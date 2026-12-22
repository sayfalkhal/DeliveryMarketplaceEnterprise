import 'package:delivery_marketplace_client/core/network/api_client.dart';

final class StoreCategorySummary {
  const StoreCategorySummary({
    required this.categoryId,
    required this.nameAr,
    required this.nameEn,
  });

  final int categoryId;
  final String nameAr;
  final String nameEn;

  factory StoreCategorySummary.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['categoryId'] is! int ||
        value['nameAr'] is! String ||
        value['nameEn'] is! String) {
      throw const ApiProtocolException();
    }
    return StoreCategorySummary(
      categoryId: value['categoryId'] as int,
      nameAr: value['nameAr'] as String,
      nameEn: value['nameEn'] as String,
    );
  }

  String localizedName(String languageCode) =>
      languageCode == 'ar' ? nameAr : nameEn;
}

final class AdminStoreSummary {
  const AdminStoreSummary({
    required this.storeId,
    required this.nameAr,
    required this.nameEn,
    required this.status,
    required this.isVisible,
    required this.categories,
  });

  final int storeId;
  final String nameAr;
  final String nameEn;
  final String status;
  final bool isVisible;
  final List<StoreCategorySummary> categories;

  factory AdminStoreSummary.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['storeId'] is! int ||
        value['nameAr'] is! String ||
        value['nameEn'] is! String ||
        value['status'] is! String ||
        !const {'open', 'closed', 'suspended'}.contains(value['status']) ||
        value['isVisible'] is! bool ||
        value['categories'] is! List) {
      throw const ApiProtocolException();
    }
    final categories = (value['categories'] as List)
        .map(StoreCategorySummary.fromJson)
        .toList(growable: false);
    return AdminStoreSummary(
      storeId: value['storeId'] as int,
      nameAr: value['nameAr'] as String,
      nameEn: value['nameEn'] as String,
      status: value['status'] as String,
      isVisible: value['isVisible'] as bool,
      categories: categories,
    );
  }

  String localizedName(String languageCode) =>
      languageCode == 'ar' ? nameAr : nameEn;
}

/// Authenticated CRUD calls for the store records and their classifications.
final class AdminStoresService {
  const AdminStoresService(this._apiClient);

  final ApiClient _apiClient;

  Future<List<AdminStoreSummary>> listStores() async {
    final response = await _apiClient.getJson(
      '/api/admin/stores',
      authenticated: true,
    );
    final rows = response['stores'];
    if (rows is! List) throw const ApiProtocolException();
    return rows.map(AdminStoreSummary.fromJson).toList(growable: false);
  }

  Future<List<StoreCategorySummary>> listCategories() async {
    final response = await _apiClient.getJson(
      '/api/admin/store-categories',
      authenticated: true,
    );
    final rows = response['categories'];
    if (rows is! List) throw const ApiProtocolException();
    return rows.map(StoreCategorySummary.fromJson).toList(growable: false);
  }

  Future<AdminStoreSummary> createStore({
    required String nameAr,
    required String nameEn,
    required List<int> categoryIds,
    required String status,
    required bool isVisible,
  }) => _writeStore(
    method: _StoreWriteMethod.create,
    storeId: null,
    nameAr: nameAr,
    nameEn: nameEn,
    categoryIds: categoryIds,
    status: status,
    isVisible: isVisible,
  );

  Future<AdminStoreSummary> updateStore({
    required int storeId,
    required String nameAr,
    required String nameEn,
    required List<int> categoryIds,
    required String status,
    required bool isVisible,
  }) => _writeStore(
    method: _StoreWriteMethod.update,
    storeId: storeId,
    nameAr: nameAr,
    nameEn: nameEn,
    categoryIds: categoryIds,
    status: status,
    isVisible: isVisible,
  );

  Future<void> deleteStore(int storeId) async {
    if (storeId <= 0) throw const ApiProtocolException();
    await _apiClient.deleteJson(
      '/api/admin/stores/$storeId',
      authenticated: true,
    );
  }

  Future<StoreCategorySummary> createCategory({
    required String nameAr,
    required String nameEn,
  }) => _writeCategory(categoryId: null, nameAr: nameAr, nameEn: nameEn);

  Future<StoreCategorySummary> updateCategory({
    required int categoryId,
    required String nameAr,
    required String nameEn,
  }) => _writeCategory(categoryId: categoryId, nameAr: nameAr, nameEn: nameEn);

  Future<void> deleteCategory(int categoryId) async {
    if (categoryId <= 0) throw const ApiProtocolException();
    await _apiClient.deleteJson(
      '/api/admin/store-categories/$categoryId',
      authenticated: true,
    );
  }

  Future<AdminStoreSummary> _writeStore({
    required _StoreWriteMethod method,
    required int? storeId,
    required String nameAr,
    required String nameEn,
    required List<int> categoryIds,
    required String status,
    required bool isVisible,
  }) async {
    if (nameAr.trim().isEmpty ||
        nameEn.trim().isEmpty ||
        !const {'open', 'closed', 'suspended'}.contains(status) ||
        categoryIds.any((id) => id <= 0) ||
        categoryIds.toSet().length != categoryIds.length ||
        (method == _StoreWriteMethod.update && (storeId ?? 0) <= 0)) {
      throw const ApiProtocolException();
    }
    final body = <String, Object?>{
      'nameAr': nameAr.trim(),
      'nameEn': nameEn.trim(),
      'categoryIds': categoryIds,
      'status': status,
      'isVisible': isVisible,
    };
    final response = method == _StoreWriteMethod.create
        ? await _apiClient.postJson(
            '/api/admin/stores',
            body,
            authenticated: true,
          )
        : await _apiClient.putJson(
            '/api/admin/stores/$storeId',
            body,
            authenticated: true,
          );
    return AdminStoreSummary.fromJson(response['store']);
  }

  Future<StoreCategorySummary> _writeCategory({
    required int? categoryId,
    required String nameAr,
    required String nameEn,
  }) async {
    if (nameAr.trim().isEmpty ||
        nameEn.trim().isEmpty ||
        (categoryId != null && categoryId <= 0)) {
      throw const ApiProtocolException();
    }
    final body = {'nameAr': nameAr.trim(), 'nameEn': nameEn.trim()};
    final response = categoryId == null
        ? await _apiClient.postJson(
            '/api/admin/store-categories',
            body,
            authenticated: true,
          )
        : await _apiClient.putJson(
            '/api/admin/store-categories/$categoryId',
            body,
            authenticated: true,
          );
    return StoreCategorySummary.fromJson(response['category']);
  }
}

enum _StoreWriteMethod { create, update }
