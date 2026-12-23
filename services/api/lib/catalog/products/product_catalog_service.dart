import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:postgres/postgres.dart';

import 'catalog_product.dart';
import 'product_catalog_repository.dart';

class ProductCatalogService {
  ProductCatalogService(this._repository, this._authorization);

  final ProductCatalogRepository _repository;
  final AuthorizationService _authorization;

  Future<List<ProductCategoryRecord>> listCategories(
    int actorAccountId, {
    int? parentCategoryId,
  }) async {
    await _require(
      actorAccountId,
      'admin.catalog.categories',
      AuthorizationAction.view,
    );
    if (parentCategoryId != null && parentCategoryId <= 0) {
      throw const FormatException('parentCategoryId must be positive.');
    }
    return _repository.listCategories(parentCategoryId: parentCategoryId);
  }

  Future<ProductCategoryRecord> createCategory(
    int actorAccountId, {
    required String nameAr,
    required String nameEn,
    int? parentCategoryId,
  }) async {
    await _require(
      actorAccountId,
      'admin.catalog.categories',
      AuthorizationAction.add,
    );
    final names = _validateNames(nameAr, nameEn);
    await _validateParent(parentCategoryId);
    try {
      return await _repository.createCategory(
        parentCategoryId: parentCategoryId,
        nameAr: names.$1,
        nameEn: names.$2,
      );
    } on ServerException catch (error) {
      if (_isConstraintConflict(error)) {
        throw const ProductCatalogConflictException();
      }
      rethrow;
    }
  }

  Future<ProductCategoryRecord?> updateCategory(
    int actorAccountId, {
    required int categoryId,
    required String nameAr,
    required String nameEn,
    int? parentCategoryId,
  }) async {
    await _require(
      actorAccountId,
      'admin.catalog.categories',
      AuthorizationAction.edit,
    );
    if (categoryId <= 0)
      throw const FormatException('categoryId must be positive.');
    final names = _validateNames(nameAr, nameEn);
    final current = await _repository.findCategory(categoryId);
    if (current == null) return null;
    if (parentCategoryId != current.parentCategoryId) {
      await _validateParent(parentCategoryId, categoryId: categoryId);
      if (await _repository.hasChildren(categoryId) ||
          await _repository.hasProducts(categoryId)) {
        throw const ProductCatalogConflictException();
      }
    }
    try {
      return await _repository.updateCategory(
        categoryId: categoryId,
        parentCategoryId: parentCategoryId,
        nameAr: names.$1,
        nameEn: names.$2,
      );
    } on ServerException catch (error) {
      if (_isConstraintConflict(error)) {
        throw const ProductCatalogConflictException();
      }
      rethrow;
    }
  }

  Future<bool> deleteCategory(
    int actorAccountId, {
    required int categoryId,
  }) async {
    await _require(
      actorAccountId,
      'admin.catalog.categories',
      AuthorizationAction.delete,
    );
    if (categoryId <= 0)
      throw const FormatException('categoryId must be positive.');
    try {
      return await _repository.deleteCategory(categoryId);
    } on ServerException catch (error) {
      if (_isConstraintConflict(error)) {
        throw const ProductCatalogConflictException();
      }
      rethrow;
    }
  }

  Future<List<CatalogProductRecord>> listProducts(int actorAccountId) async {
    await _require(
      actorAccountId,
      'admin.catalog.products',
      AuthorizationAction.view,
    );
    return _repository.listProducts();
  }

  Future<CatalogProductRecord?> getProduct(
    int actorAccountId,
    int productId,
  ) async {
    await _require(
      actorAccountId,
      'admin.catalog.products',
      AuthorizationAction.view,
    );
    if (productId <= 0)
      throw const FormatException('productId must be positive.');
    return _repository.getProduct(productId);
  }

