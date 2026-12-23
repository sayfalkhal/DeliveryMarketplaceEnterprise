import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_models.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_service.dart';

final class QuoteRoutes {
  QuoteRoutes(this._service);

  static const _basePath = '/api/customer/quotes';
  static const _regionsPath = '/api/customer/quotes/regions';
  static const _quotePattern = r'^/api/customer/quotes/([0-9]+)$';
  static const _validatePattern = r'^/api/customer/quotes/([0-9]+)/validate$';
  static const _repricePattern = r'^/api/customer/quotes/([0-9]+)/reprice$';
  static const _maximumBodyBytes = 65536;

  final QuoteService _service;

  bool matches(HttpRequest request) {
    final path = request.uri.path;
    final method = request.method;
    return (path == _regionsPath && method == 'GET') ||
        (path == _basePath && method == 'POST') ||
        (RegExp(_quotePattern).hasMatch(path) && method == 'GET') ||
        (RegExp(_validatePattern).hasMatch(path) && method == 'POST') ||
        (RegExp(_repricePattern).hasMatch(path) && method == 'POST');
  }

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
      final path = request.uri.path;
      if (path == _regionsPath && request.method == 'GET') {
        if (request.uri.queryParametersAll.isNotEmpty) {
          return await _invalid(request.response);
        }
        final regions = await _service.listAvailableRegions();
        return await _respond(request.response, HttpStatus.ok, {
          'regions': regions,
        });
      }
      if (path == _basePath && request.method == 'POST') {
        if (request.uri.queryParametersAll.isNotEmpty) {
          return await _invalid(request.response);
        }
        final body = await _readJsonObject(request);
        final quoteRequest = body == null ? null : _quoteRequestFromBody(body);
        if (quoteRequest == null) return await _invalid(request.response);
        final quote = await _service.createQuote(
          customerAccountId: claims.accountId,
          request: quoteRequest,
        );
        return await _respond(request.response, HttpStatus.created, {
          'quote': quote.toJson(),
        });
      }

      final quoteMatch = RegExp(_quotePattern).firstMatch(path);
      if (quoteMatch != null && request.method == 'GET') {
        if (request.uri.queryParametersAll.isNotEmpty) {
          return await _invalid(request.response);
        }
        final quoteId = _positiveInt(quoteMatch.group(1)!);
        if (quoteId == null) return await _invalid(request.response);
        final quote = await _service.getQuote(
          customerAccountId: claims.accountId,
          quoteId: quoteId,
        );
        return await _respond(request.response, HttpStatus.ok, {
          'quote': quote.toJson(),
        });
      }

      final validationMatch = RegExp(_validatePattern).firstMatch(path);
      if (validationMatch != null && request.method == 'POST') {
        if (request.uri.queryParametersAll.isNotEmpty ||
            !await _isEmptyJsonBody(request)) {
          return await _invalid(request.response);
        }
        final quoteId = _positiveInt(validationMatch.group(1)!);
        if (quoteId == null) return await _invalid(request.response);
        final result = await _service.validateQuote(
          customerAccountId: claims.accountId,
          quoteId: quoteId,
        );
        return await _respond(request.response, HttpStatus.ok, {
          'validation': result.toJson(),
        });
      }

