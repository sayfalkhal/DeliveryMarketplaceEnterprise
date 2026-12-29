import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/checkout/customer_order_history_service.dart';
import 'package:delivery_marketplace_api/checkout/order_confirmation_models.dart';

final class CustomerOrderHistoryRoutes {
  const CustomerOrderHistoryRoutes(this._service);

  static const collectionPath = '/api/customer/orders';
  static final _detailPath = RegExp(r'^/api/customer/orders/([0-9]+)$');
  static final _reorderPath = RegExp(
    r'^/api/customer/orders/([0-9]+)/reorder$',
  );
  final CustomerOrderHistoryService _service;

  bool matches(HttpRequest request) =>
      (request.method == 'GET' &&
          (request.uri.path == collectionPath ||
              _detailPath.hasMatch(request.uri.path))) ||
      (request.method == 'POST' && _reorderPath.hasMatch(request.uri.path));

  Future<bool> handle(
    HttpRequest request, {
    required SessionClaims claims,
  }) async {
    if (!matches(request)) return false;
    if (claims.principalKind != SessionPrincipalKind.customer ||
        claims.accountId <= 0) {
      await _respond(request.response, HttpStatus.unauthorized, {
        'error': 'unauthorized',
      });
      return true;
    }
    try {
      if (request.method == 'GET' && request.uri.path == collectionPath) {
        if (request.uri.queryParametersAll.keys.toSet().difference({
              'limit',
            }).isNotEmpty ||
            (request.uri.queryParametersAll['limit']?.length ?? 0) > 1) {
          return await _bad(request.response);
        }
        final rawLimit = request.uri.queryParameters['limit'];
        final limit = rawLimit == null ? 20 : int.tryParse(rawLimit);
        if (limit == null || limit < 1 || limit > 100)
          return await _bad(request.response);
        final orders = await _service.listForCustomer(
          claims.accountId,
          limit: limit,
        );
        await _respond(request.response, HttpStatus.ok, {'orders': orders});
        return true;
      }
      if (request.method == 'GET') {
        if (request.uri.queryParametersAll.isNotEmpty)
          return await _bad(request.response);
        final id = int.tryParse(
          _detailPath.firstMatch(request.uri.path)!.group(1)!,
        );
        if (id == null || id <= 0) return await _bad(request.response);
        final order = await _service.readForCustomer(claims.accountId, id);
        await _respond(request.response, HttpStatus.ok, {'order': order});
        return true;
      }
      if (request.uri.queryParametersAll.isNotEmpty)
        return await _bad(request.response);
      final id = int.tryParse(
        _reorderPath.firstMatch(request.uri.path)!.group(1)!,
      );
      final body = await _readBody(request);
      if (id == null ||
          id <= 0 ||
          body == null ||
          body.length != 1 ||
          body['expectedCartVersion'] is! int)
        return await _bad(request.response);
      final result = await _service.reorderToDraft(
        claims.accountId,
        id,
        expectedCartVersion: body['expectedCartVersion'] as int,
      );
      await _respond(request.response, HttpStatus.ok, result);
      return true;
    } on CustomerOrderNotFoundException catch (error) {
      await _respond(request.response, HttpStatus.notFound, {
        'error': error.code,
      });
    } on CustomerOrderConflictException catch (error) {
      await _respond(request.response, HttpStatus.conflict, {
        'error': error.code,
      });
    } on CustomerOrderValidationException catch (error) {
      await _respond(request.response, HttpStatus.badRequest, {
        'error': error.code,
      });
    } catch (_) {
      await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
    return true;
  }

  static Future<Map<String, dynamic>?> _readBody(HttpRequest request) async {
    final bytes = <int>[];
    try {
      await for (final chunk in request) {
        bytes.addAll(chunk);
        if (bytes.length > 8192) return null;
      }
      final value = jsonDecode(utf8.decode(bytes));
      return value is Map<String, dynamic> ? value : null;
    } on FormatException {
      return null;
    }
  }

  static Future<bool> _bad(HttpResponse response) async {
    await _respond(response, HttpStatus.badRequest, {
      'error': 'invalid_request',
    });
    return true;
  }

  static Future<void> _respond(
    HttpResponse response,
    int code,
    Map<String, Object?> body,
  ) async {
    response.statusCode = code;
    response.headers.contentType = ContentType.json;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.write(jsonEncode(body));
    await response.close();
  }
}
