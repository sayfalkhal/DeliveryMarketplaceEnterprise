import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/evaluation/promotion_evaluator_models.dart';
import 'package:delivery_marketplace_api/promotions/funding/promotion_funding_attributor.dart';
import 'package:postgres/postgres.dart' show Session;

enum QuoteValidationStatus { current, stale }

enum QuoteCurrencyComparison { comparable, incomparable }

/// Trusted actual-purchase price evidence supplied by the delivery workflow.
/// This is deliberately separate from [QuoteRequest], whose JSON form is
/// customer-facing and must never accept purchase prices or revisions.
final class TrustedPurchasePriceSegment {
  const TrustedPurchasePriceSegment({
    required this.sourceLineKey,
    required this.actualRevision,
    required this.deliveryUnitId,
    required this.storeId,
    required this.branchId,
    required this.productId,
    required this.quantity,
    required this.unitPriceMinor,
    required this.currency,
  });

  final String sourceLineKey;
  final int actualRevision;
  final int deliveryUnitId;
  final int storeId;
  final int branchId;
  final int productId;
  final int quantity;
  final BigInt unitPriceMinor;
  final FxCurrency currency;

  Map<String, Object?> toJson() => {
    'sourceLineKey': sourceLineKey,
    'actualRevision': actualRevision,
    'deliveryUnitId': deliveryUnitId,
    'storeId': storeId,
    'branchId': branchId,
    'productId': productId,
    'quantity': quantity,
    'unitPriceMinor': unitPriceMinor.toString(),
    'currency': currency.name,
  };

  factory TrustedPurchasePriceSegment.fromJson(Map<String, Object?> json) =>
      TrustedPurchasePriceSegment(
        sourceLineKey: json['sourceLineKey']! as String,
        actualRevision: json['actualRevision']! as int,
        deliveryUnitId: json['deliveryUnitId']! as int,
        storeId: json['storeId']! as int,
        branchId: json['branchId']! as int,
        productId: json['productId']! as int,
        quantity: json['quantity']! as int,
        unitPriceMinor: BigInt.parse(json['unitPriceMinor']! as String),
        currency: FxCurrency.values.byName(json['currency']! as String),
      );
}

/// Internal-only set of exact actual-price segments. Persisted in quote
/// private data so the same evidence must be supplied again for validation.
final class TrustedPurchasePricingInput {
  TrustedPurchasePricingInput({
    required this.parentQuoteId,
    required List<TrustedPurchasePriceSegment> segments,
  }) : segments = List.unmodifiable(segments);

  final int parentQuoteId;
  final List<TrustedPurchasePriceSegment> segments;

  Map<String, Object?> toJson() => {
    'parentQuoteId': parentQuoteId,
    'segments': segments.map((segment) => segment.toJson()).toList(),
  };

  factory TrustedPurchasePricingInput.fromJson(Map<String, Object?> json) {
    final raw = json['segments'];
    if (raw is! List || raw.any((segment) => segment is! Map)) {
      throw const QuoteValidationException('trustedPurchasePricing');
    }
    return TrustedPurchasePricingInput(
      parentQuoteId: json['parentQuoteId']! as int,
      segments: raw
          .map(
            (segment) => TrustedPurchasePriceSegment.fromJson(
              Map<String, Object?>.from(segment as Map),
            ),
          )
          .toList(growable: false),
    );
  }
}

enum QuoteError {
  invalidInput,
  contextUnavailable,
  sourceUnavailable,
  unavailableLine,
  missingDeliveryFeePolicy,
  missingDeliveryQuantity,
  missingFxVersion,
  unsupportedCouponIntent,
  invalidCoupon,
  unsupportedLoyaltyIntent,
  promotionEvaluationFailed,
  fundingUnavailable,
  currencyMismatch,
  totalOutOfRange,
  conflict,
}

final class QuotePricingException implements Exception {
  const QuotePricingException(this.code);

  final QuoteError code;
}

final class QuoteLineRequest {
  const QuoteLineRequest({
    required this.storeId,
    required this.branchId,
    required this.productId,
    required this.quantity,
  });

  final int storeId;
  final int branchId;
  final int productId;
  final int quantity;

  Map<String, Object?> toJson() => {
    'storeId': storeId,
    'branchId': branchId,
    'productId': productId,
    'quantity': quantity,
  };

