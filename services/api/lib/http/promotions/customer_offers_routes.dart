import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/promotions/customer/customer_offer_models.dart';
import 'package:delivery_marketplace_api/promotions/customer/customer_offer_service.dart';

final class CustomerOffersRoutes {
  CustomerOffersRoutes(this._service);

  static const path = '/api/customer/offers';
  static const _maxAddressParameterCount = 1;

  final CustomerOfferService _service;

  bool matches(HttpRequest request) =>
      request.method == 'GET' && request.uri.path == path;

  Future<void> handle(
    HttpRequest request, {
    required SessionClaims claims,
  }) async {
    if (claims.principalKind != SessionPrincipalKind.customer) {
      return await _respond(request.response, HttpStatus.unauthorized, {
        'error': 'unauthorized',
      });
    }
    final parameters = request.uri.queryParametersAll;
    final ids = parameters['addressId'];
    if (parameters.length != _maxAddressParameterCount ||
        ids == null ||
        ids.length != 1) {
      return await _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
    }
    final addressId = int.tryParse(ids.single);
    if (addressId == null || addressId <= 0) {
      return await _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
    }
    try {
      final offers = await _service.list(
        customerAccountId: claims.accountId,
        customerAddressId: addressId,
      );
      return await _respond(request.response, HttpStatus.ok, {
        'offers': [for (final offer in offers) offer.toJson()],
      });
    } on CustomerOfferContextUnavailableException {
      return await _respond(request.response, HttpStatus.unprocessableEntity, {
        'error': 'offer_context_unavailable',
      });
    } on CustomerOfferValidationException {
      return await _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
    } catch (_) {
      return await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
  }

  Future<void> _respond(HttpResponse response, int status, Object body) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.write(jsonEncode(body));
    await response.close();
  }
}
