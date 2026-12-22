class StoreBranch {
  const StoreBranch({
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
