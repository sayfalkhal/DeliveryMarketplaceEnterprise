import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/loyalty/loyalty_service.dart';

final class LoyaltyRoutes {
  LoyaltyRoutes(this._service);

  static const _adminProgramsPath = '/api/admin/loyalty/programs';
  static const _selfPath = '/api/loyalty/me';
  static const _selfEntriesPath = '/api/loyalty/me/entries';
  static const _programPattern = r'^/api/admin/loyalty/programs/([0-9]+)$';
  static const _maximumBodyBytes = 16384;
  static const _maximumPageSize = 100;

  final LoyaltyService _service;

  bool matches(HttpRequest request) {
    final path = request.uri.path;
    final method = request.method;
    return (path == _selfPath && method == 'GET') ||
        (path == _selfEntriesPath && method == 'GET') ||
        (path == _adminProgramsPath &&
            const {'GET', 'POST'}.contains(method)) ||
        (RegExp(_programPattern).hasMatch(path) &&
            const {'GET', 'PATCH'}.contains(method));
  }

  Future<void> handle(
    HttpRequest request, {
    required SessionClaims claims,
  }) async {
    if (!matches(request)) return await _notFound(request.response);
    try {
      final path = request.uri.path;
      if (path == _selfPath && request.method == 'GET') {
        if (claims.principalKind != SessionPrincipalKind.customer ||
            claims.accountId <= 0) {
          return await _unauthorized(request.response);
        }
        if (request.uri.queryParametersAll.isNotEmpty) {
          return await _invalid(request.response);
        }
        final balance = await _service.getOwnBalance(claims.accountId);
        return await _respond(request.response, HttpStatus.ok, {
          'balance': balance.toJson(),
        });
      }
      if (path == _selfEntriesPath && request.method == 'GET') {
        if (claims.principalKind != SessionPrincipalKind.customer ||
            claims.accountId <= 0) {
          return await _unauthorized(request.response);
        }
        final query = request.uri.queryParametersAll;
        if (query.keys.any((key) => key != 'limit' && key != 'beforeEntryId') ||
            query.values.any((values) => values.length != 1)) {
          return await _invalid(request.response);
        }
        final limit = query.containsKey('limit')
            ? _positiveInt(query['limit']!.single)
            : null;
        final beforeEntryId = query.containsKey('beforeEntryId')
            ? _positiveInt(query['beforeEntryId']!.single)
            : null;
        if ((query.containsKey('limit') &&
                (limit == null || limit > _maximumPageSize)) ||
            (query.containsKey('beforeEntryId') && beforeEntryId == null)) {
          return await _invalid(request.response);
        }
        final entries = await _service.listOwnEntries(
          claims.accountId,
          limit: limit ?? 50,
          beforeEntryId: beforeEntryId,
        );
        return await _respond(request.response, HttpStatus.ok, {
          'entries': [for (final entry in entries) entry.toJson()],
        });
      }
      if (path == _adminProgramsPath && request.method == 'GET') {
        if (claims.principalKind != SessionPrincipalKind.employee ||
            claims.accountId <= 0 ||
            request.uri.queryParametersAll.isNotEmpty) {
          return await _unauthorized(request.response);
        }
        final programs = await _service.listPrograms(claims.accountId);
        return await _respond(request.response, HttpStatus.ok, {
          'programs': [for (final program in programs) program.toJson()],
        });
      }
      if (path == _adminProgramsPath && request.method == 'POST') {
        if (claims.principalKind != SessionPrincipalKind.employee ||
            claims.accountId <= 0 ||
            request.uri.queryParametersAll.isNotEmpty) {
          return await _unauthorized(request.response);
        }
        final body = await _readJsonObject(request);
        final configuration = body == null
            ? null
            : _configurationFromBody(body);
        if (configuration == null) return await _invalid(request.response);
        final program = await _service.createProgram(
          claims.accountId,
          LoyaltyProgramTerms(configuration: configuration),
        );
        return await _respond(request.response, HttpStatus.created, {
          'program': program.toJson(),
        });
      }
      final programMatch = RegExp(_programPattern).firstMatch(path);
      if (programMatch != null) {
        if (claims.principalKind != SessionPrincipalKind.employee ||
            claims.accountId <= 0) {
          return await _unauthorized(request.response);
        }
        final programVersionId = _positiveInt(programMatch.group(1)!);
        if (programVersionId == null ||
            request.uri.queryParametersAll.isNotEmpty) {
          return await _invalid(request.response);
        }
        if (request.method == 'GET') {
          final program = await _service.getProgram(
            claims.accountId,
            programVersionId,
          );
          return await _respond(request.response, HttpStatus.ok, {
            'program': program.toJson(),
          });
        }
        final body = await _readJsonObject(request);
        final enabled = body?['enabled'];
        if (body == null ||
            !_hasExactKeys(body, const {'enabled'}) ||
            enabled is! bool) {
          return await _invalid(request.response);
        }
        final program = await _service.setEnabled(
          claims.accountId,
          programVersionId,
          enabled,
        );
        return await _respond(request.response, HttpStatus.ok, {
          'program': program.toJson(),
        });
      }
      return await _notFound(request.response);
    } on LoyaltyAuthorizationException {
      return await _forbidden(request.response);
    } on LoyaltyProgramNotFoundException {
      return await _notFound(request.response);
    } on LoyaltyCustomerNotFoundException {
      return await _notFound(request.response);
    } on LoyaltyProgramConflictException {
      return await _respond(request.response, HttpStatus.conflict, {
        'error': 'conflict',
      });
    } on LoyaltyValidationException {
      return await _invalid(request.response);
    } on FormatException {
      return await _invalid(request.response);
    } catch (_) {
      return await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
  }

  static Map<String, Object?>? _configurationFromBody(
    Map<String, dynamic> body,
  ) {
    if (!_hasExactKeys(body, const {'configuration'})) return null;
    final configuration = body['configuration'];
    if (configuration is! Map<String, dynamic>) return null;
    return Map<String, Object?>.from(configuration);
  }

  static Future<Map<String, dynamic>?> _readJsonObject(
    HttpRequest request,
  ) async {
    if (request.contentLength > _maximumBodyBytes) return null;
    final bytes = <int>[];
    try {
      await for (final chunk in request) {
        if (bytes.length + chunk.length > _maximumBodyBytes) return null;
        bytes.addAll(chunk);
      }
      final decoded = jsonDecode(utf8.decode(bytes));
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  static bool _hasExactKeys(Map<String, dynamic> value, Set<String> expected) {
    final actual = value.keys.toSet();
    return actual.length == expected.length && actual.containsAll(expected);
  }

  static int? _positiveInt(String value) {
    final parsed = int.tryParse(value);
    return parsed != null && parsed > 0 && parsed.toString() == value
        ? parsed
        : null;
  }

  static Future<void> _invalid(HttpResponse response) =>
      _respond(response, HttpStatus.badRequest, {'error': 'invalid_request'});

  static Future<void> _unauthorized(HttpResponse response) =>
      _respond(response, HttpStatus.unauthorized, {'error': 'unauthorized'});

  static Future<void> _forbidden(HttpResponse response) =>
      _respond(response, HttpStatus.forbidden, {'error': 'forbidden'});

  static Future<void> _notFound(HttpResponse response) =>
      _respond(response, HttpStatus.notFound, {'error': 'not_found'});

  static Future<void> _respond(
    HttpResponse response,
    int statusCode,
    Object body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.write(jsonEncode(body));
    await response.close();
  }
}
