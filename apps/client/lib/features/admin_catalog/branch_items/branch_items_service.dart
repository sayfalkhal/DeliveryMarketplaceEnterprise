import 'package:delivery_marketplace_client/core/network/api_client.dart';

enum BranchItemAvailability { available, unavailable }

final class BranchItemPrice {
  const BranchItemPrice({
    required this.currency,
    required this.originalMinor,
    required this.discountedMinor,
  });

  final String currency;
  final int originalMinor;
  final int? discountedMinor;

  factory BranchItemPrice.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        !const {'USD', 'LBP'}.contains(value['currency']) ||
        value['originalMinor'] is! int ||
        (value['discountedMinor'] != null &&
            value['discountedMinor'] is! int)) {
      throw const ApiProtocolException();
    }
    return BranchItemPrice(
      currency: value['currency'] as String,
      originalMinor: value['originalMinor'] as int,
      discountedMinor: value['discountedMinor'] as int?,
    );
  }
}

final class BranchItemRecord {
  const BranchItemRecord({
    required this.branchId,
    required this.productId,
    required this.availability,
    required this.substituteProductId,
    required this.prices,
  });

  final int branchId;
  final int productId;
  final BranchItemAvailability availability;
  final int? substituteProductId;
  final List<BranchItemPrice> prices;

  factory BranchItemRecord.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['branchId'] is! int ||
        value['productId'] is! int ||
        !const {'available', 'unavailable'}.contains(value['availability']) ||
        (value['substituteProductId'] != null &&
            value['substituteProductId'] is! int) ||
        value['prices'] is! List) {
      throw const ApiProtocolException();
    }
    final prices = (value['prices'] as List)
        .map(BranchItemPrice.fromJson)
        .toList(growable: false);
    if (prices.map((item) => item.currency).toSet().length != prices.length) {
      throw const ApiProtocolException();
    }
    return BranchItemRecord(
      branchId: value['branchId'] as int,
      productId: value['productId'] as int,
      availability: value['availability'] == 'available'
          ? BranchItemAvailability.available
          : BranchItemAvailability.unavailable,
      substituteProductId: value['substituteProductId'] as int?,
      prices: prices,
    );
  }
}

final class BranchItemPriceHistory {
  const BranchItemPriceHistory({
    required this.currency,
    required this.oldOriginalMinor,
    required this.newOriginalMinor,
    required this.oldDiscountedMinor,
    required this.newDiscountedMinor,
    required this.changedAt,
  });

  final String currency;
  final int? oldOriginalMinor;
  final int newOriginalMinor;
  final int? oldDiscountedMinor;
  final int? newDiscountedMinor;
  final DateTime changedAt;

  factory BranchItemPriceHistory.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        !const {'USD', 'LBP'}.contains(value['currency']) ||
        (value['oldOriginalMinor'] != null &&
            value['oldOriginalMinor'] is! int) ||
        value['newOriginalMinor'] is! int ||
        (value['oldDiscountedMinor'] != null &&
            value['oldDiscountedMinor'] is! int) ||
        (value['newDiscountedMinor'] != null &&
            value['newDiscountedMinor'] is! int) ||
        value['changedAt'] is! String) {
      throw const ApiProtocolException();
    }
    final changedAt = DateTime.tryParse(value['changedAt'] as String);
    if (changedAt == null) throw const ApiProtocolException();
    return BranchItemPriceHistory(
      currency: value['currency'] as String,
      oldOriginalMinor: value['oldOriginalMinor'] as int?,
      newOriginalMinor: value['newOriginalMinor'] as int,
      oldDiscountedMinor: value['oldDiscountedMinor'] as int?,
      newDiscountedMinor: value['newDiscountedMinor'] as int?,
      changedAt: changedAt,
    );
  }
}

final class BranchItemsService {
  const BranchItemsService(this._apiClient);

  final ApiClient _apiClient;

  Future<List<BranchItemRecord>> listItems(int branchId) async {
    _validateId(branchId);
    final response = await _apiClient.getJson(
      _branchPath(branchId),
      authenticated: true,
    );
    final rows = response['items'];
    if (rows is! List) throw const ApiProtocolException();
    final items = rows.map(BranchItemRecord.fromJson).toList(growable: false);
    if (items.any((item) => item.branchId != branchId))
      throw const ApiProtocolException();
    return items;
  }

  Future<BranchItemRecord> saveItem({
    required int branchId,
    required int productId,
    required BranchItemAvailability availability,
    required int? substituteProductId,
    required List<BranchItemPrice> prices,
    required bool exists,
  }) async {
    _validateId(branchId);
    _validateId(productId);
    if (substituteProductId != null && substituteProductId <= 0) {
      throw const ApiProtocolException();
    }
    if (prices.map((price) => price.currency).toSet().length != prices.length ||
        !prices.map((price) => price.currency).toSet().containsAll(const {
          'USD',
          'LBP',
        })) {
      throw const ApiProtocolException();
    }
    for (final price in prices) {
      if (price.originalMinor <= 0 ||
          (price.discountedMinor != null &&
              (price.discountedMinor! < 0 ||
                  price.discountedMinor! > price.originalMinor))) {
        throw const ApiProtocolException();
      }
    }
    final body = <String, Object?>{
      'branchId': branchId,
      'productId': productId,
      'availability': availability.name,
      'substituteProductId': substituteProductId,
      'prices': [
        for (final price in prices)
          {
            'currency': price.currency,
            'originalMinor': price.originalMinor,
            'discountedMinor': price.discountedMinor,
          },
      ],
    };
    final response = exists
        ? await _apiClient.putJson(
            '${_branchPath(branchId)}/$productId',
            body,
            authenticated: true,
          )
        : await _apiClient.postJson(
            _branchPath(branchId),
            body,
            authenticated: true,
          );
    final item = BranchItemRecord.fromJson(response['item']);
    if (item.branchId != branchId || item.productId != productId) {
      throw const ApiProtocolException();
    }
    return item;
  }

  Future<void> deleteItem(int branchId, int productId) async {
    _validateId(branchId);
    _validateId(productId);
    await _apiClient.deleteJson(
      '${_branchPath(branchId)}/$productId',
      authenticated: true,
    );
  }

  Future<List<BranchItemPriceHistory>> priceHistory(
    int branchId,
    int productId,
  ) async {
    _validateId(branchId);
    _validateId(productId);
    final response = await _apiClient.getJson(
      '${_branchPath(branchId)}/$productId/price-history',
      authenticated: true,
    );
    final rows = response['history'];
    if (rows is! List) throw const ApiProtocolException();
    return rows.map(BranchItemPriceHistory.fromJson).toList(growable: false);
  }

  String _branchPath(int branchId) =>
      '/api/admin/catalog/branches/$branchId/items';

  void _validateId(int id) {
    if (id <= 0) throw const ApiProtocolException();
  }
}
