import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test(
    'quote snapshots keep public/private data separate and append-only',
    () async {
      final connection = await _connect(Platform.environment);
      final schema =
          't048_quote_${pid}_${DateTime.now().microsecondsSinceEpoch}';
      var schemaCreated = false;
      try {
        await connection.execute('CREATE SCHEMA "$schema"');
        schemaCreated = true;
        await connection.execute('SET search_path TO "$schema"');
        await applyMigrations(
          connection: connection,
          migrationsDirectory: Directory('lib/database/migrations'),
        );

        final customer = await AccountRepository(connection).createAccount(
          roleKey: 'customer',
          status: 't048-test-customer-active',
        );
        final requestSnapshot = <String, Object?>{
          'lines': [
            {'storeId': 101, 'branchId': 201, 'productId': 301, 'quantity': 2},
          ],
          'reportCurrency': 'USD',
        };
        final publicSnapshot = <String, Object?>{
          'items': [
            {
              'storeId': 101,
              'branchId': 201,
              'productId': 301,
              'quantity': 2,
              'currency': 'USD',
              'originalMinor': '1000',
              'customerPayableMinor': '900',
            },
          ],
          'totalsByCurrency': {'USD': '900'},
          'sourceVersions': {'branchPriceVersionId': 401},
        };
        final privateSnapshot = <String, Object?>{
          'merchantFunding': [
            {
              'source': 'commission',
              'agreementVersionId': 501,
              'sourceAmountMinor': '100',
            },
          ],
        };
        final sourceVersions = <String, Object?>{
          'branchPriceVersionIds': [401],
          'deliveryFeeVersionId': 601,
          'fxRateVersionId': 701,
        };
        final insert = await connection.execute(
          Sql.named('''
          INSERT INTO quote_snapshots (
            customer_account_id, request_snapshot, public_snapshot,
            private_snapshot, source_versions
          ) VALUES (
            @customerAccountId, @requestSnapshot::jsonb, @publicSnapshot::jsonb,
            @privateSnapshot::jsonb, @sourceVersions::jsonb
          ) RETURNING quote_id
        '''),
          parameters: {
            'customerAccountId': customer.accountId,
            'requestSnapshot': jsonEncode(requestSnapshot),
            'publicSnapshot': jsonEncode(publicSnapshot),
            'privateSnapshot': jsonEncode(privateSnapshot),
            'sourceVersions': jsonEncode(sourceVersions),
          },
        );
        final quoteId = insert.single[0] as int;
        final storedRows = await connection.execute(
          Sql.named('''
          SELECT customer_account_id, request_snapshot, public_snapshot,
                 private_snapshot, source_versions
          FROM quote_snapshots WHERE quote_id=@quoteId
        '''),
          parameters: {'quoteId': quoteId},
        );
        expect(storedRows, hasLength(1));
        final stored = storedRows.single;
        expect(stored[0], customer.accountId);
        final storedRequest = _jsonObject(stored[1]);
        final storedPublic = _jsonObject(stored[2]);
        final storedPrivate = _jsonObject(stored[3]);
        final storedVersions = _jsonObject(stored[4]);
        expect(storedRequest, requestSnapshot);
        expect(storedPublic, publicSnapshot);
        expect(storedPrivate, privateSnapshot);
        expect(storedVersions, sourceVersions);
        expect(jsonEncode(storedPublic), isNot(contains('merchantFunding')));
        expect(jsonEncode(storedPublic), isNot(contains('agreementVersionId')));

        await _expectDatabaseReject(
          connection.execute(
            Sql.named('''
            UPDATE quote_snapshots SET public_snapshot=@snapshot::jsonb
            WHERE quote_id=@quoteId
          '''),
            parameters: {
              'quoteId': quoteId,
              'snapshot': jsonEncode({'tampered': true}),
            },
          ),
        );
        await _expectDatabaseReject(
          connection.execute(
            Sql.named('DELETE FROM quote_snapshots WHERE quote_id=@quoteId'),
            parameters: {'quoteId': quoteId},
          ),
        );
        await _expectDatabaseReject(
          connection.execute('TRUNCATE quote_snapshots'),
        );
        final afterRejectedMutations = await connection.execute(
          Sql.named('''
          SELECT public_snapshot FROM quote_snapshots WHERE quote_id=@quoteId
        '''),
          parameters: {'quoteId': quoteId},
        );
        expect(afterRejectedMutations, hasLength(1));
        expect(_jsonObject(afterRejectedMutations.single[0]), publicSnapshot);
      } finally {
        if (schemaCreated) {
          await connection.execute('DROP SCHEMA "$schema" CASCADE');
        }
        await closePostgresConnection(connection);
      }
    },
  );
}

Map<String, Object?> _jsonObject(Object? value) {
  final decoded = value is String ? jsonDecode(value) : value;
  return Map<String, Object?>.from(decoded as Map);
}

Future<void> _expectDatabaseReject(Future<Object?> operation) async {
  await expectLater(operation, throwsA(isA<ServerException>()));
}

Future<Connection> _connect(Map<String, String> environment) async {
  final requiredSettings = <String, String>{};
  for (final key in ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD']) {
    final value = environment[key]?.trim();
    if (value == null || value.isEmpty) {
      throw FormatException('Missing PostgreSQL setting $key.');
    }
    requiredSettings[key] = value;
  }
  final sslMode = switch (environment['PGSSLMODE']) {
    null || 'require' => SslMode.require,
    'disable' => SslMode.disable,
    'verify-full' => SslMode.verifyFull,
    _ => throw const FormatException('Unsupported PGSSLMODE.'),
  };
  return openPostgresConnection(
    host: requiredSettings['PGHOST']!,
    port: int.tryParse(environment['PGPORT'] ?? '5432') ?? 5432,
    database: requiredSettings['PGDATABASE']!,
    username: requiredSettings['PGUSER']!,
    password: requiredSettings['PGPASSWORD']!,
    sslMode: sslMode,
    sslRootCertFile: sslMode == SslMode.verifyFull
        ? environment['PGSSLROOTCERT_FILE']
        : null,
  );
}
