enum CustomerAddressLocationSource { manual, device }

class CustomerAddress {
  const CustomerAddress({
    required this.addressId,
    required this.customerAccountId,
    required this.label,
    required this.addressText,
    required this.deliveryRegionKey,
    required this.latitude,
    required this.longitude,
    required this.locationSource,
    required this.createdAtUtc,
    required this.updatedAtUtc,
  });

  final int addressId;
  final int customerAccountId;
  final String label;
  final String addressText;
  final String deliveryRegionKey;
  final double? latitude;
  final double? longitude;
  final CustomerAddressLocationSource locationSource;
  final DateTime createdAtUtc;
  final DateTime updatedAtUtc;

  Map<String, Object?> toJson() => {
    'addressId': addressId,
    'label': label,
    'addressText': addressText,
    'deliveryRegionKey': deliveryRegionKey,
    'latitude': latitude,
    'longitude': longitude,
    'locationSource': locationSource.name,
    'createdAt': createdAtUtc.toIso8601String(),
    'updatedAt': updatedAtUtc.toIso8601String(),
  };
}

class CustomerAddressInput {
  const CustomerAddressInput({
    required this.label,
    required this.addressText,
    required this.deliveryRegionKey,
    required this.latitude,
    required this.longitude,
    required this.locationSource,
  });

  final String label;
  final String addressText;
  final String deliveryRegionKey;
  final double? latitude;
  final double? longitude;
  final CustomerAddressLocationSource locationSource;
}

class CustomerAddressValidationException implements Exception {
  const CustomerAddressValidationException();
}

class CustomerAddressNotFoundException implements Exception {
  const CustomerAddressNotFoundException();
}
