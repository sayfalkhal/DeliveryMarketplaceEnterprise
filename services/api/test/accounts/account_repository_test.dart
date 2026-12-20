import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _approvedRoles = <(String, String, bool)>[
  ('accountant', 'Accountant', true),
  ('admin', 'Admin', true),
  ('customer', 'Customer', true),
  ('customer_support', 'Customer Support', true),
  ('data_entry', 'Data Entry', true),
  ('delivery', 'Delivery', true),
  ('super_admin', 'Super Admin', true),
  ('supervisor', 'Supervisor', true),
];

void main() {
  test('seeds approved roles idempotently and persists account role', () async {
    final settings = _connectionSettings(Platform.environment);
    final connection = await _connectOrFail(settings);
    final schema =
        't021_accounts_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;

    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      final migrations = Directory('lib/database/migrations');

      await applyMigrations(
        connection: connection,
        migrationsDirectory: migrations,
      );
      final firstSeed = await _readRoles(connection);
      expect(firstSeed, _expectedRoles());

      await applyMigrations(
        connection: connection,
        migrationsDirectory: migrations,
      );
      expect(await _readRoles(connection), _expectedRoles());

      final repository = AccountRepository(connection);
      final customerRole = await repository.findRoleByKey('customer');
      expect(customerRole, isNotNull);
      final createdAccount = await repository.createAccount(
        roleKey: 'customer',
        status: 'active',
      );
      expect(createdAccount.accountId, greaterThan(0));
      expect(createdAccount.roleKey, 'customer');

      final account = await repository.findById(createdAccount.accountId);
      expect(account, isNotNull);
      expect(account!.accountId, createdAccount.accountId);
      expect(account.roleKey, 'customer');
      expect(account.status, 'active');
      expect(account.role, isNotNull);
      expect(account.role!.roleKey, 'customer');

      await expectLater(
        repository.createAccount(roleKey: 'missing-role', status: 'active'),
        throwsA(anything),
      );
      await expectLater(
        repository.createAccount(roleKey: 'customer', status: '  '),
        throwsA(anything),
      );
      await expectLater(
        connection.execute('''
          INSERT INTO accounts (account_id, role_id, status)
          VALUES (900004, 9223372036854770000, 'active')
        '''),
        throwsA(anything),
      );
      await expectLater(
        connection.execute('''
          INSERT INTO accounts (account_id, role_id, status)
          VALUES (900005, ${customerRole!.roleId}, '  ')
        '''),
        throwsA(anything),
      );
      await expectLater(
        connection.execute('''
          INSERT INTO roles (role_key, display_name, is_system_role)
          VALUES ('   ', 'Invalid role', FALSE)
        '''),
        throwsA(anything),
      );
      await expectLater(
        connection.execute('''
          INSERT INTO roles (role_key, display_name, is_system_role)
          VALUES ('invalid-display-name', '  ', FALSE)
        '''),
        throwsA(anything),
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

List<(String, String, bool)> _expectedRoles() => _approvedRoles;

Future<List<(String, String, bool)>> _readRoles(Connection connection) async {
  final rows = await connection.execute(
    'SELECT role_key, display_name, is_system_role FROM roles ORDER BY role_key',
  );
  return rows
      .map((row) => (row[0] as String, row[1] as String, row[2] as bool))
      .toList();
}

_ConnectionSettings _connectionSettings(Map<String, String> environment) {
  const names = ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD'];
  final missing = names.where((name) {
    final value = environment[name];
    return value == null || value.trim().isEmpty;
  });
  if (missing.isNotEmpty) {
    throw FormatException('Missing required settings: ${missing.join(', ')}.');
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
