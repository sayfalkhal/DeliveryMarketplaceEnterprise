import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_cart_service.dart';

final class CustomerOrderSummary {
  const CustomerOrderSummary({
    required this.orderId,
    required this.status,
    required this.createdAtUtc,
    required this.amountMinor,
    required this.currency,
    required this.deliveryMode,
    required this.itemCount,
  });

  final int orderId;
  final String status;
  final DateTime createdAtUtc;
  final BigInt amountMinor;
  final String currency;
  final String deliveryMode;
  final int itemCount;

  factory CustomerOrderSummary.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'orderId',
          'status',
          'createdAtUtc',
          'amountMinor',
          'currency',
          'deliveryMode',
          'itemCount',
          'paymentMethod',
          'paymentStatus',
          'deliveryAtUtc',
        }).isNotEmpty ||
        value['orderId'] is! int ||
        (value['orderId'] as int) <= 0 ||
        value['status'] is! String ||
        (value['status'] as String).trim().isEmpty ||
        value['createdAtUtc'] is! String ||
        value['amountMinor'] is! String ||
        !const {'USD', 'LBP'}.contains(value['currency']) ||
        !const {'immediate', 'scheduled'}.contains(value['deliveryMode']) ||
        value['itemCount'] is! int ||
        (value['itemCount'] as int) < 0) {
      throw const ApiProtocolException();
    }
    final createdAt = _utc(value['createdAtUtc']);
    return CustomerOrderSummary(
      orderId: value['orderId'] as int,
      status: value['status'] as String,
      createdAtUtc: createdAt,
      amountMinor: _minor(value['amountMinor']),
      currency: value['currency'] as String,
      deliveryMode: value['deliveryMode'] as String,
      itemCount: value['itemCount'] as int,
    );
  }
}

final class CustomerOrderItemSnapshot {
  const CustomerOrderItemSnapshot({
    required this.nameAr,
    required this.nameEn,
    required this.quantity,
    required this.lineSubtotalMinor,
    required this.currency,
    required this.isCustom,
    this.productId,
    this.storeName,
    this.description,
  });

  final String nameAr;
  final String nameEn;
  final int quantity;
  final BigInt lineSubtotalMinor;
  final String currency;
  final bool isCustom;
  final int? productId;
  final String? storeName;
  final String? description;

  String name(String locale) => locale == 'ar' ? nameAr : nameEn;

  factory CustomerOrderItemSnapshot.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['quantity'] is! int ||
        (value['quantity'] as int) <= 0 ||
        !const {'USD', 'LBP'}.contains(value['currency']) ||
        value['lineSubtotalMinor'] is! String) {
      throw const ApiProtocolException();
    }
    if (value['lineType'] == 'custom') {
      if (value['storeName'] is! String || value['description'] is! String) {
        throw const ApiProtocolException();
      }
      final description = (value['description'] as String).trim();
      return CustomerOrderItemSnapshot(
        nameAr: description.isEmpty
            ? value['storeName'] as String
            : description,
        nameEn: description.isEmpty
            ? value['storeName'] as String
            : description,
        quantity: value['quantity'] as int,
        lineSubtotalMinor: _minor(value['lineSubtotalMinor']),
        currency: value['currency'] as String,
        isCustom: true,
        storeName: value['storeName'] as String,
        description: description,
      );
    }
    if (value['productId'] is! int ||
        value['nameAr'] is! String ||
        value['nameEn'] is! String ||
        value['originalUnitPriceMinor'] is! String ||
        value['effectiveUnitPriceMinor'] is! String) {
      throw const ApiProtocolException();
    }
    return CustomerOrderItemSnapshot(
      nameAr: value['nameAr'] as String,
      nameEn: value['nameEn'] as String,
      quantity: value['quantity'] as int,
      lineSubtotalMinor: _minor(value['lineSubtotalMinor']),
      currency: value['currency'] as String,
      isCustom: false,
      productId: value['productId'] as int,
    );
  }
}

final class CustomerOrderDetail {
  const CustomerOrderDetail({
    required this.summary,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.items,
  });

  final CustomerOrderSummary summary;
  final String paymentMethod;
  final String paymentStatus;
  final List<CustomerOrderItemSnapshot> items;

  factory CustomerOrderDetail.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {'order'}).isNotEmpty ||
        value['order'] is! Map<String, dynamic>) {
      throw const ApiProtocolException();
    }
    final order = value['order'] as Map<String, dynamic>;
    final snapshot = order['snapshot'];
    if (order.keys.toSet().difference(const {
          'orderId',
          'status',
          'createdAtUtc',
          'amountMinor',
          'currency',
          'deliveryMode',
          'itemCount',
          'paymentMethod',
          'paymentStatus',
          'deliveryAtUtc',
          'deliveryAtLocal',
          'deliveryTimezone',
          'snapshot',
        }).isNotEmpty ||
        snapshot is! Map<String, dynamic> ||
        snapshot['quote'] is! Map<String, dynamic>) {
      throw const ApiProtocolException();
    }
    final quote = snapshot['quote'] as Map<String, dynamic>;
    if (quote['quote'] is! Map<String, dynamic> ||
        (quote['quote'] as Map<String, dynamic>)['itemLines'] is! List ||
        order['paymentMethod'] is! String ||
        order['paymentStatus'] is! String) {
      throw const ApiProtocolException();
    }
    final rawItems =
        (quote['quote'] as Map<String, dynamic>)['itemLines'] as List;
    return CustomerOrderDetail(
      summary: CustomerOrderSummary.fromJson({
        'orderId': order['orderId'],
        'status': order['status'],
        'createdAtUtc': order['createdAtUtc'],
        'amountMinor': order['amountMinor'],
        'currency': order['currency'],
        'deliveryMode': order['deliveryMode'],
        'itemCount': rawItems.length,
      }),
      paymentMethod: order['paymentMethod'] as String,
      paymentStatus: order['paymentStatus'] as String,
      items: List.unmodifiable(
        rawItems.map(CustomerOrderItemSnapshot.fromJson),
      ),
    );
  }
}

