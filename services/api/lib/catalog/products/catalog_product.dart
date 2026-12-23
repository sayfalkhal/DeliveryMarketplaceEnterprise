class ProductCategoryRecord {
  const ProductCategoryRecord({
    required this.categoryId,
    required this.parentCategoryId,
    required this.nameAr,
    required this.nameEn,
  });

  final int categoryId;
  final int? parentCategoryId;
  final String nameAr;
  final String nameEn;
}

class CatalogProductRecord {
  const CatalogProductRecord({
    required this.productId,
    required this.nameAr,
    required this.nameEn,
    required this.barcode,
    required this.internalCode,
    required this.description,
    required this.categoryId,
    required this.subcategoryId,
    required this.weightValue,
    required this.weightUnit,
    required this.sizeValue,
    required this.sizeUnit,
    required this.isVisible,
  });

  final int productId;
  final String nameAr;
  final String nameEn;
  final String barcode;
  final String internalCode;
  final String? description;
  final int categoryId;
  final int? subcategoryId;
  final double? weightValue;
  final String? weightUnit;
  final double? sizeValue;
  final String? sizeUnit;
  final bool isVisible;
}
