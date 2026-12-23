enum StoreStatus { open, closed, suspended }

class StoreCategory {
  const StoreCategory({
    required this.categoryId,
    required this.nameAr,
    required this.nameEn,
  });

  final int categoryId;
  final String nameAr;
  final String nameEn;
}

class StoreRecord {
  const StoreRecord({
    required this.storeId,
    required this.nameAr,
    required this.nameEn,
    required this.status,
    required this.isVisible,
    required this.categories,
  });

  final int storeId;
  final String nameAr;
  final String nameEn;
  final StoreStatus status;
  final bool isVisible;
  final List<StoreCategory> categories;
}
