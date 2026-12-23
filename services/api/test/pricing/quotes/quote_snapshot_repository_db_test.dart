import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_models.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_repository.dart';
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
        final requestSnapshot = QuoteRequest(
          lines: const [
            QuoteLineRequest(
              storeId: 101,
              branchId: 201,
              productId: 301,
              quantity: 2,
            ),
          ],
          deliveryRegionKey: 'fixture-region',
          reportCurrency: FxCurrency.USD,
          optionalCustomerFeeAccepted: false,
        );
        final publicSnapshot = QuotePublicSnapshot(
          currency: FxCurrency.USD,
          itemLines: const [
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
          deliveryFeeLines: const [],
          promotions: const [],
          itemSubtotalMinor: BigInt.from(1000),
          deliveryFeeMinor: BigInt.zero,
          discountMinor: BigInt.from(100),
          totalMinor: BigInt.from(900),
          loyaltyPointsBalance: BigInt.from(73),
          publicVersionRefs: const {'branchPriceVersionId': 401},
        );
        final quoteRepository = QuoteRepository(connection);
        final quote = await quoteRepository.createSnapshot(
          customerAccountId: customer.accountId,
          repriceOfQuoteId: null,
          request: requestSnapshot,
          publicSnapshot: publicSnapshot,
          privateSnapshot: privateSnapshot,
          sourceVersions: sourceVersions,
        );
        final quoteId = quote.quoteId;
        final owned = await quoteRepository.findOwned(
          customerAccountId: customer.accountId,
          quoteId: quoteId,
        );
        expect(owned?.quoteId, quoteId);
        expect(
          await quoteRepository.findOwned(
            customerAccountId: customer.accountId + 1,
            quoteId: quoteId,
          ),
          isNull,
        );
        final stored = owned!;
        expect(stored.customerAccountId, customer.accountId);
        expect(stored.request.toJson(), requestSnapshot.toJson());
        expect(stored.publicSnapshot.toJson(), publicSnapshot.toJson());
        expect(stored.privateSnapshot, privateSnapshot);
        expect(stored.sourceVersions, sourceVersions);
        final clientJson = jsonEncode(stored.toJson());
        expect(clientJson, isNot(contains('merchantFunding')));
        expect(clientJson, isNot(contains('agreementVersionId')));
        expect(clientJson, isNot(contains('privateSnapshot')));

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
        expect(
          _jsonObject(afterRejectedMutations.single[0]),
          publicSnapshot.toJson(),
        );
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
