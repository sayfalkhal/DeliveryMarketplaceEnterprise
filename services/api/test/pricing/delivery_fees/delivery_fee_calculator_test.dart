import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_calculator.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:test/test.dart';

void main() {
  group('DeliveryFeeCalculator', () {
    test(
      'applies every fee component individually and as explicit additive',
      () {
        final rules = _allComponentRules();
        final input = _input(
          quantities: {
            'km': _quantity('km', 3, 2),
            'storeCount': _quantity('storeCount', 2),
            'waitMinutes': _quantity('waitMinutes', 3),
            'weightKg': _quantity('weightKg', 20),
          },
        );

        for (final rule in rules) {
          final quote = _calculate(
            [rule],
            input: _input(
              quantities: input.quantitiesByUnit,
              optionalCustomerFeeAccepted:
                  rule.component == DeliveryFeeComponent.optionalCustomer,
            ),
          );
          expect(quote.items, hasLength(1), reason: rule.component.name);
          expect(quote.items.single.component, rule.component);
        }

        final quote = _calculate(
          rules,
          input: _input(
            quantities: input.quantitiesByUnit,
            optionalCustomerFeeAccepted: true,
          ),
        );
        expect(
          quote.items.map((item) => item.component).toList(),
          DeliveryFeeComponent.values,
        );
        expect(quote.items.map((item) => item.targetMinor).toList(), [
          100,
          30,
          20,
          15,
          40,
          50,
          60,
          7,
        ]);
        expect(quote.totalMinor, 322);
        expect(
          quote.totalMinor,
          quote.items.fold<int>(0, (sum, item) => sum + item.targetMinor),
        );
        expect(quote.currency, FxCurrency.LBP);
        expect(quote.fxRateVersionId, 42);
      },
    );

    test('skips disabled components and does not require their quantity', () {
      final disabled = _rule(
        component: DeliveryFeeComponent.wait,
        kind: DeliveryFeeRuleKind.perUnit,
        amount: 500,
        currency: FxCurrency.LBP,
        unitKey: 'waitMinutes',
        enabled: false,
      );

      final quote = _calculate([disabled], input: _input());

      expect(quote.items, isEmpty);
      expect(quote.totalMinor, 0);
    });

    test('requires explicit optional customer fee acceptance', () {
      final optionalRule = _rule(
        component: DeliveryFeeComponent.optionalCustomer,
        kind: DeliveryFeeRuleKind.flat,
        amount: 17,
        currency: FxCurrency.LBP,
        unitKey: 'delivery',
      );

      final declined = _calculate([optionalRule], input: _input());
      expect(declined.items, isEmpty);
      expect(declined.totalMinor, 0);

      final accepted = _calculate([
        optionalRule,
      ], input: _input(optionalCustomerFeeAccepted: true));
      expect(accepted.items.single.targetMinor, 17);
      expect(accepted.totalMinor, 17);

      final unavailableRule = _rule(
        component: DeliveryFeeComponent.optionalCustomer,
        kind: DeliveryFeeRuleKind.flat,
        amount: 17,
        currency: FxCurrency.LBP,
        unitKey: 'delivery',
        enabled: false,
      );
      expect(
        () => _calculate([
          unavailableRule,
        ], input: _input(optionalCustomerFeeAccepted: true)),
        throwsA(
          isA<DeliveryFeeCalculationException>().having(
            (error) => error.code,
            'code',
            DeliveryFeeError.missingEnabledInput,
          ),
        ),
      );
    });

    test('selects only the zone configuration matching the input region', () {
      final north = _calculate([
        _rule(
          component: DeliveryFeeComponent.zone,
          kind: DeliveryFeeRuleKind.zone,
          amount: 110,
          currency: FxCurrency.LBP,
          unitKey: 'delivery',
          regionKey: 'north',
        ),
      ], input: _input(regionKey: 'north'));
      final south = _calculate([
        _rule(
          component: DeliveryFeeComponent.zone,
          kind: DeliveryFeeRuleKind.zone,
          amount: 220,
          currency: FxCurrency.LBP,
          unitKey: 'delivery',
          regionKey: 'south',
        ),
      ], input: _input(regionKey: 'south'));

      expect(north.totalMinor, 110);
      expect(south.totalMinor, 220);
      expect(
        () => DeliveryFeeCalculator.calculate(
          policy: _policy([
            _rule(
              component: DeliveryFeeComponent.zone,
              kind: DeliveryFeeRuleKind.zone,
              amount: 110,
              currency: FxCurrency.LBP,
              unitKey: 'delivery',
              regionKey: 'north',
            ),
          ], regionKey: 'north'),
          input: _input(regionKey: 'south'),
          fxRateVersion: _fxVersion(),
        ),
        throwsA(isA<DeliveryFeeCalculationException>()),
      );
    });

    test('honors exact weight band endpoints and exclusion flags', () {
      final rule = _rule(
        component: DeliveryFeeComponent.heavyWeight,
        kind: DeliveryFeeRuleKind.band,
        amount: 77,
        currency: FxCurrency.LBP,
        unitKey: 'weightKg',
        lowerBoundNumerator: BigInt.from(2),
        lowerBoundDenominator: BigInt.one,
        upperBoundNumerator: BigInt.from(4),
        upperBoundDenominator: BigInt.one,
        includeLowerBound: true,
        includeUpperBound: false,
      );

      expect(
        _calculate(
          [rule],
          input: _input(quantities: {'weightKg': _quantity('weightKg', 1)}),
        ).items,
        isEmpty,
      );
      expect(
        _calculate(
          [rule],
          input: _input(quantities: {'weightKg': _quantity('weightKg', 2)}),
        ).items.single.targetMinor,
        77,
      );
      expect(
        _calculate(
          [rule],
          input: _input(quantities: {'weightKg': _quantity('weightKg', 4)}),
        ).items,
        isEmpty,
      );
    });

    test(
      'uses UTC peak boundaries exactly and excludes out-of-window times',
      () {
        final start = DateTime.utc(2030, 1, 2, 18);
        final end = DateTime.utc(2030, 1, 2, 20);
        final rule = _rule(
          component: DeliveryFeeComponent.peak,
          kind: DeliveryFeeRuleKind.utcWindow,
          amount: 31,
          currency: FxCurrency.LBP,
          unitKey: 'delivery',
          windowStartUtc: start,
          windowEndUtc: end,
          includeWindowStart: false,
          includeWindowEnd: true,
        );

        expect(
          _calculate([rule], input: _input(occurredAtUtc: start)).items,
          isEmpty,
        );
        expect(
          _calculate(
            [rule],
            input: _input(occurredAtUtc: start.add(const Duration(minutes: 1))),
          ).items.single.targetMinor,
          31,
        );
        expect(
          _calculate([
            rule,
          ], input: _input(occurredAtUtc: end)).items.single.targetMinor,
          31,
        );
        expect(
          _calculate(
            [rule],
            input: _input(
              occurredAtUtc: end.add(const Duration(microseconds: 1)),
            ),
          ).items,
          isEmpty,
        );
      },
    );

    test(
      'converts source lines with linked FX and keeps target lines exact',
      () {
        final quote = _calculate([
          _rule(
            component: DeliveryFeeComponent.base,
            kind: DeliveryFeeRuleKind.flat,
            amount: 101,
            currency: FxCurrency.USD,
            unitKey: 'delivery',
          ),
          _rule(
            ruleOrder: 2,
            component: DeliveryFeeComponent.optionalCustomer,
            kind: DeliveryFeeRuleKind.flat,
            amount: 7,
            currency: FxCurrency.LBP,
            unitKey: 'delivery',
          ),
        ], input: _input(optionalCustomerFeeAccepted: true));

        expect(quote.fxRateVersionId, 42);
        expect(quote.items.map((item) => item.sourceMinor).toList(), [101, 7]);
        expect(quote.items.map((item) => item.targetMinor).toList(), [
          15150,
          7,
        ]);
        expect(quote.totalMinor, 15157);
        expect(quote.items.every((item) => item.fxRateVersionId == 42), isTrue);
      },
    );

    test(
      'preserves signed BIGINT target bounds and rejects total overflow',
      () {
        const maxSigned = 9223372036854775807;
        final largestValid = _calculate([
          _rule(
            component: DeliveryFeeComponent.base,
            kind: DeliveryFeeRuleKind.flat,
            amount: maxSigned,
            currency: FxCurrency.LBP,
            unitKey: 'delivery',
          ),
        ], input: _input());
        expect(largestValid.totalMinor, maxSigned);

        expect(
          () => _calculate([
            _rule(
              component: DeliveryFeeComponent.base,
              kind: DeliveryFeeRuleKind.flat,
              amount: maxSigned,
              currency: FxCurrency.LBP,
              unitKey: 'delivery',
            ),
            _rule(
              ruleOrder: 2,
              component: DeliveryFeeComponent.optionalCustomer,
              kind: DeliveryFeeRuleKind.flat,
              amount: 1,
              currency: FxCurrency.LBP,
              unitKey: 'delivery',
            ),
          ], input: _input(optionalCustomerFeeAccepted: true)),
          throwsA(
            isA<DeliveryFeeCalculationException>().having(
              (error) => error.code,
              'code',
              DeliveryFeeError.outputOutOfRange,
            ),
          ),
        );
      },
    );

    test('priorityOnly selects the unique lowest explicit priority', () {
      final quote = _calculate(
        [
          _rule(
            component: DeliveryFeeComponent.base,
            kind: DeliveryFeeRuleKind.flat,
            amount: 11,
            currency: FxCurrency.LBP,
            unitKey: 'delivery',
            priorityOrder: 2,
          ),
          _rule(
            ruleOrder: 2,
            component: DeliveryFeeComponent.optionalCustomer,
            kind: DeliveryFeeRuleKind.flat,
            amount: 22,
            currency: FxCurrency.LBP,
            unitKey: 'delivery',
            priorityOrder: 1,
          ),
        ],
        input: _input(optionalCustomerFeeAccepted: true),
        aggregation: DeliveryFeeAggregationPolicy.priorityOnly,
      );

      expect(quote.items, hasLength(1));
      expect(
        quote.items.single.component,
        DeliveryFeeComponent.optionalCustomer,
      );
      expect(quote.totalMinor, 22);
    });

    test('disabled priority rules do not block active priority selection', () {
      final quote = _calculate(
        [
          _rule(
            component: DeliveryFeeComponent.base,
            kind: DeliveryFeeRuleKind.flat,
            amount: 11,
            currency: FxCurrency.LBP,
            unitKey: 'delivery',
            priorityOrder: 1,
          ),
          _rule(
            ruleOrder: 2,
            component: DeliveryFeeComponent.optionalCustomer,
            kind: DeliveryFeeRuleKind.flat,
            amount: 22,
            currency: FxCurrency.LBP,
            unitKey: 'delivery',
            enabled: false,
            priorityOrder: 1,
          ),
        ],
        input: _input(),
        aggregation: DeliveryFeeAggregationPolicy.priorityOnly,
      );

      expect(quote.items, hasLength(1));
      expect(quote.items.single.component, DeliveryFeeComponent.base);
      expect(quote.totalMinor, 11);
    });

    test('rejects tied/missing priorities and missing enabled input', () {
      final tied = [
        _rule(
          component: DeliveryFeeComponent.base,
          kind: DeliveryFeeRuleKind.flat,
          amount: 1,
          currency: FxCurrency.LBP,
          unitKey: 'delivery',
          priorityOrder: 1,
        ),
        _rule(
          ruleOrder: 2,
          component: DeliveryFeeComponent.optionalCustomer,
          kind: DeliveryFeeRuleKind.flat,
          amount: 2,
          currency: FxCurrency.LBP,
          unitKey: 'delivery',
          priorityOrder: 1,
        ),
      ];
      expect(
        () => _calculate(
          tied,
          input: _input(),
          aggregation: DeliveryFeeAggregationPolicy.priorityOnly,
        ),
        throwsA(
          isA<DeliveryFeeCalculationException>().having(
            (error) => error.code,
            'code',
            DeliveryFeeError.invalidPolicy,
          ),
        ),
      );

      final missingEnabledInput = _rule(
        component: DeliveryFeeComponent.distance,
        kind: DeliveryFeeRuleKind.perUnit,
        amount: 10,
        currency: FxCurrency.LBP,
        unitKey: 'km',
      );
      expect(
        () => _calculate([missingEnabledInput], input: _input()),
        throwsA(
          isA<DeliveryFeeCalculationException>().having(
            (error) => error.code,
            'code',
            DeliveryFeeError.missingEnabledInput,
          ),
        ),
      );
    });

    test('rejects incompatible component and rule kind pairs', () {
      final incompatiblePairs = [
        (DeliveryFeeComponent.distance, DeliveryFeeRuleKind.flat),
        (DeliveryFeeComponent.multiStore, DeliveryFeeRuleKind.band),
        (DeliveryFeeComponent.wait, DeliveryFeeRuleKind.band),
        (DeliveryFeeComponent.heavyWeight, DeliveryFeeRuleKind.perUnit),
        (DeliveryFeeComponent.peak, DeliveryFeeRuleKind.band),
        (DeliveryFeeComponent.zone, DeliveryFeeRuleKind.flat),
        (DeliveryFeeComponent.optionalCustomer, DeliveryFeeRuleKind.perUnit),
      ];
      for (final pair in incompatiblePairs) {
        final region = pair.$1 == DeliveryFeeComponent.zone ? 'north' : null;
        final rule = _rule(
          component: pair.$1,
          kind: pair.$2,
          amount: 1,
          currency: FxCurrency.LBP,
          unitKey: 'delivery',
          regionKey: region,
        );
        expect(
          () => _calculate([rule], input: _input()),
          throwsA(
            isA<DeliveryFeeCalculationException>().having(
              (error) => error.code,
              'code',
              DeliveryFeeError.invalidRule,
            ),
          ),
          reason: '${pair.$1.name} cannot use ${pair.$2.name}',
        );
      }
    });

    test('requires the exact distance and multi-store quantity keys', () {
      final invalidUnitRules = [
        _rule(
          component: DeliveryFeeComponent.distance,
          kind: DeliveryFeeRuleKind.perUnit,
          amount: 1,
          currency: FxCurrency.LBP,
          unitKey: 'miles',
        ),
        _rule(
          ruleOrder: 2,
          component: DeliveryFeeComponent.multiStore,
          kind: DeliveryFeeRuleKind.perUnit,
          amount: 1,
          currency: FxCurrency.LBP,
          unitKey: 'untrustedStoreCount',
        ),
      ];

      for (final rule in invalidUnitRules) {
        expect(
          () => _calculate(
            [rule],
            input: _input(
              quantities: {rule.unitKey: _quantity(rule.unitKey, 1)},
            ),
          ),
          throwsA(
            isA<DeliveryFeeCalculationException>().having(
              (error) => error.code,
              'code',
              DeliveryFeeError.invalidRule,
            ),
          ),
          reason: '${rule.component.name} cannot use ${rule.unitKey}',
        );
      }
    });

    test('uses an explicit multi-store quantity basis literally', () {
      final storeCountRule = _rule(
        component: DeliveryFeeComponent.multiStore,
        kind: DeliveryFeeRuleKind.perUnit,
        amount: 10,
        currency: FxCurrency.LBP,
        unitKey: 'storeCount',
      );

      final storeCount = _calculate([
        storeCountRule,
      ], input: _input(quantities: {'storeCount': _quantity('storeCount', 1)}));
      final additionalStoreCountRule = _rule(
        component: DeliveryFeeComponent.multiStore,
        kind: DeliveryFeeRuleKind.perUnit,
        amount: 10,
        currency: FxCurrency.LBP,
        unitKey: 'additionalStoreCount',
      );
      final additionalStoreCount = _calculate(
        [additionalStoreCountRule],
        input: _input(
          quantities: {
            'additionalStoreCount': _quantity('additionalStoreCount', 0),
          },
        ),
      );

      expect(storeCount.items.single.targetMinor, 10);
      expect(storeCount.totalMinor, 10);
      expect(additionalStoreCount.items.single.targetMinor, 0);
      expect(additionalStoreCount.totalMinor, 0);
    });

    test(
      'rejects unapproved, future, mismatched, or malformed quote inputs',
      () {
        final policy = _policy(_allComponentRules());
        final input = _input();
        final approvedFx = _fxVersion();

        expect(
          () => DeliveryFeeCalculator.calculate(
            policy: _policy(_allComponentRules(), state: 'pending'),
            input: input,
            fxRateVersion: approvedFx,
          ),
          throwsA(isA<DeliveryFeeCalculationException>()),
        );
        expect(
          () => DeliveryFeeCalculator.calculate(
            policy: policy,
            input: _input(occurredAtUtc: DateTime.utc(2029, 1, 1)),
            fxRateVersion: approvedFx,
          ),
          throwsA(isA<DeliveryFeeCalculationException>()),
        );
        expect(
          () => DeliveryFeeCalculator.calculate(
            policy: policy,
            input: input,
            fxRateVersion: _fxVersion(versionId: 43),
          ),
          throwsA(isA<DeliveryFeeCalculationException>()),
        );
        expect(
          () => DeliveryFeeCalculator.calculate(
            policy: policy,
            input: _input(quantities: {'km': _quantity('km', -1)}),
            fxRateVersion: approvedFx,
          ),
          throwsA(isA<DeliveryFeeCalculationException>()),
        );
        expect(
          () => DeliveryFeeCalculator.calculate(
            policy: policy,
            input: _input(quantities: {'km': _quantity('km', 1, 0)}),
            fxRateVersion: approvedFx,
          ),
          throwsA(isA<DeliveryFeeCalculationException>()),
        );
        expect(
          () => DeliveryFeeCalculator.calculate(
            policy: policy,
            input: _input(occurredAtUtc: DateTime(2030, 1, 2, 19)),
            fxRateVersion: approvedFx,
          ),
          throwsA(isA<DeliveryFeeCalculationException>()),
        );
        expect(
          () => DeliveryFeeCalculator.calculate(
            policy: policy,
            input: _input(quantities: {'km': _quantity('miles', 1)}),
            fxRateVersion: approvedFx,
          ),
          throwsA(isA<DeliveryFeeCalculationException>()),
        );
      },
    );
  });
}

