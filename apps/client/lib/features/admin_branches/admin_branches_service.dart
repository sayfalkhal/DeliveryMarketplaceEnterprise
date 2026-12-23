import 'package:delivery_marketplace_client/core/network/api_client.dart';

final class BranchStoreSummary {
  const BranchStoreSummary({
    required this.storeId,
    required this.nameAr,
    required this.nameEn,
  });

  final int storeId;
  final String nameAr;
  final String nameEn;

  factory BranchStoreSummary.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['storeId'] is! int ||
        value['nameAr'] is! String ||
        value['nameEn'] is! String) {
      throw const ApiProtocolException();
    }
    return BranchStoreSummary(
      storeId: value['storeId'] as int,
      nameAr: value['nameAr'] as String,
      nameEn: value['nameEn'] as String,
    );
  }

  String localizedName(String languageCode) =>
      languageCode == 'ar' ? nameAr : nameEn;
}

final class AdminBranchSummary {
  const AdminBranchSummary({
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

  factory AdminBranchSummary.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['branchId'] is! int ||
        value['storeId'] is! int ||
        value['address'] is! String ||
        !_isNumber(value['latitude']) ||
        !_isNumber(value['longitude']) ||
        value['phone'] is! String ||
        value['openingHours'] is! String ||
        value['deliveryZone'] is! String ||
        value['isVisible'] is! bool) {
      throw const ApiProtocolException();
    }
    return AdminBranchSummary(
      branchId: value['branchId'] as int,
      storeId: value['storeId'] as int,
      address: value['address'] as String,
      latitude: (value['latitude'] as num).toDouble(),
      longitude: (value['longitude'] as num).toDouble(),
      phone: value['phone'] as String,
      openingHours: value['openingHours'] as String,
      deliveryZone: value['deliveryZone'] as String,
      isVisible: value['isVisible'] as bool,
    );
  }

  static bool _isNumber(Object? value) => value is num && value.isFinite;
}

/// Authenticated branch CRUD scoped to a selected store.
final class AdminBranchesService {
  const AdminBranchesService(this._apiClient);

  final ApiClient _apiClient;

  Future<List<BranchStoreSummary>> listStores() async {
    final response = await _apiClient.getJson(
      '/api/admin/stores',
      authenticated: true,
    );
    final rows = response['stores'];
    if (rows is! List) throw const ApiProtocolException();
    return rows.map(BranchStoreSummary.fromJson).toList(growable: false);
  }

  Future<List<AdminBranchSummary>> listBranches(int storeId) async {
    if (storeId <= 0) throw const ApiProtocolException();
    final response = await _apiClient.getJson(
      '/api/admin/stores/$storeId/branches',
      authenticated: true,
    );
    final rows = response['branches'];
    if (rows is! List) throw const ApiProtocolException();
    final branches = rows
        .map(AdminBranchSummary.fromJson)
        .toList(growable: false);
    if (branches.any((branch) => branch.storeId != storeId)) {
      throw const ApiProtocolException();
    }
    return branches;
  }

  Future<AdminBranchSummary> createBranch({
    required int storeId,
    required String address,
    required double latitude,
    required double longitude,
    required String phone,
    required String openingHours,
    required String deliveryZone,
    required bool isVisible,
  }) => _writeBranch(
    branchId: null,
    storeId: storeId,
    address: address,
    latitude: latitude,
    longitude: longitude,
    phone: phone,
    openingHours: openingHours,
    deliveryZone: deliveryZone,
    isVisible: isVisible,
  );

  Future<AdminBranchSummary> updateBranch({
    required int branchId,
    required int storeId,
    required String address,
    required double latitude,
    required double longitude,
    required String phone,
    required String openingHours,
    required String deliveryZone,
    required bool isVisible,
  }) => _writeBranch(
    branchId: branchId,
    storeId: storeId,
    address: address,
    latitude: latitude,
    longitude: longitude,
    phone: phone,
    openingHours: openingHours,
    deliveryZone: deliveryZone,
    isVisible: isVisible,
  );

  Future<void> deleteBranch(int branchId) async {
    if (branchId <= 0) throw const ApiProtocolException();
    await _apiClient.deleteJson(
      '/api/admin/branches/$branchId',
      authenticated: true,
    );
  }

  Future<AdminBranchSummary> _writeBranch({
    required int? branchId,
    required int storeId,
    required String address,
    required double latitude,
    required double longitude,
    required String phone,
    required String openingHours,
    required String deliveryZone,
    required bool isVisible,
  }) async {
    if (storeId <= 0 ||
        (branchId != null && branchId <= 0) ||
        address.trim().isEmpty ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      throw const ApiProtocolException();
    }
    final body = <String, Object?>{
      'address': address.trim(),
      'latitude': latitude,
      'longitude': longitude,
      'phone': phone.trim(),
      'openingHours': openingHours.trim(),
      'deliveryZone': deliveryZone.trim(),
      'isVisible': isVisible,
    };
    final response = branchId == null
        ? await _apiClient.postJson(
            '/api/admin/stores/$storeId/branches',
            body,
            authenticated: true,
          )
        : await _apiClient.putJson(
            '/api/admin/branches/$branchId',
            body,
            authenticated: true,
          );
    final branch = AdminBranchSummary.fromJson(response['branch']);
    if (branch.storeId != storeId) throw const ApiProtocolException();
    return branch;
  }
}
