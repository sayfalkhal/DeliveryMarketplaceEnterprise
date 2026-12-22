import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:postgres/postgres.dart';

import 'product_variant.dart';
import 'product_variant_repository.dart';

class ProductVariantService {
  ProductVariantService(this._repository, this._authorization);

  final ProductVariantRepository _repository;
  final AuthorizationService _authorization;

  Future<List<ProductVariantRecord>> listVariants(
    int actorAccountId, {
    required int productId,
  }) async {
    await _require(actorAccountId, AuthorizationAction.view);
    _validateIds(productId: productId);
    if (!await _repository.productExists(productId)) {
      throw const ProductVariantNotFoundException();
    }
    return _repository.listVariants(productId);
  }

  Future<ProductVariantRecord> createVariant(
    int actorAccountId, {
    required int productId,
    required ProductVariantKind kind,
    required String nameAr,
    required String nameEn,
  }) async {
    await _require(actorAccountId, AuthorizationAction.add);
    _validateIds(productId: productId);
    final names = _validateNames(nameAr, nameEn);
    if (!await _repository.productExists(productId)) {
      throw const ProductVariantNotFoundException();
    }
    try {
      return await _repository.createVariant(
        productId: productId,
        kind: kind,
        nameAr: names.$1,
        nameEn: names.$2,
      );
    } on ServerException catch (error) {
      if (error.code == '23505') {
        throw const ProductVariantConflictException();
      }
      if (error.code == '23503') {
        throw const ProductVariantNotFoundException();
      }
      rethrow;
    }
  }

  Future<ProductVariantRecord?> updateVariant(
    int actorAccountId, {
    required int productId,
    required int variantId,
    required ProductVariantKind kind,
    required String nameAr,
    required String nameEn,
  }) async {
    await _require(actorAccountId, AuthorizationAction.edit);
    _validateIds(productId: productId, variantId: variantId);
    final names = _validateNames(nameAr, nameEn);
    try {
      return await _repository.updateVariant(
        productId: productId,
        variantId: variantId,
        kind: kind,
        nameAr: names.$1,
        nameEn: names.$2,
      );
    } on ServerException catch (error) {
      if (error.code == '23505') {
        throw const ProductVariantConflictException();
      }
      rethrow;
    }
  }

  Future<bool> deleteVariant(
    int actorAccountId, {
    required int productId,
    required int variantId,
  }) async {
    await _require(actorAccountId, AuthorizationAction.delete);
    _validateIds(productId: productId, variantId: variantId);
    return _repository.deleteVariant(
      productId: productId,
      variantId: variantId,
    );
  }

  Future<void> _require(int actorAccountId, AuthorizationAction action) async {
    if (actorAccountId <= 0 ||
        !await _authorization.allowsAction(
          accountId: actorAccountId,
          screenKey: 'admin.catalog.products',
          action: action,
        )) {
      throw const ProductVariantAuthorizationException();
    }
  }

  void _validateIds({required int productId, int? variantId}) {
    if (productId <= 0 || (variantId != null && variantId <= 0)) {
      throw const FormatException('Product and variant IDs must be positive.');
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
}

class ProductVariantAuthorizationException implements Exception {
  const ProductVariantAuthorizationException();
}

class ProductVariantNotFoundException implements Exception {
  const ProductVariantNotFoundException();
}

class ProductVariantConflictException implements Exception {
  const ProductVariantConflictException();
}
