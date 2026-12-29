import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/features/customer_addresses/customer_addresses_service.dart';

final class CustomerNearbyBranch {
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
  final double? approximateDistanceMeters;

  factory CustomerNearbyBranch.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['branchId'] is! int ||
        value['address'] is! String ||
        (value['latitude'] != null && value['latitude'] is! num) ||
        (value['longitude'] != null && value['longitude'] is! num) ||
        value['deliveryZone'] is! String ||
        (value['approximateDistanceMeters'] != null &&
            value['approximateDistanceMeters'] is! num)) {
      throw const ApiProtocolException();
    }
    final latitude = (value['latitude'] as num?)?.toDouble();
    final longitude = (value['longitude'] as num?)?.toDouble();
    final distance = (value['approximateDistanceMeters'] as num?)?.toDouble();
    if ((latitude == null) != (longitude == null) ||
        (latitude != null &&
            (!latitude.isFinite || latitude < -90 || latitude > 90)) ||
        (longitude != null &&
            (!longitude.isFinite || longitude < -180 || longitude > 180)) ||
        (distance != null && (!distance.isFinite || distance < 0))) {
      throw const ApiProtocolException();
    }
    return CustomerNearbyBranch(
      branchId: value['branchId'] as int,
      address: value['address'] as String,
      latitude: latitude,
      longitude: longitude,
      deliveryZone: value['deliveryZone'] as String,
      approximateDistanceMeters: distance,
    );
  }
}

final class CustomerNearbyStore {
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

  String localizedName(String languageCode) =>
      languageCode == 'ar' ? nameAr : nameEn;

  factory CustomerNearbyStore.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['storeId'] is! int ||
        value['nameAr'] is! String ||
        value['nameEn'] is! String ||
        value['branches'] is! List) {
      throw const ApiProtocolException();
    }
    final branches = (value['branches'] as List)
        .map(CustomerNearbyBranch.fromJson)
        .toList(growable: false);
    if (branches.isEmpty ||
        branches.map((branch) => branch.branchId).toSet().length !=
            branches.length) {
      throw const ApiProtocolException();
    }
    return CustomerNearbyStore(
      storeId: value['storeId'] as int,
      nameAr: value['nameAr'] as String,
      nameEn: value['nameEn'] as String,
      branches: branches,
    );
  }
}

abstract interface class CustomerNearbyGateway {
  Future<List<CustomerAddress>> listOwnAddresses();

  Future<List<CustomerNearbyStore>> listNearbyStores(int customerAddressId);
}

final class CustomerNearbyService implements CustomerNearbyGateway {
  const CustomerNearbyService(this._apiClient);

  final ApiClient _apiClient;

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
  Future<List<CustomerNearbyStore>> listNearbyStores(
    int customerAddressId,
  ) async {
    if (customerAddressId <= 0) throw const ApiProtocolException();
    final response = await _apiClient.getJson(
      '/api/customer/stores/nearby?customerAddressId=$customerAddressId',
      authenticated: true,
    );
    final rows = response['stores'];
    if (rows is! List) throw const ApiProtocolException();
    final stores = rows
        .map(CustomerNearbyStore.fromJson)
        .toList(growable: false);
    if (stores.map((store) => store.storeId).toSet().length != stores.length) {
      throw const ApiProtocolException();
    }
    final branchIds = stores
        .expand((store) => store.branches)
        .map((branch) => branch.branchId);
    if (branchIds.toSet().length != branchIds.length) {
      throw const ApiProtocolException();
    }
    return stores;
  }
}
