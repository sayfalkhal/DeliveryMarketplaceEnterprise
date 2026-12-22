import 'package:postgres/postgres.dart';

import 'store.dart';

class StoreRepository {
  StoreRepository(this._connection);

  final Connection _connection;

  Future<List<StoreRecord>> listStores() async {
    final rows = await _connection.execute('''
      SELECT s.store_id, s.name_ar, s.name_en, s.status, s.is_visible,
             c.store_category_id, c.name_ar, c.name_en
      FROM stores s
      LEFT JOIN store_category_links l ON l.store_id = s.store_id
      LEFT JOIN store_categories c ON c.store_category_id = l.store_category_id
      ORDER BY s.store_id, c.store_category_id
    ''');
    final stores = <int, _StoreBuilder>{};
    for (final row in rows) {
      final id = row[0] as int;
      final builder = stores.putIfAbsent(
        id,
        () => _StoreBuilder(
          storeId: id,
          nameAr: row[1] as String,
          nameEn: row[2] as String,
          status: StoreStatus.values.byName(row[3] as String),
          isVisible: row[4] as bool,
        ),
      );
      if (row[5] != null) {
        builder.categories.add(
          StoreCategory(
            categoryId: row[5] as int,
            nameAr: row[6] as String,
            nameEn: row[7] as String,
          ),
        );
      }
    }
    return stores.values.map((store) => store.build()).toList();
  }

  Future<List<StoreCategory>> listCategories() async {
    final rows = await _connection.execute('''
      SELECT store_category_id, name_ar, name_en
      FROM store_categories
      ORDER BY name_en, store_category_id
    ''');
    return [
      for (final row in rows)
        StoreCategory(
          categoryId: row[0] as int,
          nameAr: row[1] as String,
          nameEn: row[2] as String,
        ),
    ];
  }

  Future<StoreRecord> createStore({
    required String nameAr,
    required String nameEn,
    required List<int> categoryIds,
    required StoreStatus status,
    required bool isVisible,
  }) => _writeStore(
    nameAr: nameAr,
    nameEn: nameEn,
    categoryIds: categoryIds,
    status: status,
    isVisible: isVisible,
  );

  Future<StoreRecord?> updateStore({
    required int storeId,
    required String nameAr,
    required String nameEn,
    required List<int> categoryIds,
    required StoreStatus status,
    required bool isVisible,
  }) async {
    final updated = await _connection.runTx((transaction) async {
      final rows = await transaction.execute(
        Sql.named('''
        UPDATE stores
        SET name_ar = @nameAr, name_en = @nameEn, status = @status,
            is_visible = @isVisible, updated_at = now()
        WHERE store_id = @storeId
        RETURNING store_id
        '''),
        parameters: {
          'storeId': storeId,
          'nameAr': nameAr,
          'nameEn': nameEn,
          'status': status.name,
          'isVisible': isVisible,
        },
      );
      if (rows.isEmpty) return false;
      await _replaceCategories(transaction, storeId, categoryIds);
      return true;
    });
    if (!updated) return null;
    return _findStore(storeId);
  }

  Future<bool> deleteStore(int storeId) async {
    final rows = await _connection.execute(
      Sql.named(
        'DELETE FROM stores WHERE store_id = @storeId RETURNING store_id',
      ),
      parameters: {'storeId': storeId},
    );
    return rows.isNotEmpty;
  }

  Future<StoreCategory> createCategory({
    required String nameAr,
    required String nameEn,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        INSERT INTO store_categories (name_ar, name_en)
        VALUES (@nameAr, @nameEn)
        RETURNING store_category_id
      '''),
      parameters: {'nameAr': nameAr, 'nameEn': nameEn},
    );
    return StoreCategory(
      categoryId: rows.first[0] as int,
      nameAr: nameAr,
      nameEn: nameEn,
    );
  }

  Future<StoreCategory?> updateCategory({
    required int categoryId,
    required String nameAr,
    required String nameEn,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        UPDATE store_categories
        SET name_ar = @nameAr, name_en = @nameEn, updated_at = now()
        WHERE store_category_id = @categoryId
        RETURNING store_category_id
      '''),
      parameters: {
        'categoryId': categoryId,
        'nameAr': nameAr,
        'nameEn': nameEn,
      },
    );
    if (rows.isEmpty) return null;
    return StoreCategory(
      categoryId: categoryId,
      nameAr: nameAr,
      nameEn: nameEn,
    );
  }

  Future<bool> deleteCategory(int categoryId) async {
    final rows = await _connection.execute(
      Sql.named('''
        DELETE FROM store_categories
        WHERE store_category_id = @categoryId
        RETURNING store_category_id
      '''),
      parameters: {'categoryId': categoryId},
    );
    return rows.isNotEmpty;
  }

  Future<StoreRecord> _writeStore({
    required String nameAr,
    required String nameEn,
    required List<int> categoryIds,
    required StoreStatus status,
    required bool isVisible,
  }) async {
    final id = await _connection.runTx((transaction) async {
      final rows = await transaction.execute(
        Sql.named('''
        INSERT INTO stores (name_ar, name_en, status, is_visible)
        VALUES (@nameAr, @nameEn, @status, @isVisible)
        RETURNING store_id
        '''),
        parameters: {
          'nameAr': nameAr,
          'nameEn': nameEn,
          'status': status.name,
          'isVisible': isVisible,
        },
      );
      final storeId = rows.first[0] as int;
      await _replaceCategories(transaction, storeId, categoryIds);
      return storeId;
    });
    return (await _findStore(id))!;
  }

  Future<void> _replaceCategories(
    TxSession transaction,
    int storeId,
    List<int> categoryIds,
  ) async {
    await transaction.execute(
      Sql.named('DELETE FROM store_category_links WHERE store_id = @storeId'),
      parameters: {'storeId': storeId},
    );
    for (final categoryId in categoryIds.toSet()) {
      await transaction.execute(
        Sql.named('''
          INSERT INTO store_category_links (store_id, store_category_id)
          VALUES (@storeId, @categoryId)
        '''),
        parameters: {'storeId': storeId, 'categoryId': categoryId},
      );
    }
  }

  Future<StoreRecord?> _findStore(int storeId) async {
    final stores = await listStores();
    for (final store in stores) {
      if (store.storeId == storeId) return store;
    }
    return null;
  }
}

class _StoreBuilder {
  _StoreBuilder({
    required this.storeId,
    required this.nameAr,
    required this.nameEn,
    required this.status,
    required this.isVisible,
  });

  final int storeId;
  final String nameAr;
  final String nameEn;
  final StoreStatus status;
  final bool isVisible;
  final List<StoreCategory> categories = [];

  StoreRecord build() => StoreRecord(
    storeId: storeId,
    nameAr: nameAr,
    nameEn: nameEn,
    status: status,
    isVisible: isVisible,
    categories: List.unmodifiable(categories),
  );
}
