import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';

enum CustomerOrderStatus { confirmed }

enum CustomerPaymentMethod { cash_on_delivery }

enum CustomerDeliveryTimingMode { immediate, scheduled }

final class CustomerDeliveryTimingSelection {
  const CustomerDeliveryTimingSelection.immediate()
    : mode = CustomerDeliveryTimingMode.immediate,
      scheduledAtLocal = null,
      timezone = null;

  const CustomerDeliveryTimingSelection.scheduled({
    required this.scheduledAtLocal,
    required this.timezone,
  }) : mode = CustomerDeliveryTimingMode.scheduled;

  final CustomerDeliveryTimingMode mode;
  final String? scheduledAtLocal;
  final String? timezone;

  Map<String, Object?> toRequestJson() => switch (mode) {
    CustomerDeliveryTimingMode.immediate => {'mode': 'immediate'},
    CustomerDeliveryTimingMode.scheduled => {
      'mode': 'scheduled',
      'scheduledAtLocal': scheduledAtLocal,
      'timezone': timezone,
    },
  };
}

final class CustomerOrderConfirmationRequest {
  const CustomerOrderConfirmationRequest({
    required this.quoteId,
    required this.expectedCartVersion,
    required this.customerAddressId,
    required this.settingsRevision,
    required this.paymentMethod,
    required this.paymentCurrency,
    required this.deliveryTiming,
    required this.idempotencyKey,
    this.pricingRequestId,
    this.pricingRequestRevision,
  });

  final int quoteId;
  final int expectedCartVersion;
  final int customerAddressId;
  final int settingsRevision;
  final CustomerPaymentMethod paymentMethod;
  final FxCurrency paymentCurrency;
  final CustomerDeliveryTimingSelection deliveryTiming;
  final String idempotencyKey;
  final int? pricingRequestId;
  final int? pricingRequestRevision;

  Map<String, Object?> toCanonicalJson() => {
    'quoteId': quoteId,
    'expectedCartVersion': expectedCartVersion,
    'customerAddressId': customerAddressId,
    'settingsRevision': settingsRevision,
    'paymentMethod': paymentMethod.name,
    'paymentCurrency': paymentCurrency.name,
    'deliveryTiming': deliveryTiming.toRequestJson(),
    'pricingRequestId': pricingRequestId,
    'pricingRequestRevision': pricingRequestRevision,
  };
}

final class ConfirmedCustomerOrder {
  const ConfirmedCustomerOrder({
    required this.orderId,
    required this.customerAccountId,
    required this.quoteId,
    required this.deliveryUnitId,
    required this.status,
    required this.amountMinor,
    required this.currency,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.deliveryTiming,
    required this.createdAtUtc,
    required this.snapshot,
  });

  final int orderId;
  final int customerAccountId;
  final int quoteId;
  final int deliveryUnitId;
  final CustomerOrderStatus status;
  final String amountMinor;
  final FxCurrency currency;
  final CustomerPaymentMethod paymentMethod;
  final String paymentStatus;
  final Map<String, Object?> deliveryTiming;
  final DateTime createdAtUtc;
  final Map<String, Object?> snapshot;

  Map<String, Object?> toJson() => {
    'orderId': orderId,
    'status': status.name,
    'quoteId': quoteId,
    'deliveryUnitId': deliveryUnitId,
    'amountMinor': amountMinor,
    'currency': currency.name,
    'paymentMethod': paymentMethod.name,
    'paymentStatus': paymentStatus,
    'deliveryTiming': deliveryTiming,
    'snapshot': snapshot,
    'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
  };
}

final class CustomerOrderConfirmationResult {
  const CustomerOrderConfirmationResult({
    required this.order,
    required this.idempotentReplay,
  });

  final ConfirmedCustomerOrder order;
  final bool idempotentReplay;

  Map<String, Object?> toJson() => {
    'order': order.toJson(),
    'idempotentReplay': idempotentReplay,
  };
}

enum CheckoutPricingRequestStatus {
  pending_pricing,
  priced_waiting_for_customer_quote,
  converted_to_order,
}

enum CheckoutPricingRequestItemStatus { awaiting_price, priced }