List<DeliveryFeeRule> _allComponentRules() => [
  _rule(
    component: DeliveryFeeComponent.base,
    kind: DeliveryFeeRuleKind.flat,
    amount: 100,
    currency: FxCurrency.LBP,
    unitKey: 'delivery',
  ),
  _rule(
    ruleOrder: 2,
    component: DeliveryFeeComponent.distance,
    kind: DeliveryFeeRuleKind.perUnit,
    amount: 20,
    currency: FxCurrency.LBP,
    unitKey: 'km',
  ),
  _rule(
    ruleOrder: 3,
    component: DeliveryFeeComponent.multiStore,
    kind: DeliveryFeeRuleKind.perUnit,
    amount: 10,
    currency: FxCurrency.LBP,
    unitKey: 'storeCount',
  ),
  _rule(
    ruleOrder: 4,
    component: DeliveryFeeComponent.wait,
    kind: DeliveryFeeRuleKind.perUnit,
    amount: 5,
    currency: FxCurrency.LBP,
    unitKey: 'waitMinutes',
  ),
  _rule(
    ruleOrder: 5,
    component: DeliveryFeeComponent.heavyWeight,
    kind: DeliveryFeeRuleKind.band,
    amount: 40,
    currency: FxCurrency.LBP,
    unitKey: 'weightKg',
    lowerBoundNumerator: BigInt.from(20),
    lowerBoundDenominator: BigInt.one,
    upperBoundNumerator: BigInt.from(30),
    upperBoundDenominator: BigInt.one,
    includeLowerBound: true,
    includeUpperBound: true,
  ),
  _rule(
    ruleOrder: 6,
    component: DeliveryFeeComponent.peak,
    kind: DeliveryFeeRuleKind.utcWindow,
    amount: 50,
    currency: FxCurrency.LBP,
    unitKey: 'delivery',
    windowStartUtc: DateTime.utc(2030, 1, 2, 18),
    windowEndUtc: DateTime.utc(2030, 1, 2, 20),
    includeWindowStart: true,
    includeWindowEnd: true,
  ),
  _rule(
    ruleOrder: 7,
    component: DeliveryFeeComponent.zone,
    kind: DeliveryFeeRuleKind.zone,
    amount: 60,
    currency: FxCurrency.LBP,
    unitKey: 'delivery',
    regionKey: 'north',
  ),
  _rule(
    ruleOrder: 8,
    component: DeliveryFeeComponent.optionalCustomer,
    kind: DeliveryFeeRuleKind.flat,
    amount: 7,
    currency: FxCurrency.LBP,
    unitKey: 'delivery',
  ),
];

