import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';

enum DeliveryFeeComponent {
  base,
  distance,
  multiStore,
  wait,
  heavyWeight,
  peak,
  zone,
  optionalCustomer,
}

enum DeliveryFeeRuleKind { flat, perUnit, band, zone, utcWindow }

enum DeliveryFeeAggregationPolicy { additive, priorityOnly }

enum DeliveryFeeError {
  invalidPolicy,
  invalidRule,
  missingEnabledInput,
  invalidFxVersion,
  outputOutOfRange,
}

final class DeliveryFeeCalculationException implements Exception {
  const DeliveryFeeCalculationException(this.code);

  final DeliveryFeeError code;

  @override
  String toString() => 'DeliveryFeeCalculationException(${code.name})';
}

final class DeliveryFeeValidationException implements Exception {
  const DeliveryFeeValidationException(this.message);

  final String message;
}

final class DeliveryFeeAuthorizationException implements Exception {
  const DeliveryFeeAuthorizationException();
}

final class DeliveryFeeNotFoundException implements Exception {
  const DeliveryFeeNotFoundException();
}

final class DeliveryFeeConflictException implements Exception {
  const DeliveryFeeConflictException();
}

final class DeliveryFeePolicyVersion {
  const DeliveryFeePolicyVersion({
    required this.deliveryFeeVersionId,
    required this.fxRateVersionId,
    required this.currency,
    required this.regionKey,
    required this.effectiveFrom,
    required this.state,
    required this.approvalId,
    required this.aggregationPolicy,
    required this.rules,
  });

  final int deliveryFeeVersionId;
  final int fxRateVersionId;
  final FxCurrency currency;
  final String regionKey;
  final DateTime effectiveFrom;
  final String state;
  final int? approvalId;
  final DeliveryFeeAggregationPolicy aggregationPolicy;
  final List<DeliveryFeeRule> rules;

  Map<String, Object?> toJson() => {
    'deliveryFeeVersionId': deliveryFeeVersionId,
    'fxRateVersionId': fxRateVersionId,
    'currency': currency.name,
    'regionKey': regionKey,
    'effectiveFrom': effectiveFrom.toUtc().toIso8601String(),
    'state': state,
    'approvalId': approvalId,
    'aggregationPolicy': aggregationPolicy.name,
    'rules': rules.map((rule) => rule.toJson()).toList(growable: false),
  };

  static DeliveryFeePolicyVersion fromJson(Object? value) {
    final map = _objectMap(value, 'delivery fee policy version');
    final rawRules = _required<List<Object?>>(map, 'rules');
    return DeliveryFeePolicyVersion(
      deliveryFeeVersionId: _required<int>(map, 'deliveryFeeVersionId'),
      fxRateVersionId: _required<int>(map, 'fxRateVersionId'),
      currency: _enumValue(FxCurrency.values, map, 'currency'),
      regionKey: _required<String>(map, 'regionKey'),
      effectiveFrom: _utcDateTime(map, 'effectiveFrom'),
      state: _required<String>(map, 'state'),
      approvalId: _nullable<int>(map, 'approvalId'),
      aggregationPolicy: _enumValue(
        DeliveryFeeAggregationPolicy.values,
        map,
        'aggregationPolicy',
      ),
      rules: List.unmodifiable(rawRules.map(DeliveryFeeRule.fromJson)),
    );
  }
}

/// One immutable rule in a fee version. All kind-specific optional values
/// must be present as explicit JSON nulls when they do not apply.
final class DeliveryFeeRule {
  const DeliveryFeeRule({
    required this.ruleOrder,
    required this.component,
    required this.enabled,
    required this.kind,
    required this.amountMinorNumerator,
    required this.amountMinorDenominator,
    required this.currency,
    required this.roundingMode,
    required this.unitKey,
    required this.priorityOrder,
    required this.lowerBoundNumerator,
    required this.lowerBoundDenominator,
    required this.upperBoundNumerator,
    required this.upperBoundDenominator,
    required this.includeLowerBound,
    required this.includeUpperBound,
    required this.regionKey,
    required this.windowStartUtc,
    required this.windowEndUtc,
    required this.includeWindowStart,
    required this.includeWindowEnd,
  });

