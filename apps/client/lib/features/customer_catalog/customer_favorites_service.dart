import 'package:delivery_marketplace_client/core/network/api_client.dart';

final class CustomerFavorite {
  const CustomerFavorite({
    required this.favoriteId,
    required this.itemType,
    required this.storeId,
    required this.productId,
    required this.nameAr,
    required this.nameEn,
    required this.createdAt,
  });

  final int favoriteId;
  final String itemType;
  final int? storeId;
  final int? productId;
  final String nameAr;
  final String nameEn;
  final DateTime createdAt;

  String localizedName(String locale) => locale == 'ar' ? nameAr : nameEn;

  factory CustomerFavorite.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['favoriteId'] is! int ||
        !const {'store', 'product'}.contains(value['itemType']) ||
        value['nameAr'] is! String ||
        value['nameEn'] is! String ||
        value['createdAt'] is! String ||
        (value['storeId'] != null && value['storeId'] is! int) ||
        (value['productId'] != null && value['productId'] is! int)) {
      throw const ApiProtocolException();
    }
    final itemType = value['itemType'] as String;
    final storeId = value['storeId'] as int?;
    final productId = value['productId'] as int?;
    if ((itemType == 'store' && (storeId == null || productId != null)) ||
        (itemType == 'product' && (productId == null || storeId != null))) {
      throw const ApiProtocolException();
    }
    final createdAt = DateTime.tryParse(value['createdAt'] as String);
    if (createdAt == null) throw const ApiProtocolException();
    return CustomerFavorite(
      favoriteId: value['favoriteId'] as int,
      itemType: itemType,
      storeId: storeId,
      productId: productId,
      nameAr: value['nameAr'] as String,
      nameEn: value['nameEn'] as String,
      createdAt: createdAt,
    );
  }
}

final class CustomerFavoritesService {
  const CustomerFavoritesService(this._apiClient);
  final ApiClient _apiClient;

  Future<List<CustomerFavorite>> list() async {
    final response = await _apiClient.getJson(
      '/api/customer/favorites',
      authenticated: true,
    );
    final rows = response['favorites'];
    if (rows is! List) throw const ApiProtocolException();
    return rows.map(CustomerFavorite.fromJson).toList(growable: false);
  }

  Future<CustomerFavorite> addStore(int storeId) => _add({'storeId': storeId});
  Future<CustomerFavorite> addProduct(int productId) =>
      _add({'productId': productId});

  Future<CustomerFavorite> _add(Map<String, int> body) async {
    if (body.values.single <= 0) throw const ApiProtocolException();
    final response = await _apiClient.postJson(
      '/api/customer/favorites',
      body,
      authenticated: true,
    );
    return CustomerFavorite.fromJson(response['favorite']);
  }

  Future<void> remove(int favoriteId) async {
    if (favoriteId <= 0) throw const ApiProtocolException();
    await _apiClient.deleteJson(
      '/api/customer/favorites/$favoriteId',
      authenticated: true,
    );
  }
}
