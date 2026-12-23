import 'dart:convert';

import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';

enum PromotionKind { discount, buyXGetY, freeDelivery, discountedDelivery }

enum PromotionScopeKind { product, store, branch }

enum PromotionValueKind { percentage, fixed }

enum PromotionBenefitKind { free, percentage, fixed }

enum PromotionFundingSource { platform, store, merchantCommission }

enum PromotionSegmentMatchMode { any, all }

enum PromotionFixedDiscountMultiplicity { perCart, perEligibleUnit }

enum PromotionCombinationRule { nonCombinable, combinable }

enum PromotionState { draft, pending, approved, rejected }

enum PromotionDefinitionError {
  invalidDefinition,
  conflict,
  configurationMissing,
  approvalRequired,
}

final class PromotionDefinitionTerms {
  PromotionDefinitionTerms({
    required this.name,
    required this.kind,
    required this.scopeKind,
    required this.scopeRefId,
    required this.valueKind,
    required this.valueNumerator,
    required this.valueDenominator,
    required this.valueCurrency,
    required this.valueRoundingMode,
    required this.buyProductId,
    required this.buyQuantity,
    required this.getProductId,
    required this.getQuantity,
    required this.benefitKind,
    required this.benefitNumerator,
    required this.benefitDenominator,
    required this.benefitCurrency,
    required this.benefitRoundingMode,
    required this.enabled,
    required this.firstOrderEligibilityKey,
    required this.regionKey,
    required List<String> customerSegmentKeys,
    required this.minimumOrderMinor,
    required this.minimumOrderCurrency,
    required this.startsAtUtc,
    required this.includeStart,
    required this.endsAtUtc,
    required this.includeEnd,
    required this.fundingSource,
    required this.fundingStoreId,
    required this.combinationRule,
    this.customerSegmentMatchMode = PromotionSegmentMatchMode.any,
    this.fixedDiscountMultiplicity = PromotionFixedDiscountMultiplicity.perCart,
  }) : customerSegmentKeys = List.unmodifiable(customerSegmentKeys);

  final String name;
  final PromotionKind kind;
  final PromotionScopeKind scopeKind;
  final int scopeRefId;
  final PromotionValueKind? valueKind;
  final BigInt? valueNumerator;
  final BigInt? valueDenominator;
  final FxCurrency? valueCurrency;
  final FxRoundingMode? valueRoundingMode;
  final int? buyProductId;
  final int? buyQuantity;
  final int? getProductId;
  final int? getQuantity;
  final PromotionBenefitKind? benefitKind;
  final BigInt? benefitNumerator;
  final BigInt? benefitDenominator;
  final FxCurrency? benefitCurrency;
  final FxRoundingMode? benefitRoundingMode;
  final bool enabled;
  final String? firstOrderEligibilityKey;
  final String? regionKey;
  final List<String> customerSegmentKeys;
  final BigInt? minimumOrderMinor;
  final FxCurrency? minimumOrderCurrency;
  final DateTime startsAtUtc;
  final bool includeStart;
  final DateTime? endsAtUtc;
  final bool? includeEnd;
  final PromotionFundingSource fundingSource;
  final int? fundingStoreId;
  final PromotionCombinationRule combinationRule;
  final PromotionSegmentMatchMode customerSegmentMatchMode;
  final PromotionFixedDiscountMultiplicity fixedDiscountMultiplicity;

  Map<String, Object?> toJson() => {
    'name': name,
    'kind': kind.name,
    'scopeKind': scopeKind.name,
    'scopeRefId': scopeRefId,
    'valueKind': valueKind?.name,
    'valueNumerator': valueNumerator?.toString(),
    'valueDenominator': valueDenominator?.toString(),
    'valueCurrency': valueCurrency?.name,
    'valueRoundingMode': valueRoundingMode?.name,
    'buyProductId': buyProductId,
    'buyQuantity': buyQuantity,
    'getProductId': getProductId,
    'getQuantity': getQuantity,
    'benefitKind': benefitKind?.name,
    'benefitNumerator': benefitNumerator?.toString(),
    'benefitDenominator': benefitDenominator?.toString(),
    'benefitCurrency': benefitCurrency?.name,
    'benefitRoundingMode': benefitRoundingMode?.name,
    'enabled': enabled,
    'firstOrderEligibilityKey': firstOrderEligibilityKey,
    'regionKey': regionKey,
    'customerSegmentKeys': customerSegmentKeys,
    'minimumOrderMinor': minimumOrderMinor?.toString(),
    'minimumOrderCurrency': minimumOrderCurrency?.name,
    'startsAtUtc': startsAtUtc.toUtc().toIso8601String(),
    'includeStart': includeStart,
    'endsAtUtc': endsAtUtc?.toUtc().toIso8601String(),
    'includeEnd': includeEnd,
    'fundingSource': fundingSource.name,
    'fundingStoreId': fundingStoreId,
    'combinationRule': combinationRule.name,
    'customerSegmentMatchMode': customerSegmentMatchMode.name,
    'fixedDiscountMultiplicity': fixedDiscountMultiplicity.name,
  };
}

