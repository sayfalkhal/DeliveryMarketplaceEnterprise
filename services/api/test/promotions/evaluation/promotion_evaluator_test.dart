import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/evaluation/promotion_evaluator.dart';
import 'package:delivery_marketplace_api/promotions/evaluation/promotion_evaluator_models.dart';
import 'package:test/test.dart';

final _at = DateTime.utc(2026, 12, 23, 12);

PromotionDefinitionVersion _definition({
  int id = 1,
  int? definitionId,
  PromotionKind kind = PromotionKind.discount,
  PromotionScopeKind scope = PromotionScopeKind.store,
  int scopeRefId = 10,
  PromotionValueKind? valueKind = PromotionValueKind.percentage,
  PromotionSegmentMatchMode segmentMatchMode = PromotionSegmentMatchMode.any,
  PromotionFixedDiscountMultiplicity fixedDiscountMultiplicity =
      PromotionFixedDiscountMultiplicity.perCart,
  int? buyProductId,
  int? buyQuantity,
  int? getProductId,
  int? getQuantity,
  PromotionBenefitKind? benefitKind,
  BigInt? benefitNumerator,
  BigInt? benefitDenominator,
  FxCurrency? benefitCurrency,
  FxRoundingMode? benefitRounding,
  bool noValueTerms = false,
  BigInt? numerator,
  BigInt? denominator,
  FxCurrency? valueCurrency,
  FxRoundingMode? rounding = FxRoundingMode.halfUp,
  bool enabled = true,
  String? firstOrderKey,
  String? regionKey,
  List<String> segments = const [],
  BigInt? minimum,
  FxCurrency? minimumCurrency,
  DateTime? start,
  bool includeStart = true,
  DateTime? end,
  bool? includeEnd,
  PromotionFundingSource funding = PromotionFundingSource.platform,
  int? fundingStoreId,
  PromotionCombinationRule combination = PromotionCombinationRule.nonCombinable,
  PromotionState state = PromotionState.approved,
}) => PromotionDefinitionVersion(
  promotionDefinitionId: definitionId ?? id,
  promotionVersionId: id,
  versionNumber: 1,
  name: 'fixture-promo-$id',
  kind: kind,
  scopeKind: scope,
  scopeRefId: scopeRefId,
  valueKind: valueKind,
  valueNumerator: noValueTerms ? null : (numerator ?? BigInt.one),
  valueDenominator: noValueTerms ? null : (denominator ?? BigInt.from(4)),
  valueCurrency: noValueTerms ? null : valueCurrency,
  valueRoundingMode: noValueTerms ? null : rounding,
  buyProductId: buyProductId,
  buyQuantity: buyQuantity,
  getProductId: getProductId,
  getQuantity: getQuantity,
  benefitKind: benefitKind,
  benefitNumerator: benefitNumerator,
  benefitDenominator: benefitDenominator,
  benefitCurrency: benefitCurrency,
  benefitRoundingMode: benefitRounding,
  enabled: enabled,
  firstOrderEligibilityKey: firstOrderKey,
  regionKey: regionKey,
  customerSegmentKeys: segments,
  minimumOrderMinor: minimum,
  minimumOrderCurrency: minimumCurrency,
  startsAtUtc: start ?? DateTime.utc(2026, 12, 1),
  includeStart: includeStart,
  endsAtUtc: end,
  includeEnd: includeEnd,
  fundingSource: funding,
  fundingStoreId: fundingStoreId,
  combinationRule: combination,
  customerSegmentMatchMode: segmentMatchMode,
  fixedDiscountMultiplicity: fixedDiscountMultiplicity,
  state: state,
  approvalId: 77,
  createdByAccountId: 9,
  createdAtUtc: DateTime.utc(2026, 11, 1),
);