DeliveryFeeQuote _calculate(
  List<DeliveryFeeRule> rules, {
  required DeliveryFeeQuoteInput input,
  DeliveryFeeAggregationPolicy aggregation =
      DeliveryFeeAggregationPolicy.additive,
  String? policyRegionKey,
}) => DeliveryFeeCalculator.calculate(
  policy: _policy(
    rules,
    aggregation: aggregation,
    regionKey: policyRegionKey ?? input.regionKey,
  ),
  input: input,
  fxRateVersion: _fxVersion(),
);

DeliveryFeePolicyVersion _policy(
  List<DeliveryFeeRule> rules, {
  DeliveryFeeAggregationPolicy aggregation =
      DeliveryFeeAggregationPolicy.additive,
  String state = 'approved',
  String regionKey = 'north',
}) => DeliveryFeePolicyVersion(
  deliveryFeeVersionId: 41,
  fxRateVersionId: 42,
  currency: FxCurrency.LBP,
  regionKey: regionKey,
  effectiveFrom: DateTime.utc(2030, 1, 1),
  state: state,
  approvalId: 91,
  aggregationPolicy: aggregation,
  rules: rules,
);

FxRateVersion _fxVersion({int versionId = 42, String state = 'approved'}) =>
    FxRateVersion(
      fxRateVersionId: versionId,
      policy: FxMoneyPolicy(
        sourceCurrency: FxCurrency.USD,
        targetCurrency: FxCurrency.LBP,
        rateNumerator: BigInt.from(15000),
        rateDenominator: BigInt.one,
        marginNumerator: BigInt.zero,
        marginDenominator: BigInt.one,
        roundingMode: FxRoundingMode.halfUp,
      ),
      effectiveFrom: DateTime.utc(2030, 1, 1),
      state: state,
      approvalId: 81,
      createdByAccountId: 10,
      createdAt: DateTime.utc(2029, 12, 1),
    );