final class CheckoutPricingRequestCreateRequest {
  CheckoutPricingRequestCreateRequest({
    required this.expectedCartVersion,
    required this.customerAddressId,
    required this.reportCurrency,
    required List<int> customLineIds,
    required this.idempotencyKey,
  }) : customLineIds = List.unmodifiable(customLineIds);

  final int expectedCartVersion;
  final int customerAddressId;
  final FxCurrency reportCurrency;
  final List<int> customLineIds;
  final String idempotencyKey;

  Map<String, Object?> toCanonicalJson() => {
    'expectedCartVersion': expectedCartVersion,
    'customerAddressId': customerAddressId,
    'reportCurrency': reportCurrency.name,
    'customLineIds': customLineIds,
  };
}

final class CheckoutPricingRequestItem {
  const CheckoutPricingRequestItem({
    required this.customLineId,
    required this.pricingStatus,
    required this.unitPriceMinor,
    required this.currency,
    required this.priceRevision,
    required this.pricedAtUtc,
  });

  final int customLineId;
  final CheckoutPricingRequestItemStatus pricingStatus;
  final String? unitPriceMinor;
  final FxCurrency? currency;
  final int priceRevision;
  final DateTime? pricedAtUtc;

  Map<String, Object?> toJson() => {
    'customLineId': customLineId,
    'pricingStatus': pricingStatus.name,
    if (unitPriceMinor != null) 'unitPriceMinor': unitPriceMinor,
    if (currency != null) 'currency': currency!.name,
    'priceRevision': priceRevision,
    if (pricedAtUtc != null)
      'pricedAtUtc': pricedAtUtc!.toUtc().toIso8601String(),
  };
}

final class CheckoutPricingRequestSnapshot {
  CheckoutPricingRequestSnapshot({
    required this.requestId,
    required this.customerAccountId,
    required this.status,
    required this.revision,
    required this.customerCartVersion,
    required this.customerAddressId,
    required this.reportCurrency,
    required List<CheckoutPricingRequestItem> customLines,
    required this.createdAtUtc,
    required this.updatedAtUtc,
    this.orderId,
  }) : customLines = List.unmodifiable(customLines);

  final int requestId;
  final int customerAccountId;
  final CheckoutPricingRequestStatus status;
  final int revision;
  final int customerCartVersion;
  final int customerAddressId;
  final FxCurrency reportCurrency;
  final List<CheckoutPricingRequestItem> customLines;
  final DateTime createdAtUtc;
  final DateTime updatedAtUtc;
  final int? orderId;

  Map<String, Object?> toJson() => {
    'requestId': requestId,
    'status': status.name,
    'revision': revision,
    'customerCartVersion': customerCartVersion,
    'customerAddressId': customerAddressId,
    'reportCurrency': reportCurrency.name,
    'customLines': [for (final line in customLines) line.toJson()],
    'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
    'updatedAtUtc': updatedAtUtc.toUtc().toIso8601String(),
    if (orderId != null) 'orderId': orderId,
  };
}

final class CheckoutPricingRequestResult {
  const CheckoutPricingRequestResult({
    required this.request,
    required this.idempotentReplay,
  });

  final CheckoutPricingRequestSnapshot request;
  final bool idempotentReplay;

  Map<String, Object?> toJson() => {
    'pricingRequest': request.toJson(),
    'idempotentReplay': idempotentReplay,
  };
}

final class DeliveryAvailableOrderUnit {
  const DeliveryAvailableOrderUnit({
    required this.deliveryUnitId,
    required this.orderId,
    required this.status,
    required this.createdAtUtc,
    required this.snapshot,
  });

  final int deliveryUnitId;
  final int orderId;
  final String status;
  final DateTime createdAtUtc;
  final Map<String, Object?> snapshot;

  Map<String, Object?> toJson() => {
    'deliveryUnitId': deliveryUnitId,
    'orderId': orderId,
    'status': status,
    'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
    'order': snapshot,
  };
}

class CustomerOrderValidationException implements Exception {
  const CustomerOrderValidationException(this.code);
  final String code;
}

class CustomerOrderAuthorizationException implements Exception {
  const CustomerOrderAuthorizationException();
}

class CustomerOrderConflictException implements Exception {
  const CustomerOrderConflictException(this.code);
  final String code;
}

class CustomerOrderNotFoundException implements Exception {
  const CustomerOrderNotFoundException(this.code);
  final String code;
}
