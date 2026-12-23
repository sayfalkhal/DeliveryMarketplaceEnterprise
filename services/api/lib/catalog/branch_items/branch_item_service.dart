import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/catalog/money/minor_units.dart';
import 'package:postgres/postgres.dart';

import 'branch_item.dart';
import 'branch_item_repository.dart';

class BranchItemService {
  BranchItemService(this._repository, this._authorization);

  final BranchItemRepository _repository;
  final AuthorizationService _authorization;

  Future<List<BranchItemRecord>> listItems(
    int actorAccountId, {
    required int branchId,
  }) async {
    await _require(actorAccountId, AuthorizationAction.view);
    _validateId(branchId, 'branchId');
    if (!await _repository.branchExists(branchId)) {
      throw const BranchItemNotFoundException();
    }
    return _repository.listItems(branchId);
  }

  Future<BranchItemRecord> createItem(
    int actorAccountId, {
    required int branchId,
    required int productId,
    required bool isAvailable,
    required int? substituteProductId,
    required List<BranchItemPrice> prices,
  }) async {
    await _require(actorAccountId, AuthorizationAction.add);
    _validateIds(branchId, productId, substituteProductId);
    await _validateReferences(branchId, productId, substituteProductId);
    final cleanPrices = _validatePrices(prices);
    try {
      return await _repository.createItem(
        branchId: branchId,
        productId: productId,
        isAvailable: isAvailable,
        substituteProductId: substituteProductId,
        prices: cleanPrices,
      );
    } on ServerException catch (error) {
      if (error.code == '23505') {
        throw const BranchItemConflictException();
      }
      if (error.code == '23503') {
        throw const BranchItemNotFoundException();
      }
      rethrow;
    }
  }

  Future<BranchItemRecord?> updateItem(
    int actorAccountId, {
    required int branchId,
    required int productId,
    required bool isAvailable,
    required int? substituteProductId,
    required List<BranchItemPrice> prices,
  }) async {
    await _require(actorAccountId, AuthorizationAction.edit);
    _validateIds(branchId, productId, substituteProductId);
    await _validateReferences(branchId, productId, substituteProductId);
    final cleanPrices = _validatePrices(prices);
    try {
      return await _repository.updateItem(
        branchId: branchId,
        productId: productId,
        isAvailable: isAvailable,
        substituteProductId: substituteProductId,
        prices: cleanPrices,
      );
    } on ServerException catch (error) {
      if (error.code == '23503') {
        throw const BranchItemNotFoundException();
      }
      rethrow;
    }
  }

  Future<bool> deleteItem(
    int actorAccountId, {
    required int branchId,
    required int productId,
  }) async {
    await _require(actorAccountId, AuthorizationAction.delete);
    _validateId(branchId, 'branchId');
    _validateId(productId, 'productId');
    if (!await _repository.branchExists(branchId) ||
        !await _repository.productExists(productId)) {
      throw const BranchItemNotFoundException();
    }
    return _repository.deleteItem(branchId, productId);
  }

  Future<List<BranchItemPriceHistoryRecord>> listPriceHistory(
    int actorAccountId, {
    required int branchId,
    required int productId,
  }) async {
    await _require(actorAccountId, AuthorizationAction.view);
    _validateId(branchId, 'branchId');
    _validateId(productId, 'productId');
    if (!await _repository.branchExists(branchId) ||
        !await _repository.productExists(productId)) {
      throw const BranchItemNotFoundException();
    }
    return _repository.listPriceHistory(branchId, productId);
  }

  Future<void> _validateReferences(
    int branchId,
    int productId,
    int? substituteProductId,
  ) async {
    if (!await _repository.branchExists(branchId) ||
        !await _repository.productExists(productId)) {
      throw const BranchItemNotFoundException();
    }
    if (substituteProductId != null &&
        !await _repository.productExists(substituteProductId)) {
      throw const BranchItemNotFoundException();
    }
  }

  List<BranchItemPrice> _validatePrices(List<BranchItemPrice> prices) {
    if (prices.length != BranchItemCurrency.values.length) {
      throw const FormatException('Prices for USD and LBP are both required.');
    }
    final byCurrency = <BranchItemCurrency, BranchItemPrice>{};
    for (final price in prices) {
      if (price.originalMinor <= 0 ||
          price.originalMinor > catalogMaxSignedMinor ||
          (price.discountedMinor != null &&
              (price.discountedMinor! < 0 ||
                  price.discountedMinor! > catalogMaxSignedMinor ||
                  price.discountedMinor! > price.originalMinor)) ||
          byCurrency.containsKey(price.currency)) {
        throw const FormatException('Currency price values are invalid.');
      }
      byCurrency[price.currency] = price;
    }
    if (!byCurrency.keys.toSet().containsAll(BranchItemCurrency.values)) {
      throw const FormatException('Prices for USD and LBP are both required.');
    }
    return [
      for (final currency in BranchItemCurrency.values) byCurrency[currency]!,
    ];
  }

  void _validateIds(int branchId, int productId, int? substituteProductId) {
    _validateId(branchId, 'branchId');
    _validateId(productId, 'productId');
    if (substituteProductId != null) {
      _validateId(substituteProductId, 'substituteProductId');
      if (substituteProductId == productId) {
        throw const FormatException('A product cannot substitute itself.');
      }
    }
  }

  void _validateId(int value, String name) {
    if (value <= 0) throw FormatException('$name must be positive.');
  }

  Future<void> _require(int actorAccountId, AuthorizationAction action) async {
    if (actorAccountId <= 0 ||
        !await _authorization.allowsAction(
          accountId: actorAccountId,
          screenKey: 'admin.catalog.products',
          action: action,
        )) {
      throw const BranchItemAuthorizationException();
    }
  }
}

class BranchItemAuthorizationException implements Exception {
  const BranchItemAuthorizationException();
}

class BranchItemNotFoundException implements Exception {
  const BranchItemNotFoundException();
}

class BranchItemConflictException implements Exception {
  const BranchItemConflictException();
}
