import 'package:delivery_marketplace_api/catalog/branch_items/branch_item.dart';

class CatalogImportRow {
  const CatalogImportRow({
    required this.rowNumber,
    required this.barcode,
    required this.nameAr,
    required this.nameEn,
    required this.categoryId,
    required this.branchId,
    required this.internalCode,
    required this.description,
    required this.subcategoryId,
    required this.prices,
  });

  final int rowNumber;
  final String barcode;
  final String nameAr;
  final String nameEn;
  final int categoryId;
  final int branchId;
  final String? internalCode;
  final String? description;
  final int? subcategoryId;
  final List<BranchItemPrice> prices;
}

class CatalogImportRowError {
  const CatalogImportRowError({
    required this.rowNumber,
    required this.field,
    required this.code,
  });

  final int rowNumber;
  final String field;
  final String code;
}

class CatalogImportPreview {
  const CatalogImportPreview({
    required this.totalRows,
    required this.validRows,
    required this.rows,
    required this.errors,
  });

  final int totalRows;
  final int validRows;
  final List<CatalogImportRow> rows;
  final List<CatalogImportRowError> errors;
}

class CatalogImportResult {
  const CatalogImportResult({
    required this.createdProducts,
    required this.createdBranchItems,
    required this.importReference,
  });

  final int createdProducts;
  final int createdBranchItems;
  final String importReference;
}
