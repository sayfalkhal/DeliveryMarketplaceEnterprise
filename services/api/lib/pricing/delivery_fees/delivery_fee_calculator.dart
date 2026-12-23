import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_converter.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';

import 'delivery_fee_models.dart';

final class DeliveryFeeCalculator {
  DeliveryFeeCalculator._();

  static final BigInt _minSignedBigint = BigInt.parse('-9223372036854775808');
  static final BigInt _maxSignedBigint = BigInt.parse('9223372036854775807');

  static DeliveryFeeQuote calculate({
    required DeliveryFeePolicyVersion policy,
    required DeliveryFeeQuoteInput input,
    required FxRateVersion fxRateVersion,
  }) {
    _validateVersion(policy, input, fxRateVersion);

    final matching = <_MatchedRule>[];
    for (final rule in policy.rules.where((rule) => rule.enabled)) {
      if (rule.component == DeliveryFeeComponent.optionalCustomer &&
          !input.optionalCustomerFeeAccepted) {
        continue;
      }
      final match = _matchingRule(rule, input);
      if (match != null) matching.add(match);
    }

    if (policy.aggregationPolicy == DeliveryFeeAggregationPolicy.priorityOnly &&
        matching.isNotEmpty) {
      matching.sort((left, right) {
        final leftPriority = left.rule.priorityOrder!;
        final rightPriority = right.rule.priorityOrder!;
        final byPriority = leftPriority.compareTo(rightPriority);
        return byPriority == 0
            ? left.rule.ruleOrder.compareTo(right.rule.ruleOrder)
            : byPriority;
      });
      matching.removeRange(1, matching.length);
    }

    final items = <DeliveryFeeQuoteItem>[];
    var total = BigInt.zero;
    for (final matched in matching) {
      final rule = matched.rule;
      final exactRuleAmount =
          rule.amountMinorNumerator * matched.chargeQuantity.numerator;
      final exactRuleDenominator =
          rule.amountMinorDenominator * matched.chargeQuantity.denominator;
      final sourceMinorBigInt = _roundRatio(
        numerator: exactRuleAmount,
        denominator: exactRuleDenominator,
        mode: rule.roundingMode,
      );
      if (!_isSignedBigint(sourceMinorBigInt)) {
        throw const DeliveryFeeCalculationException(
          DeliveryFeeError.outputOutOfRange,
        );
      }
      final sourceMinor = sourceMinorBigInt.toInt();
      final isSourceCurrency =
          rule.currency == fxRateVersion.policy.sourceCurrency;
      final targetMinor = isSourceCurrency
          ? _convert(sourceMinor, fxRateVersion.policy)
          : sourceMinor;
      total += BigInt.from(targetMinor);
      if (!_isSignedBigint(total)) {
        throw const DeliveryFeeCalculationException(
          DeliveryFeeError.outputOutOfRange,
        );
      }
      items.add(
        DeliveryFeeQuoteItem(
          ruleOrder: rule.ruleOrder,
          component: rule.component,
          unitKey: rule.unitKey,
          quantityNumerator: matched.displayQuantity.numerator,
          quantityDenominator: matched.displayQuantity.denominator,
          sourceCurrency: rule.currency,
          sourceMinor: sourceMinor,
          targetCurrency: policy.currency,
          targetMinor: targetMinor,
          roundingMode: rule.roundingMode,
          fxRateVersionId: fxRateVersion.fxRateVersionId,
        ),
      );
    }

    return DeliveryFeeQuote(
      deliveryFeeVersionId: policy.deliveryFeeVersionId,
      fxRateVersionId: fxRateVersion.fxRateVersionId,
      currency: policy.currency,
      items: List.unmodifiable(items),
      totalMinor: total.toInt(),
    );
  }