  Future<CatalogProductRecord> createProduct(
    int actorAccountId, {
    required String nameAr,
    required String nameEn,
    required String barcode,
    required String internalCode,
    required int categoryId,
    String? description,
    int? subcategoryId,
    double? weightValue,
    String? weightUnit,
    double? sizeValue,
    String? sizeUnit,
  }) async {
    await _require(
      actorAccountId,
      'admin.catalog.products',
      AuthorizationAction.add,
    );
    final fields = _validateProductFields(
      nameAr: nameAr,
      nameEn: nameEn,
      barcode: barcode,
      internalCode: internalCode,
      description: description,
      weightValue: weightValue,
      weightUnit: weightUnit,
      sizeValue: sizeValue,
      sizeUnit: sizeUnit,
    );
    await _validateProductCategory(categoryId, subcategoryId);
    try {
      return await _repository.createProduct(
        nameAr: fields.nameAr,
        nameEn: fields.nameEn,
        barcode: fields.barcode,
        internalCode: fields.internalCode,
        description: fields.description,
        categoryId: categoryId,
        subcategoryId: subcategoryId,
        weightValue: fields.weightValue,
        weightUnit: fields.weightUnit,
        sizeValue: fields.sizeValue,
        sizeUnit: fields.sizeUnit,
      );
    } on ServerException catch (error) {
      if (_isConstraintConflict(error)) {
        throw const ProductCatalogConflictException();
      }
      rethrow;
    }
  }

  Future<CatalogProductRecord?> updateProduct(
    int actorAccountId, {
    required int productId,
    required String nameAr,
    required String nameEn,
    required String barcode,
    required String internalCode,
    required int categoryId,
    String? description,
    int? subcategoryId,
    double? weightValue,
    String? weightUnit,
    double? sizeValue,
    String? sizeUnit,
  }) async {
    await _require(
      actorAccountId,
      'admin.catalog.products',
      AuthorizationAction.edit,
    );
    if (productId <= 0)
      throw const FormatException('productId must be positive.');
    final fields = _validateProductFields(
      nameAr: nameAr,
      nameEn: nameEn,
      barcode: barcode,
      internalCode: internalCode,
      description: description,
      weightValue: weightValue,
      weightUnit: weightUnit,
      sizeValue: sizeValue,
      sizeUnit: sizeUnit,
    );
    await _validateProductCategory(categoryId, subcategoryId);
    try {
      return await _repository.updateProduct(
        productId: productId,
        nameAr: fields.nameAr,
        nameEn: fields.nameEn,
        barcode: fields.barcode,
        internalCode: fields.internalCode,
        description: fields.description,
        categoryId: categoryId,
        subcategoryId: subcategoryId,
        weightValue: fields.weightValue,
        weightUnit: fields.weightUnit,
        sizeValue: fields.sizeValue,
        sizeUnit: fields.sizeUnit,
      );
    } on ServerException catch (error) {
      if (_isConstraintConflict(error)) {
        throw const ProductCatalogConflictException();
      }
      rethrow;
    }
  }

  Future<bool> deleteProduct(
    int actorAccountId, {
    required int productId,
  }) async {
    await _require(
      actorAccountId,
      'admin.catalog.products',
      AuthorizationAction.delete,
    );
    if (productId <= 0)
      throw const FormatException('productId must be positive.');
    return _repository.deleteProduct(productId);
  }

  Future<bool> setProductVisibility(
    int actorAccountId, {
    required int productId,
    required bool isVisible,
  }) async {
    await _require(
      actorAccountId,
      'admin.catalog.products',
      AuthorizationAction.edit,
    );
    if (productId <= 0) {
      throw const FormatException('productId must be positive.');
    }
    return _repository.setProductVisibility(productId, isVisible);
  }

  Future<bool> productIsVisible(int productId) =>
      _repository.productIsVisible(productId);

  Future<void> _validateParent(int? parentCategoryId, {int? categoryId}) async {
    if (parentCategoryId == null) return;
    if (parentCategoryId <= 0 || parentCategoryId == categoryId) {
      throw const FormatException('parentCategoryId is invalid.');
    }
    final parent = await _repository.findCategory(parentCategoryId);
    if (parent == null || parent.parentCategoryId != null) {
      throw const FormatException(
        'A subcategory parent must be a root category.',
      );
    }
  }

