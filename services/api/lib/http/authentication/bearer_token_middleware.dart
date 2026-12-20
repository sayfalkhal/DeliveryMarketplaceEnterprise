import 'dart:io';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';

typedef SessionVerifier =
    Future<SessionClaims?> Function({
      required String token,
      String? deviceId,
    });

final class BearerTokenMiddleware {
  const BearerTokenMiddleware({required SessionVerifier verifySession})
    : _verifySession = verifySession;

  final SessionVerifier _verifySession;

  Future<SessionClaims?> authenticate(HttpRequest request) async {
    final token = _bearerToken(
      request.headers.value(HttpHeaders.authorizationHeader),
    );
    if (token == null) return null;

    return _verifySession(
      token: token,
      deviceId: request.headers.value('X-Device-Id'),
    );
  }

  String? _bearerToken(String? authorization) {
    if (authorization == null) return null;

    final parts = authorization.trim().split(RegExp(r'\s+'));
    if (parts.length != 2 ||
        parts[0].toLowerCase() != 'bearer' ||
        parts[1].isEmpty) {
      return null;
    }

    return parts[1];
  }
}
