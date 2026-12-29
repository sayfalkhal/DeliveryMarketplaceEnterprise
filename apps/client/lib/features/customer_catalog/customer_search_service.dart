import 'package:delivery_marketplace_client/core/network/api_client.dart';

final class CustomerSearchPrice {
  const CustomerSearchPrice({
    required this.currency,
    required this.originalMinor,
    required this.discountedMinor,
  });

  final String currency;
  final int originalMinor;
  final int? discountedMinor;

  factory CustomerSearchPrice.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        !const {'USD', 'LBP'}.contains(value['currency']) ||
        value['originalMinor'] is! int ||
        (value['discountedMinor'] != null &&
            value['discountedMinor'] is! int)) {
      throw const ApiProtocolException();
    }
    return CustomerSearchPrice(
      currency: value['currency'] as String,
      originalMinor: value['originalMinor'] as int,
      discountedMinor: value['discountedMinor'] as int?,
    );
  }
}

final class CustomerSearchResult {
  const CustomerSearchResult({
    required this.productId,
    required this.nameAr,
    required this.nameEn,
    required this.storeId,
    required this.storeNameAr,
    required this.storeNameEn,
    required this.branchId,
    required this.branchAddress,
    required this.isAvailable,
    required this.prices,
  });

  final int productId;
  final String nameAr;
  final String nameEn;
  final int storeId;
  final String storeNameAr;
  final String storeNameEn;
  final int branchId;
  final String branchAddress;
  final bool isAvailable;
  final List<CustomerSearchPrice> prices;

  String productName(String locale) => locale == 'ar' ? nameAr : nameEn;
  String storeName(String locale) => locale == 'ar' ? storeNameAr : storeNameEn;

  factory CustomerSearchResult.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['productId'] is! int ||
        value['nameAr'] is! String ||
        value['nameEn'] is! String ||
        value['storeId'] is! int ||
        value['storeNameAr'] is! String ||
        value['storeNameEn'] is! String ||
        value['branchId'] is! int ||
        value['branchAddress'] is! String ||
        value['isAvailable'] is! bool ||
        value['prices'] is! List) {
      throw const ApiProtocolException();
    }
    final prices = (value['prices'] as List)
        .map(CustomerSearchPrice.fromJson)
        .toList(growable: false);
    if (prices.map((price) => price.currency).toSet().length != prices.length) {
      throw const ApiProtocolException();
    }
    return CustomerSearchResult(
      productId: value['productId'] as int,
      nameAr: value['nameAr'] as String,
      nameEn: value['nameEn'] as String,
      storeId: value['storeId'] as int,
      storeNameAr: value['storeNameAr'] as String,
      storeNameEn: value['storeNameEn'] as String,
      branchId: value['branchId'] as int,
      branchAddress: value['branchAddress'] as String,
      isAvailable: value['isAvailable'] as bool,
      prices: prices,
    );
  }
}

final class CustomerSearchService {
  const CustomerSearchService(this._apiClient);
  final ApiClient _apiClient;

  Future<List<CustomerSearchResult>> search(String query) async {
    final term = query.trim();
    if (term.isEmpty) return const [];
    final response = await _apiClient.getJson(
      '/api/catalog/products/search?q=${Uri.encodeQueryComponent(term)}&limit=50',
    );
    return _parse(response);
  }

  Future<List<CustomerSearchResult>> compare(List<int> productIds) async {
    if (productIds.length < 2 ||
        productIds.length > 10 ||
        productIds.any((id) => id <= 0) ||
        productIds.toSet().length != productIds.length) {
      throw const ApiProtocolException();
    }
    final response = await _apiClient.postJson(
      '/api/catalog/products/compare',
      {'productIds': productIds},
    );
    return _parse(response);
  }

  List<CustomerSearchResult> _parse(Map<String, dynamic> response) {
    final rows = response['products'];
    if (rows is! List) throw const ApiProtocolException();
    return rows.map(CustomerSearchResult.fromJson).toList(growable: false);
  }
}
