import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';

enum PromotionFirstOrderEvidence { eligible, ineligible, unknown }

final class PromotionEvaluationBonusPriceInput {
  const PromotionEvaluationBonusPriceInput({
    required this.productId,
    required this.storeId,
    required this.branchId,
    required this.unitPriceMinor,
    required this.currency,
  });

  final int productId;
  final int storeId;
  final int branchId;
  final BigInt unitPriceMinor;
  final FxCurrency currency;
}

final class PromotionBonusItem {
  const PromotionBonusItem({
    required this.productId,
    required this.storeId,
    required this.branchId,
    required this.quantity,
    required this.unitPriceMinor,
    required this.currency,
  });

  final int productId;
  final int storeId;
  final int branchId;
  final BigInt quantity;
  final BigInt unitPriceMinor;
  final FxCurrency currency;

  Map<String, Object?> toJson() => {
    'productId': productId,
    'storeId': storeId,
    'branchId': branchId,
    'quantity': quantity.toString(),
    'unitPriceMinor': unitPriceMinor.toString(),
    'currency': currency.name,
  };
}

enum PromotionEvaluationSkipReason {
  disabled,
  outsideEffectiveWindow,
  scopeMismatch,
  regionMismatch,
  minimumNotMet,
  firstOrderIneligible,
  firstOrderUnknown,
  customerSegmentMismatch,
  buyXGetYNotMet,
  usageCapReached,
}

enum PromotionEvaluationError {
  invalidInput,
  conflict,
  duplicatePromotionVersion,
  unsupportedCustomerSegmentPolicy,
  unsupportedBuyXGetYSemantics,
  unsupportedFixedDiscountMultiplicity,
  missingFxVersion,
  invalidFxVersion,
  currencyMismatch,
  missingBonusProductPrice,
  minimumCurrencyUnavailable,
  deliveryFeeRequired,
  discountExceedsPayableBasis,
  outputOutOfRange,
}

final class PromotionEvaluationException implements Exception {
  const PromotionEvaluationException(this.code);

  final PromotionEvaluationError code;

  @override
  String toString() => 'PromotionEvaluationException(${code.name})';
}

final class PromotionEvaluationLineInput {
  const PromotionEvaluationLineInput({
    required this.lineKey,
    required this.productId,
    required this.storeId,
    required this.branchId,
    required this.quantity,
    required this.unitPriceMinor,
    required this.currency,
  });

  final String lineKey;
  final int productId;
  final int storeId;
  final int? branchId;
  final int quantity;
  final BigInt unitPriceMinor;
  final FxCurrency currency;
}

final class PromotionEvaluationInput {
  PromotionEvaluationInput({
    required this.atUtc,
    required List<PromotionEvaluationLineInput> lines,
    required this.regionKey,
    required Set<String> customerSegmentKeys,
    required Map<String, PromotionFirstOrderEvidence> firstOrderEvidenceByKey,
    required this.deliveryFeeQuote,
    required List<FxRateVersion> fxVersions,
    required this.reportCurrency,
    Map<int, int> remainingUsageCapByPromotionVersionId = const {},
    List<PromotionEvaluationBonusPriceInput> bonusItemPrices = const [],
  }) : lines = List.unmodifiable(lines),
       customerSegmentKeys = Set.unmodifiable(customerSegmentKeys),
       firstOrderEvidenceByKey = Map.unmodifiable(firstOrderEvidenceByKey),
       fxVersions = List.unmodifiable(fxVersions),
       remainingUsageCapByPromotionVersionId = Map.unmodifiable(
         remainingUsageCapByPromotionVersionId,
       ),
       bonusItemPrices = List.unmodifiable(bonusItemPrices);

  final DateTime atUtc;
  final List<PromotionEvaluationLineInput> lines;
  final String? regionKey;
  final Set<String> customerSegmentKeys;
  final Map<String, PromotionFirstOrderEvidence> firstOrderEvidenceByKey;
  final DeliveryFeeQuote? deliveryFeeQuote;
  final List<FxRateVersion> fxVersions;
  final FxCurrency? reportCurrency;
  final Map<int, int> remainingUsageCapByPromotionVersionId;
  final List<PromotionEvaluationBonusPriceInput> bonusItemPrices;
}

final class PromotionEvaluationSkip {
  const PromotionEvaluationSkip({
    required this.promotionDefinitionId,
    required this.promotionVersionId,
    required this.reason,
  });

  final int promotionDefinitionId;
  final int promotionVersionId;
  final PromotionEvaluationSkipReason reason;
}

