import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/checkout/customer_order_service.dart';
import 'package:delivery_marketplace_api/checkout/order_confirmation_models.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';

final class CustomerOrderConfirmationRoutes {
  const CustomerOrderConfirmationRoutes(this._service);

  static const path = '/api/customer/checkout/confirm';
  final CustomerOrderService _service;

  bool matches(HttpRequest request) =>
      request.method == 'POST' && request.uri.path == path;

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
    final body = await _readBody(request);
    final input = body == null ? null : _parse(body);
    if (input == null) {
      await _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
      return true;
    }
    try {
      final result = await _service.confirmCustomerOrder(
        claims.accountId,
        input,
      );
      await _respond(
        request.response,
        result.idempotentReplay ? HttpStatus.ok : HttpStatus.created,
        result.toJson(),
      );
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
      await _respond(request.response, HttpStatus.unprocessableEntity, {
        'error': error.code,
      });
    } catch (_) {
      await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
    return true;
  }

  static CustomerOrderConfirmationRequest? _parse(Map<String, dynamic> body) {
    const required = {
      'quoteId',
      'expectedCartVersion',
      'customerAddressId',
      'settingsRevision',
      'paymentMethod',
      'paymentCurrency',
      'deliveryTiming',
      'idempotencyKey',
    };
    const allowed = {...required, 'pricingRequestId', 'pricingRequestRevision'};
    if (!body.keys.toSet().containsAll(required) ||
        body.keys.any((key) => !allowed.contains(key)) ||
        body['quoteId'] is! int ||
        body['expectedCartVersion'] is! int ||
        body['customerAddressId'] is! int ||
        body['settingsRevision'] is! int ||
        body['paymentMethod'] != 'cash_on_delivery' ||
        body['paymentCurrency'] is! String ||
        body['deliveryTiming'] is! Map ||
        body['idempotencyKey'] is! String ||
        (body.containsKey('pricingRequestId') &&
            body['pricingRequestId'] is! int) ||
        (body.containsKey('pricingRequestRevision') &&
            body['pricingRequestRevision'] is! int)) {
      return null;
    }
    final currency = FxCurrency.values.where(
      (value) => value.name == body['paymentCurrency'],
    );
    final timing = _timing(
      Map<String, dynamic>.from(body['deliveryTiming'] as Map),
    );
    if (currency.isEmpty || timing == null) return null;
    return CustomerOrderConfirmationRequest(
      quoteId: body['quoteId'] as int,
      expectedCartVersion: body['expectedCartVersion'] as int,
      customerAddressId: body['customerAddressId'] as int,
      settingsRevision: body['settingsRevision'] as int,
      paymentMethod: CustomerPaymentMethod.cash_on_delivery,
      paymentCurrency: currency.single,
      deliveryTiming: timing,
      idempotencyKey: body['idempotencyKey'] as String,
      pricingRequestId: body['pricingRequestId'] as int?,
      pricingRequestRevision: body['pricingRequestRevision'] as int?,
    );
  }

  static CustomerDeliveryTimingSelection? _timing(Map<String, dynamic> value) {
    if (value['mode'] == 'immediate' && value.length == 1) {
      return const CustomerDeliveryTimingSelection.immediate();
    }
    if (value.length != 3 ||
        value['mode'] != 'scheduled' ||
        value['scheduledAtLocal'] is! String ||
        value['timezone'] is! String)
      return null;
    return CustomerDeliveryTimingSelection.scheduled(
      scheduledAtLocal: value['scheduledAtLocal'] as String,
      timezone: value['timezone'] as String,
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
