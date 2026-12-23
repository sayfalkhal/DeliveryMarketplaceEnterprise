import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:test/test.dart';

void main() {
  group('DeliveryFeePolicyVersion exact JSON contract', () {
    test('round-trips large rational values and explicit null rule fields', () {
      final policy = DeliveryFeePolicyVersion(
        deliveryFeeVersionId: 41,
        fxRateVersionId: 82,
        currency: FxCurrency.LBP,
        regionKey: 'north',
        effectiveFrom: DateTime.utc(2030, 1, 2, 3, 4, 5),
        state: 'approved',
        approvalId: 91,
        aggregationPolicy: DeliveryFeeAggregationPolicy.additive,
        rules: [
          DeliveryFeeRule(
            ruleOrder: 1,
            component: DeliveryFeeComponent.distance,
            enabled: true,
            kind: DeliveryFeeRuleKind.perUnit,
            amountMinorNumerator: BigInt.parse('9223372036854775000'),
            amountMinorDenominator: BigInt.parse('9223372036854774001'),
            currency: FxCurrency.USD,
            roundingMode: FxRoundingMode.halfEven,
            unitKey: 'km',
            priorityOrder: 3,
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

      final json = policy.toJson();
      final restored = DeliveryFeePolicyVersion.fromJson(json);

      expect(restored.deliveryFeeVersionId, 41);
      expect(restored.fxRateVersionId, 82);
      expect(restored.currency, FxCurrency.LBP);
      expect(restored.regionKey, 'north');
      expect(restored.effectiveFrom, DateTime.utc(2030, 1, 2, 3, 4, 5));
      expect(restored.aggregationPolicy, DeliveryFeeAggregationPolicy.additive);
      expect(
        restored.rules.single.amountMinorNumerator,
        BigInt.parse('9223372036854775000'),
      );
      expect(
        restored.rules.single.amountMinorDenominator,
        BigInt.parse('9223372036854774001'),
      );
      expect(restored.rules.single.toJson(), (json['rules'] as List).single);
      expect(restored.rules.single.regionKey, isNull);
      expect(restored.rules.single.windowStartUtc, isNull);
    });

    test(
      'requires every kind-specific field to be present, even when null',
      () {
        final json = _policyJson();
        final rule = (json['rules'] as List).single as Map<String, Object?>;
        rule.remove('regionKey');

        expect(
          () => DeliveryFeePolicyVersion.fromJson(json),
          throwsFormatException,
        );
      },
    );

    test('rejects noncanonical or floating point rational JSON values', () {
      final leadingZero = _policyJson();
      final leadingZeroRule =
          (leadingZero['rules'] as List).single as Map<String, Object?>;
      leadingZeroRule['amountMinorNumerator'] = '01';
      expect(
        () => DeliveryFeePolicyVersion.fromJson(leadingZero),
        throwsFormatException,
      );

      final floatingPoint = _policyJson();
      final floatingPointRule =
          (floatingPoint['rules'] as List).single as Map<String, Object?>;
      floatingPointRule['amountMinorNumerator'] = 1.5;
      expect(
        () => DeliveryFeePolicyVersion.fromJson(floatingPoint),
        throwsFormatException,
      );
    });

    test('normalizes effective and window timestamps to UTC', () {
      final json = _policyJson();
      json['effectiveFrom'] = '2030-01-02T06:04:05+03:00';
      final rule = (json['rules'] as List).single as Map<String, Object?>;
      rule['windowStartUtc'] = '2030-01-02T06:00:00+03:00';
      rule['windowEndUtc'] = '2030-01-02T07:00:00+03:00';

      final restored = DeliveryFeePolicyVersion.fromJson(json);

      expect(restored.effectiveFrom, DateTime.utc(2030, 1, 2, 3, 4, 5));
      expect(restored.rules.single.windowStartUtc, DateTime.utc(2030, 1, 2, 3));
      expect(restored.rules.single.windowEndUtc, DateTime.utc(2030, 1, 2, 4));
    });
  });
}

Map<String, Object?> _policyJson() => {
  'deliveryFeeVersionId': 1,
  'fxRateVersionId': 2,
  'currency': 'LBP',
  'regionKey': 'north',
  'effectiveFrom': '2030-01-02T03:04:05Z',
  'state': 'draft',
  'approvalId': null,
  'aggregationPolicy': 'additive',
  'rules': [
    {
      'ruleOrder': 1,
      'component': 'base',
      'enabled': true,
      'kind': 'flat',
      'amountMinorNumerator': '100',
      'amountMinorDenominator': '1',
      'currency': 'LBP',
      'roundingMode': 'towardZero',
      'unitKey': 'delivery',
      'priorityOrder': 1,
      'lowerBoundNumerator': null,
      'lowerBoundDenominator': null,
      'upperBoundNumerator': null,
      'upperBoundDenominator': null,
      'includeLowerBound': null,
      'includeUpperBound': null,
      'regionKey': null,
      'windowStartUtc': null,
      'windowEndUtc': null,
      'includeWindowStart': null,
      'includeWindowEnd': null,
    },
  ],
};
