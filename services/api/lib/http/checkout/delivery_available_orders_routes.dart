import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/checkout/delivery_available_orders_service.dart';
import 'package:delivery_marketplace_api/checkout/order_confirmation_models.dart';

final class DeliveryAvailableOrdersRoutes {
  const DeliveryAvailableOrdersRoutes(this._service);

  static const path = '/api/delivery/orders/available';
  final DeliveryAvailableOrdersService _service;

  bool matches(HttpRequest request) =>
      request.method == 'GET' && request.uri.path == path;

  Future<bool> handle(
    HttpRequest request, {
    required SessionClaims claims,
  }) async {
    if (!matches(request)) return false;
    if (claims.principalKind != SessionPrincipalKind.employee ||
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
    try {
      final orders = await _service.list(claims.accountId);
      await _respond(request.response, HttpStatus.ok, {
        'orders': [for (final order in orders) order.toJson()],
      });
    } on CustomerOrderAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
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