  static void validateConfiguration({
    required DeliveryFeePolicyVersion policy,
    required FxRateVersion fxRateVersion,
  }) {
    if (policy.deliveryFeeVersionId < 0 ||
        policy.fxRateVersionId != fxRateVersion.fxRateVersionId ||
        fxRateVersion.state != 'approved' ||
        policy.currency != fxRateVersion.policy.targetCurrency ||
        fxRateVersion.policy.sourceCurrency ==
            fxRateVersion.policy.targetCurrency ||
        policy.effectiveFrom.isBefore(fxRateVersion.effectiveFrom) ||
        policy.rules.isEmpty ||
        policy.regionKey.isEmpty) {
      throw const DeliveryFeeCalculationException(
        DeliveryFeeError.invalidFxVersion,
      );
    }

    final seenRuleOrders = <int>{};
    final priorities = <int>{};
    for (final rule in policy.rules) {
      _validateRule(rule);
      if (!seenRuleOrders.add(rule.ruleOrder)) {
        throw const DeliveryFeeCalculationException(
          DeliveryFeeError.invalidPolicy,
        );
      }
      if (rule.enabled &&
          policy.aggregationPolicy ==
              DeliveryFeeAggregationPolicy.priorityOnly) {
        final priority = rule.priorityOrder;
        if (priority == null || !priorities.add(priority)) {
          throw const DeliveryFeeCalculationException(
            DeliveryFeeError.invalidPolicy,
          );
        }
      }
      if (rule.currency != fxRateVersion.policy.sourceCurrency &&
          rule.currency != fxRateVersion.policy.targetCurrency) {
        throw const DeliveryFeeCalculationException(
          DeliveryFeeError.invalidFxVersion,
        );
      }
      if (rule.kind == DeliveryFeeRuleKind.zone &&
          rule.regionKey != policy.regionKey) {
        throw const DeliveryFeeCalculationException(
          DeliveryFeeError.invalidRule,
        );
      }
    }
  }

  static void _validateVersion(
    DeliveryFeePolicyVersion policy,
    DeliveryFeeQuoteInput input,
    FxRateVersion fxRateVersion,
  ) {
    validateConfiguration(policy: policy, fxRateVersion: fxRateVersion);
    if (policy.deliveryFeeVersionId <= 0 ||
        policy.state != 'approved' ||
        policy.effectiveFrom.isAfter(input.occurredAtUtc) ||
        fxRateVersion.effectiveFrom.isAfter(input.occurredAtUtc) ||
        !input.occurredAtUtc.isUtc ||
        input.regionKey.isEmpty ||
        input.regionKey != policy.regionKey) {
      throw const DeliveryFeeCalculationException(
        DeliveryFeeError.missingEnabledInput,
      );
    }
    if (input.optionalCustomerFeeAccepted &&
        !policy.rules.any(
          (rule) =>
              rule.enabled &&
              rule.component == DeliveryFeeComponent.optionalCustomer,
        )) {
      throw const DeliveryFeeCalculationException(
        DeliveryFeeError.missingEnabledInput,
      );
    }
    for (final entry in input.quantitiesByUnit.entries) {
      final quantity = entry.value;
      if (entry.key != quantity.unitKey ||
          quantity.unitKey.isEmpty ||
          quantity.numerator < BigInt.zero ||
          quantity.denominator <= BigInt.zero) {
        throw const DeliveryFeeCalculationException(
          DeliveryFeeError.invalidPolicy,
        );
      }
    }
  }

  static void _validateRule(DeliveryFeeRule rule) {
    final commonValid =
        rule.ruleOrder > 0 &&
        rule.amountMinorNumerator >= BigInt.zero &&
        rule.amountMinorDenominator > BigInt.zero &&
        rule.unitKey.isNotEmpty;
    if (!commonValid) {
      throw const DeliveryFeeCalculationException(DeliveryFeeError.invalidRule);
    }

    final componentKindValid = switch (rule.component) {
      DeliveryFeeComponent.base => rule.kind == DeliveryFeeRuleKind.flat,
      DeliveryFeeComponent.distance =>
        rule.kind == DeliveryFeeRuleKind.perUnit && rule.unitKey == 'km',
      DeliveryFeeComponent.multiStore =>
        rule.kind == DeliveryFeeRuleKind.perUnit &&
            (rule.unitKey == 'storeCount' ||
                rule.unitKey == 'additionalStoreCount'),
      DeliveryFeeComponent.wait => rule.kind == DeliveryFeeRuleKind.perUnit,
      DeliveryFeeComponent.heavyWeight => rule.kind == DeliveryFeeRuleKind.band,
      DeliveryFeeComponent.peak => rule.kind == DeliveryFeeRuleKind.utcWindow,
      DeliveryFeeComponent.zone => rule.kind == DeliveryFeeRuleKind.zone,
      DeliveryFeeComponent.optionalCustomer =>
        rule.kind == DeliveryFeeRuleKind.flat,
    };
    if (!componentKindValid) {
      throw const DeliveryFeeCalculationException(DeliveryFeeError.invalidRule);
    }

    final validShape = switch (rule.kind) {
      DeliveryFeeRuleKind.flat =>
        rule.lowerBoundNumerator == null &&
            rule.lowerBoundDenominator == null &&
            rule.upperBoundNumerator == null &&
            rule.upperBoundDenominator == null &&
            rule.includeLowerBound == null &&
            rule.includeUpperBound == null &&
            rule.regionKey == null &&
            rule.windowStartUtc == null &&
            rule.windowEndUtc == null &&
            rule.includeWindowStart == null &&
            rule.includeWindowEnd == null,
      DeliveryFeeRuleKind.perUnit =>
        _noBand(rule) && _noRegion(rule) && _noWindow(rule),
      DeliveryFeeRuleKind.band =>
        _validBand(rule) && _noRegion(rule) && _noWindow(rule),
      DeliveryFeeRuleKind.zone =>
        _noBand(rule) &&
            _noWindow(rule) &&
            rule.regionKey != null &&
            rule.regionKey!.isNotEmpty,
      DeliveryFeeRuleKind.utcWindow =>
        _noBand(rule) && _noRegion(rule) && _validWindow(rule),
    };
    if (!validShape) {
      throw const DeliveryFeeCalculationException(DeliveryFeeError.invalidRule);
    }
  }

