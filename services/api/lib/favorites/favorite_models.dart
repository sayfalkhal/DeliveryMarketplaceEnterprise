enum FavoriteItemType { store, product }

final class CustomerFavorite {
  const CustomerFavorite({
    required this.favoriteId,
    required this.itemType,
    required this.storeId,
    required this.productId,
    required this.nameAr,
    required this.nameEn,
    required this.createdAt,
  });

  final int favoriteId;
  final FavoriteItemType itemType;
  final int? storeId;
  final int? productId;
  final String nameAr;
  final String nameEn;
  final DateTime createdAt;

  Map<String, Object?> toJson() => {
    'favoriteId': favoriteId,
    'itemType': itemType.name,
    'storeId': storeId,
    'productId': productId,
    'nameAr': nameAr,
    'nameEn': nameEn,
    'createdAt': createdAt.toUtc().toIso8601String(),
  };
}

final class FavoriteAuthorizationException implements Exception {
  const FavoriteAuthorizationException();
}

final class FavoriteNotFoundException implements Exception {
  const FavoriteNotFoundException();
}

final class FavoriteConflictException implements Exception {
  const FavoriteConflictException();
}

final class FavoriteValidationException implements Exception {
  const FavoriteValidationException();
}
