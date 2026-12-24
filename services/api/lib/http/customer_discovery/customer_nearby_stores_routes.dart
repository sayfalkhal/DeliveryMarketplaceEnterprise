import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/customer_discovery/customer_nearby_stores_service.dart';
import 'package:delivery_marketplace_api/customer_discovery/customer_nearby_store.dart';

final class CustomerNearbyStoresRoutes {
  CustomerNearbyStoresRoutes(this._service);

  static const _path = '/api/customer/stores/nearby';
  static const _addressQueryKey = 'customerAddressId';

  final CustomerNearbyStoresService _service;

  bool matches(HttpRequest request) =>
      request.method == 'GET' && request.uri.path == _path;

  Future<void> handle(
    HttpRequest request, {
    required SessionClaims claims,
  }) async {
    if (!matches(request)) return await _notFound(request.response);
    if (claims.principalKind != SessionPrincipalKind.customer ||
        claims.accountId <= 0) {
      return await _unauthorized(request.response);
    }
    try {
      final parameters = request.uri.queryParametersAll;
      if (parameters.length != 1 ||
          !parameters.containsKey(_addressQueryKey) ||
          parameters[_addressQueryKey]!.length != 1) {
        return await _invalid(request.response);
      }
      final customerAddressId = int.tryParse(
        parameters[_addressQueryKey]!.single,
      );
      if (customerAddressId == null || customerAddressId <= 0) {
        return await _invalid(request.response);
      }
      final result = await _service.listForAddress(
        customerAccountId: claims.accountId,
        customerAddressId: customerAddressId,
      );
      return await _respond(request.response, HttpStatus.ok, result.toJson());
    } on CustomerNearbyAddressNotFoundException {
      return await _notFound(request.response);
    } on CustomerNearbyStoresValidationException {
      return await _invalid(request.response);
    } catch (_) {
      return await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
  }

  static Future<void> _respond(
    HttpResponse response,
    int status,
    Map<String, Object?> body,
  ) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }

  static Future<void> _invalid(HttpResponse response) =>
      _respond(response, HttpStatus.badRequest, {'error': 'invalid_request'});

  static Future<void> _unauthorized(HttpResponse response) =>
      _respond(response, HttpStatus.unauthorized, {'error': 'unauthorized'});

  static Future<void> _notFound(HttpResponse response) =>
      _respond(response, HttpStatus.notFound, {'error': 'not_found'});
}
