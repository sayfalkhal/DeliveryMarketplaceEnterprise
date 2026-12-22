import 'package:postgres/postgres.dart';

import 'product_variant.dart';

class ProductVariantRepository {
  ProductVariantRepository(this._connection);

  final Connection _connection;

  Future<bool> productExists(int productId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT EXISTS (
          SELECT 1 FROM catalog_products WHERE product_id=@productId
        )
      '''),
      parameters: {'productId': productId},
    );
    return rows.single[0] as bool;
  }

  Future<List<ProductVariantRecord>> listVariants(int productId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT variant_id, product_id, variant_type, name_ar, name_en
        FROM catalog_product_variants
        WHERE product_id=@productId
        ORDER BY variant_type, name_en, variant_id
      '''),
      parameters: {'productId': productId},
    );
    return [for (final row in rows) _fromRow(row)];
  }

  Future<ProductVariantRecord> createVariant({
    required int productId,
    required ProductVariantKind kind,
    required String nameAr,
    required String nameEn,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        INSERT INTO catalog_product_variants
          (product_id, variant_type, name_ar, name_en)
        VALUES (@productId, @variantType, @nameAr, @nameEn)
        RETURNING variant_id
      '''),
      parameters: {
        'productId': productId,
        'variantType': kind.name,
        'nameAr': nameAr,
        'nameEn': nameEn,
      },
    );
    return ProductVariantRecord(
      variantId: rows.single[0] as int,
      productId: productId,
      kind: kind,
      nameAr: nameAr,
      nameEn: nameEn,
    );
  }

  Future<ProductVariantRecord?> updateVariant({
    required int productId,
    required int variantId,
    required ProductVariantKind kind,
    required String nameAr,
    required String nameEn,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        UPDATE catalog_product_variants
        SET variant_type=@variantType, name_ar=@nameAr, name_en=@nameEn,
            updated_at=now()
        WHERE product_id=@productId AND variant_id=@variantId
        RETURNING variant_id
      '''),
      parameters: {
        'productId': productId,
        'variantId': variantId,
        'variantType': kind.name,
        'nameAr': nameAr,
        'nameEn': nameEn,
      },
    );
    if (rows.isEmpty) return null;
    return ProductVariantRecord(
      variantId: variantId,
      productId: productId,
      kind: kind,
      nameAr: nameAr,
      nameEn: nameEn,
    );
  }

  Future<bool> deleteVariant({
    required int productId,
    required int variantId,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        DELETE FROM catalog_product_variants
        WHERE product_id=@productId AND variant_id=@variantId
        RETURNING variant_id
      '''),
      parameters: {'productId': productId, 'variantId': variantId},
    );
    return rows.isNotEmpty;
  }

  ProductVariantRecord _fromRow(ResultRow row) => ProductVariantRecord(
    variantId: row[0] as int,
    productId: row[1] as int,
    kind: ProductVariantKind.values.byName(row[2] as String),
    nameAr: row[3] as String,
    nameEn: row[4] as String,
  );
}