      final repriceMatch = RegExp(_repricePattern).firstMatch(path);
      if (repriceMatch != null && request.method == 'POST') {
        if (request.uri.queryParametersAll.isNotEmpty ||
            !await _isEmptyJsonBody(request)) {
          return await _invalid(request.response);
        }
        final quoteId = _positiveInt(repriceMatch.group(1)!);
        if (quoteId == null) return await _invalid(request.response);
        final result = await _service.repriceQuote(
          customerAccountId: claims.accountId,
          quoteId: quoteId,
        );
        return await _respond(request.response, HttpStatus.ok, {
          'reprice': result.toJson(),
        });
      }
      return await _notFound(request.response);
    } on QuoteAuthorizationException {
      return await _forbidden(request.response);
    } on QuoteNotFoundException {
      return await _notFound(request.response);
    } on QuoteValidationException {
      return await _invalid(request.response);
    } on QuoteUnsupportedIntentException {
      return await _respond(request.response, HttpStatus.unprocessableEntity, {
        'error': 'unsupported_intent',
      });
    } on QuoteContextUnavailableException {
      return await _respond(request.response, HttpStatus.unprocessableEntity, {
        'error': 'quote_context_unavailable',
      });
    } on QuoteSourceUnavailableException {
      return await _respond(request.response, HttpStatus.conflict, {
        'error': 'quote_source_unavailable',
      });
    } on QuoteConflictException {
      return await _respond(request.response, HttpStatus.conflict, {
        'error': 'quote_conflict',
      });
    } on QuotePricingException catch (error) {
      return await _respond(request.response, HttpStatus.unprocessableEntity, {
        'error': error.code.name,
      });
    } on FormatException {
      return await _invalid(request.response);
    } catch (_) {
      return await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
  }

  static QuoteRequest? _quoteRequestFromBody(Map<String, dynamic> body) {
    const requiredKeys = {
      'lines',
      'deliveryRegionKey',
      'reportCurrency',
      'optionalCustomerFeeAccepted',
    };
    const optionalKeys = {'couponCode', 'loyaltyRedemptionRequested'};
    if (!body.keys.toSet().containsAll(requiredKeys) ||
        body.keys.any(
          (key) => !requiredKeys.contains(key) && !optionalKeys.contains(key),
        )) {
      return null;
    }
    final rawLines = body['lines'];
    final deliveryRegionKey = body['deliveryRegionKey'];
    final reportCurrency = _enumValue(
      FxCurrency.values,
      body['reportCurrency'],
    );
    final optionalCustomerFeeAccepted = body['optionalCustomerFeeAccepted'];
    final couponCode = body['couponCode'];
    final loyaltyRedemptionRequested = body['loyaltyRedemptionRequested'];
    if (rawLines is! List ||
        rawLines.isEmpty ||
        deliveryRegionKey is! String ||
        deliveryRegionKey.trim().isEmpty ||
        reportCurrency == null ||
        optionalCustomerFeeAccepted is! bool ||
        (body.containsKey('couponCode') &&
            couponCode != null &&
            couponCode is! String) ||
        (body.containsKey('loyaltyRedemptionRequested') &&
            loyaltyRedemptionRequested is! bool)) {
      return null;
    }
    final lines = <QuoteLineRequest>[];
    for (final rawLine in rawLines) {
      if (rawLine is! Map<String, dynamic> ||
          !_hasExactKeys(rawLine, const {
            'storeId',
            'branchId',
            'productId',
            'quantity',
          })) {
        return null;
      }
      final storeId = rawLine['storeId'];
      final branchId = rawLine['branchId'];
      final productId = rawLine['productId'];
      final quantity = rawLine['quantity'];
      if (storeId is! int ||
          storeId <= 0 ||
          branchId is! int ||
          branchId <= 0 ||
          productId is! int ||
          productId <= 0 ||
          quantity is! int ||
          quantity <= 0) {
        return null;
      }
      lines.add(
        QuoteLineRequest(
          storeId: storeId,
          branchId: branchId,
          productId: productId,
          quantity: quantity,
        ),
      );
    }
    return QuoteRequest(
      lines: List.unmodifiable(lines),
      deliveryRegionKey: deliveryRegionKey,
      reportCurrency: reportCurrency,
      optionalCustomerFeeAccepted: optionalCustomerFeeAccepted,
      couponCode: couponCode as String?,
      loyaltyRedemptionRequested: loyaltyRedemptionRequested as bool? ?? false,
    );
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

  static Future<bool> _isEmptyJsonBody(HttpRequest request) async {
    if (request.contentLength > 2) return false;
    try {
      final bytes = <int>[];
      await for (final chunk in request) {
        if (bytes.length + chunk.length > 2) return false;
        bytes.addAll(chunk);
      }
      if (bytes.isEmpty) return true;
      final decoded = jsonDecode(utf8.decode(bytes));
      return decoded is Map<String, dynamic> && decoded.isEmpty;
    } on FormatException {
      return false;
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

  static T? _enumValue<T extends Enum>(List<T> values, Object? value) {
    if (value is! String) return null;
    for (final candidate in values) {
      if (candidate.name == value) return candidate;
    }
    return null;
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