DeliveryFeeQuoteInput _input({
  Map<String, DeliveryFeeQuantity> quantities = const {},
  String regionKey = 'north',
  DateTime? occurredAtUtc,
  bool optionalCustomerFeeAccepted = false,
}) => DeliveryFeeQuoteInput(
  quantitiesByUnit: quantities,
  regionKey: regionKey,
  occurredAtUtc: occurredAtUtc ?? DateTime.utc(2030, 1, 2, 19),
  optionalCustomerFeeAccepted: optionalCustomerFeeAccepted,
);

DeliveryFeeQuantity _quantity(
  String unitKey,
  int numerator, [
  int denominator = 1,
]) => DeliveryFeeQuantity(
  unitKey: unitKey,
  numerator: BigInt.from(numerator),
  denominator: BigInt.from(denominator),
);

DeliveryFeeRule _rule({
  int ruleOrder = 1,
  required DeliveryFeeComponent component,
  required DeliveryFeeRuleKind kind,
  required int amount,
  required FxCurrency currency,
  required String unitKey,
  bool enabled = true,
  FxRoundingMode roundingMode = FxRoundingMode.halfUp,
  int? priorityOrder,
  BigInt? lowerBoundNumerator,
  BigInt? lowerBoundDenominator,
  BigInt? upperBoundNumerator,
  BigInt? upperBoundDenominator,
  bool? includeLowerBound,
  bool? includeUpperBound,
  String? regionKey,
  DateTime? windowStartUtc,
  DateTime? windowEndUtc,
  bool? includeWindowStart,
  bool? includeWindowEnd,
}) => DeliveryFeeRule(
  ruleOrder: ruleOrder,
  component: component,
  enabled: enabled,
  kind: kind,
  amountMinorNumerator: BigInt.from(amount),
  amountMinorDenominator: BigInt.one,
  currency: currency,
  roundingMode: roundingMode,
  unitKey: unitKey,
  priorityOrder: priorityOrder,
  lowerBoundNumerator: lowerBoundNumerator,
  lowerBoundDenominator: lowerBoundDenominator,
  upperBoundNumerator: upperBoundNumerator,
  upperBoundDenominator: upperBoundDenominator,
  includeLowerBound: includeLowerBound,
  includeUpperBound: includeUpperBound,
  regionKey: regionKey,
  windowStartUtc: windowStartUtc,
  windowEndUtc: windowEndUtc,
  includeWindowStart: includeWindowStart,
  includeWindowEnd: includeWindowEnd,
);
