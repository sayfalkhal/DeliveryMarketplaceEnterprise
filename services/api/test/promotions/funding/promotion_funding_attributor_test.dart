import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:delivery_marketplace_api/pricing/merchant_agreements/merchant_agreement_models.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/evaluation/promotion_evaluator_models.dart';
import 'package:delivery_marketplace_api/promotions/funding/promotion_funding_attributor.dart';
import 'package:test/test.dart';

final _at = DateTime.utc(2026, 12, 23, 12);
const _fee = DeliveryFeeQuote(
  deliveryFeeVersionId: 61,
  fxRateVersionId: 62,
  currency: FxCurrency.USD,
  items: [],
  totalMinor: 500,
);

PromotionAppliedResult _applied({
  PromotionFundingSource funding = PromotionFundingSource.platform,
  int? storeId,
  BigInt? amount,
  bool delivery = false,
  int? feeId,
  int? feeFxId,
  List<PromotionEvaluationLineInput>? basisLines,
  List<String>? basisLineKeys,
}) => PromotionAppliedResult(
  promotionDefinitionId: 31,
  promotionVersionId: 32,
  kind: delivery ? PromotionKind.discountedDelivery : PromotionKind.discount,
  customerDiscountMinor: amount ?? BigInt.from(275),
  currency: FxCurrency.USD,
  fundingSource: funding,
  fundingStoreId: storeId,
  basisLineKeys: basisLineKeys ?? const ['fixture-line-1'],
  basisLines:
      basisLines ??
      [
        PromotionEvaluationLineInput(
          lineKey: 'fixture-line-1',
          productId: 11,
          storeId: 41,
          branchId: null,
          quantity: 1,
          unitPriceMinor: BigInt.from(1000),
          currency: FxCurrency.USD,
        ),
      ],
  fxRateVersionIds: const [],
  isDeliveryDiscount: delivery,
  deliveryFeeVersionId: feeId,
  deliveryFeeFxRateVersionId: feeFxId,
);

PromotionMerchantCommissionResolution _resolution({
  required PromotionCommissionStatus status,
  int store = 41,
  int? branch,
  MerchantAgreementQuote? quote,
}) => PromotionMerchantCommissionResolution(
  status: status,
  storeId: store,
  branchId: branch,
  quote: quote,
);

MerchantAgreementQuote _commission({int store = 41, BigInt? amount}) =>
    MerchantAgreementQuote(
      agreementVersionId: 91,
      storeId: store,
      branchId: null,
      scope: MerchantAgreementScope.store,
      kind: MerchantAgreementKind.fixedPerOrder,
      invoiceBasisKey: null,
      invoiceMinor: BigInt.from(1000),
      invoiceCurrency: FxCurrency.USD,
      resultMinor: amount ?? BigInt.from(80),
      agreementCurrency: FxCurrency.USD,
      fxRateVersionId: null,
      appliedFxRateVersionId: null,
      occurredAtUtc: _at,
    );

FxRateVersion _fx({
  int id = 71,
  String state = 'approved',
  DateTime? effective,
  FxCurrency source = FxCurrency.USD,
  FxCurrency target = FxCurrency.LBP,
}) => FxRateVersion(
  fxRateVersionId: id,
  policy: FxMoneyPolicy(
    sourceCurrency: source,
    targetCurrency: target,
    rateNumerator: BigInt.from(150000),
    rateDenominator: BigInt.from(100),
    marginNumerator: BigInt.zero,
    marginDenominator: BigInt.one,
    roundingMode: FxRoundingMode.halfUp,
  ),
  effectiveFrom: effective ?? DateTime.utc(2026, 12, 1),
  state: state,
  approvalId: 8,
  createdByAccountId: 9,
  createdAt: DateTime.utc(2026, 11, 1),
);