  final int ruleOrder;
  final DeliveryFeeComponent component;
  final bool enabled;
  final DeliveryFeeRuleKind kind;
  final BigInt amountMinorNumerator;
  final BigInt amountMinorDenominator;
  final FxCurrency currency;
  final FxRoundingMode roundingMode;
  final String unitKey;
  final int? priorityOrder;
  final BigInt? lowerBoundNumerator;
  final BigInt? lowerBoundDenominator;
  final BigInt? upperBoundNumerator;
  final BigInt? upperBoundDenominator;
  final bool? includeLowerBound;
  final bool? includeUpperBound;
  final String? regionKey;
  final DateTime? windowStartUtc;
  final DateTime? windowEndUtc;
  final bool? includeWindowStart;
  final bool? includeWindowEnd;

  Map<String, Object?> toJson() => {
    'ruleOrder': ruleOrder,
    'component': component.name,
    'enabled': enabled,
    'kind': kind.name,
    'amountMinorNumerator': amountMinorNumerator.toString(),
    'amountMinorDenominator': amountMinorDenominator.toString(),
    'currency': currency.name,
    'roundingMode': roundingMode.name,
    'unitKey': unitKey,
    'priorityOrder': priorityOrder,
    'lowerBoundNumerator': lowerBoundNumerator?.toString(),
    'lowerBoundDenominator': lowerBoundDenominator?.toString(),
    'upperBoundNumerator': upperBoundNumerator?.toString(),
    'upperBoundDenominator': upperBoundDenominator?.toString(),
    'includeLowerBound': includeLowerBound,
    'includeUpperBound': includeUpperBound,
    'regionKey': regionKey,
    'windowStartUtc': windowStartUtc?.toUtc().toIso8601String(),
    'windowEndUtc': windowEndUtc?.toUtc().toIso8601String(),
    'includeWindowStart': includeWindowStart,
    'includeWindowEnd': includeWindowEnd,
  };

  static DeliveryFeeRule fromJson(Object? value) {
    final map = _objectMap(value, 'delivery fee rule');
    return DeliveryFeeRule(
      ruleOrder: _required<int>(map, 'ruleOrder'),
      component: _enumValue(DeliveryFeeComponent.values, map, 'component'),
      enabled: _required<bool>(map, 'enabled'),
      kind: _enumValue(DeliveryFeeRuleKind.values, map, 'kind'),
      amountMinorNumerator: _bigInt(map, 'amountMinorNumerator'),
      amountMinorDenominator: _bigInt(map, 'amountMinorDenominator'),
      currency: _enumValue(FxCurrency.values, map, 'currency'),
      roundingMode: _enumValue(FxRoundingMode.values, map, 'roundingMode'),
      unitKey: _required<String>(map, 'unitKey'),
      priorityOrder: _nullable<int>(map, 'priorityOrder'),
      lowerBoundNumerator: _nullableBigInt(map, 'lowerBoundNumerator'),
      lowerBoundDenominator: _nullableBigInt(map, 'lowerBoundDenominator'),
      upperBoundNumerator: _nullableBigInt(map, 'upperBoundNumerator'),
      upperBoundDenominator: _nullableBigInt(map, 'upperBoundDenominator'),
      includeLowerBound: _nullable<bool>(map, 'includeLowerBound'),
      includeUpperBound: _nullable<bool>(map, 'includeUpperBound'),
      regionKey: _nullable<String>(map, 'regionKey'),
      windowStartUtc: _nullableUtcDateTime(map, 'windowStartUtc'),
      windowEndUtc: _nullableUtcDateTime(map, 'windowEndUtc'),
      includeWindowStart: _nullable<bool>(map, 'includeWindowStart'),
      includeWindowEnd: _nullable<bool>(map, 'includeWindowEnd'),
    );
  }
}

final class DeliveryFeeQuantity {
  const DeliveryFeeQuantity({
    required this.unitKey,
    required this.numerator,
    required this.denominator,
  });

  final String unitKey;
  final BigInt numerator;
  final BigInt denominator;
}

final class DeliveryFeeQuoteInput {
  const DeliveryFeeQuoteInput({
    required this.quantitiesByUnit,
    required this.regionKey,
    required this.occurredAtUtc,
    required this.optionalCustomerFeeAccepted,
  });

  final Map<String, DeliveryFeeQuantity> quantitiesByUnit;
  final String regionKey;
  final DateTime occurredAtUtc;
  final bool optionalCustomerFeeAccepted;
}

