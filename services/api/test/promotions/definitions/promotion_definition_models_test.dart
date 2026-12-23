import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:test/test.dart';

void main() {
  group('PromotionDefinitionVersion JSON', () {
    test(
      'PromotionDefinitionTerms preserves exact JSON and freezes segments',
      () {
        final sourceSegments = <String>['fixture-segment-north'];
        final terms = PromotionDefinitionTerms(
          name: 'Fixture immutable terms',
          kind: PromotionKind.discount,
          scopeKind: PromotionScopeKind.product,
          scopeRefId: 101,
          valueKind: PromotionValueKind.percentage,
          valueNumerator: BigInt.from(125),
          valueDenominator: BigInt.from(10000),
          valueCurrency: null,
          valueRoundingMode: FxRoundingMode.halfEven,
          buyProductId: null,
          buyQuantity: null,
          getProductId: null,
          getQuantity: null,
          benefitKind: null,
          benefitNumerator: null,
          benefitDenominator: null,
          benefitCurrency: null,
          benefitRoundingMode: null,
          enabled: true,
          firstOrderEligibilityKey: 'fixture-first-order-key',
          regionKey: 'fixture-zone-north',
          customerSegmentKeys: sourceSegments,
          minimumOrderMinor: BigInt.zero,
          minimumOrderCurrency: FxCurrency.USD,
          startsAtUtc: DateTime.utc(2026, 12, 23),
          includeStart: true,
          endsAtUtc: null,
          includeEnd: null,
          fundingSource: PromotionFundingSource.platform,
          fundingStoreId: null,
          combinationRule: PromotionCombinationRule.nonCombinable,
        );
        sourceSegments.add('fixture-late-mutation');
        expect(terms.customerSegmentKeys, ['fixture-segment-north']);
        expect(terms.toJson()['valueNumerator'], '125');
        expect(terms.toJson()['valueCurrency'], isNull);
        expect(terms.toJson()['minimumOrderMinor'], '0');
        expect(
          terms.toJson()['firstOrderEligibilityKey'],
          'fixture-first-order-key',
        );
      },
    );

    test('preserves exact percentage, targeting, first-order key, and funding settings', () {
      final version = _version(
        promotionDefinitionId: 31,
        promotionVersionId: 47,
        versionNumber: 2,
        name: 'Fixture percentage promotion',
        kind: PromotionKind.discount,
        scopeKind: PromotionScopeKind.product,
        scopeRefId: 101,
        valueKind: PromotionValueKind.percentage,
        valueNumerator: BigInt.from(1250),
        valueDenominator: BigInt.from(10000),
        valueCurrency: null,
        valueRoundingMode: FxRoundingMode.halfEven,
        enabled: true,
        firstOrderEligibilityKey: 'fixture-first-order-policy-v1',
        regionKey: 'fixture-region-north',
        customerSegmentKeys: const ['fixture-segment-a', 'fixture-segment-b'],
        minimumOrderMinor: BigInt.parse('9223372036854775807'),
        minimumOrderCurrency: FxCurrency.USD,
        fundingSource: PromotionFundingSource.platform,
        fundingStoreId: null,
        combinationRule: PromotionCombinationRule.combinable,
      );
      final json = version.toJson();

      expect(json['valueKind'], 'percentage');
      expect(json['valueNumerator'], '1250');
      expect(json['valueDenominator'], '10000');
      expect(json['valueCurrency'], isNull);
      expect(json['valueRoundingMode'], 'halfEven');
      expect(json['minimumOrderMinor'], '9223372036854775807');
      expect(json['firstOrderEligibilityKey'], 'fixture-first-order-policy-v1');
      expect(json['customerSegmentKeys'], [
        'fixture-segment-a',
        'fixture-segment-b',
      ]);
      expect(json['fundingSource'], 'platform');
      expect(json['fundingStoreId'], isNull);
      expect(json['combinationRule'], 'combinable');
      expect(json['customerSegmentMatchMode'], 'any');
      expect(json['fixedDiscountMultiplicity'], 'perCart');
    });

    test('preserves fixed amount and funding store without converting BIGINT to double', () {
      final version = _version(
        kind: PromotionKind.discount,
        scopeKind: PromotionScopeKind.store,
        scopeRefId: 8,
        valueKind: PromotionValueKind.fixed,
        valueNumerator: BigInt.parse('9223372036854775807'),
        valueDenominator: BigInt.one,
        valueCurrency: FxCurrency.LBP,
        valueRoundingMode: FxRoundingMode.towardZero,
        fundingSource: PromotionFundingSource.store,
        fundingStoreId: 8,
        combinationRule: PromotionCombinationRule.nonCombinable,
      );
      final json = version.toJson();
      expect(json['scopeKind'], 'store');
      expect(json['scopeRefId'], 8);
      expect(json['valueNumerator'], '9223372036854775807');
      expect(json['valueDenominator'], '1');
      expect(json['valueCurrency'], 'LBP');
      expect(json['fundingSource'], 'store');
      expect(json['fundingStoreId'], 8);
      expect(json['combinationRule'], 'nonCombinable');
    });

    test('preserves explicit customer segment and fixed discount policies', () {
      final version = _version(
        valueNumerator: BigInt.from(125),
        valueDenominator: BigInt.from(10000),
        customerSegmentMatchMode: PromotionSegmentMatchMode.all,
        fixedDiscountMultiplicity:
            PromotionFixedDiscountMultiplicity.perEligibleUnit,
      );

      expect(version.toJson()['customerSegmentMatchMode'], 'all');
      expect(version.toJson()['fixedDiscountMultiplicity'], 'perEligibleUnit');
    });

    test('records Buy X Get Y products, quantities, and explicit benefit', () {
      final version = _version(
        kind: PromotionKind.buyXGetY,
        scopeKind: PromotionScopeKind.branch,
        scopeRefId: 19,
        valueKind: null,
        valueNumerator: null,
        valueDenominator: null,
        valueCurrency: null,
        valueRoundingMode: null,
        buyProductId: 101,
        buyQuantity: 2,
        getProductId: 205,
        getQuantity: 1,
        benefitKind: PromotionBenefitKind.fixed,
        benefitNumerator: BigInt.parse('9007199254740991'),
        benefitDenominator: BigInt.one,
        benefitCurrency: FxCurrency.LBP,
        benefitRoundingMode: FxRoundingMode.halfUp,
        combinationRule: PromotionCombinationRule.nonCombinable,
      );
      final json = version.toJson();
      expect(json['scopeKind'], 'branch');
      expect(json['scopeRefId'], 19);
      expect(json['buyProductId'], 101);
      expect(json['buyQuantity'], 2);
      expect(json['getProductId'], 205);
      expect(json['getQuantity'], 1);
      expect(json['benefitKind'], 'fixed');
      expect(json['benefitNumerator'], '9007199254740991');
      expect(json['benefitCurrency'], 'LBP');
      expect(json['benefitRoundingMode'], 'halfUp');
    });

    test('free delivery stores no invented monetary benefit', () {
      final version = _version(
        kind: PromotionKind.freeDelivery,
        scopeKind: PromotionScopeKind.store,
        scopeRefId: 8,
        valueKind: null,
        valueNumerator: null,
        valueDenominator: null,
        valueCurrency: null,
        valueRoundingMode: null,
        benefitKind: null,
        benefitNumerator: null,
        benefitDenominator: null,
        benefitCurrency: null,
        benefitRoundingMode: null,
        fundingSource: PromotionFundingSource.store,
        fundingStoreId: 8,
      );
      final json = version.toJson();
      expect(json['kind'], 'freeDelivery');
      expect(json['valueKind'], isNull);
      expect(json['valueNumerator'], isNull);
      expect(json['benefitKind'], isNull);
      expect(json['benefitNumerator'], isNull);
      expect(json['fundingSource'], 'store');
    });

    test(
      'preserves explicit reduced delivery discount and half-open interval',
      () {
        final start = DateTime.utc(2026, 12, 23, 10);
        final end = DateTime.utc(2026, 12, 23, 11);
        final version = _version(
          kind: PromotionKind.discountedDelivery,
          scopeKind: PromotionScopeKind.branch,
          scopeRefId: 19,
          valueKind: PromotionValueKind.fixed,
          valueNumerator: BigInt.from(250),
          valueDenominator: BigInt.one,
          valueCurrency: FxCurrency.USD,
          valueRoundingMode: FxRoundingMode.floor,
          startsAtUtc: start,
          includeStart: true,
          endsAtUtc: end,
          includeEnd: false,
        );
        final json = version.toJson();
        expect(json['kind'], 'discountedDelivery');
        expect(json['startsAtUtc'], start.toIso8601String());
        expect(json['includeStart'], isTrue);
        expect(json['endsAtUtc'], end.toIso8601String());
        expect(json['includeEnd'], isFalse);
      },
    );
  });
}

