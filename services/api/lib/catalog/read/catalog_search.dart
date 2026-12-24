class PublicProductComparisonPrice {
  const PublicProductComparisonPrice({
    required this.currency,
    required this.originalMinor,
    required this.discountedMinor,
  });

  final String currency;
  final int originalMinor;
  final int? discountedMinor;
}

/// A product result in one visible and available branch. Price rows remain
/// separated by currency; this model does not rank or convert them.
class PublicProductSearchResult {
  const PublicProductSearchResult({
    required this.productId,
    required this.nameAr,
    required this.nameEn,
    required this.storeId,
    required this.storeNameAr,
    required this.storeNameEn,
    required this.branchId,
    required this.branchAddress,
    required this.isAvailable,
    required this.prices,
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
  final List<PublicProductComparisonPrice> prices;
}