final class PromotionDefinitionValidationException implements Exception {
  const PromotionDefinitionValidationException(this.message);

  final String message;
}

final class PromotionDefinitionAuthorizationException implements Exception {
  const PromotionDefinitionAuthorizationException();
}

final class PromotionDefinitionNotFoundException implements Exception {
  const PromotionDefinitionNotFoundException();
}

final class PromotionDefinitionConflictException implements Exception {
  const PromotionDefinitionConflictException();
}

final class PromotionDefinitionVersion {
  const PromotionDefinitionVersion({
    required this.promotionDefinitionId,
    required this.promotionVersionId,
    required this.versionNumber,
    required this.name,
    required this.kind,
    required this.scopeKind,
    required this.scopeRefId,
    required this.valueKind,
    required this.valueNumerator,
    required this.valueDenominator,
    required this.valueCurrency,
    required this.valueRoundingMode,
    required this.buyProductId,
    required this.buyQuantity,
    required this.getProductId,
    required this.getQuantity,
    required this.benefitKind,
    required this.benefitNumerator,
    required this.benefitDenominator,
    required this.benefitCurrency,
    required this.benefitRoundingMode,
    required this.enabled,
    required this.firstOrderEligibilityKey,
    required this.regionKey,
    required this.customerSegmentKeys,
    required this.minimumOrderMinor,
    required this.minimumOrderCurrency,
    required this.startsAtUtc,
    required this.includeStart,
    required this.endsAtUtc,
    required this.includeEnd,
    required this.fundingSource,
    required this.fundingStoreId,
    required this.combinationRule,
    this.customerSegmentMatchMode = PromotionSegmentMatchMode.any,
    this.fixedDiscountMultiplicity = PromotionFixedDiscountMultiplicity.perCart,
    required this.state,
    required this.approvalId,
    required this.createdByAccountId,
    required this.createdAtUtc,
  });

  final int promotionDefinitionId;
  final int promotionVersionId;
  final int versionNumber;
  final String name;
  final PromotionKind kind;
  final PromotionScopeKind scopeKind;
  final int scopeRefId;
  final PromotionValueKind? valueKind;
  final BigInt? valueNumerator;
  final BigInt? valueDenominator;
  final FxCurrency? valueCurrency;
  final FxRoundingMode? valueRoundingMode;
  final int? buyProductId;
  final int? buyQuantity;
  final int? getProductId;
  final int? getQuantity;
  final PromotionBenefitKind? benefitKind;
  final BigInt? benefitNumerator;
  final BigInt? benefitDenominator;
  final FxCurrency? benefitCurrency;
  final FxRoundingMode? benefitRoundingMode;
  final bool enabled;
  final String? firstOrderEligibilityKey;
  final String? regionKey;
  final List<String> customerSegmentKeys;
  final BigInt? minimumOrderMinor;
  final FxCurrency? minimumOrderCurrency;
  final DateTime startsAtUtc;
  final bool includeStart;
  final DateTime? endsAtUtc;
  final bool? includeEnd;
  final PromotionFundingSource fundingSource;
  final int? fundingStoreId;
  final PromotionCombinationRule combinationRule;
  final PromotionSegmentMatchMode customerSegmentMatchMode;
  final PromotionFixedDiscountMultiplicity fixedDiscountMultiplicity;
  final PromotionState state;
  final int? approvalId;
  final int createdByAccountId;
  final DateTime createdAtUtc;