final class PromotionAppliedResult {
  PromotionAppliedResult({
    required this.promotionDefinitionId,
    required this.promotionVersionId,
    required this.kind,
    required this.customerDiscountMinor,
    required this.currency,
    required this.fundingSource,
    required this.fundingStoreId,
    required this.basisLineKeys,
    required List<PromotionEvaluationLineInput> basisLines,
    required this.fxRateVersionIds,
    required this.isDeliveryDiscount,
    required this.deliveryFeeVersionId,
    required this.deliveryFeeFxRateVersionId,
    List<PromotionBonusItem> bonusItems = const [],
  }) : basisLines = List.unmodifiable(basisLines),
       bonusItems = List.unmodifiable(bonusItems);

  final int promotionDefinitionId;
  final int promotionVersionId;
  final PromotionKind kind;
  final BigInt customerDiscountMinor;
  final FxCurrency currency;
  final PromotionFundingSource fundingSource;
  final int? fundingStoreId;
  final List<String> basisLineKeys;
  final List<PromotionEvaluationLineInput> basisLines;
  final List<int> fxRateVersionIds;
  final bool isDeliveryDiscount;
  final int? deliveryFeeVersionId;
  final int? deliveryFeeFxRateVersionId;
  final List<PromotionBonusItem> bonusItems;

  Map<String, Object?> toJson() => {
    'promotionDefinitionId': promotionDefinitionId,
    'promotionVersionId': promotionVersionId,
    'kind': kind.name,
    'customerDiscountMinor': customerDiscountMinor.toString(),
    'currency': currency.name,
    'fundingSource': fundingSource.name,
    'fundingStoreId': fundingStoreId,
    'basisLineKeys': basisLineKeys,
    'basisLines': basisLines
        .map(
          (line) => {
            'lineKey': line.lineKey,
            'productId': line.productId,
            'storeId': line.storeId,
            'branchId': line.branchId,
            'quantity': line.quantity,
            'unitPriceMinor': line.unitPriceMinor.toString(),
            'currency': line.currency.name,
          },
        )
        .toList(),
    'fxRateVersionIds': fxRateVersionIds,
    'isDeliveryDiscount': isDeliveryDiscount,
    'deliveryFeeVersionId': deliveryFeeVersionId,
    'deliveryFeeFxRateVersionId': deliveryFeeFxRateVersionId,
    'bonusItems': bonusItems.map((item) => item.toJson()).toList(),
  };
}

final class PromotionEvaluationResult {
  PromotionEvaluationResult({
    required List<PromotionAppliedResult> applied,
    required List<PromotionEvaluationSkip> skipped,
    required Map<FxCurrency, BigInt> totalCustomerDiscountsByCurrency,
    required Map<FxCurrency, BigInt> deliveryFeeAfterByCurrency,
    required this.deliveryFeeVersionId,
    required this.deliveryFeeFxRateVersionId,
    required this.reportCurrency,
    required this.reportCustomerDiscountMinor,
    required List<int> reportFxRateVersionIds,
  }) : applied = List.unmodifiable(applied),
       skipped = List.unmodifiable(skipped),
       totalCustomerDiscountsByCurrency = Map.unmodifiable(
         totalCustomerDiscountsByCurrency,
       ),
       deliveryFeeAfterByCurrency = Map.unmodifiable(
         deliveryFeeAfterByCurrency,
       ),
       reportFxRateVersionIds = List.unmodifiable(reportFxRateVersionIds);

  final List<PromotionAppliedResult> applied;
  final List<PromotionEvaluationSkip> skipped;
  final Map<FxCurrency, BigInt> totalCustomerDiscountsByCurrency;
  final Map<FxCurrency, BigInt> deliveryFeeAfterByCurrency;
  final int? deliveryFeeVersionId;
  final int? deliveryFeeFxRateVersionId;
  final FxCurrency? reportCurrency;
  final BigInt? reportCustomerDiscountMinor;
  final List<int> reportFxRateVersionIds;

  Map<String, Object?> toJson() => {
    'applied': applied.map((item) => item.toJson()).toList(),
    'skipped': skipped
        .map(
          (item) => {
            'promotionDefinitionId': item.promotionDefinitionId,
            'promotionVersionId': item.promotionVersionId,
            'reason': item.reason.name,
          },
        )
        .toList(),
    'totalCustomerDiscountsByCurrency': {
      for (final entry in totalCustomerDiscountsByCurrency.entries)
        entry.key.name: entry.value.toString(),
    },
    'deliveryFeeAfterByCurrency': {
      for (final entry in deliveryFeeAfterByCurrency.entries)
        entry.key.name: entry.value.toString(),
    },
    'deliveryFeeVersionId': deliveryFeeVersionId,
    'deliveryFeeFxRateVersionId': deliveryFeeFxRateVersionId,
    'reportCurrency': reportCurrency?.name,
    'reportCustomerDiscountMinor': reportCustomerDiscountMinor?.toString(),
    'reportFxRateVersionIds': reportFxRateVersionIds,
  };
}
