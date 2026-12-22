import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';

import 'store.dart';
import 'store_repository.dart';

class StoreService {
  StoreService({
    required StoreRepository repository,
    required AuthorizationService authorization,
  }) : _repository = repository,
       _authorization = authorization;

  final StoreRepository _repository;
  final AuthorizationService _authorization;

  Future<List<StoreRecord>> listStores({required int actorAccountId}) async {
    await _require(actorAccountId, 'admin.stores', AuthorizationAction.view);
    return _repository.listStores();
  }

  Future<List<StoreCategory>> listCategories({
    required int actorAccountId,
  }) async {
    await _require(
      actorAccountId,
      'admin.store_categories',
      AuthorizationAction.view,
    );
    return _repository.listCategories();
  }

  Future<StoreRecord> createStore({
    required int actorAccountId,
    required String nameAr,
    required String nameEn,
    required List<int> categoryIds,
    required StoreStatus status,
    required bool isVisible,
  }) async {
    await _require(actorAccountId, 'admin.stores', AuthorizationAction.add);
    _validateNames(nameAr, nameEn);
    _validateCategoryIds(categoryIds);
    return _repository.createStore(
      nameAr: nameAr.trim(),
      nameEn: nameEn.trim(),
      categoryIds: categoryIds,
      status: status,
      isVisible: isVisible,
    );
  }

  Future<StoreRecord?> updateStore({
    required int actorAccountId,
    required int storeId,
    required String nameAr,
    required String nameEn,
    required List<int> categoryIds,
    required StoreStatus status,
    required bool isVisible,
  }) async {
    await _require(actorAccountId, 'admin.stores', AuthorizationAction.edit);
    if (storeId <= 0) throw const FormatException('storeId must be positive.');
    _validateNames(nameAr, nameEn);
    _validateCategoryIds(categoryIds);
    return _repository.updateStore(
      storeId: storeId,
      nameAr: nameAr.trim(),
      nameEn: nameEn.trim(),
      categoryIds: categoryIds,
      status: status,
      isVisible: isVisible,
    );
  }

  Future<bool> deleteStore({
    required int actorAccountId,
    required int storeId,
  }) async {
    await _require(actorAccountId, 'admin.stores', AuthorizationAction.delete);
    if (storeId <= 0) throw const FormatException('storeId must be positive.');
    return _repository.deleteStore(storeId);
  }

  Future<StoreCategory> createCategory({
    required int actorAccountId,
    required String nameAr,
    required String nameEn,
  }) async {
    await _require(
      actorAccountId,
      'admin.store_categories',
      AuthorizationAction.add,
    );
    _validateNames(nameAr, nameEn);
    return _repository.createCategory(
      nameAr: nameAr.trim(),
      nameEn: nameEn.trim(),
    );
  }

  Future<StoreCategory?> updateCategory({
    required int actorAccountId,
    required int categoryId,
    required String nameAr,
    required String nameEn,
  }) async {
    await _require(
      actorAccountId,
      'admin.store_categories',
      AuthorizationAction.edit,
    );
    if (categoryId <= 0)
      throw const FormatException('categoryId must be positive.');
    _validateNames(nameAr, nameEn);
    return _repository.updateCategory(
      categoryId: categoryId,
      nameAr: nameAr.trim(),
      nameEn: nameEn.trim(),
    );
  }

  Future<bool> deleteCategory({
    required int actorAccountId,
    required int categoryId,
  }) async {
    await _require(
      actorAccountId,
      'admin.store_categories',
      AuthorizationAction.delete,
    );
    if (categoryId <= 0) {
      throw const FormatException('categoryId must be positive.');
    }
    return _repository.deleteCategory(categoryId);
  }

  Future<void> _require(
    int actorAccountId,
    String screen,
    AuthorizationAction action,
  ) async {
    if (actorAccountId <= 0 ||
        !await _authorization.allowsAction(
          accountId: actorAccountId,
          screenKey: screen,
          action: action,
        )) {
      throw StoreAuthorizationException();
    }
  }

  void _validateNames(String nameAr, String nameEn) {
    if (nameAr.trim().isEmpty || nameEn.trim().isEmpty) {
      throw const FormatException('nameAr and nameEn are required.');
    }
  }

  void _validateCategoryIds(List<int> ids) {
    if (ids.any((id) => id <= 0) || ids.toSet().length != ids.length) {
      throw const FormatException(
        'categoryIds must be unique positive integers.',
      );
    }
  }
}

class StoreAuthorizationException implements Exception {
  const StoreAuthorizationException();
}
