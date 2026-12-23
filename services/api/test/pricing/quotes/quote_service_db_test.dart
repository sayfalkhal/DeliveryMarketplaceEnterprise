import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_models.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_repository.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_service.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/evaluation/promotion_evaluator_models.dart';
import 'package:delivery_marketplace_api/promotions/funding/promotion_funding_attributor.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test('quote service stores exact server calculation and reprices from stored input', () async {
    final connection = await _connect(Platform.environment);
    final schema =
        't048_quote_service_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;
    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );

      final customer = await AccountRepository(
        connection,
      ).createAccount(roleKey: 'customer', status: 't048-test-customer-active');
      final context = _TestContextProvider();
      final sources = _TestSourceProvider();
      final repository = QuoteRepository(connection);
      final service = QuoteService(
        repository: repository,
        contextProvider: context,
        sourceProvider: sources,
        pointsBalanceProvider: _TestPointsBalanceProvider(),
      );
      final request = _request();

      final quote = await service.createQuote(
        customerAccountId: customer.accountId,
        request: request,
      );
      expect(quote.publicSnapshot.itemSubtotalMinor, BigInt.from(5));
      expect(quote.publicSnapshot.deliveryFeeMinor, BigInt.from(25));
      expect(quote.publicSnapshot.discountMinor, BigInt.zero);
      expect(quote.publicSnapshot.totalMinor, BigInt.from(30));
      expect(quote.publicSnapshot.currency, FxCurrency.LBP);
      expect(quote.publicSnapshot.loyaltyPointsBalance, BigInt.from(73));
      expect(
        quote.publicSnapshot.toJson(),
        containsPair('loyaltyPointsBalance', '73'),
      );
      expect(
        quote.publicSnapshot.publicVersionRefs['branchPriceVersionId'],
        11,
      );
      final publicJson = jsonEncode(quote.toJson());
      expect(publicJson, isNot(contains('merchantAgreement')));
      expect(publicJson, isNot(contains('privateCommissionRef')));
      expect(publicJson, isNot(contains('privateSnapshot')));

      expect(
        (await service.getQuote(
          customerAccountId: customer.accountId,
          quoteId: quote.quoteId,
        )).quoteId,
        quote.quoteId,
      );
      await expectLater(
        service.getQuote(
          customerAccountId: customer.accountId + 100,
          quoteId: quote.quoteId,
        ),
        throwsA(isA<QuoteNotFoundException>()),
      );

      expect(
        (await service.validateQuote(
          customerAccountId: customer.accountId,
          quoteId: quote.quoteId,
        )).status,
        QuoteValidationStatus.current,
      );
      sources.unitPriceMinor = BigInt.from(200);
      sources.publicPriceVersionId = 12;
      sources.privateSnapshot = const {
        'privateCommissionRef': 'fixture-private-ref-2',
      };
      sources.sourceVersions = const {'privateSourceVersion': 92};
      final validation = await service.validateQuote(
        customerAccountId: customer.accountId,
        quoteId: quote.quoteId,
      );
      expect(validation.status, QuoteValidationStatus.stale);
      expect(validation.repriceRequired, isTrue);
      expect(
        validation.changedPublicVersionRefs,
        contains('branchPriceVersionId'),
      );
      expect(validation.changedPublicVersionRefs, contains('quotePricing'));
      expect(
        validation.changedPublicVersionRefs.join(','),
        isNot(contains('private')),
      );

      final repriced = await service.repriceQuote(
        customerAccountId: customer.accountId,
        quoteId: quote.quoteId,
      );
      expect(repriced.quote.repriceOfQuoteId, quote.quoteId);
      expect(repriced.quote.publicSnapshot.totalMinor, BigInt.from(33));
      expect(repriced.comparisonStatus, QuoteCurrencyComparison.comparable);
      expect(repriced.deltaByCurrency, {'LBP': '3'});
      final storedPrior = await service.getQuote(
        customerAccountId: customer.accountId,
        quoteId: quote.quoteId,
      );
      expect(storedPrior.publicSnapshot.totalMinor, BigInt.from(30));

      sources.sourceVersions = const {'privateSourceVersion': 93};
      sources.privateSnapshot = const {
        'privateCommissionRef': 'fixture-private-ref-3',
      };
      final privateOnlyValidation = await service.validateQuote(
        customerAccountId: customer.accountId,
        quoteId: repriced.quote.quoteId,
      );
      expect(privateOnlyValidation.status, QuoteValidationStatus.stale);
      expect(privateOnlyValidation.repriceRequired, isTrue);
      expect(
        privateOnlyValidation.changedPublicVersionRefs.join(','),
        isNot(contains('private')),
      );
      expect(
        jsonEncode(privateOnlyValidation.toJson()),
        isNot(contains('fixture-private-ref-3')),
      );

      final beforeUnsupportedIntents = await _snapshotCount(connection);
      await expectLater(
        service.createQuote(
          customerAccountId: customer.accountId,
          request: _request(couponCode: 'fixture-coupon'),
        ),
        throwsA(isA<QuoteUnsupportedIntentException>()),
      );
      await expectLater(
        service.createQuote(
          customerAccountId: customer.accountId,
          request: _request(loyaltyRedemptionRequested: true),
        ),
        throwsA(isA<QuoteUnsupportedIntentException>()),
      );
      expect(await _snapshotCount(connection), beforeUnsupportedIntents);
      expect(
        sources.loadCount,
        5,
        reason: 'unsupported intents must fail before source reads',
      );

      sources.fxVersions = const [];
      await expectLater(
        service.createQuote(
          customerAccountId: customer.accountId,
          request: request,
        ),
        throwsA(
          isA<QuotePricingException>().having(
            (error) => error.code,
            'code',
            QuoteError.missingFxVersion,
          ),
        ),
      );
      sources.fxVersions = [_fx()];

      sources.deliveryFeePolicy = null;
      await expectLater(
        service.createQuote(
          customerAccountId: customer.accountId,
          request: request,
        ),
        throwsA(
          isA<QuotePricingException>().having(
            (error) => error.code,
            'code',
            QuoteError.missingDeliveryFeePolicy,
          ),
        ),
      );
      sources.deliveryFeePolicy = _feePolicy();

      sources.deliveryFeePolicy = _feePolicy(requiresDistance: true);
      context.feeQuantities = const {};
      await expectLater(
        service.createQuote(
          customerAccountId: customer.accountId,
          request: request,
        ),
        throwsA(
          isA<QuotePricingException>().having(
            (error) => error.code,
            'code',
            QuoteError.missingDeliveryQuantity,
          ),
        ),
      );
      expect(await _snapshotCount(connection), 2);

      final loadsBeforeMissingRegion = sources.loadCount;
      context.regionKey = ' ';
      await expectLater(
        service.createQuote(
          customerAccountId: customer.accountId,
          request: request,
        ),
        throwsA(isA<QuoteContextUnavailableException>()),
      );
      expect(sources.loadCount, loadsBeforeMissingRegion);
      expect(await _snapshotCount(connection), 2);
    } finally {
      if (schemaCreated)
        await connection.execute('DROP SCHEMA "$schema" CASCADE');
      await closePostgresConnection(connection);
    }
  });
}