  static bool _noBand(DeliveryFeeRule rule) =>
      rule.lowerBoundNumerator == null &&
      rule.lowerBoundDenominator == null &&
      rule.upperBoundNumerator == null &&
      rule.upperBoundDenominator == null &&
      rule.includeLowerBound == null &&
      rule.includeUpperBound == null;

  static bool _noRegion(DeliveryFeeRule rule) => rule.regionKey == null;

  static bool _noWindow(DeliveryFeeRule rule) =>
      rule.windowStartUtc == null &&
      rule.windowEndUtc == null &&
      rule.includeWindowStart == null &&
      rule.includeWindowEnd == null;

  static bool _validBand(DeliveryFeeRule rule) {
    final lowerNumerator = rule.lowerBoundNumerator;
    final lowerDenominator = rule.lowerBoundDenominator;
    final upperNumerator = rule.upperBoundNumerator;
    final upperDenominator = rule.upperBoundDenominator;
    if (lowerNumerator == null ||
        lowerDenominator == null ||
        upperNumerator == null ||
        upperDenominator == null ||
        rule.includeLowerBound == null ||
        rule.includeUpperBound == null ||
        lowerNumerator < BigInt.zero ||
        lowerDenominator <= BigInt.zero ||
        upperNumerator < BigInt.zero ||
        upperDenominator <= BigInt.zero) {
      return false;
    }
    return lowerNumerator * upperDenominator <=
        upperNumerator * lowerDenominator;
  }

  static bool _validWindow(DeliveryFeeRule rule) {
    final start = rule.windowStartUtc;
    final end = rule.windowEndUtc;
    return start != null &&
        end != null &&
        start.isUtc &&
        end.isUtc &&
        start.isBefore(end) &&
        rule.includeWindowStart != null &&
        rule.includeWindowEnd != null;
  }

  static _MatchedRule? _matchingRule(
    DeliveryFeeRule rule,
    DeliveryFeeQuoteInput input,
  ) {
    switch (rule.kind) {
      case DeliveryFeeRuleKind.flat:
        final one = DeliveryFeeQuantity(
          unitKey: rule.unitKey,
          numerator: BigInt.one,
          denominator: BigInt.one,
        );
        return _MatchedRule(rule, chargeQuantity: one, displayQuantity: one);
      case DeliveryFeeRuleKind.perUnit:
        final quantity = _requiredQuantity(rule, input);
        if (rule.component == DeliveryFeeComponent.multiStore &&
            (quantity.denominator != BigInt.one ||
                (rule.unitKey == 'storeCount' &&
                    quantity.numerator < BigInt.one))) {
          throw const DeliveryFeeCalculationException(
            DeliveryFeeError.missingEnabledInput,
          );
        }
        return _MatchedRule(
          rule,
          chargeQuantity: quantity,
          displayQuantity: quantity,
        );
      case DeliveryFeeRuleKind.band:
        final quantity = _requiredQuantity(rule, input);
        if (!_withinBand(rule, quantity)) return null;
        final one = DeliveryFeeQuantity(
          unitKey: rule.unitKey,
          numerator: BigInt.one,
          denominator: BigInt.one,
        );
        return _MatchedRule(
          rule,
          chargeQuantity: one,
          displayQuantity: quantity,
        );
      case DeliveryFeeRuleKind.zone:
        if (input.regionKey != rule.regionKey) return null;
        final one = DeliveryFeeQuantity(
          unitKey: rule.unitKey,
          numerator: BigInt.one,
          denominator: BigInt.one,
        );
        return _MatchedRule(rule, chargeQuantity: one, displayQuantity: one);
      case DeliveryFeeRuleKind.utcWindow:
        if (!_withinWindow(rule, input.occurredAtUtc)) return null;
        final one = DeliveryFeeQuantity(
          unitKey: rule.unitKey,
          numerator: BigInt.one,
          denominator: BigInt.one,
        );
        return _MatchedRule(rule, chargeQuantity: one, displayQuantity: one);
    }
  }