  factory QuoteLineRequest.fromJson(Map<String, Object?> json) =>
      QuoteLineRequest(
        storeId: json['storeId']! as int,
        branchId: json['branchId']! as int,
        productId: json['productId']! as int,
        quantity: json['quantity']! as int,
      );
}

final class QuoteRequest {
  QuoteRequest({
    required List<QuoteLineRequest> lines,
    List<int> customLineIds = const [],
    this.pricingRequestId,
    this.pricingRequestRevision,
    this.customerAddressId,
    required this.reportCurrency,
    required this.optionalCustomerFeeAccepted,
    this.couponCode,
    this.loyaltyRedemptionRequested = false,
  }) : lines = List.unmodifiable(lines),
       customLineIds = List.unmodifiable(customLineIds);

  final List<QuoteLineRequest> lines;

  /// Customer-owned custom cart item identifiers. Prices are never accepted
  /// from this request; the server source provider resolves them by owner and
  /// pending-pricing request.
  final List<int> customLineIds;
  final int? pricingRequestId;
  final int? pricingRequestRevision;

  /// Customer-owned delivery address that anchors trusted quote context.
  /// Null is retained only so historical snapshots from the older B05 request
  /// shape remain readable; new requests must provide a positive address ID.
  final int? customerAddressId;
  final FxCurrency reportCurrency;
  final bool optionalCustomerFeeAccepted;
  final String? couponCode;
  final bool loyaltyRedemptionRequested;

  Map<String, Object?> toJson() => {
    'lines': lines.map((line) => line.toJson()).toList(growable: false),
    'customLineIds': customLineIds,
    'pricingRequestId': pricingRequestId,
    'pricingRequestRevision': pricingRequestRevision,
    'customerAddressId': customerAddressId,
    'reportCurrency': reportCurrency.name,
    'optionalCustomerFeeAccepted': optionalCustomerFeeAccepted,
    'couponCode': couponCode,
    'loyaltyRedemptionRequested': loyaltyRedemptionRequested,
  };

  factory QuoteRequest.fromJson(Map<String, Object?> json) {
    final rawLines = json['lines'];
    if (rawLines is! List) throw const QuoteValidationException('lines');
    final rawCustomLineIds = json['customLineIds'] ?? const <Object?>[];
    if (rawCustomLineIds is! List ||
        rawCustomLineIds.any((value) => value is! int)) {
      throw const QuoteValidationException('customLineIds');
    }
    final pricingRequestId = json['pricingRequestId'];
    final pricingRequestRevision = json['pricingRequestRevision'];
    if ((pricingRequestId != null && pricingRequestId is! int) ||
        (pricingRequestRevision != null && pricingRequestRevision is! int)) {
      throw const QuoteValidationException('pricingRequest');
    }
    return QuoteRequest(
      lines: rawLines
          .map(
            (line) => QuoteLineRequest.fromJson(
              Map<String, Object?>.from(line as Map),
            ),
          )
          .toList(growable: false),
      customLineIds: rawCustomLineIds.cast<int>(),
      pricingRequestId: pricingRequestId as int?,
      pricingRequestRevision: pricingRequestRevision as int?,
      customerAddressId: json['customerAddressId'] is int
          ? json['customerAddressId'] as int
          : null,
      reportCurrency: FxCurrency.values.byName(
        json['reportCurrency']! as String,
      ),
      optionalCustomerFeeAccepted: json['optionalCustomerFeeAccepted']! as bool,
      couponCode: json['couponCode'] as String?,
      loyaltyRedemptionRequested:
          json['loyaltyRedemptionRequested'] as bool? ?? false,
    );
  }
}

final class QuotePricedCustomLine {
  const QuotePricedCustomLine({
    required this.customLineId,
    required this.sourceStoreName,
    required this.description,
    this.imageId,
    required this.quantity,
    required this.unitPriceMinor,
    required this.currency,
    required this.priceRevision,
  });

  final int customLineId;
  final String sourceStoreName;
  final String? description;
  final String? imageId;
  final int quantity;
  final BigInt unitPriceMinor;
  final FxCurrency currency;
  final int priceRevision;
}

final class QuoteCustomLinePriceBundle {
  QuoteCustomLinePriceBundle({
    required this.pricingRequestId,
    required this.pricingRequestRevision,
    required List<QuotePricedCustomLine> lines,
  }) : lines = List.unmodifiable(lines);

