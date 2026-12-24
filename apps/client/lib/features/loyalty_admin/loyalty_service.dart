import 'package:delivery_marketplace_client/core/network/api_client.dart';

final class LoyaltyAdminService {
  const LoyaltyAdminService(this.apiClient);
  final ApiClient apiClient;
  static const _base = '/api/admin/loyalty/programs';

  Future<List<Map<String, dynamic>>> listPrograms() async => _objects(
    (await apiClient.getJson(_base, authenticated: true))['programs'],
  );

  Future<Map<String, dynamic>> createProgram(
    Map<String, Object?> configuration,
  ) async => _object(
    (await apiClient.postJson(_base, {
      'configuration': configuration,
    }, authenticated: true))['program'],
  );

  Future<Map<String, dynamic>> setEnabled(int id, bool enabled) async =>
      _object(
        (await apiClient.patchJson('$_base/$id', {
          'enabled': enabled,
        }, authenticated: true))['program'],
      );

  Future<Map<String, dynamic>> ownBalance() async => _object(
    (await apiClient.getJson(
      '/api/loyalty/me',
      authenticated: true,
    ))['balance'],
  );

  Future<List<Map<String, dynamic>>> ownEntries() async => _objects(
    (await apiClient.getJson(
      '/api/loyalty/me/entries?limit=50',
      authenticated: true,
    ))['entries'],
  );
}

List<Map<String, dynamic>> _objects(Object? value) => value is List
    ? value.whereType<Map<String, dynamic>>().toList(growable: false)
    : throw const ApiProtocolException();
Map<String, dynamic> _object(Object? value) =>
    value is Map<String, dynamic> ? value : throw const ApiProtocolException();
