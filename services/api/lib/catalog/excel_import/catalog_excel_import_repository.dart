import 'package:postgres/postgres.dart';

import 'catalog_import.dart';

class CatalogExcelImportRepository {
  CatalogExcelImportRepository(this._connection);

  final Connection _connection;

  Future<List<CatalogImportRowError>> validateReferences(
    List<CatalogImportRow> rows,
  ) async {
    final errors = <CatalogImportRowError>[];
    for (final row in rows) {
      if (!await _branchExists(_connection, row.branchId)) {
        errors.add(_error(row.rowNumber, 'branch_id', 'branch_not_found'));
      }
      final categoryRows = await _connection.execute(
        Sql.named('''
          SELECT parent_category_id FROM catalog_categories
          WHERE category_id=@categoryId
        '''),
        parameters: {'categoryId': row.categoryId},
      );
      if (categoryRows.isEmpty || categoryRows.single[0] != null) {
        errors.add(_error(row.rowNumber, 'category_id', 'category_not_found'));
      }
      if (row.subcategoryId != null) {
        final subcategoryRows = await _connection.execute(
          Sql.named('''
            SELECT parent_category_id FROM catalog_categories
            WHERE category_id=@subcategoryId
          '''),
          parameters: {'subcategoryId': row.subcategoryId},
        );
        if (subcategoryRows.isEmpty ||
            subcategoryRows.single[0] != row.categoryId) {
          errors.add(
            _error(row.rowNumber, 'subcategory_id', 'subcategory_mismatch'),
          );
        }
      }
      final existingBarcode = await _connection.execute(
        Sql.named(
          'SELECT product_id FROM catalog_products WHERE barcode=@barcode',
        ),
        parameters: {'barcode': row.barcode},
      );
      if (existingBarcode.isNotEmpty) {
        errors.add(_error(row.rowNumber, 'barcode', 'barcode_exists'));
      }
      final internalCode = row.internalCode ?? row.barcode;
      final existingCode = await _connection.execute(
        Sql.named('''
          SELECT product_id FROM catalog_products WHERE internal_code=@internalCode
        '''),
        parameters: {'internalCode': internalCode},
      );
      if (existingCode.isNotEmpty) {
        errors.add(
          _error(row.rowNumber, 'internal_code', 'internal_code_exists'),
        );
      }
    }
    return errors;
  }

  Future<CatalogImportCommitAttempt> commit({
    required List<CatalogImportRow> rows,
    required int actorAccountId,
    required String importReference,
    required int totalRows,
  }) async => _connection.runTx((transaction) async {
    final errors = await _validateReferencesInTransaction(transaction, rows);
    if (errors.isNotEmpty) {
      return CatalogImportCommitAttempt(
        errors: errors,
        createdProducts: 0,
        createdBranchItems: 0,
      );
    }
    final products = <String, int>{};
    for (final row in rows) {
      var productId = products[row.barcode];
      if (productId == null) {
        final internalCode = row.internalCode ?? row.barcode;
        final productRows = await transaction.execute(
          Sql.named('''
            INSERT INTO catalog_products (
              name_ar, name_en, barcode, internal_code, description,
              category_id, subcategory_id
            ) VALUES (
              @nameAr, @nameEn, @barcode, @internalCode, @description,
              @categoryId, @subcategoryId
            ) RETURNING product_id
          '''),
          parameters: {
            'nameAr': row.nameAr,
            'nameEn': row.nameEn,
            'barcode': row.barcode,
            'internalCode': internalCode,
            'description': row.description,
            'categoryId': row.categoryId,
            'subcategoryId': row.subcategoryId,
          },
        );
        productId = productRows.single[0] as int;
        products[row.barcode] = productId;
      }
      await transaction.execute(
        Sql.named('''
          INSERT INTO branch_items (branch_id, product_id, is_available)
          VALUES (@branchId, @productId, FALSE)
        '''),
        parameters: {'branchId': row.branchId, 'productId': productId},
      );
      for (final price in row.prices) {
        await transaction.execute(
          Sql.named('''
            INSERT INTO branch_item_prices
              (branch_id, product_id, currency, original_minor, discounted_minor)
            VALUES (@branchId, @productId, @currency, @originalMinor, @discountedMinor)
          '''),
          parameters: {
            'branchId': row.branchId,
            'productId': productId,
            'currency': price.currency.name,
            'originalMinor': price.originalMinor,
            'discountedMinor': price.discountedMinor,
          },
        );
        await transaction.execute(
          Sql.named('''
            INSERT INTO branch_item_price_history (
              branch_id, product_id, currency, old_original_minor,
              old_discounted_minor, new_original_minor, new_discounted_minor,
              actor_account_id, change_reference
            ) VALUES (
              @branchId, @productId, @currency, NULL, NULL,
              @newOriginalMinor, @newDiscountedMinor, @actorAccountId,
              @changeReference
            )
          '''),
          parameters: {
            'branchId': row.branchId,
            'productId': productId,
            'currency': price.currency.name,
            'newOriginalMinor': price.originalMinor,
            'newDiscountedMinor': price.discountedMinor,
            'actorAccountId': actorAccountId,
            'changeReference': importReference,
          },
        );
      }
    }
    return CatalogImportCommitAttempt(
      errors: const [],
      createdProducts: products.length,
      createdBranchItems: rows.length,
    );
  });

