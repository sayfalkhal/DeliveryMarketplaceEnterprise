import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/checkout/checkout_policy_settings.dart';
import 'package:delivery_marketplace_api/checkout/checkout_policy_settings_repository.dart';
import 'package:delivery_marketplace_api/checkout/checkout_policy_settings_service.dart';

final class AdminCheckoutSettingsRoutes {
  const AdminCheckoutSettingsRoutes(this._service);

  static const path = '/api/admin/checkout/settings';
  static const _maximumBodyBytes = 32768;
  static const _putKeys = {'expectedRevision', 'settings'};

  final CheckoutPolicySettingsService _service;

  bool matches(HttpRequest request) =>
      request.uri.path == path && const {'GET', 'PUT'}.contains(request.method);

  Future<bool> handle(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    if (!matches(request)) return false;
    if (request.uri.queryParametersAll.isNotEmpty) {
      await _invalid(request.response);
      return true;
    }
    try {
      if (request.method == 'GET') {
        final settings = await _service.list(actorAccountId: actorAccountId);
        await _respond(request.response, HttpStatus.ok, {
          'settings': settings.toJson(),
        });
        return true;
      }
      final body = await _readJsonObject(request);
      if (body == null ||
          !_hasExactKeys(body, _putKeys) ||
          body['expectedRevision'] is! int) {
        await _invalid(request.response);
        return true;
      }
      final settings = CheckoutPolicySettings.fromJson(body['settings']);
      if (settings == null) {
        await _invalid(request.response);
        return true;
      }
      final updated = await _service.update(
        actorAccountId: actorAccountId,
        expectedRevision: body['expectedRevision'] as int,
        settings: settings,
      );
      await _respond(request.response, HttpStatus.ok, {
        'settings': updated.toJson(),
      });
      return true;
    } on CheckoutPolicySettingsAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
      return true;
    } on CheckoutPolicySettingsConflictException {
      await _respond(request.response, HttpStatus.conflict, {
        'error': 'revision_conflict',
      });
      return true;
    } on CheckoutPolicySettingsValidationException {
      await _invalid(request.response);
      return true;
    } on CheckoutPolicySettingsUnavailableException {
      await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'settings_unavailable',
      });
      return true;
    } catch (_) {
      await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
      return true;
    }
  }

  static bool _hasExactKeys(Map<String, dynamic> value, Set<String> expected) =>
      value.length == expected.length && value.keys.toSet().containsAll(expected);

  static Future<Map<String, dynamic>?> _readJsonObject(
    HttpRequest request,
  ) async {
    try {
      final bytes = <int>[];
      await for (final chunk in request) {
        bytes.addAll(chunk);
        if (bytes.length > _maximumBodyBytes) return null;
      }
      final decoded = jsonDecode(utf8.decode(bytes));
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  static Future<void> _invalid(HttpResponse response) =>
      _respond(response, HttpStatus.badRequest, {'error': 'invalid_request'});

  static Future<void> _respond(
    HttpResponse response,
    int statusCode,
    Map<String, Object?> body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.write(jsonEncode(body));
    await response.close();
  }
}
