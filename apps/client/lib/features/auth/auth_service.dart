import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';

final class CustomerOtpChallenge {
  const CustomerOtpChallenge({
    required this.challengeId,
    required this.expiresAt,
  });

  final int challengeId;
  final DateTime expiresAt;
}

/// Coordinates the approved customer OTP and employee password login flows.
final class AuthService {
  const AuthService({required this.apiClient, required this.tokenStore});

  final ApiClient apiClient;
  final SessionTokenStore tokenStore;

  Future<CustomerOtpChallenge> requestCustomerOtp(String phoneNumber) async {
    final response = await apiClient.postJson('/api/auth/request-otp', {
      'phoneNumber': phoneNumber,
    });
    final challengeId = response['challengeId'];
    final expiresAt = response['expiresAt'];
    if (challengeId is! int || expiresAt is! String) {
      throw const ApiProtocolException();
    }
    return CustomerOtpChallenge(
      challengeId: challengeId,
      expiresAt: _parseTimestamp(expiresAt),
    );
  }

  Future<StoredSessionToken> verifyCustomerOtp({
    required int challengeId,
    required String code,
  }) async {
    final response = await apiClient.postJson('/api/auth/verify', {
      'challengeId': challengeId,
      'code': code,
    });
    return _saveSession(response, SessionPrincipalKind.customer);
  }

  Future<StoredSessionToken> loginEmployee({
    required String username,
    required String password,
  }) async {
    final response = await apiClient.postJson('/api/admin/auth/login', {
      'username': username,
      'password': password,
    });
    return _saveSession(response, SessionPrincipalKind.employee);
  }

  Future<StoredSessionToken> _saveSession(
    Map<String, dynamic> response,
    SessionPrincipalKind principalKind,
  ) async {
    final token = response['token'];
    final sessionId = response['sessionId'];
    final expiresAt = response['expiresAt'];
    if (token is! String ||
        token.trim().isEmpty ||
        sessionId is! int ||
        sessionId <= 0 ||
        expiresAt is! String) {
      throw const ApiProtocolException();
    }
    final expiry = _parseTimestamp(expiresAt);
    if (!expiry.isAfter(DateTime.now().toUtc())) {
      throw const ApiProtocolException();
    }
    final session = StoredSessionToken(
      token: token,
      sessionId: sessionId,
      expiresAt: expiry,
      principalKind: principalKind,
    );
    await tokenStore.write(session);
    return session;
  }

  DateTime _parseTimestamp(String value) {
    final parsed = DateTime.tryParse(value);
    if (parsed == null) throw const ApiProtocolException();
    return parsed.toUtc();
  }
}