void main() {
  test('platform attribution exactly funds discount and leaves commission separate', () {
    final result = PromotionFundingAttributor.attribute(
      applied: _applied(amount: BigInt.from(275)),
      atUtc: _at,
      commissionRequested: true,
      commissionScopes: const [
        PromotionMerchantStoreBranchScope(storeId: 41, branchId: null),
      ],
      commissionResolutions: [
        _resolution(
          status: PromotionCommissionStatus.quoted,
          quote: _commission(),
        ),
      ],
      deliveryFeeQuote: null,
    );
    expect(result.fundedMinor, BigInt.from(275));
    expect(result.fundingCurrency, FxCurrency.USD);
    expect(result.allocations, hasLength(1));
    expect(result.allocations.single.source, PromotionFundingSource.platform);
    expect(result.allocations.single.amountMinor, BigInt.from(275));
    expect(
      result.commissionReferences.single.merchantCommissionMinor,
      BigInt.from(80),
    );
    expect(
      result.commissionReferences.single.status,
      PromotionCommissionStatus.quoted,
    );
    expect(
      result.commissionReferences.single.agreementScope,
      MerchantAgreementScope.store,
    );
    expect(result.toJson()['fundedMinor'], '275');
    expect(
      (result.toJson()['commissionReferences'] as List)
          .single['merchantCommissionMinor'],
      '80',
    );
  });

  test('merchant commission source rejects product discount at attribution boundary', () {
    expect(
      () => PromotionFundingAttributor.attribute(
        applied: _applied(
          funding: PromotionFundingSource.merchantCommission,
          storeId: 41,
          delivery: false,
        ),
        atUtc: _at,
        commissionRequested: false,
        commissionScopes: const [],
        commissionResolutions: const [],
        deliveryFeeQuote: null,
      ),
      throwsA(
        isA<PromotionFundingException>().having(
          (error) => error.code,
          'code',
          PromotionFundingError.invalidInput,
        ),
      ),
    );
  });

  test(
    'merchant commission shortfall needs approved supplemental allocation',
    () {
      final commissionFunding = _applied(
        funding: PromotionFundingSource.merchantCommission,
        storeId: 41,
        amount: BigInt.from(275),
        delivery: true,
        feeId: _fee.deliveryFeeVersionId,
        feeFxId: _fee.fxRateVersionId,
      );
      final quoteResolution = _resolution(
        status: PromotionCommissionStatus.quoted,
        quote: _commission(amount: BigInt.from(80)),
      );
      PromotionFundingException failureFor(
        List<PromotionFundingSupplement> supplements,
      ) {
        try {
          PromotionFundingAttributor.attribute(
            applied: commissionFunding,
            atUtc: _at,
            commissionRequested: true,
            commissionScopes: const [
              PromotionMerchantStoreBranchScope(storeId: 41, branchId: null),
            ],
            commissionResolutions: [quoteResolution],
            deliveryFeeQuote: _fee,
            supplementalSources: supplements,
          );
        } on PromotionFundingException catch (error) {
          return error;
        }
        throw StateError('Expected insufficient coverage.');
      }

      expect(
        failureFor(const []).code,
        PromotionFundingError.insufficientCoverage,
      );
      expect(
        failureFor([
          PromotionFundingSupplement(
            source: PromotionFundingSource.platform,
            storeId: null,
            branchId: null,
            approvedCoverageMinor: BigInt.from(195),
            currency: FxCurrency.USD,
            isApproved: false,
            approvedAtUtc: _at,
            approvalReference: 'fixture-unapproved',
          ),
        ]).code,
        PromotionFundingError.invalidSupplementalSource,
      );

      final result = PromotionFundingAttributor.attribute(
        applied: commissionFunding,
        atUtc: _at,
        commissionRequested: true,
        commissionScopes: const [
          PromotionMerchantStoreBranchScope(storeId: 41, branchId: null),
        ],
        commissionResolutions: [quoteResolution],
        deliveryFeeQuote: _fee,
        supplementalSources: [
          PromotionFundingSupplement(
            source: PromotionFundingSource.platform,
            storeId: null,
            branchId: null,
            approvedCoverageMinor: BigInt.from(195),
            currency: FxCurrency.USD,
            isApproved: true,
            approvedAtUtc: _at.subtract(const Duration(minutes: 1)),
            approvalReference: 'fixture-approval-901',
          ),
        ],
      );
      expect(result.fundedMinor, BigInt.from(275));
      expect(result.allocations.map((allocation) => allocation.amountMinor), [
        BigInt.from(80),
        BigInt.from(195),
      ]);
      expect(result.allocations.map((allocation) => allocation.source), [
        PromotionFundingSource.merchantCommission,
        PromotionFundingSource.platform,
      ]);
      expect(result.allocations.last.sourceReference, 'fixture-approval-901');
      expect(
        result.allocations.fold<BigInt>(
          BigInt.zero,
          (sum, allocation) => sum + allocation.amountMinor,
        ),
        BigInt.from(275),
      );
    },
  );

  test('store funding requires explicit matching commission resolution', () {
    final noAgreement = PromotionFundingAttributor.attribute(
      applied: _applied(funding: PromotionFundingSource.store, storeId: 41),
      atUtc: _at,
      commissionRequested: true,
      commissionScopes: const [
        PromotionMerchantStoreBranchScope(storeId: 41, branchId: null),
      ],
      commissionResolutions: [
        _resolution(status: PromotionCommissionStatus.noApplicableAgreement),
      ],
      deliveryFeeQuote: null,
    );
    expect(
      noAgreement.commissionReferences.single.status,
      PromotionCommissionStatus.noApplicableAgreement,
    );
    expect(
      noAgreement.commissionReferences.single.merchantCommissionMinor,
      isNull,
    );
    expect(noAgreement.fundedMinor, BigInt.from(275));
    expect(noAgreement.allocations, hasLength(1));
    expect(noAgreement.allocations.single.source, PromotionFundingSource.store);
    expect(noAgreement.allocations.single.storeId, 41);
    expect(noAgreement.allocations.single.amountMinor, BigInt.from(275));

    final unknown = PromotionFundingAttributor.attribute(
      applied: _applied(funding: PromotionFundingSource.store, storeId: 41),
      atUtc: _at,
      commissionRequested: true,
      commissionScopes: const [
        PromotionMerchantStoreBranchScope(storeId: 41, branchId: null),
      ],
      commissionResolutions: [
        _resolution(status: PromotionCommissionStatus.unknown),
      ],
      deliveryFeeQuote: null,
    );
    expect(
      unknown.commissionReferences.single.status,
      PromotionCommissionStatus.unknown,
    );
    expect(unknown.commissionReferences.single.merchantCommissionMinor, isNull);
    expect(unknown.fundedMinor, BigInt.from(275));

    expect(
      () => PromotionFundingAttributor.attribute(
        applied: _applied(funding: PromotionFundingSource.store, storeId: 41),
        atUtc: _at,
        commissionRequested: true,
        commissionScopes: const [
          PromotionMerchantStoreBranchScope(storeId: 41, branchId: null),
        ],
        commissionResolutions: const [],
        deliveryFeeQuote: null,
      ),
      throwsA(
        isA<PromotionFundingException>().having(
          (error) => error.code,
          'code',
          PromotionFundingError.unknownCommission,
        ),
      ),
    );
    expect(
      () => PromotionFundingAttributor.attribute(
        applied: _applied(funding: PromotionFundingSource.store, storeId: 41),
        atUtc: _at,
        commissionRequested: true,
        commissionScopes: const [
          PromotionMerchantStoreBranchScope(storeId: 41, branchId: null),
        ],
        commissionResolutions: [
          _resolution(
            status: PromotionCommissionStatus.quoted,
            quote: _commission(store: 42),
          ),
        ],
        deliveryFeeQuote: null,
      ),
      throwsA(
        isA<PromotionFundingException>().having(
          (error) => error.code,
          'code',
          PromotionFundingError.invalidCommissionQuote,
        ),
      ),
    );
  });

  test(
    'commission references cover each participating store independently',
    () {
      final lines = [
        PromotionEvaluationLineInput(
          lineKey: 'fixture-line-a',
          productId: 11,
          storeId: 41,
          branchId: null,
          quantity: 1,
          unitPriceMinor: BigInt.from(400),
          currency: FxCurrency.USD,
        ),
        PromotionEvaluationLineInput(
          lineKey: 'fixture-line-b',
          productId: 12,
          storeId: 42,
          branchId: 23,
          quantity: 1,
          unitPriceMinor: BigInt.from(600),
          currency: FxCurrency.USD,
        ),
      ];
      final result = PromotionFundingAttributor.attribute(
        applied: _applied(
          funding: PromotionFundingSource.store,
          storeId: 99,
          basisLines: lines,
          basisLineKeys: const ['fixture-line-a', 'fixture-line-b'],
        ),
        atUtc: _at,
        commissionRequested: true,
        commissionScopes: const [
          PromotionMerchantStoreBranchScope(storeId: 42, branchId: 23),
          PromotionMerchantStoreBranchScope(storeId: 41, branchId: null),
        ],
        commissionResolutions: [
          _resolution(
            status: PromotionCommissionStatus.noApplicableAgreement,
            store: 42,
            branch: 23,
          ),
          _resolution(
            status: PromotionCommissionStatus.quoted,
            quote: _commission(),
          ),
        ],
        deliveryFeeQuote: null,
      );
      expect(result.fundingStoreId, 99);
      expect(result.fundedMinor, result.customerDiscountMinor);
      expect(result.commissionReferences.map((item) => item.storeId), [41, 42]);
      expect(result.commissionReferences.map((item) => item.status), [
        PromotionCommissionStatus.quoted,
        PromotionCommissionStatus.noApplicableAgreement,
      ]);
    },
  );

  test(
    'delivery funding requires and preserves the exact fee quote reference',
    () {
      const quote = _fee;
      final result = PromotionFundingAttributor.attribute(
        applied: _applied(
          delivery: true,
          feeId: 61,
          feeFxId: 62,
          amount: BigInt.from(500),
        ),
        atUtc: _at,
        commissionRequested: false,
        commissionScopes: const [],
        commissionResolutions: const [],
        deliveryFeeQuote: quote,
      );
      expect(result.deliveryFeeVersionId, 61);
      expect(result.deliveryFeeFxRateVersionId, 62);
      expect(result.fundedMinor, BigInt.from(500));
      expect(
        () => PromotionFundingAttributor.attribute(
          applied: _applied(delivery: true, feeId: 61, feeFxId: 63),
          atUtc: _at,
          commissionRequested: false,
          commissionScopes: const [],
          commissionResolutions: const [],
          deliveryFeeQuote: quote,
        ),
        throwsA(isA<PromotionFundingException>()),
      );
    },
  );

  test('explicit common-currency conversion uses only the exact approved effective FX', () {
    final converted = PromotionFundingConversion.convert(
      amountMinor: BigInt.from(500),
      sourceCurrency: FxCurrency.USD,
      targetCurrency: FxCurrency.LBP,
      atUtc: _at,
      fxVersion: _fx(),
    );
    expect(converted.amountMinor, BigInt.from(7500));
    expect(converted.currency, FxCurrency.LBP);
    expect(converted.fxRateVersionId, 71);
    expect(
      () => PromotionFundingConversion.convert(
        amountMinor: BigInt.from(500),
        sourceCurrency: FxCurrency.USD,
        targetCurrency: FxCurrency.LBP,
        atUtc: _at,
        fxVersion: _fx(state: 'draft'),
      ),
      throwsA(
        isA<PromotionFundingException>().having(
          (error) => error.code,
          'code',
          PromotionFundingError.invalidFxVersion,
        ),
      ),
    );
    expect(
      () => PromotionFundingConversion.convert(
        amountMinor: BigInt.from(500),
        sourceCurrency: FxCurrency.USD,
        targetCurrency: FxCurrency.LBP,
        atUtc: _at,
        fxVersion: _fx(effective: DateTime.utc(2027)),
      ),
      throwsA(
        isA<PromotionFundingException>().having(
          (error) => error.code,
          'code',
          PromotionFundingError.fxNotEffective,
        ),
      ),
    );
    expect(
      () => PromotionFundingConversion.convert(
        amountMinor: BigInt.from(500),
        sourceCurrency: FxCurrency.USD,
        targetCurrency: FxCurrency.LBP,
        atUtc: _at,
        fxVersion: null,
      ),
      throwsA(
        isA<PromotionFundingException>().having(
          (error) => error.code,
          'code',
          PromotionFundingError.missingFxVersion,
        ),
      ),
    );
  });

  test('funding preserves signed BIGINT bounds without float conversion', () {
    final max = BigInt.parse('9223372036854775807');
    final exact = PromotionFundingConversion.convert(
      amountMinor: max,
      sourceCurrency: FxCurrency.LBP,
      targetCurrency: FxCurrency.LBP,
      atUtc: _at,
      fxVersion: null,
    );
    expect(exact.amountMinor, max);
    expect(exact.fxRateVersionId, isNull);
    expect(
      () => PromotionFundingConversion.convert(
        amountMinor: max + BigInt.one,
        sourceCurrency: FxCurrency.LBP,
        targetCurrency: FxCurrency.LBP,
        atUtc: _at,
        fxVersion: null,
      ),
      throwsA(
        isA<PromotionFundingException>().having(
          (error) => error.code,
          'code',
          PromotionFundingError.amountOutOfRange,
        ),
      ),
    );
    expect(
      () => PromotionFundingAttributor.attribute(
        applied: _applied(amount: -BigInt.one),
        atUtc: _at,
        commissionRequested: false,
        commissionScopes: const [],
        commissionResolutions: const [],
        deliveryFeeQuote: null,
      ),
      throwsA(
        isA<PromotionFundingException>().having(
          (error) => error.code,
          'code',
          PromotionFundingError.negativeAmount,
        ),
      ),
    );
  });
}
