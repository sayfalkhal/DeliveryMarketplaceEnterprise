import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/cart/customer_cart.dart';
import 'package:delivery_marketplace_api/cart/customer_cart_service.dart';

final class CustomerCartRoutes {
  CustomerCartRoutes(this._service);

  static const _path = '/api/customer/cart';
  static final _linePath = RegExp(r'^/api/customer/cart/lines/([0-9]+)$');
  static const _maximumBodyBytes = 4096;

  final CustomerCartService _service;

  bool matches(HttpRequest request) =>
      (request.uri.path == _path &&
          const {'GET', 'POST'}.contains(request.method)) ||
      (request.method == 'PATCH' && _linePath.hasMatch(request.uri.path)) ||
      (request.method == 'DELETE' && _linePath.hasMatch(request.uri.path));

  Future<void> handle(
    HttpRequest request, {
    required SessionClaims claims,
  }) async {
    if (!matches(request))
      return _respond(request.response, HttpStatus.notFound, {
        'error': 'not_found',
      });
    if (claims.principalKind != SessionPrincipalKind.customer ||
        claims.accountId <= 0) {
      return _respond(request.response, HttpStatus.unauthorized, {
        'error': 'unauthorized',
      });
    }
    try {
      if (request.method != 'DELETE' &&
          request.uri.queryParametersAll.isNotEmpty) {
        return await _invalid(request.response);
      }
      if (request.uri.path == _path && request.method == 'GET') {
        if (request.uri.queryParametersAll.isNotEmpty)
          return await _invalid(request.response);
        return await _respond(
          request.response,
          HttpStatus.ok,
          (await _service.read(claims.accountId)).toJson(),
        );
      }
      final body = await _readObject(request);
      if (body == null) return await _invalid(request.response);
      if (request.uri.path == _path && request.method == 'POST') {
        if (!_exactKeys(body, const {
          'expectedVersion',
          'storeId',
          'branchId',
          'productId',
          'quantity',
          'customerNote',
        })) {
          return await _invalid(request.response);
        }
        final note = body['customerNote'];
        if (body['expectedVersion'] is! int ||
            body['storeId'] is! int ||
            body['branchId'] is! int ||
            body['productId'] is! int ||
            body['quantity'] is! int ||
            note is! String)
          return await _invalid(request.response);
        final cart = await _service.add(
          customerAccountId: claims.accountId,
          expectedVersion: body['expectedVersion'] as int,
          input: CustomerCartLineInput(
            storeId: body['storeId'] as int,
            branchId: body['branchId'] as int,
            productId: body['productId'] as int,
            quantity: body['quantity'] as int,
            customerNote: note,
          ),
        );
        return await _respond(request.response, HttpStatus.ok, cart.toJson());
      }
      final lineId = int.tryParse(
        _linePath.firstMatch(request.uri.path)!.group(1)!,
      );
      if (lineId == null || lineId <= 0)
        return await _invalid(request.response);
      if (request.method == 'DELETE') {
        final query = request.uri.queryParametersAll;
        final expectedVersion = int.tryParse(
          query['expectedVersion']?.singleOrNull ?? '',
        );
        if (body.isNotEmpty ||
            query.keys.length != 1 ||
            !query.containsKey('expectedVersion') ||
            expectedVersion == null) {
          return await _invalid(request.response);
        }
        final cart = await _service.remove(
          customerAccountId: claims.accountId,
          expectedVersion: expectedVersion,
          cartLineId: lineId,
        );
        return await _respond(request.response, HttpStatus.ok, cart.toJson());
      }
      if (body['expectedVersion'] is! int)
        return await _invalid(request.response);
      if (request.method == 'PATCH') {
        if (!_exactKeys(body, const {
              'expectedVersion',
              'quantity',
              'customerNote',
            }) ||
            body['quantity'] is! int ||
            body['customerNote'] is! String)
          return await _invalid(request.response);
        final cart = await _service.update(
          customerAccountId: claims.accountId,
          expectedVersion: body['expectedVersion'] as int,
          cartLineId: lineId,
          quantity: body['quantity'] as int,
          customerNote: body['customerNote'] as String,
        );
        return await _respond(request.response, HttpStatus.ok, cart.toJson());
      }
    } on CustomerCartConflictException {
      return _respond(request.response, HttpStatus.conflict, {
        'error': 'cart_version_conflict',
      });
    } on CustomerCartLineNotFoundException {
      return _respond(request.response, HttpStatus.notFound, {
        'error': 'cart_line_not_found',
      });
    } on CustomerCartItemUnavailableException {
      return _respond(request.response, HttpStatus.conflict, {
        'error': 'cart_item_unavailable',
      });
    } on CustomerCartValidationException {
      return _invalid(request.response);
    } on FormatException {
      return _invalid(request.response);
    } catch (_) {
      return _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
  }

  static bool _exactKeys(Map<String, dynamic> body, Set<String> keys) =>
      body.keys.toSet().length == keys.length &&
      body.keys.toSet().containsAll(keys);

  static Future<Map<String, dynamic>?> _readObject(HttpRequest request) async {
    if (request.contentLength > _maximumBodyBytes) return null;
    final bytes = <int>[];
    try {
      await for (final chunk in request) {
        if (bytes.length + chunk.length > _maximumBodyBytes) return null;
        bytes.addAll(chunk);
      }
      if (bytes.isEmpty) return <String, dynamic>{};
      final decoded = jsonDecode(utf8.decode(bytes));
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  static Future<void> _respond(
    HttpResponse response,
    int status,
    Object body,
  ) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.write(jsonEncode(body));
    await response.close();
  }

  static Future<void> _invalid(HttpResponse response) =>
      _respond(response, HttpStatus.badRequest, {'error': 'invalid_request'});
}