  final int pricingRequestId;
  final int pricingRequestRevision;
  final List<QuotePricedCustomLine> lines;
}

abstract interface class QuoteCustomLinePriceSourceProvider {
  Future<QuoteCustomLinePriceBundle> load({
    required int customerAccountId,
    required QuoteRequest request,
  });
}

final class QuoteTrustedContext {
  QuoteTrustedContext({
    required this.atUtc,
    required this.regionKey,
    required Map<String, DeliveryFeeQuantity> feeQuantities,
    required Set<String> customerSegmentKeys,
    required Map<String, PromotionFirstOrderEvidence> firstOrderEvidenceByKey,
    Map<String, QuoteInvoiceBasis> invoiceBasisByStoreBranch = const {},
  }) : feeQuantities = Map.unmodifiable(feeQuantities),
       customerSegmentKeys = Set.unmodifiable(customerSegmentKeys),
       firstOrderEvidenceByKey = Map.unmodifiable(firstOrderEvidenceByKey),
       invoiceBasisByStoreBranch = Map.unmodifiable(invoiceBasisByStoreBranch);

  final DateTime atUtc;
  final String regionKey;
  final Map<String, DeliveryFeeQuantity> feeQuantities;
  final Set<String> customerSegmentKeys;
  final Map<String, PromotionFirstOrderEvidence> firstOrderEvidenceByKey;
  final Map<String, QuoteInvoiceBasis> invoiceBasisByStoreBranch;
}

final class QuoteInvoiceBasis {
  const QuoteInvoiceBasis({
    required this.storeId,
    required this.branchId,
    required this.invoiceBasisKey,
    required this.invoiceMinor,
    required this.currency,
  });

  final int storeId;
  final int branchId;
  final String invoiceBasisKey;
  final BigInt invoiceMinor;
  final FxCurrency currency;
}

abstract interface class QuoteContextProvider {
  Future<List<String>> listAvailableRegions();

  Future<QuoteTrustedContext> resolve({
    required int customerAccountId,
    required QuoteRequest request,
  });
}

/// Transaction-scoped quote adapters guarantee that current trusted context
/// and source reads use the caller's order-confirmation transaction.
abstract interface class TransactionalQuoteContextProvider {
  Future<QuoteTrustedContext> resolveInTransaction({
    required Session session,
    required int customerAccountId,
    required QuoteRequest request,
  });
}

abstract interface class QuotePointsBalanceProvider {
  Future<BigInt> balanceForCustomer(int customerAccountId);
}

abstract interface class TransactionalQuotePointsBalanceProvider {
  Future<BigInt> balanceForCustomerInTransaction({
    required Session session,
    required int customerAccountId,
  });
}

final class QuotePricedLine {
  const QuotePricedLine({
    required this.storeId,
    required this.branchId,
    required this.productId,
    required this.nameAr,
    required this.nameEn,
    required this.quantity,
    required this.originalUnitPriceMinor,
    required this.effectiveUnitPriceMinor,
    required this.currency,
    required this.priceFingerprint,
    this.trustedSourceLineKey,
    this.trustedActualRevision,
    this.trustedDeliveryUnitId,
  });

  final int storeId;
  final int branchId;
  final int productId;
  final String nameAr;
  final String nameEn;
  final int quantity;
  final BigInt originalUnitPriceMinor;
  final BigInt effectiveUnitPriceMinor;
  final FxCurrency currency;
  final String priceFingerprint;
  final String? trustedSourceLineKey;
  final int? trustedActualRevision;
  final int? trustedDeliveryUnitId;
}

