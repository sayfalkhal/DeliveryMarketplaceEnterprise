import 'package:delivery_marketplace_client/core/network/api_client.dart';

/// Thin client for the protected promotion-definition endpoints.
final class PromotionDefinitionsService {
  const PromotionDefinitionsService(this.apiClient);
  final ApiClient apiClient;

  Future<List<Map<String, dynamic>>> list() async {
    final result = await apiClient.getJson(
      '/api/admin/promotions/definitions/versions',
      authenticated: true,
    );
    return _objects(result['versions']);
  }

  Future<Map<String, dynamic>> create(Map<String, Object?> terms) async =>
      _object(
        (await apiClient.postJson(
          '/api/admin/promotions/definitions/versions',
          terms,
          authenticated: true,
        ))['version'],
      );

  Future<Map<String, dynamic>> append(
    int definitionId,
    Map<String, Object?> terms,
  ) async => _object(
    (await apiClient.postJson(
      '/api/admin/promotions/definitions/$definitionId/versions',
      terms,
      authenticated: true,
    ))['version'],
  );

  Future<Map<String, dynamic>> requestApproval(int versionId) async => _object(
    (await apiClient.postJson(
      '/api/admin/promotions/definitions/versions/$versionId/approval',
      const {},
      authenticated: true,
    ))['version'],
  );

  Future<Map<String, dynamic>> activate(int versionId, int approvalId) async =>
      _object(
        (await apiClient.postJson(
          '/api/admin/promotions/definitions/versions/$versionId/activate',
          {'approvalId': approvalId},
          authenticated: true,
        ))['version'],
      );
}

List<Map<String, dynamic>> _objects(Object? value) => value is List
    ? value.whereType<Map<String, dynamic>>().toList(growable: false)
    : throw const ApiProtocolException();

Map<String, dynamic> _object(Object? value) =>
    value is Map<String, dynamic> ? value : throw const ApiProtocolException();
