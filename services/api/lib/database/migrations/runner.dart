import 'dart:io';

import 'package:postgres/postgres.dart';

Future<void> applyMigrations({
  required Connection connection,
  required Directory migrationsDirectory,
}) async {
  final migrations = await _loadMigrations(migrationsDirectory);

  await connection.runTx((transaction) async {
    await transaction.execute('SELECT pg_advisory_xact_lock(1296389708, 1)');
    await transaction.execute('''
      CREATE TABLE IF NOT EXISTS schema_migrations (
        version TEXT PRIMARY KEY,
        applied_at TIMESTAMPTZ NOT NULL DEFAULT now()
      )
    ''');

    final rows = await transaction.execute(
      'SELECT version FROM schema_migrations',
    );
    final appliedVersions = rows.map((row) => row[0] as String).toSet();

    for (final migration in migrations) {
      if (appliedVersions.contains(migration.version)) continue;

      if (migration.sql.trim().isNotEmpty) {
        await transaction.execute(
          migration.sql,
          queryMode: QueryMode.simple,
        );
      }
      await transaction.execute(
        Sql.named('INSERT INTO schema_migrations (version) VALUES (@version)'),
        parameters: {'version': migration.version},
      );
    }
  });
}

Future<List<_Migration>> _loadMigrations(Directory directory) async {
  final entities = await directory
      .list(followLinks: false)
      .where((entity) => entity is File && entity.path.endsWith('.sql'))
      .toList();
  entities.sort((left, right) => left.path.compareTo(right.path));

  final migrations = <_Migration>[];
  final versions = <String>{};
  final filenamePattern = RegExp(r'^\d{4}_[a-z0-9_]+\.sql$');

  for (final entity in entities) {
    final filename = entity.uri.pathSegments.last;
    if (!filenamePattern.hasMatch(filename) || !versions.add(filename)) {
      throw const FormatException('Invalid migration filename.');
    }

    migrations.add(
      _Migration(
        version: filename,
        sql: await File.fromUri(entity.uri).readAsString(),
      ),
    );
  }

  return migrations;
}

class _Migration {
  const _Migration({required this.version, required this.sql});

  final String version;
  final String sql;
}