final class QuoteSourceBundle {
  QuoteSourceBundle({
    required List<QuotePricedLine> pricedLines,
    required this.deliveryFeePolicy,
    required this.deliveryFeeFxVersion,
    required List<FxRateVersion> fxVersions,
    required List<PromotionDefinitionVersion> promotions,
    required List<PromotionEvaluationBonusPriceInput> bonusItemPrices,
    required List<PromotionMerchantStoreBranchScope> commissionScopes,
    required List<PromotionMerchantCommissionResolution> commissionResolutions,
    Map<int, List<PromotionFundingSupplement>>
        fundingSupplementsByPromotionVersionId =
        const {},
    required Map<String, Object?> sourceVersions,
    required Map<String, Object?> publicVersionRefs,
    required Map<String, Object?> privateSnapshot,
  }) : pricedLines = List.unmodifiable(pricedLines),
       fxVersions = List.unmodifiable(fxVersions),
       promotions = List.unmodifiable(promotions),
       bonusItemPrices = List.unmodifiable(bonusItemPrices),
       commissionScopes = List.unmodifiable(commissionScopes),
       commissionResolutions = List.unmodifiable(commissionResolutions),
       fundingSupplementsByPromotionVersionId = Map.unmodifiable({
         for (final entry in fundingSupplementsByPromotionVersionId.entries)
           entry.key: List<PromotionFundingSupplement>.unmodifiable(
             entry.value,
           ),
       }),
       sourceVersions = Map.unmodifiable(sourceVersions),
       publicVersionRefs = Map.unmodifiable(publicVersionRefs),
       privateSnapshot = Map.unmodifiable(privateSnapshot);

  final List<QuotePricedLine> pricedLines;
  final DeliveryFeePolicyVersion? deliveryFeePolicy;
  final FxRateVersion? deliveryFeeFxVersion;
  final List<FxRateVersion> fxVersions;
  final List<PromotionDefinitionVersion> promotions;
  final List<PromotionEvaluationBonusPriceInput> bonusItemPrices;
  final List<PromotionMerchantStoreBranchScope> commissionScopes;
  final List<PromotionMerchantCommissionResolution> commissionResolutions;
  final Map<int, List<PromotionFundingSupplement>>
  fundingSupplementsByPromotionVersionId;
  final Map<String, Object?> sourceVersions;
  final Map<String, Object?> publicVersionRefs;
  final Map<String, Object?> privateSnapshot;
}

abstract interface class QuoteSourceProvider {
  /// Loads prices and approved effective pricing records from server storage.
  Future<QuoteSourceBundle> load({
    required QuoteRequest request,
    required QuoteTrustedContext context,
  });
}

abstract interface class TransactionalQuoteSourceProvider {
  Future<QuoteSourceBundle> loadInTransaction({
    required Session session,
    required QuoteRequest request,
    required QuoteTrustedContext context,
  });
}

abstract interface class TransactionalQuoteCustomLinePriceSourceProvider {
  Future<QuoteCustomLinePriceBundle> loadInTransaction({
    required Session session,
    required int customerAccountId,
    required QuoteRequest request,
  });
}

final class QuotePublicSnapshot {
  QuotePublicSnapshot({
    required this.currency,
    required List<Map<String, Object?>> itemLines,
    required List<Map<String, Object?>> deliveryFeeLines,
    required List<Map<String, Object?>> promotions,
    required this.itemSubtotalMinor,
    required this.deliveryFeeMinor,
    required this.discountMinor,
    required this.totalMinor,
    required this.loyaltyPointsBalance,
    required Map<String, Object?> publicVersionRefs,
    this.coupon,
  }) : itemLines = List.unmodifiable(itemLines),
       deliveryFeeLines = List.unmodifiable(deliveryFeeLines),
       promotions = List.unmodifiable(promotions),
       publicVersionRefs = Map.unmodifiable(publicVersionRefs);

  final FxCurrency currency;
  final List<Map<String, Object?>> itemLines;
  final List<Map<String, Object?>> deliveryFeeLines;
  final List<Map<String, Object?>> promotions;
  final BigInt itemSubtotalMinor;
  final BigInt deliveryFeeMinor;
  final BigInt discountMinor;
  final BigInt totalMinor;
  final BigInt loyaltyPointsBalance;

  /// Server-evaluated coupon details; null when no coupon was accepted.
  final Map<String, Object?>? coupon;
  final Map<String, Object?> publicVersionRefs;

  factory QuotePublicSnapshot.fromJson(Map<String, Object?> json) =>
      QuotePublicSnapshot(
        currency: FxCurrency.values.byName(json['currency']! as String),
        itemLines: _mapList(json['itemLines']),
        deliveryFeeLines: _mapList(json['deliveryFeeLines']),
        promotions: _mapList(json['promotions']),
        itemSubtotalMinor: BigInt.parse(json['itemSubtotalMinor']! as String),
        deliveryFeeMinor: BigInt.parse(json['deliveryFeeMinor']! as String),
        discountMinor: BigInt.parse(json['discountMinor']! as String),
        totalMinor: BigInt.parse(json['totalMinor']! as String),
        loyaltyPointsBalance: BigInt.parse(
          json['loyaltyPointsBalance'] as String? ?? '0',
        ),
        coupon: json['coupon'] is Map
            ? Map<String, Object?>.from(json['coupon']! as Map)
            : null,
        publicVersionRefs: Map<String, Object?>.from(
          json['sourceVersions']! as Map,
        ),
      );

