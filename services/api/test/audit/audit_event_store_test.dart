import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test(
    'stores successful and failed login facts without payload fields',
    () async {
      final settings = _connectionSettings(Platform.environment);
      final connection = await _connectOrFail(settings);
      final schema =
          't026_audit_' +
          pid.toString() +
          '_' +
          DateTime.now().microsecondsSinceEpoch.toString();
      var schemaCreated = false;

      try {
        await connection.execute('CREATE SCHEMA "$schema"');
        schemaCreated = true;
        await connection.execute('SET search_path TO "$schema"');
        await applyMigrations(
          connection: connection,
          migrationsDirectory: Directory('lib/database/migrations'),
        );

        final account = await AccountRepository(connection)
            .createAccount(roleKey: 'admin', status: 'test-staff-active');
        final store = AuditEventStore(connection);
        final success = await store.append(
          actorAccountId: account.accountId,
          operationKey: 'auth.employee.login',
          resultKey: 'success',
        );
        final failure = await store.append(
          operationKey: 'auth.employee.login',
          resultKey: 'failure',
        );

        expect(success.actorAccountId, account.accountId);
        expect(success.operationKey, 'auth.employee.login');
        expect(success.resultKey, 'success');
        expect(success.occurredAt.isUtc, isTrue);
        expect(failure.actorAccountId, isNull);
        expect(failure.subjectAccountId, isNull);
        expect(failure.operationKey, 'auth.employee.login');
        expect(failure.resultKey, 'failure');

        final rows = await connection.execute('''
        SELECT actor_account_id, subject_account_id, operation_key, result_key
        FROM audit_events
        ORDER BY event_id
      ''');
        expect(rows.length, 2);
        expect(rows[0][0], account.accountId);
        expect(rows[0][2], 'auth.employee.login');
        expect(rows[0][3], 'success');
        expect(rows[1][0], isNull);
        expect(rows[1][2], 'auth.employee.login');
        expect(rows[1][3], 'failure');

        final columns = await connection.execute('''
        SELECT column_name
        FROM information_schema.columns
        WHERE table_schema = current_schema()
          AND table_name = 'audit_events'
        ORDER BY ordinal_position
      ''');
        expect(columns.map((row) => row[0] as String).toList(), [
          'event_id',
          'actor_account_id',
          'subject_account_id',
          'operation_key',
          'occurred_at',
          'result_key',
        ]);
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

  test(
    'transactional audit appends commit or roll back with their operation',
    () async {
      final settings = _connectionSettings(Platform.environment);
      final connection = await _connectOrFail(settings);
      final schema =
          't026_audit_tx_${pid}_${DateTime.now().microsecondsSinceEpoch}';
      var schemaCreated = false;

      try {
        await connection.execute('CREATE SCHEMA "$schema"');
        schemaCreated = true;
        await connection.execute('SET search_path TO "$schema"');
        await applyMigrations(
          connection: connection,
          migrationsDirectory: Directory('lib/database/migrations'),
        );

        final store = AuditEventStore(connection);
        final committed = await connection.runTx((transaction) async {
          return store.appendInTransaction(
            transaction,
            operationKey: 'admin.role.create',
            resultKey: 'success',
          );
        });
        expect(committed.operationKey, 'admin.role.create');

        await expectLater(
          connection.runTx<void>((transaction) async {
            await store.appendInTransaction(
              transaction,
              operationKey: 'admin.role.create',
              resultKey: 'failure',
            );
            throw StateError('test transaction rollback');
          }),
          throwsA(isA<StateError>()),
        );

        final rows = await connection.execute(
          'SELECT operation_key, result_key FROM audit_events',
        );
        expect(rows, hasLength(1));
        expect(rows.single[0], 'admin.role.create');
        expect(rows.single[1], 'success');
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

  test(
    'rejects unsafe keys and prevents update, delete, and truncate',
    () async {
      final settings = _connectionSettings(Platform.environment);
      final connection = await _connectOrFail(settings);
      final schema =
          't026_append_only_' +
          pid.toString() +
          '_' +
          DateTime.now().microsecondsSinceEpoch.toString();
      var schemaCreated = false;

      try {
        await connection.execute('CREATE SCHEMA "$schema"');
        schemaCreated = true;
        await connection.execute('SET search_path TO "$schema"');
        await applyMigrations(
          connection: connection,
          migrationsDirectory: Directory('lib/database/migrations'),
        );

        final account = await AccountRepository(connection)
            .createAccount(roleKey: 'admin', status: 'test-staff-active');
        final store = AuditEventStore(connection);
        final event = await store.append(
          actorAccountId: account.accountId,
          operationKey: 'admin.account.credentials.set',
          resultKey: 'denied',
        );

        await expectLater(
          store.append(
            actorAccountId: account.accountId,
            operationKey: 'AUTH.employee.login',
            resultKey: 'failure',
          ),
          throwsA(isA<ArgumentError>()),
        );
        await expectLater(
          store.append(
            actorAccountId: account.accountId,
            operationKey: 'admin.role.rename',
            resultKey: 'invalid-result',
          ),
          throwsA(isA<ArgumentError>()),
        );

        await expectLater(
          connection.execute(
            Sql.named('''
            UPDATE audit_events
            SET result_key = 'success'
            WHERE event_id = @event_id:int8
          '''),
            parameters: {'event_id': event.eventId},
          ),
          throwsA(anything),
        );
        await expectLater(
          connection.execute(
            Sql.named('''
            DELETE FROM audit_events
            WHERE event_id = @event_id:int8
          '''),
            parameters: {'event_id': event.eventId},
          ),
          throwsA(anything),
        );
        await expectLater(
          connection.execute('TRUNCATE audit_events'),
          throwsA(anything),
        );

        final rows = await connection.execute('''
        SELECT event_id, result_key FROM audit_events ORDER BY event_id
      ''');
        expect(rows.length, 1);
        expect(rows.single[0], event.eventId);
        expect(rows.single[1], 'denied');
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
  test('allows only the defined approval audit keys and outcomes', () async {
    final settings = _connectionSettings(Platform.environment);
    final connection = await _connectOrFail(settings);
    final schema =
        't027_approval_audit_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;

    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );

      final store = AuditEventStore(connection);
      final cases = <(String, String)>[
        ('admin.approval.request', 'success'),
        ('admin.approval.list', 'success'),
        ('admin.approval.review', 'approved'),
        ('admin.approval.review', 'rejected'),
        ('admin.promotions.coupons.create', 'success'),
        ('admin.promotions.coupons.setEnabled', 'success'),
        ('admin.customer_promotion_segments.create', 'success'),
        ('admin.customer_promotion_segments.assign', 'success'),
        ('admin.customer_promotion_segments.remove', 'success'),
        ('admin.loyalty.programs.create', 'success'),
        ('admin.loyalty.programs.setEnabled', 'approved'),
        ('admin.loyalty.programs.setEnabled', 'success'),
        ('loyalty.trusted_event.apply', 'success'),
      ];
      for (final (operationKey, resultKey) in cases) {
        final event = await store.append(
          operationKey: operationKey,
          resultKey: resultKey,
        );
        expect(event.operationKey, operationKey);
        expect(event.resultKey, resultKey);
      }

      await expectLater(
        store.append(
          operationKey: 'admin.approval.execute',
          resultKey: 'success',
        ),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        store.append(
          operationKey: 'admin.approval.review',
          resultKey: 'approved-with-custom-text',
        ),
        throwsA(isA<ArgumentError>()),
      );

      final rows = await connection.execute('''
        SELECT operation_key, result_key
        FROM audit_events
        ORDER BY event_id
      ''');
      expect(
        rows.map((row) => (row[0] as String, row[1] as String)).toList(),
        cases,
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
  });
}

_ConnectionSettings _connectionSettings(Map<String, String> environment) {
  const requiredNames = ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD'];
  final missing = requiredNames.where((name) {
    final value = environment[name];
    return value == null || value.trim().isEmpty;
  });
  if (missing.isNotEmpty) {
    throw FormatException(
      'Missing PostgreSQL settings: ' + missing.join(', ') + '.',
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
