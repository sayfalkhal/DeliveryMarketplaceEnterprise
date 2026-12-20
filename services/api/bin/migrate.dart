import 'dart:io';

import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:postgres/postgres.dart';

Future<void> main() async {
  Connection? connection;
  try {
    final environment = Platform.environment;
    connection = await openPostgresConnection(
      host: _requiredSetting(environment, 'PGHOST'),
      port: _port(environment),
      database: _requiredSetting(environment, 'PGDATABASE'),
      username: _requiredSetting(environment, 'PGUSER'),
      password: _requiredSetting(environment, 'PGPASSWORD'),
      sslMode: _sslMode(environment),
    );

    final migrationsDirectory = Directory.fromUri(
      Platform.script.resolve('../lib/database/migrations/'),
    );
    await applyMigrations(
      connection: connection,
      migrationsDirectory: migrationsDirectory,
    );
    stdout.writeln('Database migrations complete.');
  } on FormatException catch (error) {
    stderr.writeln(error.message);
    exitCode = 1;
  } catch (_) {
    stderr.writeln('Database migration failed.');
    exitCode = 1;
  } finally {
    if (connection != null) {
      try {
        await closePostgresConnection(connection);
      } catch (_) {
        stderr.writeln('Database connection cleanup failed.');
        exitCode = 1;
      }
    }
  }
}

String _requiredSetting(Map<String, String> environment, String name) {
  final rawValue = environment[name];
  final value = name == 'PGPASSWORD' ? rawValue : rawValue?.trim();
  if (value == null || (name != 'PGPASSWORD' && value.isEmpty)) {
    throw FormatException('Required environment variable $name is missing.');
  }
  return value;
}

int _port(Map<String, String> environment) {
  final rawPort = environment['PGPORT'];
  if (rawPort == null) return 5432;

  final port = int.tryParse(rawPort);
  if (port == null || port < 1 || port > 65535) {
    throw const FormatException('PGPORT must be an integer from 1 to 65535.');
  }
  return port;
}

SslMode _sslMode(Map<String, String> environment) {
  switch (environment['PGSSLMODE']) {
    case null:
    case 'require':
      return SslMode.require;
    case 'disable':
      return SslMode.disable;
    default:
      throw const FormatException('PGSSLMODE must be require or disable.');
  }
}
