import 'package:postgres/postgres.dart';

import 'branch_item.dart';

class BranchItemRepository {
  BranchItemRepository(this._connection);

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

  Future<List<BranchItemRecord>> listItems(int branchId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT i.branch_id, i.product_id, i.is_available,
               i.substitute_product_id, p.currency, p.original_minor,
               p.discounted_minor
        FROM branch_items i
        LEFT JOIN branch_item_prices p
          ON p.branch_id=i.branch_id AND p.product_id=i.product_id
        WHERE i.branch_id=@branchId
        ORDER BY i.product_id, CASE p.currency WHEN 'USD' THEN 0 ELSE 1 END
      '''),
      parameters: {'branchId': branchId},
    );
    final records = <int, _BranchItemBuilder>{};
    for (final row in rows) {
      final productId = row[1] as int;
      final builder = records.putIfAbsent(
        productId,
        () => _BranchItemBuilder(
          branchId: row[0] as int,
          productId: productId,
          isAvailable: row[2] as bool,
          substituteProductId: row[3] as int?,
        ),
      );
      if (row[4] != null) {
        builder.prices.add(
          BranchItemPrice(
            currency: BranchItemCurrency.values.byName(row[4] as String),
            originalMinor: row[5] as int,
            discountedMinor: row[6] as int?,
          ),
        );
      }
    }
    return [for (final builder in records.values) builder.build()];
  }

  Future<BranchItemRecord?> findItem(int branchId, int productId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT i.branch_id, i.product_id, i.is_available,
               i.substitute_product_id, p.currency, p.original_minor,
               p.discounted_minor
        FROM branch_items i
        LEFT JOIN branch_item_prices p
          ON p.branch_id=i.branch_id AND p.product_id=i.product_id
        WHERE i.branch_id=@branchId AND i.product_id=@productId
        ORDER BY CASE p.currency WHEN 'USD' THEN 0 ELSE 1 END
      '''),
      parameters: {'branchId': branchId, 'productId': productId},
    );
    if (rows.isEmpty) return null;
    final builder = _BranchItemBuilder(
      branchId: rows.first[0] as int,
      productId: rows.first[1] as int,
      isAvailable: rows.first[2] as bool,
      substituteProductId: rows.first[3] as int?,
    );
    for (final row in rows) {
      if (row[4] != null) {
        builder.prices.add(
          BranchItemPrice(
            currency: BranchItemCurrency.values.byName(row[4] as String),
            originalMinor: row[5] as int,
            discountedMinor: row[6] as int?,
          ),
        );
      }
    }
    return builder.build();
  }

  Future<BranchItemRecord> createItem({
    required int branchId,
    required int productId,
    required bool isAvailable,
    required int? substituteProductId,
    required List<BranchItemPrice> prices,
  }) async => _connection.runTx((transaction) async {
    await transaction.execute(
      Sql.named('''
        INSERT INTO branch_items
          (branch_id, product_id, is_available, substitute_product_id)
        VALUES (@branchId, @productId, @isAvailable, @substituteProductId)
      '''),
      parameters: {
        'branchId': branchId,
        'productId': productId,
        'isAvailable': isAvailable,
        'substituteProductId': substituteProductId,
      },
    );
    for (final price in prices) {
      await _writePrice(
        transaction,
        branchId: branchId,
        productId: productId,
        next: price,
        previous: null,
      );
    }
    return (await _findItem(transaction, branchId, productId))!;
  });

  Future<BranchItemRecord?> updateItem({
    required int branchId,
    required int productId,
    required bool isAvailable,
    required int? substituteProductId,
    required List<BranchItemPrice> prices,
  }) async => _connection.runTx((transaction) async {
    final existing = await transaction.execute(
      Sql.named('''
        SELECT branch_id FROM branch_items
        WHERE branch_id=@branchId AND product_id=@productId FOR UPDATE
      '''),
      parameters: {'branchId': branchId, 'productId': productId},
    );
    if (existing.isEmpty) return null;
    await transaction.execute(
      Sql.named('''
        UPDATE branch_items
        SET is_available=@isAvailable, substitute_product_id=@substituteProductId,
            updated_at=now()
        WHERE branch_id=@branchId AND product_id=@productId
      '''),
      parameters: {
        'branchId': branchId,
        'productId': productId,
        'isAvailable': isAvailable,
        'substituteProductId': substituteProductId,
      },
    );
    for (final price in prices) {
      final oldRows = await transaction.execute(
        Sql.named('''
          SELECT original_minor, discounted_minor FROM branch_item_prices
          WHERE branch_id=@branchId AND product_id=@productId AND currency=@currency
          FOR UPDATE
        '''),
        parameters: {
          'branchId': branchId,
          'productId': productId,
          'currency': price.currency.name,
        },
      );
      final oldOriginal = oldRows.isEmpty ? null : oldRows.single[0] as int;
      final oldDiscounted = oldRows.isEmpty ? null : oldRows.single[1] as int?;
      if (oldOriginal != price.originalMinor ||
          oldDiscounted != price.discountedMinor) {
        await _writePrice(
          transaction,
          branchId: branchId,
          productId: productId,
          next: price,
          previous: oldRows.isEmpty ? null : (oldOriginal!, oldDiscounted),
        );
      }
    }
    return _findItem(transaction, branchId, productId);
  });

  Future<void> _writePrice(
    TxSession transaction, {
    required int branchId,
    required int productId,
    required BranchItemPrice next,
    required (int, int?)? previous,
  }) async {
    await transaction.execute(
      Sql.named('''
        INSERT INTO branch_item_prices
          (branch_id, product_id, currency, original_minor, discounted_minor)
        VALUES (@branchId, @productId, @currency, @originalMinor, @discountedMinor)
        ON CONFLICT (branch_id, product_id, currency) DO UPDATE SET
          original_minor=EXCLUDED.original_minor,
          discounted_minor=EXCLUDED.discounted_minor, updated_at=now()
      '''),
      parameters: {
        'branchId': branchId,
        'productId': productId,
        'currency': next.currency.name,
        'originalMinor': next.originalMinor,
        'discountedMinor': next.discountedMinor,
      },
    );
    await transaction.execute(
      Sql.named('''
        INSERT INTO branch_item_price_history (
          branch_id, product_id, currency, old_original_minor,
          old_discounted_minor, new_original_minor, new_discounted_minor
        ) VALUES (
          @branchId, @productId, @currency, @oldOriginalMinor,
          @oldDiscountedMinor, @newOriginalMinor, @newDiscountedMinor
        )
      '''),
      parameters: {
        'branchId': branchId,
        'productId': productId,
        'currency': next.currency.name,
        'oldOriginalMinor': previous?.$1,
        'oldDiscountedMinor': previous?.$2,
        'newOriginalMinor': next.originalMinor,
        'newDiscountedMinor': next.discountedMinor,
      },
    );
  }

  Future<bool> deleteItem(int branchId, int productId) async {
    final rows = await _connection.execute(
      Sql.named('''
        DELETE FROM branch_items WHERE branch_id=@branchId AND product_id=@productId
        RETURNING product_id
      '''),
      parameters: {'branchId': branchId, 'productId': productId},
    );
    return rows.isNotEmpty;
  }

  Future<List<BranchItemPriceHistoryRecord>> listPriceHistory(
    int branchId,
    int productId,
  ) async {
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

  Future<BranchItemRecord?> _findItem(
    TxSession transaction,
    int branchId,
    int productId,
  ) async {
    final rows = await transaction.execute(
      Sql.named('''
        SELECT i.branch_id, i.product_id, i.is_available,
               i.substitute_product_id, p.currency, p.original_minor,
               p.discounted_minor
        FROM branch_items i
        LEFT JOIN branch_item_prices p
          ON p.branch_id=i.branch_id AND p.product_id=i.product_id
        WHERE i.branch_id=@branchId AND i.product_id=@productId
        ORDER BY CASE p.currency WHEN 'USD' THEN 0 ELSE 1 END
      '''),
      parameters: {'branchId': branchId, 'productId': productId},
    );
    if (rows.isEmpty) return null;
    final builder = _BranchItemBuilder(
      branchId: rows.first[0] as int,
      productId: rows.first[1] as int,
      isAvailable: rows.first[2] as bool,
      substituteProductId: rows.first[3] as int?,
    );
    for (final row in rows) {
      if (row[4] != null) {
        builder.prices.add(
          BranchItemPrice(
            currency: BranchItemCurrency.values.byName(row[4] as String),
            originalMinor: row[5] as int,
            discountedMinor: row[6] as int?,
          ),
        );
      }
    }
    return builder.build();
  }

  BranchItemPriceHistoryRecord _historyFromRow(ResultRow row) =>
      BranchItemPriceHistoryRecord(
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

class _BranchItemBuilder {
  _BranchItemBuilder({
    required this.branchId,
    required this.productId,
    required this.isAvailable,
    required this.substituteProductId,
  });

  final int branchId;
  final int productId;
  final bool isAvailable;
  final int? substituteProductId;
  final prices = <BranchItemPrice>[];

  BranchItemRecord build() => BranchItemRecord(
    branchId: branchId,
    productId: productId,
    isAvailable: isAvailable,
    substituteProductId: substituteProductId,
    prices: List.unmodifiable(prices),
  );
}
