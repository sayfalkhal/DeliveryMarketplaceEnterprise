import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/checkout/checkout_pricing_request_service.dart';
import 'package:delivery_marketplace_api/checkout/order_confirmation_models.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';

final class CustomerCheckoutPricingRequestRoutes {
  CustomerCheckoutPricingRequestRoutes(this._service);

  static const path = '/api/customer/checkout/pricing-requests';
  static final _idPath = RegExp(
    r'^/api/customer/checkout/pricing-requests/([0-9]+)$',
  );
  final CheckoutPricingRequestService _service;

  bool matches(HttpRequest request) =>
      request.uri.path == path && {'POST'}.contains(request.method) ||
      _idPath.hasMatch(request.uri.path) && request.method == 'GET';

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
      if (request.method == 'POST') {
        if (request.uri.queryParametersAll.isNotEmpty)
          return await _bad(request.response);
        final body = await _readBody(request);
        final input = body == null ? null : _createRequest(body);
        if (input == null) return await _bad(request.response);
        final result = await _service.create(claims.accountId, input);
        await _respond(request.response, HttpStatus.accepted, result.toJson());
      } else {
        if (request.uri.queryParametersAll.isNotEmpty)
          return await _bad(request.response);
        final id = int.tryParse(
          _idPath.firstMatch(request.uri.path)!.group(1)!,
        );
        if (id == null || id <= 0) return await _bad(request.response);
        final pricingRequest = await _service.readForCustomer(
          claims.accountId,
          id,
        );
        await _respond(request.response, HttpStatus.ok, {
          'pricingRequest': pricingRequest.toJson(),
        });
      }
    } on CustomerOrderAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
    } on CustomerOrderNotFoundException {
      await _respond(request.response, HttpStatus.notFound, {
        'error': 'not_found',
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

  static CheckoutPricingRequestCreateRequest? _createRequest(
    Map<String, dynamic> body,
  ) {
    const keys = {
      'expectedCartVersion',
      'customerAddressId',
      'reportCurrency',
      'customLineIds',
      'idempotencyKey',
    };
    if (body.length != keys.length ||
        !body.keys.toSet().containsAll(keys) ||
        body['expectedCartVersion'] is! int ||
        body['customerAddressId'] is! int ||
        body['reportCurrency'] is! String ||
        body['customLineIds'] is! List ||
        (body['customLineIds'] as List).any((id) => id is! int) ||
        body['idempotencyKey'] is! String)
      return null;
    final currencies = FxCurrency.values.where(
      (value) => value.name == body['reportCurrency'],
    );
    if (currencies.isEmpty) return null;
    return CheckoutPricingRequestCreateRequest(
      expectedCartVersion: body['expectedCartVersion'] as int,
      customerAddressId: body['customerAddressId'] as int,
      reportCurrency: currencies.single,
      customLineIds: (body['customLineIds'] as List).cast<int>(),
      idempotencyKey: body['idempotencyKey'] as String,
    );
  }

  static Future<Map<String, dynamic>?> _readBody(HttpRequest request) async {
    final bytes = <int>[];
    try {
      await for (final chunk in request) {
        bytes.addAll(chunk);
        if (bytes.length > 16384) return null;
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
