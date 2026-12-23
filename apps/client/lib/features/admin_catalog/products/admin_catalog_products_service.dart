import 'package:delivery_marketplace_client/core/network/api_client.dart';

final class CatalogCategory {
  const CatalogCategory({
    required this.categoryId,
    required this.parentCategoryId,
    required this.nameAr,
    required this.nameEn,
  });

  final int categoryId;
  final int? parentCategoryId;
  final String nameAr;
  final String nameEn;

  String localizedName(String languageCode) =>
      languageCode == 'ar' ? nameAr : nameEn;

  factory CatalogCategory.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['categoryId'] is! int ||
        value['nameAr'] is! String ||
        value['nameEn'] is! String ||
        (value['parentCategoryId'] != null &&
            value['parentCategoryId'] is! int)) {
      throw const ApiProtocolException();
    }
    return CatalogCategory(
      categoryId: value['categoryId'] as int,
      parentCategoryId: value['parentCategoryId'] as int?,
      nameAr: value['nameAr'] as String,
      nameEn: value['nameEn'] as String,
    );
  }
}

final class CatalogProduct {
  const CatalogProduct({
    required this.productId,
    required this.nameAr,
    required this.nameEn,
    required this.barcode,
    required this.internalCode,
    required this.description,
    required this.categoryId,
    required this.subcategoryId,
    required this.weightValue,
    required this.weightUnit,
    required this.sizeValue,
    required this.sizeUnit,
    this.isVisible = false,
  });

  final int productId;
  final String nameAr;
  final String nameEn;
  final String barcode;
  final String internalCode;
  final String? description;
  final int categoryId;
  final int? subcategoryId;
  final num? weightValue;
  final String? weightUnit;
  final num? sizeValue;
  final String? sizeUnit;
  final bool isVisible;

  String localizedName(String languageCode) =>
      languageCode == 'ar' ? nameAr : nameEn;

  factory CatalogProduct.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['productId'] is! int ||
        value['nameAr'] is! String ||
        value['nameEn'] is! String ||
        value['barcode'] is! String ||
        value['internalCode'] is! String ||
        (value['description'] != null && value['description'] is! String) ||
        value['categoryId'] is! int ||
        (value['subcategoryId'] != null && value['subcategoryId'] is! int) ||
        (value['weightValue'] != null && value['weightValue'] is! num) ||
        (value['weightUnit'] != null && value['weightUnit'] is! String) ||
        (value['sizeValue'] != null && value['sizeValue'] is! num) ||
        (value['sizeUnit'] != null && value['sizeUnit'] is! String)) {
      throw const ApiProtocolException();
    }
    if (value['isVisible'] != null && value['isVisible'] is! bool) {
      throw const ApiProtocolException();
    }
    return CatalogProduct(
      productId: value['productId'] as int,
      nameAr: value['nameAr'] as String,
      nameEn: value['nameEn'] as String,
      barcode: value['barcode'] as String,
      internalCode: value['internalCode'] as String,
      description: value['description'] as String?,
      categoryId: value['categoryId'] as int,
      subcategoryId: value['subcategoryId'] as int?,
      weightValue: value['weightValue'] as num?,
      weightUnit: value['weightUnit'] as String?,
      sizeValue: value['sizeValue'] as num?,
      sizeUnit: value['sizeUnit'] as String?,
      isVisible: value['isVisible'] as bool? ?? false,
    );
  }
}

final class AdminCatalogProductsService {
  const AdminCatalogProductsService(this._apiClient);

  final ApiClient _apiClient;

  Future<List<CatalogCategory>> listCategories() async {
    final response = await _apiClient.getJson(
      '/api/admin/catalog/categories',
      authenticated: true,
    );
    final values = response['categories'];
    if (values is! List) throw const ApiProtocolException();
    return values.map(CatalogCategory.fromJson).toList(growable: false);
  }

  Future<CatalogCategory> saveCategory({
    int? categoryId,
    required String nameAr,
    required String nameEn,
    int? parentCategoryId,
  }) async {
    final payload = <String, Object?>{
      'nameAr': nameAr.trim(),
      'nameEn': nameEn.trim(),
      'parentCategoryId': parentCategoryId,
    };
    final response = categoryId == null
        ? await _apiClient.postJson(
            '/api/admin/catalog/categories',
            payload,
            authenticated: true,
          )
        : await _apiClient.putJson(
            '/api/admin/catalog/categories/$categoryId',
            payload,
            authenticated: true,
          );
    return CatalogCategory.fromJson(response['category']);
  }

  Future<void> deleteCategory(int categoryId) async {
    await _apiClient.deleteJson(
      '/api/admin/catalog/categories/$categoryId',
      authenticated: true,
    );
  }

  Future<List<CatalogProduct>> listProducts() async {
    final response = await _apiClient.getJson(
      '/api/admin/catalog/products',
      authenticated: true,
    );
    final values = response['products'];
    if (values is! List) throw const ApiProtocolException();
    return values.map(CatalogProduct.fromJson).toList(growable: false);
  }

  Future<CatalogProduct> saveProduct({
    int? productId,
    required Map<String, Object?> fields,
  }) async {
    final response = productId == null
        ? await _apiClient.postJson(
            '/api/admin/catalog/products',
            fields,
            authenticated: true,
          )
        : await _apiClient.putJson(
            '/api/admin/catalog/products/$productId',
            fields,
            authenticated: true,
          );
    return CatalogProduct.fromJson(response['product']);
  }

  Future<void> deleteProduct(int productId) async {
    await _apiClient.deleteJson(
      '/api/admin/catalog/products/$productId',
      authenticated: true,
    );
  }
}
