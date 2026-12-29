import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/checkout/checkout_pricing_request_service.dart';
import 'package:delivery_marketplace_api/checkout/order_confirmation_models.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';

final class AdminCheckoutPricingRequestRoutes {
  const AdminCheckoutPricingRequestRoutes(this._service);

  static const path = '/api/admin/checkout/pricing-requests';
  static final _pricePath = RegExp(
    r'^/api/admin/checkout/pricing-requests/([0-9]+)/items/([0-9]+)/price$',
  );
  final CheckoutPricingRequestService _service;

  bool matches(HttpRequest request) =>
      (request.method == 'GET' && request.uri.path == path) ||
      (request.method == 'PUT' && _pricePath.hasMatch(request.uri.path));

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
    try {
      if (request.method == 'GET') {
        if (request.uri.queryParametersAll.keys.toSet().difference({
              'status',
            }).isNotEmpty ||
            request.uri.queryParametersAll['status']?.length != 1)
          return await _bad(request.response);
        final status = request.uri.queryParameters['status']!;
        final requests = await _service.listForStaff(
          actorAccountId: claims.accountId,
          status: status,
        );
        await _respond(request.response, HttpStatus.ok, {
          'requests': [for (final value in requests) value.toJson()],
        });
      } else {
        if (request.uri.queryParametersAll.isNotEmpty)
          return await _bad(request.response);
        final match = _pricePath.firstMatch(request.uri.path)!;
        final requestId = int.tryParse(match.group(1)!);
        final lineId = int.tryParse(match.group(2)!);
        final body = await _readBody(request);
        if (requestId == null ||
            lineId == null ||
            body == null ||
            body.length != 3 ||
            !body.keys.toSet().containsAll({
              'expectedRevision',
              'unitPriceMinor',
              'currency',
            }) ||
            body['expectedRevision'] is! int ||
            body['unitPriceMinor'] is! String ||
            body['currency'] is! String)
          return await _bad(request.response);
        final price = BigInt.tryParse(body['unitPriceMinor'] as String);
        final currencies = FxCurrency.values.where(
          (value) => value.name == body['currency'],
        );
        if (price == null || price <= BigInt.zero || currencies.isEmpty)
          return await _bad(request.response);
        final updated = await _service.setPrice(
          actorAccountId: claims.accountId,
          requestId: requestId,
          customLineId: lineId,
          expectedRevision: body['expectedRevision'] as int,
          unitPriceMinor: price,
          currency: currencies.single,
        );
        await _respond(request.response, HttpStatus.ok, {
          'pricingRequest': updated.toJson(),
        });
      }
    } on CustomerOrderAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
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
