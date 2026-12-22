import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/features/authorizations/authorization_grant.dart';

final class AuthorizationService {
  const AuthorizationService(this._apiClient);

  final ApiClient _apiClient;

  Future<Set<AuthorizationGrant>> loadEffectiveGrants() async {
    final response = await _apiClient.getJson(
      '/api/admin/auth/permissions',
      authenticated: true,
    );
    final raw = response['permissions'];
    if (raw is! List) throw const ApiProtocolException();
    try {
      return raw.map(AuthorizationGrant.fromJson).toSet();
    } on FormatException {
      throw const ApiProtocolException();
    }
  }
}
