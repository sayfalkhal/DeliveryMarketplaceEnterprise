import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/branch_items/branch_items_service.dart';

final class BulkBranchPriceService {
  const BulkBranchPriceService(this._apiClient);

  final ApiClient _apiClient;

  Future<List<BranchItemRecord>> listBranchItems(int branchId) async {
    _validateId(branchId);
    final response = await _apiClient.getJson(
      '/api/admin/catalog/branches/$branchId/items',
      authenticated: true,
    );
    final items = response['items'];
    if (items is! List) throw const ApiProtocolException();
    final records = items
        .map(BranchItemRecord.fromJson)
        .toList(growable: false);
    if (records.any((item) => item.branchId != branchId)) {
      throw const ApiProtocolException();
    }
    return records;
  }

  Future<List<BranchItemRecord>> updatePrices({
    required int branchId,
    required String changeReference,
    required List<BranchItemPriceUpdate> entries,
  }) async {
    _validateId(branchId);
    final reference = changeReference.trim();
    if (reference.isEmpty || reference.length > 128 || entries.isEmpty) {
      throw const ApiProtocolException();
    }
    final productIds = <int>{};
    for (final entry in entries) {
      _validateId(entry.productId);
      if (!productIds.add(entry.productId) || !_validPrices(entry.prices)) {
        throw const ApiProtocolException();
      }
    }
    final response = await _apiClient.postJson(
      '/api/admin/catalog/branches/$branchId/items/bulk-prices',
      {
        'changeReference': reference,
        'entries': [
          for (final entry in entries)
            {
              'productId': entry.productId,
              'prices': [
                for (final price in entry.prices)
                  {
                    'currency': price.currency,
                    'originalMinor': price.originalMinor,
                    'discountedMinor': price.discountedMinor,
                  },
              ],
            },
        ],
      },
      authenticated: true,
    );
    final updated = response['updated'];
    if (updated is! List || updated.length != entries.length) {
      throw const ApiProtocolException();
    }
    final records = updated
        .map(BranchItemRecord.fromJson)
        .toList(growable: false);
    if (records.any((item) => item.branchId != branchId) ||
        records.map((item) => item.productId).toSet().length !=
            entries.length ||
        !records
            .map((item) => item.productId)
            .toSet()
            .containsAll(productIds)) {
      throw const ApiProtocolException();
    }
    return records;
  }

  bool _validPrices(List<BranchItemPrice> prices) {
    final currencies = prices.map((price) => price.currency).toSet();
    return prices.length == 2 &&
        currencies.length == 2 &&
        currencies.containsAll(const {'USD', 'LBP'}) &&
        prices.every(
          (price) =>
              price.originalMinor > 0 &&
              (price.discountedMinor == null ||
                  (price.discountedMinor! >= 0 &&
                      price.discountedMinor! <= price.originalMinor)),
        );
  }

  void _validateId(int id) {
    if (id <= 0) throw const ApiProtocolException();
  }
}

final class BranchItemPriceUpdate {
  const BranchItemPriceUpdate({required this.productId, required this.prices});
  final int productId;
  final List<BranchItemPrice> prices;
}