PromotionEvaluationLineInput _line({
  String key = 'fixture-line-1',
  int product = 11,
  int store = 10,
  int? branch = 20,
  int quantity = 1,
  int price = 1000,
  FxCurrency currency = FxCurrency.USD,
}) => PromotionEvaluationLineInput(
  lineKey: key,
  productId: product,
  storeId: store,
  branchId: branch,
  quantity: quantity,
  unitPriceMinor: BigInt.from(price),
  currency: currency,
);

PromotionEvaluationInput _input({
  List<PromotionEvaluationLineInput>? lines,
  DateTime? at,
  String? region = 'fixture-north',
  Map<String, PromotionFirstOrderEvidence> firstOrder = const {},
  Set<String> segments = const {},
  DeliveryFeeQuote? fee,
  List<FxRateVersion> fx = const [],
  FxCurrency? reportCurrency,
  List<PromotionEvaluationBonusPriceInput> bonusItemPrices = const [],
  Map<int, int> remainingUsageCapByPromotionVersionId = const {},
}) => PromotionEvaluationInput(
  atUtc: at ?? _at,
  lines: lines ?? [_line()],
  regionKey: region,
  customerSegmentKeys: segments,
  firstOrderEvidenceByKey: firstOrder,
  deliveryFeeQuote: fee,
  fxVersions: fx,
  reportCurrency: reportCurrency,
  bonusItemPrices: bonusItemPrices,
  remainingUsageCapByPromotionVersionId: remainingUsageCapByPromotionVersionId,
);

const _fee = DeliveryFeeQuote(
  deliveryFeeVersionId: 61,
  fxRateVersionId: 62,
  currency: FxCurrency.USD,
  items: [],
  totalMinor: 500,
);