  Future<void> _validateProductCategory(
    int categoryId,
    int? subcategoryId,
  ) async {
    if (categoryId <= 0 || (subcategoryId != null && subcategoryId <= 0)) {
      throw const FormatException('Category IDs must be positive.');
    }
    final category = await _repository.findCategory(categoryId);
    if (category == null || category.parentCategoryId != null) {
      throw const FormatException('categoryId must identify a root category.');
    }
    if (subcategoryId != null) {
      final subcategory = await _repository.findCategory(subcategoryId);
      if (subcategory == null || subcategory.parentCategoryId != categoryId) {
        throw const FormatException('subcategoryId must belong to categoryId.');
      }
    }
  }

  (String, String) _validateNames(String nameAr, String nameEn) {
    final ar = nameAr.trim();
    final en = nameEn.trim();
    if (ar.isEmpty || en.isEmpty) {
      throw const FormatException('Arabic and English names are required.');
    }
    return (ar, en);
  }

  _ValidatedProductFields _validateProductFields({
    required String nameAr,
    required String nameEn,
    required String barcode,
    required String internalCode,
    required String? description,
    required double? weightValue,
    required String? weightUnit,
    required double? sizeValue,
    required String? sizeUnit,
  }) {
    final names = _validateNames(nameAr, nameEn);
    final cleanBarcode = barcode.trim();
    final cleanInternalCode = internalCode.trim();
    if (cleanBarcode.isEmpty || cleanInternalCode.isEmpty) {
      throw const FormatException('Barcode and internalCode are required.');
    }
    final cleanDescription = description?.trim();
    final cleanWeightUnit = _optionalUnit(weightValue, weightUnit, 'weight');
    final cleanSizeUnit = _optionalUnit(sizeValue, sizeUnit, 'size');
    if (weightValue != null && (!weightValue.isFinite || weightValue <= 0)) {
      throw const FormatException(
        'weightValue must be a positive finite number.',
      );
    }
    if (sizeValue != null && (!sizeValue.isFinite || sizeValue <= 0)) {
      throw const FormatException(
        'sizeValue must be a positive finite number.',
      );
    }
    return _ValidatedProductFields(
      nameAr: names.$1,
      nameEn: names.$2,
      barcode: cleanBarcode,
      internalCode: cleanInternalCode,
      description: cleanDescription == null || cleanDescription.isEmpty
          ? null
          : cleanDescription,
      weightValue: weightValue,
      weightUnit: cleanWeightUnit,
      sizeValue: sizeValue,
      sizeUnit: cleanSizeUnit,
    );
  }

  String? _optionalUnit(double? value, String? unit, String label) {
    final trimmed = unit?.trim();
    if ((value == null) != (trimmed == null || trimmed.isEmpty)) {
      throw FormatException('$label value and unit must be provided together.');
    }
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  Future<void> _require(
    int actorAccountId,
    String screenKey,
    AuthorizationAction action,
  ) async {
    if (actorAccountId <= 0 ||
        !await _authorization.allowsAction(
          accountId: actorAccountId,
          screenKey: screenKey,
          action: action,
        )) {
      throw const ProductCatalogAuthorizationException();
    }
  }

  bool _isConstraintConflict(ServerException error) =>
      error.code == '23503' || error.code == '23505' || error.code == '23514';
}

class ProductCatalogAuthorizationException implements Exception {
  const ProductCatalogAuthorizationException();
}

class ProductCatalogConflictException implements Exception {
  const ProductCatalogConflictException();
}

class _ValidatedProductFields {
  const _ValidatedProductFields({
    required this.nameAr,
    required this.nameEn,
    required this.barcode,
    required this.internalCode,
    required this.description,
    required this.weightValue,
    required this.weightUnit,
    required this.sizeValue,
    required this.sizeUnit,
  });

  final String nameAr;
  final String nameEn;
  final String barcode;
  final String internalCode;
  final String? description;
  final double? weightValue;
  final String? weightUnit;
  final double? sizeValue;
  final String? sizeUnit;
}
