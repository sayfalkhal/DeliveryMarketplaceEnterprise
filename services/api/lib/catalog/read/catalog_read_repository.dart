import 'package:postgres/postgres.dart';

import 'catalog_read.dart';
import 'catalog_search.dart';

class CatalogReadRepository {
  CatalogReadRepository(this._connection);

  final Connection _connection;

  Future<List<PublicProductSearchResult>> searchVisibleProducts({
    required String query,
    required int limit,
  }) => _loadSearchResults(query: query, limit: limit);

  Future<List<PublicProductSearchResult>> compareVisibleProducts(
    List<int> productIds,
  ) => _loadSearchResults(productIds: productIds, limit: 500);

  Future<List<PublicProductSearchResult>> _loadSearchResults({
    String? query,
    List<int>? productIds,
    required int limit,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        WITH candidates AS (
          SELECT DISTINCT p.product_id, p.name_ar, p.name_en,
                 s.store_id, s.name_ar AS store_name_ar,
                 s.name_en AS store_name_en, b.branch_id, b.address,
                 i.is_available
          FROM branch_items i
          INNER JOIN store_branches b
            ON b.branch_id=i.branch_id AND b.is_visible=TRUE
          INNER JOIN stores s
            ON s.store_id=b.store_id AND s.is_visible=TRUE
          INNER JOIN catalog_products p
            ON p.product_id=i.product_id AND p.is_visible=TRUE
          INNER JOIN branch_item_prices available_price
            ON available_price.branch_id=i.branch_id
           AND available_price.product_id=i.product_id
          WHERE i.is_available=TRUE
            AND (@query::TEXT IS NULL OR p.name_ar ILIKE @pattern OR
                 p.name_en ILIKE @pattern OR p.barcode ILIKE @pattern OR
                 s.name_ar ILIKE @pattern OR s.name_en ILIKE @pattern)
            AND (@productIds::BIGINT[] IS NULL OR
                 p.product_id=ANY(@productIds))
          ORDER BY p.product_id, s.store_id, b.branch_id
          LIMIT @limit
        )
        SELECT c.product_id, c.name_ar, c.name_en, c.store_id,
               c.store_name_ar, c.store_name_en, c.branch_id, c.address,
               c.is_available, prices.currency, prices.original_minor,
               prices.discounted_minor
        FROM candidates c
        INNER JOIN branch_item_prices prices
          ON prices.branch_id=c.branch_id AND prices.product_id=c.product_id
        ORDER BY c.product_id, c.store_id, c.branch_id,
                 CASE prices.currency WHEN 'USD' THEN 0 ELSE 1 END
      '''),
      parameters: {
        'query': query,
        'pattern': query == null ? null : '%$query%',
        'productIds': productIds,
        'limit': limit,
      },
    );
    final builders = <(int, int, int), _SearchProductBuilder>{};
    for (final row in rows) {
      final key = (row[0] as int, row[3] as int, row[6] as int);
      final item = builders.putIfAbsent(
        key,
        () => _SearchProductBuilder(
          productId: row[0] as int,
          nameAr: row[1] as String,
          nameEn: row[2] as String,
          storeId: row[3] as int,
          storeNameAr: row[4] as String,
          storeNameEn: row[5] as String,
          branchId: row[6] as int,
          branchAddress: row[7] as String,
          isAvailable: row[8] as bool,
        ),
      );
      item.prices.add(
        PublicProductComparisonPrice(
          currency: row[9] as String,
          originalMinor: row[10] as int,
          discountedMinor: row[11] as int?,
        ),
      );
    }
    return [for (final item in builders.values) item.build()];
  }

  Future<List<PublicStore>> listVisibleStores() async {
    final storeRows = await _connection.execute('''
      SELECT store_id, name_ar, name_en, status
      FROM stores WHERE is_visible = TRUE ORDER BY store_id
    ''');
    if (storeRows.isEmpty) return const [];
    final ids = storeRows.map((row) => row[0] as int).toList();
    final categoryRows = await _connection.execute(
      Sql.named('''
        SELECT l.store_id, c.store_category_id, c.name_ar, c.name_en
        FROM store_category_links l
        INNER JOIN store_categories c ON c.store_category_id=l.store_category_id
        WHERE l.store_id = ANY(@storeIds)
        ORDER BY l.store_id, c.store_category_id
      '''),
      parameters: {'storeIds': ids},
    );
    final mediaRows = await _connection.execute(
      Sql.named('''
        SELECT store_id, media_kind
        FROM store_media WHERE store_id = ANY(@storeIds)
      '''),
      parameters: {'storeIds': ids},
    );
    final categories = <int, List<PublicStoreCategory>>{};
    for (final row in categoryRows) {
      categories
          .putIfAbsent(row[0] as int, () => [])
          .add(
            PublicStoreCategory(
              categoryId: row[1] as int,
              nameAr: row[2] as String,
              nameEn: row[3] as String,
            ),
          );
    }
    final kinds = <int, Set<String>>{};
    for (final row in mediaRows) {
      kinds.putIfAbsent(row[0] as int, () => {}).add(row[1] as String);
    }
    return [
      for (final row in storeRows)
        PublicStore(
          storeId: row[0] as int,
          nameAr: row[1] as String,
          nameEn: row[2] as String,
          status: row[3] as String,
          categories: List.unmodifiable(categories[row[0] as int] ?? const []),
          logoUrl: kinds[row[0] as int]?.contains('logo') == true
              ? '/api/stores/${row[0]}/media/logo'
              : null,
          coverUrl: kinds[row[0] as int]?.contains('cover') == true
              ? '/api/stores/${row[0]}/media/cover'
              : null,
        ),
    ];
  }

  Future<PublicStore?> getVisibleStore(int storeId) async {
    final stores = await listVisibleStores();
    for (final store in stores) {
      if (store.storeId == storeId) return store;
    }
    return null;
  }

  Future<List<PublicStoreBranch>> listVisibleBranches(int storeId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT b.branch_id, b.store_id, b.address, b.latitude, b.longitude,
               b.phone, b.opening_hours, b.delivery_zone, b.is_visible
        FROM store_branches b
        INNER JOIN stores s ON s.store_id=b.store_id
        WHERE b.store_id=@storeId AND b.is_visible=TRUE AND s.is_visible=TRUE
        ORDER BY b.branch_id
      '''),
      parameters: {'storeId': storeId},
    );
    return [
      for (final row in rows)
        PublicStoreBranch(
          branchId: row[0] as int,
          storeId: row[1] as int,
          address: row[2] as String,
          latitude: (row[3] as num).toDouble(),
          longitude: (row[4] as num).toDouble(),
          phone: row[5] as String,
          openingHours: row[6] as String,
          deliveryZone: row[7] as String,
          isVisible: row[8] as bool,
        ),
    ];
  }

  Future<List<PublicBranchProduct>> listAvailableProducts(int branchId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT p.product_id, p.name_ar, p.name_en, p.description,
               p.category_id, p.subcategory_id, i.is_available,
               prices.currency, prices.original_minor, prices.discounted_minor,
               media.media_id, media.position, media.is_primary,
               media.content_type, media.byte_size
        FROM branch_items i
        INNER JOIN store_branches b ON b.branch_id=i.branch_id AND b.is_visible=TRUE
        INNER JOIN stores s ON s.store_id=b.store_id AND s.is_visible=TRUE
        INNER JOIN catalog_products p ON p.product_id=i.product_id AND p.is_visible=TRUE
        LEFT JOIN branch_item_prices prices
          ON prices.branch_id=i.branch_id AND prices.product_id=i.product_id
        LEFT JOIN catalog_product_media media ON media.product_id=p.product_id
        WHERE i.branch_id=@branchId AND i.is_available=TRUE
        ORDER BY p.product_id, CASE prices.currency WHEN 'USD' THEN 0 ELSE 1 END,
                 media.position, media.media_id
      '''),
      parameters: {'branchId': branchId},
    );
    final builders = <int, _ProductBuilder>{};
    for (final row in rows) {
      final id = row[0] as int;
      final product = builders.putIfAbsent(
        id,
        () => _ProductBuilder(
          productId: id,
          nameAr: row[1] as String,
          nameEn: row[2] as String,
          description: row[3] as String?,
          categoryId: row[4] as int,
          subcategoryId: row[5] as int?,
          isAvailable: row[6] as bool,
        ),
      );
      if (row[7] != null) {
        final currency = row[7] as String;
        product.prices.putIfAbsent(
          currency,
          () => PublicProductPrice(
            currency: currency,
            originalMinor: row[8] as int,
            discountedMinor: row[9] as int?,
          ),
        );
      }
      if (row[10] != null) {
        final mediaId = row[10] as int;
        product.media.putIfAbsent(
          mediaId,
          () => PublicProductImage(
            mediaId: mediaId,
            position: row[11] as int,
            isPrimary: row[12] as bool,
            contentType: row[13] as String,
            sizeBytes: row[14] as int,
            url: '/api/catalog/products/$id/media/$mediaId',
          ),
        );
      }
    }
    return [for (final product in builders.values) product.build()];
  }
}

class _SearchProductBuilder {
  _SearchProductBuilder({
    required this.productId,
    required this.nameAr,
    required this.nameEn,
    required this.storeId,
    required this.storeNameAr,
    required this.storeNameEn,
    required this.branchId,
    required this.branchAddress,
    required this.isAvailable,
  });

  final int productId;
  final String nameAr;
  final String nameEn;
  final int storeId;
  final String storeNameAr;
  final String storeNameEn;
  final int branchId;
  final String branchAddress;
  final bool isAvailable;
  final List<PublicProductComparisonPrice> prices = [];

  PublicProductSearchResult build() => PublicProductSearchResult(
    productId: productId,
    nameAr: nameAr,
    nameEn: nameEn,
    storeId: storeId,
    storeNameAr: storeNameAr,
    storeNameEn: storeNameEn,
    branchId: branchId,
    branchAddress: branchAddress,
    isAvailable: isAvailable,
    prices: List.unmodifiable(prices),
  );
}

class _ProductBuilder {
  _ProductBuilder({
    required this.productId,
    required this.nameAr,
    required this.nameEn,
    required this.description,
    required this.categoryId,
    required this.subcategoryId,
    required this.isAvailable,
  });

  final int productId;
  final String nameAr;
  final String nameEn;
  final String? description;
  final int categoryId;
  final int? subcategoryId;
  final bool isAvailable;
  final Map<String, PublicProductPrice> prices = {};
  final Map<int, PublicProductImage> media = {};

  PublicBranchProduct build() => PublicBranchProduct(
    productId: productId,
    nameAr: nameAr,
    nameEn: nameEn,
    description: description,
    categoryId: categoryId,
    subcategoryId: subcategoryId,
    isAvailable: isAvailable,
    prices: List.unmodifiable(prices.values),
    media: List.unmodifiable(media.values),
  );
}
