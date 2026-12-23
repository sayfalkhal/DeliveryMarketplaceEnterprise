import 'package:delivery_marketplace_api/catalog/branch_items/branch_item.dart';
import 'package:postgres/postgres.dart';

import 'bulk_price.dart';

class BulkPriceRepository {
  BulkPriceRepository(this._connection);

  final Connection _connection;

  Future<bool> branchExists(int branchId) async {
    final rows = await _connection.execute(
      Sql.named(
        'SELECT EXISTS (SELECT 1 FROM store_branches WHERE branch_id=@branchId)',
      ),
      parameters: {'branchId': branchId},
    );
    return rows.single[0] as bool;
  }

  Future<bool> productExists(int productId) async {
    final rows = await _connection.execute(
      Sql.named(
        'SELECT EXISTS (SELECT 1 FROM catalog_products WHERE product_id=@productId)',
      ),
      parameters: {'productId': productId},
    );
    return rows.single[0] as bool;
  }

  Future<List<BranchItemRecord>> applyBulkPrices({
    required int branchId,
    required int actorAccountId,
    required String changeReference,
    required List<BulkPriceEntry> entries,
  }) async => _connection.runTx((transaction) async {
    final branch = await transaction.execute(
      Sql.named(
        'SELECT branch_id FROM store_branches WHERE branch_id=@branchId',
      ),
      parameters: {'branchId': branchId},
    );
    if (branch.isEmpty) throw const BulkPriceNotFoundException();
    final output = <BranchItemRecord>[];
    for (final entry in entries) {
      final item = await transaction.execute(
        Sql.named('''
          SELECT is_available, substitute_product_id FROM branch_items
          WHERE branch_id=@branchId AND product_id=@productId FOR UPDATE
        '''),
        parameters: {'branchId': branchId, 'productId': entry.productId},
      );
      if (item.isEmpty) throw const BulkPriceNotFoundException();
      final resultPrices = <BranchItemPrice>[];
      for (final next in entry.prices) {
        final oldRows = await transaction.execute(
          Sql.named('''
            SELECT original_minor, discounted_minor FROM branch_item_prices
            WHERE branch_id=@branchId AND product_id=@productId AND currency=@currency
            FOR UPDATE
          '''),
          parameters: {
            'branchId': branchId,
            'productId': entry.productId,
            'currency': next.currency.name,
          },
        );
        if (oldRows.isEmpty) throw const BulkPriceConflictException();
        final oldOriginal = oldRows.single[0] as int;
        final oldDiscounted = oldRows.single[1] as int?;
        if (oldOriginal != next.originalMinor ||
            oldDiscounted != next.discountedMinor) {
          await transaction.execute(
            Sql.named('''
              UPDATE branch_item_prices
              SET original_minor=@originalMinor,
                  discounted_minor=@discountedMinor, updated_at=now()
              WHERE branch_id=@branchId AND product_id=@productId AND currency=@currency
            '''),
            parameters: {
              'branchId': branchId,
              'productId': entry.productId,
              'currency': next.currency.name,
              'originalMinor': next.originalMinor,
              'discountedMinor': next.discountedMinor,
            },
          );
          await transaction.execute(
            Sql.named('''
              INSERT INTO branch_item_price_history (
                branch_id, product_id, currency, old_original_minor,
                old_discounted_minor, new_original_minor, new_discounted_minor,
                actor_account_id, change_reference
              ) VALUES (
                @branchId, @productId, @currency, @oldOriginalMinor,
                @oldDiscountedMinor, @newOriginalMinor, @newDiscountedMinor,
                @actorAccountId, @changeReference
              )
            '''),
            parameters: {
              'branchId': branchId,
              'productId': entry.productId,
              'currency': next.currency.name,
              'oldOriginalMinor': oldOriginal,
              'oldDiscountedMinor': oldDiscounted,
              'newOriginalMinor': next.originalMinor,
              'newDiscountedMinor': next.discountedMinor,
              'actorAccountId': actorAccountId,
              'changeReference': changeReference,
            },
          );
        }
        resultPrices.add(next);
      }
      output.add(
        BranchItemRecord(
          branchId: branchId,
          productId: entry.productId,
          isAvailable: item.single[0] as bool,
          substituteProductId: item.single[1] as int?,
          prices: List.unmodifiable(resultPrices),
        ),
      );
    }
    return output;
  });

  Future<List<BulkPriceHistoryRecord>> listPriceHistory({
    required int branchId,
    required int productId,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT history_id, branch_id, product_id, currency,
               old_original_minor, old_discounted_minor,
               new_original_minor, new_discounted_minor, changed_at,
               actor_account_id, change_reference
        FROM branch_item_price_history
        WHERE branch_id=@branchId AND product_id=@productId
        ORDER BY changed_at DESC, history_id DESC
      '''),
      parameters: {'branchId': branchId, 'productId': productId},
    );
    return [for (final row in rows) _historyFromRow(row)];
  }

  BulkPriceHistoryRecord _historyFromRow(ResultRow row) =>
      BulkPriceHistoryRecord(
        historyId: row[0] as int,
        branchId: row[1] as int,
        productId: row[2] as int,
        currency: BranchItemCurrency.values.byName(row[3] as String),
        oldOriginalMinor: row[4] as int?,
        oldDiscountedMinor: row[5] as int?,
        newOriginalMinor: row[6] as int,
        newDiscountedMinor: row[7] as int?,
        changedAt: row[8] as DateTime,
        changedByAccountId: row[9] as int?,
        changeReference: row[10] as String?,
      );
}

class BulkPriceNotFoundException implements Exception {
  const BulkPriceNotFoundException();
}

class BulkPriceConflictException implements Exception {
  const BulkPriceConflictException();
}
