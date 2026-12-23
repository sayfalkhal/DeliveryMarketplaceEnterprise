import 'package:postgres/postgres.dart';

import 'catalog_product.dart';

class ProductCatalogRepository {
  ProductCatalogRepository(this._connection);

  final Connection _connection;

  Future<List<ProductCategoryRecord>> listCategories({
    int? parentCategoryId,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT category_id, parent_category_id, name_ar, name_en
        FROM catalog_categories
        WHERE (@filterParent = FALSE OR parent_category_id = @parentCategoryId)
        ORDER BY parent_category_id NULLS FIRST, name_en, category_id
      '''),
      parameters: {
        'filterParent': parentCategoryId != null,
        'parentCategoryId': parentCategoryId,
      },
    );
    return [for (final row in rows) _categoryFromRow(row)];
  }

  Future<ProductCategoryRecord?> findCategory(int categoryId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT category_id, parent_category_id, name_ar, name_en
        FROM catalog_categories WHERE category_id=@categoryId
      '''),
      parameters: {'categoryId': categoryId},
    );
    return rows.isEmpty ? null : _categoryFromRow(rows.single);
  }

  Future<bool> hasChildren(int categoryId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT EXISTS (
          SELECT 1 FROM catalog_categories WHERE parent_category_id=@categoryId
        )
      '''),
      parameters: {'categoryId': categoryId},
    );
    return rows.single[0] as bool;
  }

  Future<bool> hasProducts(int categoryId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT EXISTS (
          SELECT 1 FROM catalog_products
          WHERE category_id=@categoryId OR subcategory_id=@categoryId
        )
      '''),
      parameters: {'categoryId': categoryId},
    );
    return rows.single[0] as bool;
  }

  Future<ProductCategoryRecord> createCategory({
    required int? parentCategoryId,
    required String nameAr,
    required String nameEn,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        INSERT INTO catalog_categories (parent_category_id, name_ar, name_en)
        VALUES (@parentCategoryId, @nameAr, @nameEn)
        RETURNING category_id
      '''),
      parameters: {
        'parentCategoryId': parentCategoryId,
        'nameAr': nameAr,
        'nameEn': nameEn,
      },
    );
    return ProductCategoryRecord(
      categoryId: rows.single[0] as int,
      parentCategoryId: parentCategoryId,
      nameAr: nameAr,
      nameEn: nameEn,
    );
  }

  Future<ProductCategoryRecord?> updateCategory({
    required int categoryId,
    required int? parentCategoryId,
    required String nameAr,
    required String nameEn,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        UPDATE catalog_categories
        SET parent_category_id=@parentCategoryId, name_ar=@nameAr,
            name_en=@nameEn, updated_at=now()
        WHERE category_id=@categoryId
        RETURNING category_id
      '''),
      parameters: {
        'categoryId': categoryId,
        'parentCategoryId': parentCategoryId,
        'nameAr': nameAr,
        'nameEn': nameEn,
      },
    );
    if (rows.isEmpty) return null;
    return ProductCategoryRecord(
      categoryId: categoryId,
      parentCategoryId: parentCategoryId,
      nameAr: nameAr,
      nameEn: nameEn,
    );
  }

  Future<bool> deleteCategory(int categoryId) async {
    final rows = await _connection.execute(
      Sql.named('''
        DELETE FROM catalog_categories WHERE category_id=@categoryId
        RETURNING category_id
      '''),
      parameters: {'categoryId': categoryId},
    );
    return rows.isNotEmpty;
  }

  Future<List<CatalogProductRecord>> listProducts() async {
    final rows = await _connection.execute('''
      SELECT product_id, name_ar, name_en, barcode, internal_code,
             description, category_id, subcategory_id, weight_value,
             weight_unit, size_value, size_unit, is_visible
      FROM catalog_products ORDER BY name_en, product_id
    ''');
    return [for (final row in rows) _productFromRow(row)];
  }

  Future<CatalogProductRecord?> getProduct(int productId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT product_id, name_ar, name_en, barcode, internal_code,
               description, category_id, subcategory_id, weight_value,
               weight_unit, size_value, size_unit, is_visible
        FROM catalog_products WHERE product_id=@productId
      '''),
      parameters: {'productId': productId},
    );
    return rows.isEmpty ? null : _productFromRow(rows.single);
  }

  Future<CatalogProductRecord> createProduct({
    required String nameAr,
    required String nameEn,
    required String barcode,
    required String internalCode,
    required String? description,
    required int categoryId,
    required int? subcategoryId,
    required double? weightValue,
    required String? weightUnit,
    required double? sizeValue,
    required String? sizeUnit,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        INSERT INTO catalog_products (
          name_ar, name_en, barcode, internal_code, description,
          category_id, subcategory_id, weight_value, weight_unit,
          size_value, size_unit
        ) VALUES (
          @nameAr, @nameEn, @barcode, @internalCode, @description,
          @categoryId, @subcategoryId, @weightValue, @weightUnit,
          @sizeValue, @sizeUnit
        ) RETURNING product_id, is_visible
      '''),
      parameters: {
        'nameAr': nameAr,
        'nameEn': nameEn,
        'barcode': barcode,
        'internalCode': internalCode,
        'description': description,
        'categoryId': categoryId,
        'subcategoryId': subcategoryId,
        'weightValue': weightValue,
        'weightUnit': weightUnit,
        'sizeValue': sizeValue,
        'sizeUnit': sizeUnit,
      },
    );
    return CatalogProductRecord(
      productId: rows.single[0] as int,
      nameAr: nameAr,
      nameEn: nameEn,
      barcode: barcode,
      internalCode: internalCode,
      description: description,
      categoryId: categoryId,
      subcategoryId: subcategoryId,
      weightValue: weightValue,
      weightUnit: weightUnit,
      sizeValue: sizeValue,
      sizeUnit: sizeUnit,
      isVisible: rows.single[1] as bool,
    );
  }

  Future<CatalogProductRecord?> updateProduct({
    required int productId,
    required String nameAr,
    required String nameEn,
    required String barcode,
    required String internalCode,
    required String? description,
    required int categoryId,
    required int? subcategoryId,
    required double? weightValue,
    required String? weightUnit,
    required double? sizeValue,
    required String? sizeUnit,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        UPDATE catalog_products
        SET name_ar=@nameAr, name_en=@nameEn, barcode=@barcode,
            internal_code=@internalCode, description=@description,
            category_id=@categoryId, subcategory_id=@subcategoryId,
            weight_value=@weightValue, weight_unit=@weightUnit,
            size_value=@sizeValue, size_unit=@sizeUnit, updated_at=now()
        WHERE product_id=@productId
        RETURNING product_id, is_visible
      '''),
      parameters: {
        'productId': productId,
        'nameAr': nameAr,
        'nameEn': nameEn,
        'barcode': barcode,
        'internalCode': internalCode,
        'description': description,
        'categoryId': categoryId,
        'subcategoryId': subcategoryId,
        'weightValue': weightValue,
        'weightUnit': weightUnit,
        'sizeValue': sizeValue,
        'sizeUnit': sizeUnit,
      },
    );
    if (rows.isEmpty) return null;
    return CatalogProductRecord(
      productId: productId,
      nameAr: nameAr,
      nameEn: nameEn,
      barcode: barcode,
      internalCode: internalCode,
      description: description,
      categoryId: categoryId,
      subcategoryId: subcategoryId,
      weightValue: weightValue,
      weightUnit: weightUnit,
      sizeValue: sizeValue,
      sizeUnit: sizeUnit,
      isVisible: rows.single[1] as bool,
    );
  }

  Future<bool> deleteProduct(int productId) async {
    final rows = await _connection.execute(
      Sql.named('''
        DELETE FROM catalog_products WHERE product_id=@productId
        RETURNING product_id
      '''),
      parameters: {'productId': productId},
    );
    return rows.isNotEmpty;
  }

  Future<bool> setProductVisibility(int productId, bool isVisible) async {
    final rows = await _connection.execute(
      Sql.named('''
        UPDATE catalog_products SET is_visible=@isVisible, updated_at=now()
        WHERE product_id=@productId RETURNING product_id
      '''),
      parameters: {'productId': productId, 'isVisible': isVisible},
    );
    return rows.isNotEmpty;
  }

  Future<bool> productIsVisible(int productId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT is_visible FROM catalog_products WHERE product_id=@productId
      '''),
      parameters: {'productId': productId},
    );
    return rows.isNotEmpty && rows.single[0] as bool;
  }

  ProductCategoryRecord _categoryFromRow(ResultRow row) =>
      ProductCategoryRecord(
        categoryId: row[0] as int,
        parentCategoryId: row[1] as int?,
        nameAr: row[2] as String,
        nameEn: row[3] as String,
      );

  CatalogProductRecord _productFromRow(ResultRow row) => CatalogProductRecord(
    productId: row[0] as int,
    nameAr: row[1] as String,
    nameEn: row[2] as String,
    barcode: row[3] as String,
    internalCode: row[4] as String,
    description: row[5] as String?,
    categoryId: row[6] as int,
    subcategoryId: row[7] as int?,
    weightValue: _numeric(row[8]),
    weightUnit: row[9] as String?,
    sizeValue: _numeric(row[10]),
    sizeUnit: row[11] as String?,
    isVisible: row[12] as bool,
  );

  double? _numeric(Object? value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    if (value is String) {
      final parsed = double.tryParse(value);
      if (parsed != null && parsed.isFinite) return parsed;
    }
    throw const FormatException(
      'PostgreSQL returned an invalid catalog number.',
    );
  }
}
