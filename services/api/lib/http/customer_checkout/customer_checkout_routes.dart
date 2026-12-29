import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/cart/customer_cart.dart';
import 'package:delivery_marketplace_api/checkout/customer_checkout_quote_service.dart';
import 'package:delivery_marketplace_api/checkout/customer_checkout_repository.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_models.dart';

final class CustomerCheckoutRoutes {
  CustomerCheckoutRoutes(this._service);

  static const _optionsPath = '/api/customer/checkout/options';
  static const _quotePath = '/api/customer/checkout/quote';
  static final _validatePath = RegExp(
    r'^/api/customer/checkout/quote/([0-9]+)/validate$',
  );
  static const _maximumBodyBytes = 8192;

  final CustomerCheckoutQuoteService _service;

  bool matches(HttpRequest request) {
    final path = request.uri.path;
    return (path == _optionsPath && request.method == 'GET') ||
        (path == _quotePath && request.method == 'POST') ||
        (_validatePath.hasMatch(path) && request.method == 'POST');
  }

  Future<void> handle(
    HttpRequest request, {
    required SessionClaims claims,
    bool confirmationAvailable = false,
  }) async {
    if (!matches(request)) {
      return _respond(request.response, HttpStatus.notFound, {
        'error': 'not_found',
      });
    }
    if (claims.principalKind != SessionPrincipalKind.customer ||
        claims.accountId <= 0) {
      return await _respond(request.response, HttpStatus.unauthorized, {
        'error': 'unauthorized',
      });
    }
    if (request.uri.queryParametersAll.isNotEmpty) {
      return await _invalid(request.response);
    }
    try {
      if (request.uri.path == _optionsPath) {
        return await _respond(
          request.response,
          HttpStatus.ok,
          await _service.readOptions(
            confirmationAvailable: confirmationAvailable,
          ),
        );
      }
      if (request.uri.path == _quotePath) {
        final body = await _readJson(request);
        final input = body == null ? null : _quoteInput(body);
        if (input == null) return await _invalid(request.response);
        final quote = await _service.createQuote(
          customerAccountId: claims.accountId,
          expectedCartVersion: input.expectedCartVersion,
          customerAddressId: input.customerAddressId,
          reportCurrency: input.reportCurrency,
          optionalCustomerFeeAccepted: input.optionalCustomerFeeAccepted,
          couponCode: input.couponCode,
          pricingRequestId: input.pricingRequestId,
          pricingRequestRevision: input.pricingRequestRevision,
        );
        return await _respond(request.response, HttpStatus.created, {
          'quote': quote.toJson(),
        });
      }

      final match = _validatePath.firstMatch(request.uri.path)!;
      final quoteId = int.tryParse(match.group(1)!);
      final body = await _readJson(request);
      if (quoteId == null || quoteId <= 0 || body == null) {
        return await _invalid(request.response);
      }
      const allowedKeys = {'expectedCartVersion', 'customerAddressId'};
      if (body.keys.length != allowedKeys.length ||
          !body.keys.every(allowedKeys.contains) ||
          body['expectedCartVersion'] is! int ||
          body['customerAddressId'] is! int) {
        return await _invalid(request.response);
      }
      final validation = await _service.validateQuote(
        customerAccountId: claims.accountId,
        quoteId: quoteId,
        expectedCartVersion: body['expectedCartVersion'] as int,
        customerAddressId: body['customerAddressId'] as int,
      );
      return await _respond(request.response, HttpStatus.ok, {
        'validation': validation.toJson(),
      });
    } on CustomerCartConflictException {
      return _respond(request.response, HttpStatus.conflict, {
        'error': 'cart_version_conflict',
      });
    } on CustomerAddressNotFoundException {
      return _respond(request.response, HttpStatus.notFound, {
        'error': 'address_not_found',
      });
    } on CustomerCheckoutQuoteContextMismatchException {
      return _respond(request.response, HttpStatus.conflict, {
        'error': 'checkout_quote_context_changed',
      });
    } on CustomerCheckoutQuoteMismatchException {
      return _respond(request.response, HttpStatus.conflict, {
        'error': 'checkout_quote_cart_changed',
      });
    } on CustomerCheckoutUnknownCustomPriceException {
      return _respond(request.response, HttpStatus.unprocessableEntity, {
        'error': 'custom_item_price_unknown',
      });
    } on CustomerCheckoutEmptyCartException {
      return _respond(request.response, HttpStatus.unprocessableEntity, {
        'error': 'cart_empty',
      });
    } on CustomerCheckoutInputException {
      return _invalid(request.response);
    } on QuoteAuthorizationException {
      return _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
    } on QuoteNotFoundException {
      return _respond(request.response, HttpStatus.notFound, {
        'error': 'quote_not_found',
      });
    } on QuoteValidationException {
      return _invalid(request.response);
    } on QuoteUnsupportedIntentException {
      return _respond(request.response, HttpStatus.unprocessableEntity, {
        'error': 'unsupported_intent',
      });
    } on QuoteContextUnavailableException {
      return _respond(request.response, HttpStatus.unprocessableEntity, {
        'error': 'quote_context_unavailable',
      });
    } on QuoteSourceUnavailableException {
      return _respond(request.response, HttpStatus.conflict, {
        'error': 'quote_source_unavailable',
      });
    } on QuoteConflictException {
      return _respond(request.response, HttpStatus.conflict, {
        'error': 'quote_conflict',
      });
    } on QuotePricingException catch (error) {
      return _respond(request.response, HttpStatus.unprocessableEntity, {
        'error': error.code.name,
      });
    } on FormatException {
      return _invalid(request.response);
    } catch (_) {
      return _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
  }

  static _CustomerCheckoutQuoteInput? _quoteInput(Map<String, dynamic> body) {
    const requiredKeys = {
      'expectedCartVersion',
      'customerAddressId',
      'reportCurrency',
      'optionalCustomerFeeAccepted',
    };
    const allowedKeys = {
      ...requiredKeys,
      'couponCode',
      'pricingRequestId',
      'pricingRequestRevision',
    };
    final pricingRequestId = body['pricingRequestId'];
    final pricingRequestRevision = body['pricingRequestRevision'];
    if (body.keys.length < requiredKeys.length ||
        !body.keys.toSet().containsAll(requiredKeys) ||
        body.keys.any((key) => !allowedKeys.contains(key)) ||
        body['expectedCartVersion'] is! int ||
        body['customerAddressId'] is! int ||
        body['reportCurrency'] is! String ||
        body['optionalCustomerFeeAccepted'] is! bool ||
        (body.containsKey('couponCode') && body['couponCode'] is! String) ||
        (pricingRequestId != null && pricingRequestId is! int) ||
        (pricingRequestRevision != null && pricingRequestRevision is! int) ||
        ((pricingRequestId == null) != (pricingRequestRevision == null)) ||
        (pricingRequestId is int && pricingRequestId <= 0) ||
        (pricingRequestRevision is int && pricingRequestRevision < 0)) {
      return null;
    }
    final reportCurrency = FxCurrency.values.where(
      (currency) => currency.name == body['reportCurrency'],
    );
    if (reportCurrency.isEmpty) return null;
    return _CustomerCheckoutQuoteInput(
      expectedCartVersion: body['expectedCartVersion'] as int,
      customerAddressId: body['customerAddressId'] as int,
      reportCurrency: reportCurrency.single,
      optionalCustomerFeeAccepted: body['optionalCustomerFeeAccepted'] as bool,
      couponCode: body['couponCode'] as String?,
      pricingRequestId: pricingRequestId as int?,
      pricingRequestRevision: pricingRequestRevision as int?,
    );
  }

  static Future<Map<String, dynamic>?> _readJson(HttpRequest request) async {
    if (request.contentLength > _maximumBodyBytes) {
      request.response.persistentConnection = false;
      return null;
    }
    final builder = BytesBuilder(copy: false);
    final iterator = StreamIterator<List<int>>(request);
    try {
      while (await iterator.moveNext()) {
        if (builder.length + iterator.current.length > _maximumBodyBytes) {
          await iterator.cancel();
          request.response.persistentConnection = false;
          return null;
        }
        builder.add(iterator.current);
      }
    } finally {
      await iterator.cancel();
    }
    try {
      final decoded = jsonDecode(utf8.decode(builder.takeBytes()));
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
    Object body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.write(jsonEncode(body));
    await response.close();
  }
}

final class _CustomerCheckoutQuoteInput {
  const _CustomerCheckoutQuoteInput({
    required this.expectedCartVersion,
    required this.customerAddressId,
    required this.reportCurrency,
    required this.optionalCustomerFeeAccepted,
    required this.couponCode,
    required this.pricingRequestId,
    required this.pricingRequestRevision,
  });

  final int expectedCartVersion;
  final int customerAddressId;
  final FxCurrency reportCurrency;
  final bool optionalCustomerFeeAccepted;
  final String? couponCode;
  final int? pricingRequestId;
  final int? pricingRequestRevision;
}
