import 'package:delivery_marketplace_client/core/network/api_client.dart';

/// Calls the existing versioned FX, delivery fee and merchant agreement APIs.
/// Terms are passed through only after the screen has collected explicit input.
final class AdminPricingService {
  const AdminPricingService(this._apiClient);

  final ApiClient _apiClient;

  Future<List<Map<String, dynamic>>> listFxVersions() =>
      _listVersions('/api/admin/pricing/fx/versions');

  Future<List<Map<String, dynamic>>> listFeeVersions() =>
      _listVersions('/api/admin/pricing/fees/versions');

  Future<List<Map<String, dynamic>>> listAgreementVersions() =>
      _listVersions('/api/admin/pricing/merchant-agreements/versions');

  Future<List<Map<String, dynamic>>> listSubscriptionVersions({
    required int storeId,
  }) async {
    if (storeId <= 0) throw const ApiProtocolException();
    final response = await _apiClient.getJson(
      '/api/admin/pricing/merchant-agreements/subscriptions/versions?storeId=$storeId',
      authenticated: true,
    );
    return _versions(response);
  }

  Future<Map<String, dynamic>> createFxDraft(Map<String, Object?> terms) =>
      _writeDraft('/api/admin/pricing/fx/versions', terms);

  Future<Map<String, dynamic>> createFeeDraft(Map<String, Object?> terms) =>
      _writeDraft('/api/admin/pricing/fees/versions', terms);

  Future<Map<String, dynamic>> createAgreementDraft(
    Map<String, Object?> terms,
  ) => _writeDraft('/api/admin/pricing/merchant-agreements/versions', terms);

  Future<Map<String, dynamic>> createSubscriptionDraft(
    Map<String, Object?> terms,
  ) => _writeDraft(
    '/api/admin/pricing/merchant-agreements/subscriptions/versions',
    terms,
  );

  Future<Map<String, dynamic>> requestFxApproval(int versionId) =>
      _requestApproval('/api/admin/pricing/fx/versions/$versionId/approval');

  Future<Map<String, dynamic>> requestFeeApproval(int versionId) =>
      _requestApproval('/api/admin/pricing/fees/versions/$versionId/approval');

  Future<Map<String, dynamic>> requestAgreementApproval(int versionId) =>
      _requestApproval(
        '/api/admin/pricing/merchant-agreements/versions/$versionId/approval',
      );

  Future<Map<String, dynamic>> requestSubscriptionApproval(
    int versionId,
  ) => _requestApproval(
    '/api/admin/pricing/merchant-agreements/subscriptions/versions/$versionId/approval',
  );

  Future<Map<String, dynamic>> _writeDraft(
    String path,
    Map<String, Object?> terms,
  ) async {
    if (terms.isEmpty) throw const ApiProtocolException();
    final response = await _apiClient.postJson(
      path,
      terms,
      authenticated: true,
    );
    final version = response['version'];
    if (version is! Map<String, dynamic>) throw const ApiProtocolException();
    return version;
  }

  Future<Map<String, dynamic>> _requestApproval(String path) async {
    final response = await _apiClient.postJson(
      path,
      const {},
      authenticated: true,
    );
    final version = response['version'];
    if (version is! Map<String, dynamic>) throw const ApiProtocolException();
    return version;
  }

  Future<List<Map<String, dynamic>>> _listVersions(String path) async {
    final response = await _apiClient.getJson(path, authenticated: true);
    return _versions(response);
  }

  List<Map<String, dynamic>> _versions(Map<String, dynamic> response) {
    final versions = response['versions'];
    if (versions is! List || versions.any((value) => value is! Map)) {
      throw const ApiProtocolException();
    }
    return versions
        .map((value) => Map<String, dynamic>.from(value as Map))
        .toList(growable: false);
  }
}
