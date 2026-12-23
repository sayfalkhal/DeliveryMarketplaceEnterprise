import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/catalog/branch_items/branch_item.dart';
import 'package:delivery_marketplace_api/catalog/branch_items/branch_item_service.dart';
import 'package:delivery_marketplace_api/catalog/money/minor_units.dart';
import 'package:postgres/postgres.dart';

import 'bulk_price.dart';
import 'bulk_price_repository.dart';

const int maxBulkPriceEntries = 100;

class BulkPriceService {
  BulkPriceService(this._repository, this._authorization);

  final BulkPriceRepository _repository;
  final AuthorizationService _authorization;

  Future<List<BranchItemRecord>> applyBulkPrices(
    int actorAccountId, {
    required int branchId,
    required String changeReference,
    required List<BulkPriceEntry> entries,
  }) async {
    await _require(actorAccountId, AuthorizationAction.edit);
    if (branchId <= 0)
      throw const FormatException('branchId must be positive.');
    final cleanReference = changeReference.trim();
    if (cleanReference.isEmpty || cleanReference.length > 128) {
      throw const FormatException(
        'changeReference must contain 1 to 128 characters.',
      );
    }
    if (entries.isEmpty || entries.length > maxBulkPriceEntries) {
      throw FormatException(
        'Price entries must contain 1 to $maxBulkPriceEntries products.',
      );
    }
    final productIds = <int>{};
    final validated = <BulkPriceEntry>[];
    for (final entry in entries) {
      if (entry.productId <= 0 || !productIds.add(entry.productId)) {
        throw const FormatException(
          'Product IDs must be positive and unique within the batch.',
        );
      }
      validated.add(
        BulkPriceEntry(
          productId: entry.productId,
          prices: _validatePrices(entry.prices),
        ),
      );
    }
    if (!await _repository.branchExists(branchId)) {
      throw const BranchItemNotFoundException();
    }
    try {
      return await _repository.applyBulkPrices(
        branchId: branchId,
        actorAccountId: actorAccountId,
        changeReference: cleanReference,
        entries: validated,
      );
    } on BulkPriceNotFoundException {
      throw const BranchItemNotFoundException();
    } on BulkPriceConflictException {
      throw const BranchItemConflictException();
    } on ServerException catch (error) {
      if (error.code == '23503') {
        throw const BranchItemNotFoundException();
      }
      if (error.code == '23514' || error.code == '23505') {
        throw const BranchItemConflictException();
      }
      rethrow;
    }
  }

  Future<List<BulkPriceHistoryRecord>> listPriceHistory(
    int actorAccountId, {
    required int branchId,
    required int productId,
  }) async {
    await _require(actorAccountId, AuthorizationAction.view);
    if (branchId <= 0 || productId <= 0) {
      throw const FormatException('Branch and product IDs must be positive.');
    }
    if (!await _repository.branchExists(branchId) ||
        !await _repository.productExists(productId)) {
      throw const BranchItemNotFoundException();
    }
    return _repository.listPriceHistory(
      branchId: branchId,
      productId: productId,
    );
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
