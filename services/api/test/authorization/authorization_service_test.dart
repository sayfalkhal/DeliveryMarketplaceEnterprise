import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test(
    'each exact action grant is independent and record scope is exact',
    () async {
      final settings = _connectionSettings(Platform.environment);
      final connection = await _connectOrFail(settings);
      final schema =
          't022_authorization_${pid}_${DateTime.now().microsecondsSinceEpoch}';
      var schemaCreated = false;

      try {
        await connection.execute('CREATE SCHEMA "$schema"');
        schemaCreated = true;
        await connection.execute('SET search_path TO "$schema"');
        await applyMigrations(
          connection: connection,
          migrationsDirectory: Directory('lib/database/migrations'),
        );

        const screenKey = 't022.test_screen';
        final accountIds = <AuthorizationAction, int>{};
        for (final action in AuthorizationAction.values) {
          final roleKey = 't022_role_${action.name}';
          final roleRows = await connection.execute(
            Sql.named('''
              INSERT INTO roles (role_key, display_name, is_system_role, is_staff_role)
              VALUES (@roleKey, @displayName, FALSE, FALSE)
              RETURNING role_id
            '''),
            parameters: {
              'roleKey': roleKey,
              'displayName': 'T022 ${action.name} Test Role',
            },
          );
          expect(roleRows, hasLength(1));
          final roleId = roleRows.first[0] as int;
          final account = await AccountRepository(connection).createAccount(
            roleKey: roleKey,
            status: 'active',
          );
          accountIds[action] = account.accountId;

          final permissionRows = await connection.execute(
            Sql.named('''
              INSERT INTO permissions (screen_key, action_key)
              VALUES (@screenKey, @actionKey)
              RETURNING permission_id
            '''),
            parameters: {'screenKey': screenKey, 'actionKey': action.name},
          );
          expect(permissionRows, hasLength(1));
          await connection.execute(
            Sql.named('''
              INSERT INTO role_permission_grants (role_id, permission_id)
              VALUES (@roleId, @permissionId)
            '''),
            parameters: {
              'roleId': roleId,
              'permissionId': permissionRows.first[0] as int,
            },
          );
        }

        final ungrantedRole = await connection.execute(
          Sql.named('''
            INSERT INTO roles (role_key, display_name, is_system_role, is_staff_role)
            VALUES (@roleKey, @displayName, FALSE, FALSE)
            RETURNING role_id
          '''),
          parameters: {
            'roleKey': 't022_role_without_grant',
            'displayName': 'T022 Role Without Grant',
          },
        );
        final ungrantedAccount = await connection.execute(
          Sql.named('''
            INSERT INTO accounts (role_id, status)
            VALUES (@roleId, 'active')
            RETURNING account_id
          '''),
          parameters: {'roleId': ungrantedRole.first[0] as int},
        );
        final authorization = AuthorizationService(
          AuthorizationRepository(connection),
        );

        for (final grantedAction in AuthorizationAction.values) {
          for (final checkedAction in AuthorizationAction.values) {
            expect(
              await authorization.allowsAction(
                accountId: accountIds[grantedAction]!,
                screenKey: screenKey,
                action: checkedAction,
              ),
              checkedAction == grantedAction,
              reason:
                  '${grantedAction.name} must only allow itself; '
                  '${checkedAction.name} must be denied otherwise.',
            );
          }
        }

        expect(
          await authorization.allowsAction(
            accountId: ungrantedAccount.first[0] as int,
            screenKey: screenKey,
            action: AuthorizationAction.view,
          ),
          isFalse,
        );
        expect(
          await authorization.allowsAction(
            accountId: 9223372036854770000,
            screenKey: screenKey,
            action: AuthorizationAction.view,
          ),
          isFalse,
        );
        expect(
          await authorization.allowsAction(
            accountId: accountIds[AuthorizationAction.view]!,
            screenKey: 't022.ungranted_screen',
            action: AuthorizationAction.view,
          ),
          isFalse,
        );
        expect(
          await authorization.allowsAction(
            accountId: accountIds[AuthorizationAction.view]!,
            screenKey: '',
            action: AuthorizationAction.view,
          ),
          isFalse,
          reason: 'A blank screen key must be denied.',
        );

        await expectLater(
          connection.execute(
            Sql.named('''
              INSERT INTO permissions (screen_key, action_key)
              VALUES (@screenKey, @actionKey)
            '''),
            parameters: {
              'screenKey': screenKey,
              'actionKey': 'unrecognized',
            },
          ),
          throwsA(isA<Exception>()),
          reason: 'The schema must reject an unrecognized action key.',
        );

        final secondViewAccount =
            await AccountRepository(connection).createAccount(
          roleKey: 't022_role_view',
          status: 'active',
        );

        const resourceKey = 't022.test_resource';
        const recordKey = 'record-001';
        final viewAccountId = accountIds[AuthorizationAction.view]!;
        await connection.execute(
          Sql.named('''
            INSERT INTO account_resource_scopes
              (account_id, resource_key, record_key)
            VALUES (@accountId, @resourceKey, @recordKey)
          '''),
          parameters: {
            'accountId': viewAccountId,
            'resourceKey': resourceKey,
            'recordKey': recordKey,
          },
        );

        expect(
          await authorization.allowsRecordAction(
            accountId: viewAccountId,
            screenKey: screenKey,
            action: AuthorizationAction.view,
            resourceKey: resourceKey,
            recordKey: recordKey,
          ),
          isTrue,
        );
        expect(
          await authorization.allowsRecordAction(
            accountId: viewAccountId,
            screenKey: screenKey,
            action: AuthorizationAction.view,
            resourceKey: 't022.other_resource',
            recordKey: recordKey,
          ),
          isFalse,
        );
        expect(
          await authorization.allowsRecordAction(
            accountId: viewAccountId,
            screenKey: screenKey,
            action: AuthorizationAction.view,
            resourceKey: resourceKey,
            recordKey: 'other-record',
          ),
          isFalse,
        );
        expect(
          await authorization.allowsRecordAction(
            accountId: secondViewAccount.accountId,
            screenKey: screenKey,
            action: AuthorizationAction.view,
            resourceKey: resourceKey,
            recordKey: recordKey,
          ),
          isFalse,
          reason:
              'A second account with the same view grant must still need its own record scope.',
        );
        expect(
          await authorization.allowsRecordAction(
            accountId: accountIds[AuthorizationAction.add]!,
            screenKey: screenKey,
            action: AuthorizationAction.add,
            resourceKey: resourceKey,
            recordKey: recordKey,
          ),
          isFalse,
          reason: 'Record scope is account-specific.',
        );
        expect(
          await authorization.allowsRecordAction(
            accountId: viewAccountId,
            screenKey: screenKey,
            action: AuthorizationAction.view,
            resourceKey: '',
            recordKey: recordKey,
          ),
          isFalse,
        );
        expect(
          await authorization.allowsRecordAction(
            accountId: viewAccountId,
            screenKey: screenKey,
            action: AuthorizationAction.view,
            resourceKey: resourceKey,
            recordKey: '',
          ),
          isFalse,
        );
      } finally {
        try {
          if (schemaCreated) {
            await connection.execute('DROP SCHEMA "$schema" CASCADE');
          }
        } finally {
          await closePostgresConnection(connection);
        }
      }
    },
  );
}

