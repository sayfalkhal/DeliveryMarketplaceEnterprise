class CustomerDeliveryDestination {
  const CustomerDeliveryDestination({
    required this.deliveryRegionKey,
    required this.latitude,
    required this.longitude,
  });

  final String deliveryRegionKey;
  final double? latitude;
  final double? longitude;

  bool get hasCoordinates => latitude != null && longitude != null;
}

class CustomerStoreDiscoveryRecord {
  const CustomerStoreDiscoveryRecord({
    required this.storeId,
    required this.nameAr,
    required this.nameEn,
    required this.branchId,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.deliveryZone,
  });

  final int storeId;
  final String nameAr;
  final String nameEn;
  final int branchId;
  final String address;
  final double? latitude;
  final double? longitude;
  final String deliveryZone;
}

class CustomerNearbyBranch {
  const CustomerNearbyBranch({
    required this.branchId,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.deliveryZone,
    required this.approximateDistanceMeters,
  });

  final int branchId;
  final String address;
  final double? latitude;
  final double? longitude;
  final String deliveryZone;
  final int? approximateDistanceMeters;

  Map<String, Object?> toJson() => {
    'branchId': branchId,
    'address': address,
    'latitude': latitude,
    'longitude': longitude,
    'deliveryZone': deliveryZone,
    if (approximateDistanceMeters != null)
      'approximateDistanceMeters': approximateDistanceMeters,
  };
}

class CustomerNearbyStore {
  const CustomerNearbyStore({
    required this.storeId,
    required this.nameAr,
    required this.nameEn,
    required this.branches,
  });

  final int storeId;
  final String nameAr;
  final String nameEn;
  final List<CustomerNearbyBranch> branches;

  int? get nearestApproximateDistanceMeters {
    final measured = branches
        .map((branch) => branch.approximateDistanceMeters)
        .whereType<int>();
    if (measured.isEmpty) return null;
    return measured.reduce((left, right) => left < right ? left : right);
  }

  Map<String, Object?> toJson() => {
    'storeId': storeId,
    'nameAr': nameAr,
    'nameEn': nameEn,
    'branches': [for (final branch in branches) branch.toJson()],
  };
}

class CustomerNearbyStoresResult {
  const CustomerNearbyStoresResult({required this.stores});

  final List<CustomerNearbyStore> stores;

  Map<String, Object?> toJson() => {
    'stores': [for (final store in stores) store.toJson()],
  };
}

class CustomerNearbyAddressNotFoundException implements Exception {
  const CustomerNearbyAddressNotFoundException();
}

class CustomerNearbyStoresValidationException implements Exception {
  const CustomerNearbyStoresValidationException();
}
