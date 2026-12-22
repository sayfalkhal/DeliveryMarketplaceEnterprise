import 'dart:io';

import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:postgres/postgres.dart';

Future<void> main() async {
  Connection? connection;
  try {
    final environment = Platform.environment;
    final appEnv = _requiredSetting(environment, 'APP_ENV');
    if (!const {'dev', 'test', 'prod'}.contains(appEnv)) {
      throw const FormatException('APP_ENV must be dev, test, or prod.');
    }
    final (sslMode, sslRootCertFile) = _sslConfig(environment, appEnv);
    connection = await openPostgresConnection(
      host: _requiredSetting(environment, 'PGHOST'),
      port: _port(environment),
      database: _requiredSetting(environment, 'PGDATABASE'),
      username: _requiredSetting(environment, 'PGUSER'),
      password: _requiredSetting(environment, 'PGPASSWORD'),
      sslMode: sslMode,
      sslRootCertFile: sslRootCertFile,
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

(SslMode, String?) _sslConfig(Map<String, String> environment, String appEnv) {
  final rawMode = environment['PGSSLMODE'];
  if (appEnv == 'prod') {
    if (rawMode != 'verify-full') {
      throw const FormatException('Production requires PGSSLMODE=verify-full.');
    }
    return (
      SslMode.verifyFull,
      _requiredSetting(environment, 'PGSSLROOTCERT_FILE'),
    );
  }

  switch (rawMode) {
    case 'disable':
      if (environment.containsKey('PGSSLROOTCERT_FILE')) {
        throw const FormatException(
          'PGSSLROOTCERT_FILE is only valid with PostgreSQL TLS verify-full.',
        );
      }
      return (SslMode.disable, null);
    case 'require':
      if (environment.containsKey('PGSSLROOTCERT_FILE')) {
        throw const FormatException(
          'PGSSLROOTCERT_FILE is only valid with PostgreSQL TLS verify-full.',
        );
      }
      return (SslMode.require, null);
    case 'verify-full':
      return (
        SslMode.verifyFull,
        _requiredSetting(environment, 'PGSSLROOTCERT_FILE'),
      );
    default:
      throw const FormatException(
        'Non-production PGSSLMODE must be explicitly set to disable, require, or verify-full.',
      );
  }
}