_ConnectionSettings _connectionSettings(Map<String, String> environment) {
  const requiredNames = ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD'];
  final missingNames = requiredNames.where((name) {
    final value = environment[name];
    return value == null || value.trim().isEmpty;
  });
  if (missingNames.isNotEmpty) {
    throw FormatException(
      'Missing required settings: ${missingNames.join(', ')}.',
    );
  }

  final rawPort = environment['PGPORT'];
  final port = rawPort == null ? 5432 : int.tryParse(rawPort);
  if (port == null || port < 1 || port > 65535) {
    throw const FormatException('PGPORT must be an integer from 1 to 65535.');
  }

  final sslMode = switch (environment['PGSSLMODE']) {
    null || 'require' => SslMode.require,
    'disable' => SslMode.disable,
    _ => throw const FormatException('PGSSLMODE must be require or disable.'),
  };

  return _ConnectionSettings(
    host: environment['PGHOST']!.trim(),
    port: port,
    database: environment['PGDATABASE']!.trim(),
    username: environment['PGUSER']!.trim(),
    password: environment['PGPASSWORD']!,
    sslMode: sslMode,
  );
}

Future<Connection> _connectOrFail(_ConnectionSettings settings) async {
  try {
    return await openPostgresConnection(
      host: settings.host,
      port: settings.port,
      database: settings.database,
      username: settings.username,
      password: settings.password,
      sslMode: settings.sslMode,
    );
  } catch (_) {
    throw StateError('PostgreSQL connection failed; verify PG* settings.');
  }
}

class _ConnectionSettings {
  const _ConnectionSettings({
    required this.host,
    required this.port,
    required this.database,
    required this.username,
    required this.password,
    required this.sslMode,
  });

  final String host;
  final int port;
  final String database;
  final String username;
  final String password;
  final SslMode sslMode;
}