final class CustomerOrderReorderLine {
  const CustomerOrderReorderLine({
    required this.lineType,
    required this.sourceLineId,
    required this.status,
    this.currentUnitPriceMinor,
    this.currency,
  });

  final String lineType;
  final int sourceLineId;
  final String status;
  final BigInt? currentUnitPriceMinor;
  final String? currency;

  factory CustomerOrderReorderLine.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        !const {'product', 'custom'}.contains(value['lineType']) ||
        value['sourceLineId'] is! int ||
        (value['sourceLineId'] as int) <= 0 ||
        !const {
          'added',
          'price_changed',
          'unavailable',
          'needs_pricing',
        }.contains(value['status']) ||
        (value['currentUnitPriceMinor'] != null &&
            value['currentUnitPriceMinor'] is! String) ||
        (value['currency'] != null &&
            !const {'USD', 'LBP'}.contains(value['currency']))) {
      throw const ApiProtocolException();
    }
    return CustomerOrderReorderLine(
      lineType: value['lineType'] as String,
      sourceLineId: value['sourceLineId'] as int,
      status: value['status'] as String,
      currentUnitPriceMinor: value['currentUnitPriceMinor'] == null
          ? null
          : _minor(value['currentUnitPriceMinor']),
      currency: value['currency'] as String?,
    );
  }
}

final class CustomerOrderReorderResult {
  const CustomerOrderReorderResult({
    required this.cart,
    required this.sourceOrderId,
    required this.lines,
  });
  final CustomerCart cart;
  final int sourceOrderId;
  final List<CustomerOrderReorderLine> lines;

  factory CustomerOrderReorderResult.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {'cart', 'reorder'}).isNotEmpty ||
        value['cart'] is! Map<String, dynamic> ||
        value['reorder'] is! Map<String, dynamic>) {
      throw const ApiProtocolException();
    }
    final reorder = value['reorder'] as Map<String, dynamic>;
    if (reorder.keys.toSet().difference(const {
          'sourceOrderId',
          'autoConfirmed',
          'items',
        }).isNotEmpty ||
        reorder['sourceOrderId'] is! int ||
        (reorder['sourceOrderId'] as int) <= 0 ||
        reorder['autoConfirmed'] != false ||
        reorder['items'] is! List) {
      throw const ApiProtocolException();
    }
    return CustomerOrderReorderResult(
      cart: CustomerCart.fromJson(value['cart']),
      sourceOrderId: reorder['sourceOrderId'] as int,
      lines: List.unmodifiable(
        (reorder['items'] as List).map(CustomerOrderReorderLine.fromJson),
      ),
    );
  }
}

final class CustomerOrderHistoryService {
  const CustomerOrderHistoryService(this._api);
  final ApiClient _api;

  Future<List<CustomerOrderSummary>> list({int limit = 20}) async {
    if (limit < 1 || limit > 100) throw ArgumentError.value(limit, 'limit');
    final response = await _api.getJson(
      '/api/customer/orders?limit=$limit',
      authenticated: true,
    );
    final rows = response['orders'];
    if (rows is! List) throw const ApiProtocolException();
    return List.unmodifiable(rows.map(CustomerOrderSummary.fromJson));
  }

  Future<CustomerOrderDetail> detail(int orderId) async {
    if (orderId <= 0) throw ArgumentError.value(orderId, 'orderId');
    return CustomerOrderDetail.fromJson(
      await _api.getJson('/api/customer/orders/$orderId', authenticated: true),
    );
  }

  Future<CustomerOrderReorderResult> reorder({
    required int orderId,
    required int expectedCartVersion,
  }) async {
    if (orderId <= 0 || expectedCartVersion < 0) {
      throw ArgumentError('Order and cart version must be valid.');
    }
    return CustomerOrderReorderResult.fromJson(
      await _api.postJson('/api/customer/orders/$orderId/reorder', {
        'expectedCartVersion': expectedCartVersion,
      }, authenticated: true),
    );
  }
}

DateTime _utc(Object? value) {
  if (value is! String) throw const ApiProtocolException();
  final result = DateTime.tryParse(value);
  if (result == null || !result.isUtc || !value.endsWith('Z')) {
    throw const ApiProtocolException();
  }
  return result;
}

BigInt _minor(Object? value) {
  if (value is! String || !RegExp(r'^(0|[1-9]\d*)$').hasMatch(value)) {
    throw const ApiProtocolException();
  }
  try {
    return BigInt.parse(value);
  } on FormatException {
    throw const ApiProtocolException();
  }
}
