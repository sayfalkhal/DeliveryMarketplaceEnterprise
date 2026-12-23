enum ProductVariantKind { size, color, flavor }

class ProductVariantRecord {
  const ProductVariantRecord({
    required this.variantId,
    required this.productId,
    required this.kind,
    required this.nameAr,
    required this.nameEn,
  });

  final int variantId;
  final int productId;
  final ProductVariantKind kind;
  final String nameAr;
  final String nameEn;
}