QuoteRequest _request({
  String? couponCode,
  bool loyaltyRedemptionRequested = false,
}) => QuoteRequest(
  lines: const [
    QuoteLineRequest(storeId: 101, branchId: 201, productId: 301, quantity: 2),
  ],
  reportCurrency: FxCurrency.LBP,
  deliveryRegionKey: 'fixture-region',
  optionalCustomerFeeAccepted: false,
  couponCode: couponCode,
  loyaltyRedemptionRequested: loyaltyRedemptionRequested,
);

FxRateVersion _fx() => FxRateVersion(
  fxRateVersionId: 701,
  policy: FxMoneyPolicy(
    sourceCurrency: FxCurrency.USD,
    targetCurrency: FxCurrency.LBP,
    rateNumerator: BigInt.from(2),
    rateDenominator: BigInt.one,
    marginNumerator: BigInt.zero,
    marginDenominator: BigInt.one,
    roundingMode: FxRoundingMode.halfUp,
  ),
  effectiveFrom: DateTime.utc(2026, 1, 1),
  state: 'approved',
  approvalId: 1,
  createdByAccountId: 2,
  createdAt: DateTime.utc(2026, 1, 1),
);

DeliveryFeePolicyVersion _feePolicy({bool requiresDistance = false}) =>
    DeliveryFeePolicyVersion(
      deliveryFeeVersionId: 601,
      fxRateVersionId: 701,
      currency: FxCurrency.LBP,
      regionKey: 'fixture-region',
      effectiveFrom: DateTime.utc(2026, 1, 1),
      state: 'approved',
      approvalId: 2,
      aggregationPolicy: DeliveryFeeAggregationPolicy.additive,
      rules: [
        DeliveryFeeRule(
          ruleOrder: 1,
          component: DeliveryFeeComponent.base,
          enabled: true,
          kind: DeliveryFeeRuleKind.flat,
          amountMinorNumerator: BigInt.from(25),
          amountMinorDenominator: BigInt.one,
          currency: FxCurrency.LBP,
          roundingMode: FxRoundingMode.halfUp,
          unitKey: 'order',
          priorityOrder: null,
          lowerBoundNumerator: null,
          lowerBoundDenominator: null,
          upperBoundNumerator: null,
          upperBoundDenominator: null,
          includeLowerBound: null,
          includeUpperBound: null,
          regionKey: null,
          windowStartUtc: null,
          windowEndUtc: null,
          includeWindowStart: null,
          includeWindowEnd: null,
        ),
        if (requiresDistance)
          DeliveryFeeRule(
            ruleOrder: 2,
            component: DeliveryFeeComponent.distance,
            enabled: true,
            kind: DeliveryFeeRuleKind.perUnit,
            amountMinorNumerator: BigInt.one,
            amountMinorDenominator: BigInt.one,
            currency: FxCurrency.LBP,
            roundingMode: FxRoundingMode.halfUp,
            unitKey: 'km',
            priorityOrder: null,
            lowerBoundNumerator: null,
            lowerBoundDenominator: null,
            upperBoundNumerator: null,
            upperBoundDenominator: null,
            includeLowerBound: null,
            includeUpperBound: null,
            regionKey: null,
            windowStartUtc: null,
            windowEndUtc: null,
            includeWindowStart: null,
            includeWindowEnd: null,
          ),
      ],
    );