PromotionDefinitionVersion _version({
  int promotionDefinitionId = 31,
  int promotionVersionId = 47,
  int versionNumber = 1,
  String name = 'Fixture promotion',
  PromotionKind kind = PromotionKind.discount,
  PromotionScopeKind scopeKind = PromotionScopeKind.product,
  int scopeRefId = 101,
  PromotionValueKind? valueKind = PromotionValueKind.percentage,
  required BigInt? valueNumerator,
  required BigInt? valueDenominator,
  FxCurrency? valueCurrency = FxCurrency.USD,
  FxRoundingMode? valueRoundingMode = FxRoundingMode.halfUp,
  int? buyProductId,
  int? buyQuantity,
  int? getProductId,
  int? getQuantity,
  PromotionBenefitKind? benefitKind,
  BigInt? benefitNumerator,
  BigInt? benefitDenominator,
  FxCurrency? benefitCurrency,
  FxRoundingMode? benefitRoundingMode,
  bool enabled = true,
  String? firstOrderEligibilityKey,
  String? regionKey,
  List<String> customerSegmentKeys = const [],
  BigInt? minimumOrderMinor,
  FxCurrency? minimumOrderCurrency,
  DateTime? startsAtUtc,
  bool includeStart = true,
  DateTime? endsAtUtc,
  bool? includeEnd,
  PromotionFundingSource fundingSource = PromotionFundingSource.platform,
  int? fundingStoreId,
  PromotionCombinationRule combinationRule =
      PromotionCombinationRule.nonCombinable,
  PromotionSegmentMatchMode customerSegmentMatchMode =
      PromotionSegmentMatchMode.any,
  PromotionFixedDiscountMultiplicity fixedDiscountMultiplicity =
      PromotionFixedDiscountMultiplicity.perCart,
  PromotionState state = PromotionState.draft,
  int? approvalId,
  int createdByAccountId = 9,
  DateTime? createdAtUtc,
}) => PromotionDefinitionVersion(
  promotionDefinitionId: promotionDefinitionId,
  promotionVersionId: promotionVersionId,
  versionNumber: versionNumber,
  name: name,
  kind: kind,
  scopeKind: scopeKind,
  scopeRefId: scopeRefId,
  valueKind: valueKind,
  valueNumerator: valueNumerator,
  valueDenominator: valueDenominator,
  valueCurrency: valueCurrency,
  valueRoundingMode: valueRoundingMode,
  buyProductId: buyProductId,
  buyQuantity: buyQuantity,
  getProductId: getProductId,
  getQuantity: getQuantity,
  benefitKind: benefitKind,
  benefitNumerator: benefitNumerator,
  benefitDenominator: benefitDenominator,
  benefitCurrency: benefitCurrency,
  benefitRoundingMode: benefitRoundingMode,
  enabled: enabled,
  firstOrderEligibilityKey: firstOrderEligibilityKey,
  regionKey: regionKey,
  customerSegmentKeys: customerSegmentKeys,
  minimumOrderMinor: minimumOrderMinor,
  minimumOrderCurrency: minimumOrderCurrency,
  startsAtUtc: startsAtUtc ?? DateTime.utc(2026, 12, 23),
  includeStart: includeStart,
  endsAtUtc: endsAtUtc,
  includeEnd: includeEnd,
  fundingSource: fundingSource,
  fundingStoreId: fundingStoreId,
  combinationRule: combinationRule,
  customerSegmentMatchMode: customerSegmentMatchMode,
  fixedDiscountMultiplicity: fixedDiscountMultiplicity,
  state: state,
  approvalId: approvalId,
  createdByAccountId: createdByAccountId,
  createdAtUtc: createdAtUtc ?? DateTime.utc(2026, 12, 23),
);
