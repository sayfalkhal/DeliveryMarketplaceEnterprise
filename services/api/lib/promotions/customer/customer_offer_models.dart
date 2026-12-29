final class CustomerOffer {
  const CustomerOffer({
    required this.promotionVersionId,
    required this.name,
    required this.scopeKind,
    required this.scopeTarget,
    required this.buyXGetYTargets,
    required this.fixedDiscountMultiplicity,
    required this.startsAt,
    required this.endsAt,
    required this.applicability,
    required this.conditions,
    required this.benefit,
  });

  final int promotionVersionId;
  final String name;
  final String scopeKind;
  final CustomerOfferCatalogTarget scopeTarget;
  final CustomerOfferBuyXGetYTargets? buyXGetYTargets;
  final String? fixedDiscountMultiplicity;
  final DateTime startsAt;
  final DateTime? endsAt;
  final String applicability;
  final List<CustomerOfferCondition> conditions;
  final CustomerOfferBenefit benefit;

  Map<String, Object?> toJson() => {
    'promotionVersionId': promotionVersionId,
    'name': name,
    'scopeKind': scopeKind,
    'scopeTarget': scopeTarget.toJson(),
    'buyXGetYTargets': buyXGetYTargets?.toJson(),
    'fixedDiscountMultiplicity': fixedDiscountMultiplicity,
    'startsAt': startsAt.toUtc().toIso8601String(),
    'endsAt': endsAt?.toUtc().toIso8601String(),
    'applicability': applicability,
    'conditions': [for (final condition in conditions) condition.toJson()],
    'benefit': benefit.toJson(),
  };
}

final class CustomerOfferCatalogTarget {
  const CustomerOfferCatalogTarget({
    required this.kind,
    required this.refId,
    required this.nameAr,
    required this.nameEn,
    this.address,
  });

  final String kind;
  final int refId;
  final String nameAr;
  final String nameEn;
  final String? address;

  Map<String, Object?> toJson() => {
    'kind': kind,
    'refId': refId,
    'nameAr': nameAr,
    'nameEn': nameEn,
    if (address != null) 'address': address,
  };

  Map<String, Object?> toProductJson() => {
    'id': refId,
    'nameAr': nameAr,
    'nameEn': nameEn,
  };
}

final class CustomerOfferBuyXGetYTargets {
  const CustomerOfferBuyXGetYTargets({
    required this.buyProduct,
    required this.getProduct,
  });

  final CustomerOfferCatalogTarget buyProduct;
  final CustomerOfferCatalogTarget getProduct;

  Map<String, Object?> toJson() => {
    'buyProduct': buyProduct.toProductJson(),
    'getProduct': getProduct.toProductJson(),
  };
}

sealed class CustomerOfferBenefit {
  const CustomerOfferBenefit();

  Map<String, Object?> toJson();
}

final class CustomerOfferPercentageBenefit extends CustomerOfferBenefit {
  const CustomerOfferPercentageBenefit({
    required this.numerator,
    required this.denominator,
  });

  final String numerator;
  final String denominator;

  @override
  Map<String, Object?> toJson() => {
    'type': 'percentage_discount',
    'numerator': numerator,
    'denominator': denominator,
  };
}

final class CustomerOfferFixedBenefit extends CustomerOfferBenefit {
  const CustomerOfferFixedBenefit({
    required this.amountMinor,
    required this.currency,
  });

  final String amountMinor;
  final String currency;

  @override
  Map<String, Object?> toJson() => {
    'type': 'fixed_discount',
    'amountMinor': amountMinor,
    'currency': currency,
  };
}

final class CustomerOfferBuyXGetYBenefit extends CustomerOfferBenefit {
  const CustomerOfferBuyXGetYBenefit({
    required this.buyQuantity,
    required this.getQuantity,
    required this.benefitKind,
    this.amountMinor,
    this.numerator,
    this.denominator,
    this.currency,
  });

  final int buyQuantity;
  final int getQuantity;
  final String benefitKind;
  final String? amountMinor;
  final String? numerator;
  final String? denominator;
  final String? currency;

  @override
  Map<String, Object?> toJson() => {
    'type': 'buy_x_get_y',
    'buyQuantity': buyQuantity,
    'getQuantity': getQuantity,
    'benefitKind': benefitKind,
    if (amountMinor != null) 'amountMinor': amountMinor,
    if (numerator != null) 'numerator': numerator,
    if (denominator != null) 'denominator': denominator,
    if (currency != null) 'currency': currency,
  };
}

final class CustomerOfferFreeDeliveryBenefit extends CustomerOfferBenefit {
  const CustomerOfferFreeDeliveryBenefit();

  @override
  Map<String, Object?> toJson() => {'type': 'free_delivery'};
}

final class CustomerOfferDiscountedDeliveryBenefit
    extends CustomerOfferBenefit {
  const CustomerOfferDiscountedDeliveryBenefit({
    required this.valueKind,
    this.amountMinor,
    this.numerator,
    this.denominator,
    this.currency,
  });

  final String valueKind;
  final String? amountMinor;
  final String? numerator;
  final String? denominator;
  final String? currency;

  @override
  Map<String, Object?> toJson() => {
    'type': 'discounted_delivery',
    'valueKind': valueKind,
    if (amountMinor != null) 'amountMinor': amountMinor,
    if (numerator != null) 'numerator': numerator,
    if (denominator != null) 'denominator': denominator,
    if (currency != null) 'currency': currency,
  };
}

sealed class CustomerOfferCondition {
  const CustomerOfferCondition();

  Map<String, Object?> toJson();
}

final class CustomerOfferMinimumOrderCondition extends CustomerOfferCondition {
  const CustomerOfferMinimumOrderCondition({
    required this.minimumOrderMinor,
    required this.currency,
  });

  final String minimumOrderMinor;
  final String currency;

  @override
  Map<String, Object?> toJson() => {
    'type': 'minimum_order',
    'minimumOrderMinor': minimumOrderMinor,
    'currency': currency,
  };
}

final class CustomerOfferBuyXGetYCondition extends CustomerOfferCondition {
  const CustomerOfferBuyXGetYCondition({
    required this.buyQuantity,
    required this.getQuantity,
  });

  final int buyQuantity;
  final int getQuantity;

  @override
  Map<String, Object?> toJson() => {
    'type': 'buy_x_get_y',
    'buyQuantity': buyQuantity,
    'getQuantity': getQuantity,
  };
}

final class CustomerOfferDeliveryCondition extends CustomerOfferCondition {
  const CustomerOfferDeliveryCondition({required this.kind});

  final String kind;

  @override
  Map<String, Object?> toJson() => {'type': 'delivery', 'kind': kind};
}

final class CustomerPromotionSegment {
  const CustomerPromotionSegment(this.segmentKey);

  final String segmentKey;
}

final class CustomerOfferValidationException implements Exception {
  const CustomerOfferValidationException();
}

final class CustomerOfferContextUnavailableException implements Exception {
  const CustomerOfferContextUnavailableException();
}

final class CustomerPromotionSegmentAuthorizationException
    implements Exception {
  const CustomerPromotionSegmentAuthorizationException();
}

final class CustomerPromotionSegmentConflictException implements Exception {
  const CustomerPromotionSegmentConflictException();
}

final class CustomerPromotionSegmentNotFoundException implements Exception {
  const CustomerPromotionSegmentNotFoundException();
}
