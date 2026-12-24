enum PromotionCouponPreviewStatus {
  valid,
  unknown,
  disabled,
  notStarted,
  expired,
  promotionInactive,
  exhausted,
}

enum PromotionCouponUseStatus { reserved, consumed, cancelled }

final class PromotionCouponTerms {
  const PromotionCouponTerms({
    required this.promotionVersionId,
    required this.code,
    required this.enabled,
    required this.startsAtUtc,
    required this.endsAtUtc,
    required this.maximumUses,
  });

  final int promotionVersionId;
  final String code;
  final bool enabled;
  final DateTime startsAtUtc;
  final DateTime? endsAtUtc;
  final int? maximumUses;
}

final class PromotionCouponDefinition {
  const PromotionCouponDefinition({
    required this.couponId,
    required this.promotionVersionId,
    required this.code,
    required this.enabled,
    required this.startsAtUtc,
    required this.endsAtUtc,
    required this.maximumUses,
    required this.reservedCount,
    required this.usedCount,
    required this.remainingUses,
  });

  final int couponId;
  final int promotionVersionId;
  final String code;
  final bool enabled;
  final DateTime startsAtUtc;
  final DateTime? endsAtUtc;
  final int? maximumUses;
  final int reservedCount;
  final int usedCount;
  final int? remainingUses;

  Map<String, Object?> toJson() => {
    'couponId': couponId,
    'promotionVersionId': promotionVersionId,
    'code': code,
    'enabled': enabled,
    'startsAtUtc': startsAtUtc.toUtc().toIso8601String(),
    'endsAtUtc': endsAtUtc?.toUtc().toIso8601String(),
    'maximumUses': maximumUses,
    'reservedCount': reservedCount,
    'usedCount': usedCount,
    'remainingUses': remainingUses,
  };
}

final class PromotionCouponPreview {
  const PromotionCouponPreview({
    required this.status,
    required this.couponId,
    required this.promotionVersionId,
    required this.startsAtUtc,
    required this.endsAtUtc,
    required this.maximumUses,
    required this.reservedCount,
    required this.usedCount,
    required this.remainingUses,
  });

  final PromotionCouponPreviewStatus status;
  final int? couponId;
  final int? promotionVersionId;
  final DateTime? startsAtUtc;
  final DateTime? endsAtUtc;
  final int? maximumUses;
  final int? reservedCount;
  final int? usedCount;
  final int? remainingUses;

  Map<String, Object?> toJson() => {
    'status': status.name,
    'couponId': couponId,
    'promotionVersionId': promotionVersionId,
    'startsAtUtc': startsAtUtc?.toUtc().toIso8601String(),
    'endsAtUtc': endsAtUtc?.toUtc().toIso8601String(),
    'maximumUses': maximumUses,
    'reservedCount': reservedCount,
    'usedCount': usedCount,
    'remainingUses': remainingUses,
  };
}

final class PromotionCouponUse {
  const PromotionCouponUse({
    required this.couponUseId,
    required this.couponId,
    required this.idempotencyKey,
    required this.operationReference,
    required this.status,
    required this.reservedAtUtc,
    required this.consumedAtUtc,
    required this.cancelledAtUtc,
    required this.promotionVersionId,
    required this.discountByCurrency,
  });

  final int couponUseId;
  final int couponId;
  final String idempotencyKey;
  final String operationReference;
  final PromotionCouponUseStatus status;
  final DateTime reservedAtUtc;
  final DateTime? consumedAtUtc;
  final DateTime? cancelledAtUtc;
  final int promotionVersionId;
  final Map<String, String> discountByCurrency;

  Map<String, Object?> toJson() => {
    'couponUseId': couponUseId,
    'couponId': couponId,
    'operationReference': operationReference,
    'status': status.name,
    'reservedAtUtc': reservedAtUtc.toUtc().toIso8601String(),
    'consumedAtUtc': consumedAtUtc?.toUtc().toIso8601String(),
    'cancelledAtUtc': cancelledAtUtc?.toUtc().toIso8601String(),
    'promotionVersionId': promotionVersionId,
    'discountByCurrency': discountByCurrency,
  };
}
