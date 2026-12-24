import 'package:delivery_marketplace_client/core/network/api_client.dart';

final class CustomerAddress {
  const CustomerAddress({
    required this.addressId,
    required this.label,
    required this.addressText,
    required this.latitude,
    required this.longitude,
    required this.locationSource,
    required this.deliveryRegionKey,
    required this.createdAt,
    required this.updatedAt,
  });

  final int addressId;
  final String label;
  final String addressText;
  final double? latitude;
  final double? longitude;
  final String locationSource;
  final String deliveryRegionKey;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory CustomerAddress.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['addressId'] is! int ||
        value['label'] is! String ||
        value['addressText'] is! String ||
        (value['latitude'] != null && value['latitude'] is! num) ||
        (value['longitude'] != null && value['longitude'] is! num) ||
        value['locationSource'] is! String ||
        value['deliveryRegionKey'] is! String ||
        value['createdAt'] is! String ||
        value['updatedAt'] is! String) {
      throw const ApiProtocolException();
    }
    final latitude = (value['latitude'] as num?)?.toDouble();
    final longitude = (value['longitude'] as num?)?.toDouble();
    if ((latitude == null) != (longitude == null) ||
        (latitude != null &&
            (!latitude.isFinite || latitude < -90 || latitude > 90)) ||
        (longitude != null &&
            (!longitude.isFinite || longitude < -180 || longitude > 180)) ||
        !const {'manual', 'device'}.contains(value['locationSource'])) {
      throw const ApiProtocolException();
    }
    if ((value['deliveryRegionKey'] as String).trim().isEmpty) {
      throw const ApiProtocolException();
    }
    final createdAt = DateTime.tryParse(value['createdAt'] as String);
    final updatedAt = DateTime.tryParse(value['updatedAt'] as String);
    if (createdAt == null || updatedAt == null) {
      throw const ApiProtocolException();
    }
    return CustomerAddress(
      addressId: value['addressId'] as int,
      label: value['label'] as String,
      addressText: value['addressText'] as String,
      latitude: latitude,
      longitude: longitude,
      locationSource: value['locationSource'] as String,
      deliveryRegionKey: value['deliveryRegionKey'] as String,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }
}

abstract interface class CustomerAddressesGateway {
  Future<List<String>> listDeliveryRegions();

  Future<List<CustomerAddress>> listOwnAddresses();

  Future<CustomerAddress> createAddress({
    required String label,
    required String addressText,
    required double? latitude,
    required double? longitude,
    required String locationSource,
    required String deliveryRegionKey,
  });

  Future<CustomerAddress> updateAddress(
    int addressId, {
    required String label,
    required String addressText,
    required double? latitude,
    required double? longitude,
    required String locationSource,
    required String deliveryRegionKey,
  });

  Future<void> deleteAddress(int addressId);
}

final class CustomerAddressesService implements CustomerAddressesGateway {
  const CustomerAddressesService(this._apiClient);

  final ApiClient _apiClient;

  @override
  Future<List<String>> listDeliveryRegions() async {
    final response = await _apiClient.getJson(
      '/api/customer/addresses/regions',
      authenticated: true,
    );
    final rows = response['regions'];
    if (rows is! List || rows.any((value) => value is! String)) {
      throw const ApiProtocolException();
    }
    final regions = rows.cast<String>().toList(growable: false);
    if (regions.any((region) => region.trim().isEmpty) ||
        regions.toSet().length != regions.length) {
      throw const ApiProtocolException();
    }
    return regions;
  }

  @override
  Future<List<CustomerAddress>> listOwnAddresses() async {
    final response = await _apiClient.getJson(
      '/api/customer/addresses',
      authenticated: true,
    );
    final rows = response['addresses'];
    if (rows is! List) throw const ApiProtocolException();
    final addresses = rows
        .map(CustomerAddress.fromJson)
        .toList(growable: false);
    if (addresses.map((address) => address.addressId).toSet().length !=
        addresses.length) {
      throw const ApiProtocolException();
    }
    return addresses;
  }

  @override
  Future<CustomerAddress> createAddress({
    required String label,
    required String addressText,
    required double? latitude,
    required double? longitude,
    required String locationSource,
    required String deliveryRegionKey,
  }) async {
    final response = await _apiClient.postJson(
      '/api/customer/addresses',
      _payload(
        label: label,
        addressText: addressText,
        latitude: latitude,
        longitude: longitude,
        locationSource: locationSource,
        deliveryRegionKey: deliveryRegionKey,
      ),
      authenticated: true,
    );
    return CustomerAddress.fromJson(response['address']);
  }

  @override
  Future<CustomerAddress> updateAddress(
    int addressId, {
    required String label,
    required String addressText,
    required double? latitude,
    required double? longitude,
    required String locationSource,
    required String deliveryRegionKey,
  }) async {
    _validateId(addressId);
    final response = await _apiClient.patchJson(
      '/api/customer/addresses/$addressId',
      _payload(
        label: label,
        addressText: addressText,
        latitude: latitude,
        longitude: longitude,
        locationSource: locationSource,
        deliveryRegionKey: deliveryRegionKey,
      ),
      authenticated: true,
    );
    return CustomerAddress.fromJson(response['address']);
  }

  @override
  Future<void> deleteAddress(int addressId) async {
    _validateId(addressId);
    final response = await _apiClient.deleteJson(
      '/api/customer/addresses/$addressId',
      authenticated: true,
    );
    if (response['deleted'] != true) throw const ApiProtocolException();
  }

  Map<String, Object?> _payload({
    required String label,
    required String addressText,
    required double? latitude,
    required double? longitude,
    required String locationSource,
    required String deliveryRegionKey,
  }) => {
    'label': label.trim(),
    'addressText': addressText.trim(),
    'latitude': latitude,
    'longitude': longitude,
    'locationSource': locationSource,
    'deliveryRegionKey': deliveryRegionKey.trim(),
  };

  void _validateId(int addressId) {
    if (addressId <= 0) throw const ApiProtocolException();
  }
}