FxRateVersion _feeFx() => _fx();

final class _TestContextProvider implements QuoteContextProvider {
  Map<String, DeliveryFeeQuantity> feeQuantities = const {};
  String regionKey = 'fixture-region';

  @override
  Future<List<String>> listAvailableRegions() async => const ['fixture-region'];

  @override
  Future<QuoteTrustedContext> resolve({
    required int customerAccountId,
    required QuoteRequest request,
  }) async => QuoteTrustedContext(
    atUtc: DateTime.utc(2026, 6, 1),
    regionKey: regionKey,
    feeQuantities: feeQuantities,
    customerSegmentKeys: const {},
    firstOrderEvidenceByKey: const {},
  );
}

final class _TestPointsBalanceProvider implements QuotePointsBalanceProvider {
  @override
  Future<BigInt> balanceForCustomer(int customerAccountId) async =>
      BigInt.from(73);
}

final class _TestSourceProvider implements QuoteSourceProvider {
  BigInt unitPriceMinor = BigInt.from(123);
  int publicPriceVersionId = 11;
  Map<String, Object?> privateSnapshot = const {
    'merchantAgreement': 'fixture-private-agreement',
    'privateCommissionRef': 'fixture-private-ref',
  };
  Map<String, Object?> sourceVersions = const {'privateSourceVersion': 91};
  DeliveryFeePolicyVersion? deliveryFeePolicy = _feePolicy();
  List<FxRateVersion> fxVersions = [_fx()];
  int loadCount = 0;

  @override
  Future<QuoteSourceBundle> load({
    required QuoteRequest request,
    required QuoteTrustedContext context,
  }) async {
    loadCount++;
    return QuoteSourceBundle(
      pricedLines: [
        QuotePricedLine(
          storeId: 101,
          branchId: 201,
          productId: 301,
          nameAr: 'عنصر تجريبي',
          nameEn: 'Fixture item',
          quantity: request.lines.single.quantity,
          originalUnitPriceMinor: unitPriceMinor,
          effectiveUnitPriceMinor: unitPriceMinor,
          currency: FxCurrency.USD,
          priceFingerprint: 'fixture-price-$publicPriceVersionId',
        ),
      ],
      deliveryFeePolicy: deliveryFeePolicy,
      deliveryFeeFxVersion: _feeFx(),
      fxVersions: fxVersions,
      promotions: const <PromotionDefinitionVersion>[],
      bonusItemPrices: const <PromotionEvaluationBonusPriceInput>[],
      commissionScopes: const <PromotionMerchantStoreBranchScope>[],
      commissionResolutions: const <PromotionMerchantCommissionResolution>[],
      sourceVersions: sourceVersions,
      publicVersionRefs: {'branchPriceVersionId': publicPriceVersionId},
      privateSnapshot: privateSnapshot,
    );
  }
}

Future<int> _snapshotCount(Connection connection) async {
  final rows = await connection.execute(
    'SELECT count(*)::int FROM quote_snapshots',
  );
  return rows.single[0] as int;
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
