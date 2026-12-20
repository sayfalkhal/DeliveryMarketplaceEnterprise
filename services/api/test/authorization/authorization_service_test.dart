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
    'authorization requires an exact action grant and exact record scope',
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

        const roleKey = 't022_dynamic_role';
        final roleRows = await connection.execute(
          Sql.named('''
            INSERT INTO roles (role_key, display_name, is_system_role)
            VALUES (@roleKey, @displayName, FALSE)
            RETURNING role_id
          '''),
          parameters: {
            'roleKey': roleKey,
            'displayName': 'T022 Dynamic Test Role',
          },
        );
        expect(roleRows, hasLength(1));
        final roleId = roleRows.first[0] as int;

        final accounts = AccountRepository(connection);
        final account = await accounts.createAccount(
          roleKey: roleKey,
          status: 'active',
        );
        final otherAccount = await accounts.createAccount(
          roleKey: roleKey,
          status: 'active',
        );

        const screenKey = 't022.test_screen';
        final permissionRows = await connection.execute(
          Sql.named('''
            INSERT INTO permissions (screen_key, action_key)
            VALUES (@screenKey, @actionKey)
            RETURNING permission_id
          '''),
          parameters: {
            'screenKey': screenKey,
            'actionKey': AuthorizationAction.view.name,
          },
        );
        expect(permissionRows, hasLength(1));
        final permissionId = permissionRows.first[0] as int;

        await connection.execute(
          Sql.named('''
            INSERT INTO role_permission_grants (role_id, permission_id)
            VALUES (@roleId, @permissionId)
          '''),
          parameters: {'roleId': roleId, 'permissionId': permissionId},
        );

        const resourceKey = 't022.test_resource';
        const recordKey = 'record-001';
        await connection.execute(
          Sql.named('''
            INSERT INTO account_resource_scopes
              (account_id, resource_key, record_key)
            VALUES (@accountId, @resourceKey, @recordKey)
          '''),
          parameters: {
            'accountId': account.accountId,
            'resourceKey': resourceKey,
            'recordKey': recordKey,
          },
        );

        final authorization = AuthorizationService(
          AuthorizationRepository(connection),
        );

        expect(
          await authorization.allowsAction(
            accountId: account.accountId,
            screenKey: screenKey,
            action: AuthorizationAction.view,
          ),
          isTrue,
        );

        for (final action in AuthorizationAction.values.where(
          (action) => action != AuthorizationAction.view,
        )) {
          expect(
            await authorization.allowsAction(
              accountId: account.accountId,
              screenKey: screenKey,
              action: action,
            ),
            isFalse,
            reason: 'A view grant must not imply ${action.name}.',
          );
        }

        expect(
          await authorization.allowsAction(
            accountId: account.accountId,
            screenKey: 't022.ungranted_screen',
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
            accountId: account.accountId,
            screenKey: '',
            action: AuthorizationAction.view,
          ),
          isFalse,
        );

        expect(
          await authorization.allowsRecordAction(
            accountId: account.accountId,
            screenKey: screenKey,
            action: AuthorizationAction.view,
            resourceKey: resourceKey,
            recordKey: recordKey,
          ),
          isTrue,
        );

        expect(
          await authorization.allowsRecordAction(
            accountId: otherAccount.accountId,
            screenKey: screenKey,
            action: AuthorizationAction.view,
            resourceKey: resourceKey,
            recordKey: recordKey,
          ),
          isFalse,
        );
        expect(
          await authorization.allowsRecordAction(
            accountId: account.accountId,
            screenKey: screenKey,
            action: AuthorizationAction.view,
            resourceKey: 't022.other_resource',
            recordKey: recordKey,
          ),
          isFalse,
        );
        expect(
          await authorization.allowsRecordAction(
            accountId: account.accountId,
            screenKey: screenKey,
            action: AuthorizationAction.view,
            resourceKey: resourceKey,
            recordKey: 'other-record',
          ),
          isFalse,
        );
        expect(
          await authorization.allowsRecordAction(
            accountId: account.accountId,
            screenKey: screenKey,
            action: AuthorizationAction.add,
            resourceKey: resourceKey,
            recordKey: recordKey,
          ),
          isFalse,
        );
        expect(
          await authorization.allowsRecordAction(
            accountId: account.accountId,
            screenKey: screenKey,
            action: AuthorizationAction.view,
            resourceKey: '',
            recordKey: recordKey,
          ),
          isFalse,
        );
        expect(
          await authorization.allowsRecordAction(
            accountId: account.accountId,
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