  Map<String, Object?> toJson() => {
    'currency': currency.name,
    'itemLines': itemLines,
    'deliveryFeeLines': deliveryFeeLines,
    'promotions': promotions,
    'itemSubtotalMinor': itemSubtotalMinor.toString(),
    'deliveryFeeMinor': deliveryFeeMinor.toString(),
    'discountMinor': discountMinor.toString(),
    'totalMinor': totalMinor.toString(),
    'loyaltyPointsBalance': loyaltyPointsBalance.toString(),
    'coupon': coupon,
    'sourceVersions': publicVersionRefs,
  };
}

final class QuoteCouponReservationDraft {
  const QuoteCouponReservationDraft({
    required this.code,
    required this.couponId,
    required this.promotionVersionId,
    required this.atUtc,
    required this.discountByCurrency,
  });

  final String code;
  final int couponId;
  final int promotionVersionId;
  final DateTime atUtc;
  final Map<String, String> discountByCurrency;
}

final class QuoteSnapshot {
  const QuoteSnapshot({
    required this.quoteId,
    required this.repriceOfQuoteId,
    required this.customerAccountId,
    required this.request,
    required this.publicSnapshot,
    required this.privateSnapshot,
    required this.sourceVersions,
    required this.createdAtUtc,
  });

  final int quoteId;
  final int? repriceOfQuoteId;
  final int customerAccountId;
  final QuoteRequest request;
  final QuotePublicSnapshot publicSnapshot;
  final Map<String, Object?> privateSnapshot;
  final Map<String, Object?> sourceVersions;
  final DateTime createdAtUtc;

  Map<String, Object?> toJson() => {
    'quoteId': quoteId,
    'repriceOfQuoteId': repriceOfQuoteId,
    'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
    'request': request.toJson(),
    'quote': publicSnapshot.toJson(),
  };
}

final class QuoteValidationResult {
  const QuoteValidationResult({
    required this.status,
    required this.repriceRequired,
    required this.changedPublicVersionRefs,
  });

  final QuoteValidationStatus status;
  final bool repriceRequired;
  final List<String> changedPublicVersionRefs;

  Map<String, Object?> toJson() => {
    'status': status.name,
    'repriceRequired': repriceRequired,
    'changedPublicVersionRefs': changedPublicVersionRefs,
  };
}

final class QuoteRepriceResult {
  const QuoteRepriceResult({
    required this.quote,
    required this.deltaByCurrency,
    required this.comparisonStatus,
    required this.priorCurrency,
    required this.newCurrency,
  });

  final QuoteSnapshot quote;
  final Map<String, String> deltaByCurrency;
  final QuoteCurrencyComparison comparisonStatus;
  final FxCurrency priorCurrency;
  final FxCurrency newCurrency;

  Map<String, Object?> toJson() => {
    'quote': quote.toJson(),
    'deltaByCurrency': deltaByCurrency,
    'comparisonStatus': comparisonStatus.name,
    'priorCurrency': priorCurrency.name,
    'newCurrency': newCurrency.name,
  };
}

class QuoteValidationException implements Exception {
  const QuoteValidationException(this.field);

  final String field;
}

class QuoteAuthorizationException implements Exception {
  const QuoteAuthorizationException();
}

class QuoteNotFoundException implements Exception {
  const QuoteNotFoundException();
}

class QuoteContextUnavailableException implements Exception {
  const QuoteContextUnavailableException();
}

class QuoteSourceUnavailableException implements Exception {
  const QuoteSourceUnavailableException();
}

class QuoteUnsupportedIntentException implements Exception {
  const QuoteUnsupportedIntentException(this.intent);

  final String intent;
}

class QuoteConflictException implements Exception {
  const QuoteConflictException();
}

List<Map<String, Object?>> _mapList(Object? value) {
  if (value is! List) return const [];
  return [for (final item in value) Map<String, Object?>.from(item as Map)];
}