void main() {
  test('percentage applies to original matching-scope line basis exactly', () {
    final result = PromotionEvaluator.evaluate(
      definitions: [
        _definition(
          scope: PromotionScopeKind.store,
          numerator: BigInt.from(15),
          denominator: BigInt.from(100),
        ),
      ],
      input: _input(
        lines: [
          _line(key: 'fixture-a', price: 101),
          _line(key: 'fixture-b', product: 12, price: 99),
          _line(key: 'fixture-other-store', store: 99, price: 900),
        ],
      ),
    );
    expect(result.applied.single.customerDiscountMinor, BigInt.from(30));
    expect(result.applied.single.basisLineKeys, ['fixture-a', 'fixture-b']);
    expect(
      result.totalCustomerDiscountsByCurrency[FxCurrency.USD],
      BigInt.from(30),
    );
  });

  test('scope, region, interval and minimum eligibility skip explicitly', () {
    final definitions = [
      _definition(id: 1, scope: PromotionScopeKind.branch, scopeRefId: 999),
      _definition(
        id: 6,
        scope: PromotionScopeKind.branch,
        scopeRefId: 999,
        start: _at,
        includeStart: false,
      ),
      _definition(id: 2, regionKey: 'fixture-south'),
      _definition(id: 3, start: _at, includeStart: false),
      _definition(id: 4, end: _at, includeEnd: false),
      _definition(
        id: 5,
        minimum: BigInt.from(1001),
        minimumCurrency: FxCurrency.USD,
      ),
    ];
    final result = PromotionEvaluator.evaluate(
      definitions: definitions,
      input: _input(),
    );
    expect(result.applied, isEmpty);
    expect(result.skipped.map((skip) => skip.reason), [
      PromotionEvaluationSkipReason.scopeMismatch,
      PromotionEvaluationSkipReason.outsideEffectiveWindow,
      PromotionEvaluationSkipReason.regionMismatch,
      PromotionEvaluationSkipReason.outsideEffectiveWindow,
      PromotionEvaluationSkipReason.outsideEffectiveWindow,
      PromotionEvaluationSkipReason.minimumNotMet,
    ]);
  });

  test('cart minimum keeps precedence over customer segment mismatch', () {
    final result = PromotionEvaluator.evaluate(
      definitions: [
        _definition(
          minimum: BigInt.from(1001),
          minimumCurrency: FxCurrency.USD,
          segments: const ['fixture-target'],
        ),
      ],
      input: _input(),
    );
    expect(
      result.skipped.single.reason,
      PromotionEvaluationSkipReason.minimumNotMet,
    );
  });

  test('Buy X/Get Y repeats per complete X group up to caller usage cap', () {
    final promotion = _definition(
      kind: PromotionKind.buyXGetY,
      valueKind: null,
      noValueTerms: true,
      buyProductId: 11,
      buyQuantity: 2,
      getProductId: 12,
      getQuantity: 1,
      benefitKind: PromotionBenefitKind.fixed,
      benefitNumerator: BigInt.from(150),
      benefitDenominator: BigInt.one,
      benefitCurrency: FxCurrency.USD,
      benefitRounding: FxRoundingMode.halfUp,
      scope: PromotionScopeKind.store,
    );
    final lines = [
      _line(key: 'fixture-buy-a', product: 11, quantity: 2),
      _line(key: 'fixture-buy-b', product: 11, quantity: 3),
    ];
    final capped = PromotionEvaluator.evaluate(
      definitions: [promotion],
      input: _input(
        lines: lines,
        bonusItemPrices: [
          PromotionEvaluationBonusPriceInput(
            productId: 12,
            storeId: 10,
            branchId: 20,
            unitPriceMinor: BigInt.from(400),
            currency: FxCurrency.USD,
          ),
        ],
        remainingUsageCapByPromotionVersionId: {
          promotion.promotionVersionId: 2,
        },
      ),
    );
    expect(capped.applied, hasLength(1));
    expect(capped.applied.single.customerDiscountMinor, BigInt.from(300));
    expect(capped.applied.single.bonusItems, hasLength(1));
    expect(capped.applied.single.bonusItems.single.productId, 12);
    expect(capped.applied.single.bonusItems.single.quantity, BigInt.from(2));
    expect(
      capped.applied.single.bonusItems.single.unitPriceMinor,
      BigInt.from(400),
    );
    expect(
      capped.applied.single.basisLines.fold<int>(
        0,
        (sum, line) => sum + line.quantity,
      ),
      4,
    );

    final branchScoped = PromotionEvaluator.evaluate(
      definitions: [promotion],
      input: _input(
        lines: [
          _line(key: 'fixture-branch-first', product: 11, quantity: 2),
          _line(
            key: 'fixture-branch-second',
            product: 11,
            branch: 21,
            quantity: 2,
          ),
        ],
        bonusItemPrices: [
          PromotionEvaluationBonusPriceInput(
            productId: 12,
            storeId: 10,
            branchId: 20,
            unitPriceMinor: BigInt.from(300),
            currency: FxCurrency.USD,
          ),
          PromotionEvaluationBonusPriceInput(
            productId: 12,
            storeId: 10,
            branchId: 21,
            unitPriceMinor: BigInt.from(500),
            currency: FxCurrency.USD,
          ),
        ],
        remainingUsageCapByPromotionVersionId: {
          promotion.promotionVersionId: 1,
        },
      ),
    );
    expect(branchScoped.applied.single.bonusItems, hasLength(1));
    expect(branchScoped.applied.single.bonusItems.single.branchId, 20);

    final partialGroup = PromotionEvaluator.evaluate(
      definitions: [promotion],
      input: _input(
        lines: [_line(key: 'fixture-buy-partial', product: 11, quantity: 1)],
      ),
    );
    expect(partialGroup.applied, isEmpty);
    expect(
      partialGroup.skipped.single.reason,
      PromotionEvaluationSkipReason.buyXGetYNotMet,
    );

    expect(
      () => PromotionEvaluator.evaluate(
        definitions: [promotion],
        input: _input(
          lines: [_line(key: 'fixture-buy-complete', product: 11, quantity: 2)],
        ),
      ),
      throwsA(
        isA<PromotionEvaluationException>().having(
          (error) => error.code,
          'code',
          PromotionEvaluationError.missingBonusProductPrice,
        ),
      ),
    );
    expect(
      () => PromotionEvaluator.evaluate(
        definitions: [promotion],
        input: _input(
          lines: [_line(key: 'fixture-buy-complete', product: 11, quantity: 2)],
          bonusItemPrices: [
            PromotionEvaluationBonusPriceInput(
              productId: 12,
              storeId: 10,
              branchId: 20,
              unitPriceMinor: BigInt.from(400),
              currency: FxCurrency.USD,
            ),
            PromotionEvaluationBonusPriceInput(
              productId: 12,
              storeId: 10,
              branchId: 20,
              unitPriceMinor: BigInt.from(450),
              currency: FxCurrency.USD,
            ),
          ],
        ),
      ),
      throwsA(
        isA<PromotionEvaluationException>().having(
          (error) => error.code,
          'code',
          PromotionEvaluationError.invalidInput,
        ),
      ),
    );

    final exhausted = PromotionEvaluator.evaluate(
      definitions: [promotion],
      input: _input(
        lines: lines,
        remainingUsageCapByPromotionVersionId: {
          promotion.promotionVersionId: 0,
        },
      ),
    );
    expect(exhausted.applied, isEmpty);
    expect(
      exhausted.skipped.single.reason,
      PromotionEvaluationSkipReason.usageCapReached,
    );
  });

  test(
    'customer segment matching defaults to OR and supports explicit AND',
    () {
      final any = _definition(segments: ['fixture-vip', 'fixture-student']);
      final all = _definition(
        id: 2,
        segments: ['fixture-vip', 'fixture-student'],
        segmentMatchMode: PromotionSegmentMatchMode.all,
      );
      final oneSegment = _input(segments: {'fixture-vip'});
      final defaultAny = PromotionEvaluator.evaluate(
        definitions: [any],
        input: oneSegment,
      );
      final explicitAll = PromotionEvaluator.evaluate(
        definitions: [all],
        input: oneSegment,
      );
      expect(defaultAny.applied, hasLength(1));
      expect(explicitAll.applied, isEmpty);

      final bothSegments = PromotionEvaluator.evaluate(
        definitions: [all],
        input: _input(segments: {'fixture-vip', 'fixture-student'}),
      );
      expect(bothSegments.applied, hasLength(1));
    },
  );

  test(
    'fixed product discount defaults per cart and supports per eligible unit',
    () {
      final lines = [
        _line(key: 'fixture-fixed-a', quantity: 2, price: 500),
        _line(key: 'fixture-fixed-b', product: 12, quantity: 2, price: 500),
      ];
      final perCart = _definition(
        valueKind: PromotionValueKind.fixed,
        numerator: BigInt.from(100),
        denominator: BigInt.one,
        valueCurrency: FxCurrency.USD,
      );
      final perUnit = _definition(
        id: 2,
        valueKind: PromotionValueKind.fixed,
        numerator: BigInt.from(100),
        denominator: BigInt.one,
        valueCurrency: FxCurrency.USD,
        fixedDiscountMultiplicity:
            PromotionFixedDiscountMultiplicity.perEligibleUnit,
      );
      final defaultResult = PromotionEvaluator.evaluate(
        definitions: [perCart],
        input: _input(lines: lines),
      );
      final unitResult = PromotionEvaluator.evaluate(
        definitions: [perUnit],
        input: _input(lines: lines),
      );
      expect(
        defaultResult.applied.single.customerDiscountMinor,
        BigInt.from(100),
      );
      expect(unitResult.applied, hasLength(1));
      expect(unitResult.applied.single.customerDiscountMinor, BigInt.from(400));
      expect(
        defaultResult.totalCustomerDiscountsByCurrency[FxCurrency.USD],
        BigInt.from(100),
      );
      expect(
        unitResult.totalCustomerDiscountsByCurrency[FxCurrency.USD],
        BigInt.from(400),
      );
    },
  );

  test(
    'first-order evidence fails closed when unknown and skips ineligible',
    () {
      final definition = _definition(
        firstOrderKey: 'fixture-first-order-policy',
      );
      final unknown = PromotionEvaluator.evaluate(
        definitions: [definition],
        input: _input(),
      );
      final ineligible = PromotionEvaluator.evaluate(
        definitions: [definition],
        input: _input(
          firstOrder: const {
            'fixture-first-order-policy':
                PromotionFirstOrderEvidence.ineligible,
          },
        ),
      );
      final eligible = PromotionEvaluator.evaluate(
        definitions: [definition],
        input: _input(
          firstOrder: const {
            'fixture-first-order-policy': PromotionFirstOrderEvidence.eligible,
          },
        ),
      );
      expect(
        unknown.skipped.single.reason,
        PromotionEvaluationSkipReason.firstOrderUnknown,
      );
      expect(
        ineligible.skipped.single.reason,
        PromotionEvaluationSkipReason.firstOrderIneligible,
      );
      expect(eligible.applied.single.customerDiscountMinor, BigInt.from(250));
    },
  );

  test('exact report-currency conversion requires one approved effective FX version', () {
    final fx = FxRateVersion(
      fxRateVersionId: 701,
      policy: FxMoneyPolicy(
        sourceCurrency: FxCurrency.USD,
        targetCurrency: FxCurrency.LBP,
        rateNumerator: BigInt.from(150000),
        rateDenominator: BigInt.from(100),
        marginNumerator: BigInt.zero,
        marginDenominator: BigInt.one,
        roundingMode: FxRoundingMode.halfUp,
      ),
      effectiveFrom: DateTime.utc(2026, 12, 1),
      state: 'approved',
      approvalId: 8,
      createdByAccountId: 9,
      createdAt: DateTime.utc(2026, 11, 1),
    );
    final result = PromotionEvaluator.evaluate(
      definitions: [
        _definition(numerator: BigInt.one, denominator: BigInt.from(2)),
      ],
      input: _input(fx: [fx], reportCurrency: FxCurrency.LBP),
    );
    expect(result.reportCustomerDiscountMinor, BigInt.from(7500));
    expect(result.reportFxRateVersionIds, [701]);
    expect(
      () => PromotionEvaluator.evaluate(
        definitions: [_definition()],
        input: _input(reportCurrency: FxCurrency.LBP),
      ),
      throwsA(
        isA<PromotionEvaluationException>().having(
          (error) => error.code,
          'code',
          PromotionEvaluationError.missingFxVersion,
        ),
      ),
    );
  });

  test(
    'minimum threshold converts the original basket only through explicit FX',
    () {
      final fx = FxRateVersion(
        fxRateVersionId: 703,
        policy: FxMoneyPolicy(
          sourceCurrency: FxCurrency.USD,
          targetCurrency: FxCurrency.LBP,
          rateNumerator: BigInt.from(150000),
          rateDenominator: BigInt.from(100),
          marginNumerator: BigInt.zero,
          marginDenominator: BigInt.one,
          roundingMode: FxRoundingMode.halfUp,
        ),
        effectiveFrom: DateTime.utc(2026, 12, 1),
        state: 'approved',
        approvalId: 10,
        createdByAccountId: 9,
        createdAt: DateTime.utc(2026, 11, 1),
      );
      final qualifies = _definition(
        minimum: BigInt.from(15000),
        minimumCurrency: FxCurrency.LBP,
        numerator: BigInt.one,
        denominator: BigInt.from(2),
      );
      final result = PromotionEvaluator.evaluate(
        definitions: [qualifies],
        input: _input(fx: [fx]),
      );
      expect(result.applied, hasLength(1));
      expect(result.applied.single.customerDiscountMinor, BigInt.from(500));
      expect(result.applied.single.fxRateVersionIds, [703]);

      final belowThreshold = PromotionEvaluator.evaluate(
        definitions: [
          _definition(
            id: 2,
            minimum: BigInt.from(15001),
            minimumCurrency: FxCurrency.LBP,
          ),
        ],
        input: _input(fx: [fx]),
      );
      expect(
        belowThreshold.skipped.single.reason,
        PromotionEvaluationSkipReason.minimumNotMet,
      );
      expect(
        () => PromotionEvaluator.evaluate(
          definitions: [qualifies],
          input: _input(),
        ),
        throwsA(
          isA<PromotionEvaluationException>().having(
            (error) => error.code,
            'code',
            PromotionEvaluationError.missingFxVersion,
          ),
        ),
      );
      final reverseOnly = FxRateVersion(
        fxRateVersionId: 704,
        policy: FxMoneyPolicy(
          sourceCurrency: FxCurrency.LBP,
          targetCurrency: FxCurrency.USD,
          rateNumerator: BigInt.one,
          rateDenominator: BigInt.from(1500),
          marginNumerator: BigInt.zero,
          marginDenominator: BigInt.one,
          roundingMode: FxRoundingMode.halfUp,
        ),
        effectiveFrom: DateTime.utc(2026, 12, 1),
        state: 'approved',
        approvalId: 10,
        createdByAccountId: 9,
        createdAt: DateTime.utc(2026, 11, 1),
      );
      expect(
        () => PromotionEvaluator.evaluate(
          definitions: [qualifies],
          input: _input(fx: [reverseOnly]),
        ),
        throwsA(
          isA<PromotionEvaluationException>().having(
            (error) => error.code,
            'code',
            PromotionEvaluationError.missingFxVersion,
          ),
        ),
      );
    },
  );

  test('free and reduced delivery use the referenced fee quote, with explicit fixed FX', () {
    final free = PromotionEvaluator.evaluate(
      definitions: [
        _definition(
          kind: PromotionKind.freeDelivery,
          valueKind: null,
          noValueTerms: true,
        ),
      ],
      input: _input(fee: _fee),
    );
    expect(free.applied.single.customerDiscountMinor, BigInt.from(500));
    expect(free.applied.single.deliveryFeeVersionId, 61);
    expect(free.deliveryFeeAfterByCurrency[FxCurrency.USD], BigInt.zero);

    final fx = FxRateVersion(
      fxRateVersionId: 702,
      policy: FxMoneyPolicy(
        sourceCurrency: FxCurrency.LBP,
        targetCurrency: FxCurrency.USD,
        rateNumerator: BigInt.one,
        rateDenominator: BigInt.from(1500),
        marginNumerator: BigInt.zero,
        marginDenominator: BigInt.one,
        roundingMode: FxRoundingMode.halfUp,
      ),
      effectiveFrom: DateTime.utc(2026, 12, 1),
      state: 'approved',
      approvalId: 10,
      createdByAccountId: 9,
      createdAt: DateTime.utc(2026, 11, 1),
    );
    final reduced = PromotionEvaluator.evaluate(
      definitions: [
        _definition(
          kind: PromotionKind.discountedDelivery,
          valueKind: PromotionValueKind.fixed,
          numerator: BigInt.from(3000),
          denominator: BigInt.one,
          valueCurrency: FxCurrency.LBP,
        ),
      ],
      input: _input(fee: _fee, fx: [fx]),
    );
    expect(reduced.applied.single.customerDiscountMinor, BigInt.from(200));
    expect(reduced.applied.single.fxRateVersionIds, [702]);
    expect(
      reduced.deliveryFeeAfterByCurrency[FxCurrency.USD],
      BigInt.from(300),
    );
  });

  test('duplicate version ids and non-combinable pairs conflict', () {
    expect(
      () => PromotionEvaluator.evaluate(
        definitions: [_definition(id: 8), _definition(id: 8, definitionId: 99)],
        input: _input(),
      ),
      throwsA(
        isA<PromotionEvaluationException>().having(
          (error) => error.code,
          'code',
          PromotionEvaluationError.duplicatePromotionVersion,
        ),
      ),
    );
    expect(
      () => PromotionEvaluator.evaluate(
        definitions: [_definition(id: 8), _definition(id: 9)],
        input: _input(),
      ),
      throwsA(
        isA<PromotionEvaluationException>().having(
          (error) => error.code,
          'code',
          PromotionEvaluationError.conflict,
        ),
      ),
    );
  });

  test('one promotion across currencies is not a self-conflict', () {
    final result = PromotionEvaluator.evaluate(
      definitions: [
        _definition(numerator: BigInt.one, denominator: BigInt.from(2)),
      ],
      input: _input(
        lines: [
          _line(key: 'fixture-usd', price: 1000, currency: FxCurrency.USD),
          _line(key: 'fixture-lbp', price: 2000, currency: FxCurrency.LBP),
        ],
      ),
    );
    expect(result.applied, hasLength(2));
    expect(result.totalCustomerDiscountsByCurrency, {
      FxCurrency.USD: BigInt.from(500),
      FxCurrency.LBP: BigInt.from(1000),
    });
  });

  test(
    'two explicitly combinable promotions use original basis with no priority',
    () {
      final result = PromotionEvaluator.evaluate(
        definitions: [
          _definition(
            id: 20,
            combination: PromotionCombinationRule.combinable,
            numerator: BigInt.one,
            denominator: BigInt.from(4),
          ),
          _definition(
            id: 21,
            combination: PromotionCombinationRule.combinable,
            numerator: BigInt.one,
            denominator: BigInt.from(4),
          ),
        ],
        input: _input(),
      );
      expect(result.applied, hasLength(2));
      expect(result.applied.map((line) => line.customerDiscountMinor), [
        BigInt.from(250),
        BigInt.from(250),
      ]);
      expect(
        result.totalCustomerDiscountsByCurrency[FxCurrency.USD],
        BigInt.from(500),
      );
    },
  );

  test('discount never exceeds the payable basis and malformed definitions are typed', () {
    expect(
      () => PromotionEvaluator.evaluate(
        definitions: [
          _definition(numerator: BigInt.from(2), denominator: BigInt.one),
        ],
        input: _input(),
      ),
      throwsA(
        isA<PromotionEvaluationException>().having(
          (error) => error.code,
          'code',
          PromotionEvaluationError.discountExceedsPayableBasis,
        ),
      ),
    );
    expect(
      () => PromotionEvaluator.evaluate(
        definitions: [_definition(denominator: null, rounding: null)],
        input: _input(),
      ),
      throwsA(
        isA<PromotionEvaluationException>().having(
          (error) => error.code,
          'code',
          PromotionEvaluationError.invalidInput,
        ),
      ),
    );
  });

  test('signed BIGINT line totals remain exact and overflow is typed', () {
    final max = BigInt.parse('9223372036854775807');
    final exact = PromotionEvaluator.evaluate(
      definitions: [
        _definition(numerator: BigInt.one, denominator: BigInt.one),
      ],
      input: _input(lines: [_line(price: 9223372036854775807)]),
    );
    expect(exact.totalCustomerDiscountsByCurrency[FxCurrency.USD], max);
    expect(
      () => PromotionEvaluator.evaluate(
        definitions: [_definition()],
        input: _input(lines: [_line(price: 9223372036854775807, quantity: 2)]),
      ),
      throwsA(
        isA<PromotionEvaluationException>().having(
          (error) => error.code,
          'code',
          PromotionEvaluationError.outputOutOfRange,
        ),
      ),
    );
  });
}
