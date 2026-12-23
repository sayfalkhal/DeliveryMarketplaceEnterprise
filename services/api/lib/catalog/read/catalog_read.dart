class PublicStoreCategory {
  const PublicStoreCategory({
    required this.categoryId,
    required this.nameAr,
    required this.nameEn,
  });

  final int categoryId;
  final String nameAr;
  final String nameEn;
}

class PublicStore {
  const PublicStore({
    required this.storeId,
    required this.nameAr,
    required this.nameEn,
    required this.status,
    required this.categories,
    required this.logoUrl,
    required this.coverUrl,
  });

  final int storeId;
  final String nameAr;
  final String nameEn;
  final String status;
  final List<PublicStoreCategory> categories;
  final String? logoUrl;
  final String? coverUrl;
}

class PublicStoreBranch {
  const PublicStoreBranch({
    required this.branchId,
    required this.storeId,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.phone,
    required this.openingHours,
    required this.deliveryZone,
    required this.isVisible,
  });

  final int branchId;
  final int storeId;
  final String address;
  final double latitude;
  final double longitude;
  final String phone;
  final String openingHours;
  final String deliveryZone;
  final bool isVisible;
}

class PublicProductPrice {
  const PublicProductPrice({
    required this.currency,
    required this.originalMinor,
    required this.discountedMinor,
  });

  final String currency;
  final int originalMinor;
  final int? discountedMinor;
}

class PublicProductImage {
  const PublicProductImage({
    required this.mediaId,
    required this.position,
    required this.isPrimary,
    required this.contentType,
    required this.sizeBytes,
    required this.url,
  });

  final int mediaId;
  final int position;
  final bool isPrimary;
  final String contentType;
  final int sizeBytes;
  final String url;
}

class PublicBranchProduct {
  const PublicBranchProduct({
    required this.productId,
    required this.nameAr,
    required this.nameEn,
    required this.description,
    required this.categoryId,
    required this.subcategoryId,
    required this.isAvailable,
    required this.prices,
    required this.media,
  });

  final int productId;
  final String nameAr;
  final String nameEn;
  final String? description;
  final int categoryId;
  final int? subcategoryId;
  final bool isAvailable;
  final List<PublicProductPrice> prices;
  final List<PublicProductImage> media;
}
