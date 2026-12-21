import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/auth/staff/employee_authentication_service.dart';

final class EmployeeAuthRoutes {
  const EmployeeAuthRoutes(this._authenticationService);

  final EmployeeAuthenticationService _authenticationService;

  Future<bool> handle(HttpRequest request) async {
    if (request.method != 'POST' ||
        request.uri.path != '/api/admin/auth/login') {
      return false;
    }

    final Object? decodedBody;
    try {
      decodedBody = jsonDecode(await utf8.decoder.bind(request).join());
    } catch (_) {
      await _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
      return true;
    }

    if (decodedBody is! Map<String, dynamic> ||
        decodedBody['username'] is! String ||
        decodedBody['password'] is! String) {
      await _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
      return true;
    }

    final receipt = await _authenticationService.login(
      username: decodedBody['username'] as String,
      password: decodedBody['password'] as String,
      deviceId: request.headers.value('X-Device-Id'),
    );
    if (receipt == null) {
      await _respond(request.response, HttpStatus.unauthorized, {
        'error': 'unauthorized',
      });
      return true;
    }

    await _respond(request.response, HttpStatus.ok, {
      'token': receipt.token,
      'sessionId': receipt.sessionId,
      'expiresAt': receipt.expiresAt.toUtc().toIso8601String(),
    });
    return true;
  }

  Future<void> _respond(
    HttpResponse response,
    int statusCode,
    Map<String, Object?> body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }
}
