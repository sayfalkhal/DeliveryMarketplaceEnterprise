import 'package:postgres/postgres.dart';

import 'favorite_models.dart';

class FavoriteRepository {
  FavoriteRepository(this._connection);

  final Connection _connection;

  Future<List<CustomerFavorite>> listForCustomer(int customerAccountId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT f.favorite_id, f.store_id, f.product_id, f.created_at,
               s.name_ar, s.name_en, p.name_ar, p.name_en
        FROM customer_favorites f
        LEFT JOIN stores s ON s.store_id=f.store_id AND s.is_visible=TRUE
        LEFT JOIN catalog_products p ON p.product_id=f.product_id
          AND p.is_visible=TRUE
        WHERE f.customer_account_id=@customerAccountId
          AND (
            (f.store_id IS NOT NULL AND s.store_id IS NOT NULL) OR
            (f.product_id IS NOT NULL AND p.product_id IS NOT NULL AND EXISTS (
              SELECT 1 FROM branch_items i
              JOIN store_branches b ON b.branch_id=i.branch_id AND b.is_visible
              JOIN stores visible_store ON visible_store.store_id=b.store_id
                AND visible_store.is_visible
              JOIN branch_item_prices price ON price.branch_id=i.branch_id
                AND price.product_id=i.product_id
              WHERE i.product_id=f.product_id AND i.is_available
            ))
          )
        ORDER BY f.created_at DESC, f.favorite_id DESC
      '''),
      parameters: {'customerAccountId': customerAccountId},
    );
    return [
      for (final row in rows)
        CustomerFavorite(
          favoriteId: row[0] as int,
          itemType: row[1] == null
              ? FavoriteItemType.product
              : FavoriteItemType.store,
          storeId: row[1] as int?,
          productId: row[2] as int?,
          nameAr: (row[1] == null ? row[6] : row[4]) as String,
          nameEn: (row[1] == null ? row[7] : row[5]) as String,
          createdAt: (row[3] as DateTime).toUtc(),
        ),
    ];
  }

  Future<CustomerFavorite?> addStore({
    required int customerAccountId,
    required int storeId,
  }) async {
    final visible = await _connection.execute(
      Sql.named(
        'SELECT store_id FROM stores WHERE store_id=@id AND is_visible',
      ),
      parameters: {'id': storeId},
    );
    if (visible.isEmpty) throw const FavoriteNotFoundException();
    final inserted = await _connection.execute(
      Sql.named('''INSERT INTO customer_favorites(customer_account_id,store_id)
        VALUES (@account,@store) RETURNING favorite_id,created_at'''),
      parameters: {'account': customerAccountId, 'store': storeId},
    );
    final store = await _connection.execute(
      Sql.named(
        'SELECT name_ar,name_en FROM stores WHERE store_id=@id AND is_visible',
      ),
      parameters: {'id': storeId},
    );
    return CustomerFavorite(
      favoriteId: inserted.single[0] as int,
      itemType: FavoriteItemType.store,
      storeId: storeId,
      productId: null,
      nameAr: store.single[0] as String,
      nameEn: store.single[1] as String,
      createdAt: (inserted.single[1] as DateTime).toUtc(),
    );
  }

  Future<CustomerFavorite?> addProduct({
    required int customerAccountId,
    required int productId,
  }) async {
    final visible = await _connection.execute(
      Sql.named('''SELECT p.product_id,p.name_ar,p.name_en
        FROM catalog_products p WHERE p.product_id=@id AND p.is_visible
          AND EXISTS (
            SELECT 1 FROM branch_items i
            JOIN store_branches b ON b.branch_id=i.branch_id AND b.is_visible
            JOIN stores s ON s.store_id=b.store_id AND s.is_visible
            JOIN branch_item_prices price ON price.branch_id=i.branch_id
              AND price.product_id=i.product_id
            WHERE i.product_id=p.product_id AND i.is_available
          )'''),
      parameters: {'id': productId},
    );
    if (visible.isEmpty) throw const FavoriteNotFoundException();
    final inserted = await _connection.execute(
      Sql.named(
        '''INSERT INTO customer_favorites(customer_account_id,product_id)
        VALUES (@account,@product) RETURNING favorite_id,created_at''',
      ),
      parameters: {'account': customerAccountId, 'product': productId},
    );
    return CustomerFavorite(
      favoriteId: inserted.single[0] as int,
      itemType: FavoriteItemType.product,
      storeId: null,
      productId: productId,
      nameAr: visible.single[1] as String,
      nameEn: visible.single[2] as String,
      createdAt: (inserted.single[1] as DateTime).toUtc(),
    );
  }

  Future<bool> deleteForCustomer({
    required int customerAccountId,
    required int favoriteId,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''DELETE FROM customer_favorites
        WHERE favorite_id=@favoriteId AND customer_account_id=@customerAccountId
        RETURNING favorite_id'''),
      parameters: {
        'favoriteId': favoriteId,
        'customerAccountId': customerAccountId,
      },
    );
    return rows.isNotEmpty;
  }
}
