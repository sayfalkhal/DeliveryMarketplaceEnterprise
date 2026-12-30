import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/delivery_orders/delivery_order_execution_service.dart';

/// Returns an authenticated customer's own order execution snapshot and
/// append-only initial timeline. State mutation is intentionally not exposed.
final class DeliveryOrderExecutionRoutes {
  const DeliveryOrderExecutionRoutes(this._service);

  static final _path = RegExp(r'^/api/customer/orders/([0-9]+)/execution$');

  final DeliveryOrderExecutionService _service;

  bool matches(HttpRequest request) =>
      request.method == 'GET' && _path.hasMatch(request.uri.path);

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
    if (request.uri.queryParametersAll.isNotEmpty) {
      await _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
      return true;
    }

    final orderId = int.tryParse(_path.firstMatch(request.uri.path)!.group(1)!);
    if (orderId == null || orderId <= 0) {
      await _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
      return true;
    }
    try {
      final execution = await _service.readForCustomer(
        customerAccountId: claims.accountId,
        orderId: orderId,
      );
      await _respond(request.response, HttpStatus.ok, {'execution': execution});
    } on DeliveryOrderExecutionNotFoundException {
      // Hide whether an order exists when it belongs to another customer.
      await _respond(request.response, HttpStatus.notFound, {
        'error': 'order_not_found',
      });
    } on DeliveryOrderExecutionValidationException {
      await _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
    } catch (_) {
      await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
    return true;
  }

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