  static PromotionDefinitionVersion fromRow(
    List<Object?> row, {
    List<String>? customerSegmentKeys,
  }) => PromotionDefinitionVersion(
    promotionDefinitionId: row[0] as int,
    promotionVersionId: row[1] as int,
    versionNumber: row[2] as int,
    name: row[3] as String,
    kind: PromotionKind.values.byName(row[4] as String),
    scopeKind: PromotionScopeKind.values.byName(row[5] as String),
    scopeRefId: row[6] as int,
    valueKind: _enumOrNull(PromotionValueKind.values, row[7]),
    valueNumerator: _bigIntOrNull(row[8]),
    valueDenominator: _bigIntOrNull(row[9]),
    valueCurrency: _enumOrNull(FxCurrency.values, row[10]),
    valueRoundingMode: _enumOrNull(FxRoundingMode.values, row[11]),
    buyProductId: row[12] as int?,
    buyQuantity: row[13] as int?,
    getProductId: row[14] as int?,
    getQuantity: row[15] as int?,
    benefitKind: _enumOrNull(PromotionBenefitKind.values, row[16]),
    benefitNumerator: _bigIntOrNull(row[17]),
    benefitDenominator: _bigIntOrNull(row[18]),
    benefitCurrency: _enumOrNull(FxCurrency.values, row[19]),
    benefitRoundingMode: _enumOrNull(FxRoundingMode.values, row[20]),
    enabled: row[21] as bool,
    firstOrderEligibilityKey: row[22] as String?,
    regionKey: row[23] as String?,
    customerSegmentKeys: customerSegmentKeys ?? _segments(row[24]),
    minimumOrderMinor: _bigIntOrNull(row[25]),
    minimumOrderCurrency: _enumOrNull(FxCurrency.values, row[26]),
    startsAtUtc: (row[27] as DateTime).toUtc(),
    includeStart: row[28] as bool,
    endsAtUtc: (row[29] as DateTime?)?.toUtc(),
    includeEnd: row[30] as bool?,
    fundingSource: PromotionFundingSource.values.byName(row[31] as String),
    fundingStoreId: row[32] as int?,
    combinationRule: PromotionCombinationRule.values.byName(row[33] as String),
    state: PromotionState.values.byName(row[34] as String),
    approvalId: row[35] as int?,
    createdByAccountId: row[36] as int,
    createdAtUtc: (row[37] as DateTime).toUtc(),
    customerSegmentMatchMode: PromotionSegmentMatchMode.values.byName(
      row[38] as String,
    ),
    fixedDiscountMultiplicity: PromotionFixedDiscountMultiplicity.values.byName(
      row[39] as String,
    ),
  );

  Map<String, Object?> toJson() => {
    'promotionDefinitionId': promotionDefinitionId,
    'promotionVersionId': promotionVersionId,
    'versionNumber': versionNumber,
    'name': name,
    'kind': kind.name,
    'scopeKind': scopeKind.name,
    'scopeRefId': scopeRefId,
    'valueKind': valueKind?.name,
    'valueNumerator': valueNumerator?.toString(),
    'valueDenominator': valueDenominator?.toString(),
    'valueCurrency': valueCurrency?.name,
    'valueRoundingMode': valueRoundingMode?.name,
    'buyProductId': buyProductId,
    'buyQuantity': buyQuantity,
    'getProductId': getProductId,
    'getQuantity': getQuantity,
    'benefitKind': benefitKind?.name,
    'benefitNumerator': benefitNumerator?.toString(),
    'benefitDenominator': benefitDenominator?.toString(),
    'benefitCurrency': benefitCurrency?.name,
    'benefitRoundingMode': benefitRoundingMode?.name,
    'enabled': enabled,
    'firstOrderEligibilityKey': firstOrderEligibilityKey,
    'regionKey': regionKey,
    'customerSegmentKeys': customerSegmentKeys,
    'minimumOrderMinor': minimumOrderMinor?.toString(),
    'minimumOrderCurrency': minimumOrderCurrency?.name,
    'startsAtUtc': startsAtUtc.toIso8601String(),
    'includeStart': includeStart,
    'endsAtUtc': endsAtUtc?.toIso8601String(),
    'includeEnd': includeEnd,
    'fundingSource': fundingSource.name,
    'fundingStoreId': fundingStoreId,
    'combinationRule': combinationRule.name,
    'customerSegmentMatchMode': customerSegmentMatchMode.name,
    'fixedDiscountMultiplicity': fixedDiscountMultiplicity.name,
    'state': state.name,
    'approvalId': approvalId,
    'createdByAccountId': createdByAccountId,
    'createdAtUtc': createdAtUtc.toIso8601String(),
  };

  static BigInt? _bigIntOrNull(Object? value) =>
      value == null ? null : BigInt.parse(value as String);

  static T? _enumOrNull<T extends Enum>(List<T> values, Object? value) =>
      value == null ? null : values.byName(value as String);

  static List<String> _segments(Object? value) {
    if (value == null) return const [];
    final decoded = value is String ? jsonDecode(value) : value;
    if (decoded is! List<Object?>) {
      throw const FormatException('Customer segments must be a JSON array.');
    }
    return List.unmodifiable(decoded.map((item) => item as String));
  }
}