  static DeliveryFeeQuantity _requiredQuantity(
    DeliveryFeeRule rule,
    DeliveryFeeQuoteInput input,
  ) {
    final quantity = input.quantitiesByUnit[rule.unitKey];
    if (quantity == null || quantity.unitKey != rule.unitKey) {
      throw const DeliveryFeeCalculationException(
        DeliveryFeeError.missingEnabledInput,
      );
    }
    return quantity;
  }

  static bool _withinBand(DeliveryFeeRule rule, DeliveryFeeQuantity value) {
    final lowerNumerator = rule.lowerBoundNumerator!;
    final lowerDenominator = rule.lowerBoundDenominator!;
    final upperNumerator = rule.upperBoundNumerator!;
    final upperDenominator = rule.upperBoundDenominator!;
    final lowerComparison =
        value.numerator * lowerDenominator - lowerNumerator * value.denominator;
    final upperComparison =
        value.numerator * upperDenominator - upperNumerator * value.denominator;
    final atOrAboveLower = rule.includeLowerBound!
        ? lowerComparison >= BigInt.zero
        : lowerComparison > BigInt.zero;
    final atOrBelowUpper = rule.includeUpperBound!
        ? upperComparison <= BigInt.zero
        : upperComparison < BigInt.zero;
    return atOrAboveLower && atOrBelowUpper;
  }

  static bool _withinWindow(DeliveryFeeRule rule, DateTime value) {
    final start = rule.windowStartUtc!;
    final end = rule.windowEndUtc!;
    final afterStart = rule.includeWindowStart!
        ? !value.isBefore(start)
        : value.isAfter(start);
    final beforeEnd = rule.includeWindowEnd!
        ? !value.isAfter(end)
        : value.isBefore(end);
    return afterStart && beforeEnd;
  }

  static BigInt _roundRatio({
    required BigInt numerator,
    required BigInt denominator,
    required FxRoundingMode mode,
  }) {
    if (denominator <= BigInt.zero) {
      throw const DeliveryFeeCalculationException(DeliveryFeeError.invalidRule);
    }
    final quotient = numerator ~/ denominator;
    final remainder = numerator.remainder(denominator);
    if (remainder == BigInt.zero) return quotient;
    final direction = remainder.isNegative ? -BigInt.one : BigInt.one;
    return switch (mode) {
      FxRoundingMode.towardZero => quotient,
      FxRoundingMode.awayFromZero => quotient + direction,
      FxRoundingMode.floor =>
        remainder.isNegative ? quotient - BigInt.one : quotient,
      FxRoundingMode.ceiling =>
        remainder.isNegative ? quotient : quotient + BigInt.one,
      FxRoundingMode.halfUp =>
        remainder.abs() * BigInt.two >= denominator
            ? quotient + direction
            : quotient,
      FxRoundingMode.halfEven => _halfEven(
        quotient: quotient,
        remainder: remainder,
        denominator: denominator,
        direction: direction,
      ),
    };
  }

  static BigInt _halfEven({
    required BigInt quotient,
    required BigInt remainder,
    required BigInt denominator,
    required BigInt direction,
  }) {
    final twiceRemainder = remainder.abs() * BigInt.two;
    if (twiceRemainder < denominator) return quotient;
    if (twiceRemainder > denominator || quotient.isOdd) {
      return quotient + direction;
    }
    return quotient;
  }

  static int _convert(int sourceMinor, FxMoneyPolicy policy) {
    try {
      return FxMoneyConverter.convertMinor(
        sourceMinor: sourceMinor,
        policy: policy,
      );
    } on FxMoneyException {
      throw const DeliveryFeeCalculationException(
        DeliveryFeeError.outputOutOfRange,
      );
    }
  }

  static bool _isSignedBigint(BigInt value) =>
      value >= _minSignedBigint && value <= _maxSignedBigint;
}

final class _MatchedRule {
  const _MatchedRule(
    this.rule, {
    required this.chargeQuantity,
    required this.displayQuantity,
  });

  final DeliveryFeeRule rule;
  final DeliveryFeeQuantity chargeQuantity;
  final DeliveryFeeQuantity displayQuantity;
}
