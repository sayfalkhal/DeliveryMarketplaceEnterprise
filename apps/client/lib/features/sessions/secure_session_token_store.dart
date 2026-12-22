import 'dart:convert';

import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

final class SecureSessionTokenStore implements SessionTokenStore {
  SecureSessionTokenStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _storageKey = 'delivery_marketplace.session.v1';

  final FlutterSecureStorage _storage;

  @override
  Future<StoredSessionToken?> read() async {
    final encoded = await _storage.read(key: _storageKey);
    if (encoded == null || encoded.isEmpty) return null;

    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! Map<String, dynamic>) return null;
      final token = decoded['token'];
      final sessionId = decoded['sessionId'];
      final expiresAt = decoded['expiresAt'];
      final principalKind = decoded['principalKind'];
      if (token is! String ||
          token.isEmpty ||
          sessionId is! int ||
          sessionId <= 0 ||
          expiresAt is! String ||
          principalKind is! String) {
        return null;
      }
      final parsedExpiry = DateTime.tryParse(expiresAt);
      final parsedPrincipalKind = switch (principalKind) {
        'customer' => SessionPrincipalKind.customer,
        'employee' => SessionPrincipalKind.employee,
        _ => null,
      };
      if (parsedExpiry == null || parsedPrincipalKind == null) return null;
      return StoredSessionToken(
        token: token,
        sessionId: sessionId,
        expiresAt: parsedExpiry.toUtc(),
        principalKind: parsedPrincipalKind,
      );
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> write(StoredSessionToken session) async {
    if (session.token.isEmpty || session.sessionId <= 0) {
      throw ArgumentError('A valid session is required.');
    }
    await _storage.write(
      key: _storageKey,
      value: jsonEncode({
        'token': session.token,
        'sessionId': session.sessionId,
        'expiresAt': session.expiresAt.toUtc().toIso8601String(),
        'principalKind': session.principalKind.name,
      }),
    );
  }

  @override
  Future<void> clear() => _storage.delete(key: _storageKey);
}