final class DeliveryFeeQuoteItem {
  const DeliveryFeeQuoteItem({
    required this.ruleOrder,
    required this.component,
    required this.unitKey,
    required this.quantityNumerator,
    required this.quantityDenominator,
    required this.sourceCurrency,
    required this.sourceMinor,
    required this.targetCurrency,
    required this.targetMinor,
    required this.roundingMode,
    required this.fxRateVersionId,
  });

  final int ruleOrder;
  final DeliveryFeeComponent component;
  final String unitKey;
  final BigInt quantityNumerator;
  final BigInt quantityDenominator;
  final FxCurrency sourceCurrency;
  final int sourceMinor;
  final FxCurrency targetCurrency;
  final int targetMinor;
  final FxRoundingMode roundingMode;
  final int fxRateVersionId;

  Map<String, Object?> toJson() => {
    'ruleOrder': ruleOrder,
    'component': component.name,
    'unitKey': unitKey,
    'quantityNumerator': quantityNumerator.toString(),
    'quantityDenominator': quantityDenominator.toString(),
    'sourceCurrency': sourceCurrency.name,
    'sourceMinor': sourceMinor,
    'targetCurrency': targetCurrency.name,
    'targetMinor': targetMinor,
    'roundingMode': roundingMode.name,
    'fxRateVersionId': fxRateVersionId,
  };
}

final class DeliveryFeeQuote {
  const DeliveryFeeQuote({
    required this.deliveryFeeVersionId,
    required this.fxRateVersionId,
    required this.currency,
    required this.items,
    required this.totalMinor,
  });

  final int deliveryFeeVersionId;
  final int fxRateVersionId;
  final FxCurrency currency;
  final List<DeliveryFeeQuoteItem> items;
  final int totalMinor;

  Map<String, Object?> toJson() => {
    'deliveryFeeVersionId': deliveryFeeVersionId,
    'fxRateVersionId': fxRateVersionId,
    'currency': currency.name,
    'items': items.map((item) => item.toJson()).toList(growable: false),
    'totalMinor': totalMinor,
  };
}

Map<String, Object?> _objectMap(Object? value, String label) {
  if (value is! Map) throw FormatException('$label must be an object.');
  return value.map((key, value) {
    if (key is! String) throw FormatException('$label keys must be strings.');
    return MapEntry(key, value);
  });
}

T _required<T>(Map<String, Object?> map, String key) {
  if (!map.containsKey(key) || map[key] is! T) {
    throw FormatException('Missing or invalid $key.');
  }
  return map[key] as T;
}

T? _nullable<T>(Map<String, Object?> map, String key) {
  if (!map.containsKey(key)) throw FormatException('Missing $key.');
  final value = map[key];
  if (value == null) return null;
  if (value is! T) throw FormatException('Invalid $key.');
  return value as T;
}

BigInt _bigInt(Map<String, Object?> map, String key) {
  final raw = _required<String>(map, key);
  if (!RegExp(r'^(0|[1-9][0-9]*)$').hasMatch(raw)) {
    throw FormatException('Invalid exact integer $key.');
  }
  return BigInt.parse(raw);
}

BigInt? _nullableBigInt(Map<String, Object?> map, String key) {
  final raw = _nullable<String>(map, key);
  if (raw == null) return null;
  if (!RegExp(r'^(0|[1-9][0-9]*)$').hasMatch(raw)) {
    throw FormatException('Invalid exact integer $key.');
  }
  return BigInt.parse(raw);
}

T _enumValue<T extends Enum>(
  List<T> values,
  Map<String, Object?> map,
  String key,
) {
  final name = _required<String>(map, key);
  for (final value in values) {
    if (value.name == name) return value;
  }
  throw FormatException('Invalid $key.');
}

DateTime _utcDateTime(Map<String, Object?> map, String key) =>
    _parseUtcDateTime(_required<String>(map, key), key);

DateTime? _nullableUtcDateTime(Map<String, Object?> map, String key) {
  final value = _nullable<String>(map, key);
  return value == null ? null : _parseUtcDateTime(value, key);
}

DateTime _parseUtcDateTime(String value, String key) {
  if (!value.endsWith('Z') && !RegExp(r'[+-]\d{2}:\d{2}$').hasMatch(value)) {
    throw FormatException('$key must include a timezone.');
  }
  return DateTime.parse(value).toUtc();
}