  Future<List<CatalogImportRowError>> _validateReferencesInTransaction(
    TxSession transaction,
    List<CatalogImportRow> rows,
  ) async {
    final errors = <CatalogImportRowError>[];
    final seenBarcodes = <String, CatalogImportRow>{};
    final seenBranches = <String, Set<int>>{};
    final groupedAttributes = <String, CatalogImportRow>{};
    final seenInternalCodes = <String, CatalogImportRow>{};
    for (final row in rows) {
      if (!await _branchExists(transaction, row.branchId)) {
        errors.add(_error(row.rowNumber, 'branch_id', 'branch_not_found'));
      }
      final categoryRows = await transaction.execute(
        Sql.named('''
          SELECT parent_category_id FROM catalog_categories
          WHERE category_id=@categoryId FOR KEY SHARE
        '''),
        parameters: {'categoryId': row.categoryId},
      );
      if (categoryRows.isEmpty || categoryRows.single[0] != null) {
        errors.add(_error(row.rowNumber, 'category_id', 'category_not_found'));
      }
      if (row.subcategoryId != null) {
        final subRows = await transaction.execute(
          Sql.named('''
            SELECT parent_category_id FROM catalog_categories
            WHERE category_id=@subcategoryId FOR KEY SHARE
          '''),
          parameters: {'subcategoryId': row.subcategoryId},
        );
        if (subRows.isEmpty || subRows.single[0] != row.categoryId) {
          errors.add(
            _error(row.rowNumber, 'subcategory_id', 'subcategory_mismatch'),
          );
        }
      }
      final existing = await transaction.execute(
        Sql.named('''
          SELECT product_id FROM catalog_products WHERE barcode=@barcode
        '''),
        parameters: {'barcode': row.barcode},
      );
      if (existing.isNotEmpty) {
        errors.add(_error(row.rowNumber, 'barcode', 'barcode_exists'));
      }
      final previous = seenBarcodes[row.barcode];
      if (previous != null) {
        final branches = seenBranches[row.barcode]!;
        if (!branches.add(row.branchId)) {
          errors.add(
            _error(row.rowNumber, 'barcode', 'duplicate_barcode_branch'),
          );
        }
        final first = groupedAttributes[row.barcode]!;
        if (!_sameProductAttributes(first, row)) {
          errors.add(
            _error(row.rowNumber, 'barcode', 'product_attributes_mismatch'),
          );
        }
      } else {
        seenBarcodes[row.barcode] = row;
        seenBranches[row.barcode] = {row.branchId};
        groupedAttributes[row.barcode] = row;
      }
      final internalCode = row.internalCode ?? row.barcode;
      final codeOwner = seenInternalCodes[internalCode];
      if (codeOwner != null && codeOwner.barcode != row.barcode) {
        errors.add(
          _error(row.rowNumber, 'internal_code', 'duplicate_internal_code'),
        );
      } else {
        seenInternalCodes[internalCode] = row;
      }
      final existingCode = await transaction.execute(
        Sql.named('''
          SELECT product_id FROM catalog_products WHERE internal_code=@internalCode
        '''),
        parameters: {'internalCode': internalCode},
      );
      if (existingCode.isNotEmpty) {
        errors.add(
          _error(row.rowNumber, 'internal_code', 'internal_code_exists'),
        );
      }
    }
    return errors;
  }

  bool _sameProductAttributes(CatalogImportRow first, CatalogImportRow next) =>
      first.nameAr == next.nameAr &&
      first.nameEn == next.nameEn &&
      first.categoryId == next.categoryId &&
      first.subcategoryId == next.subcategoryId &&
      (first.internalCode ?? first.barcode) ==
          (next.internalCode ?? next.barcode) &&
      first.description == next.description;

  Future<bool> _branchExists(dynamic executor, int branchId) async {
    final rows = await executor.execute(
      Sql.named(
        'SELECT EXISTS (SELECT 1 FROM store_branches WHERE branch_id=@branchId)',
      ),
      parameters: {'branchId': branchId},
    );
    return rows.single[0] as bool;
  }

  CatalogImportRowError _error(int rowNumber, String field, String code) =>
      CatalogImportRowError(rowNumber: rowNumber, field: field, code: code);
}

class CatalogImportCommitAttempt {
  const CatalogImportCommitAttempt({
    required this.errors,
    required this.createdProducts,
    required this.createdBranchItems,
  });

  final List<CatalogImportRowError> errors;
  final int createdProducts;
  final int createdBranchItems;
}
