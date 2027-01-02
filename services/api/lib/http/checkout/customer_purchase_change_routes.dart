import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/checkout/customer_purchase_change_service.dart';

final class CustomerPurchaseChangeRoutes {
  const CustomerPurchaseChangeRoutes(this._service);
  final CustomerPurchaseChangeService _service;

  static final _courierCollection = RegExp(
    r'^/api/delivery/orders/([1-9][0-9]*)/units/([1-9][0-9]*)/purchase-change-proposals$',
  );
  static final _customerCollection = RegExp(
    r'^/api/customer/orders/([1-9][0-9]*)/units/([1-9][0-9]*)/purchase-change-proposals$',
  );
  static final _customerDecision = RegExp(
    r'^/api/customer/orders/([1-9][0-9]*)/units/([1-9][0-9]*)/purchase-change-proposals/([1-9][0-9]*)/(approve|reject)$',
  );

  bool matches(HttpRequest request) =>
      _courierCollection.hasMatch(request.uri.path) ||
      _customerCollection.hasMatch(request.uri.path) ||
      _customerDecision.hasMatch(request.uri.path);

  Future<bool> handle(
    HttpRequest request, {
    required SessionClaims claims,
  }) async {
    if (!matches(request)) return false;
    try {
      if (request.uri.queryParametersAll.isNotEmpty) {
        await _respond(request.response, HttpStatus.badRequest, {
          'error': 'invalid_request',
        });
        return true;
      }
      final courier = _courierCollection.firstMatch(request.uri.path);
      final customer = _customerCollection.firstMatch(request.uri.path);
      final decision = _customerDecision.firstMatch(request.uri.path);
      if (courier != null) {
        if (claims.principalKind != SessionPrincipalKind.employee ||
            claims.accountId <= 0) {
          await _respond(request.response, HttpStatus.unauthorized, {
            'error': 'unauthorized',
          });
          return true;
        }
        final orderId = int.parse(courier[1]!);
        final unitId = int.parse(courier[2]!);
        if (request.method == 'GET') {
          final proposals = await _service.listForCourier(
            courierAccountId: claims.accountId,
            orderId: orderId,
            deliveryUnitId: unitId,
          );
          await _respond(request.response, HttpStatus.ok, {
            'proposals': proposals,
          });
          return true;
        }
        if (request.method != 'POST') {
          await _respond(request.response, HttpStatus.methodNotAllowed, {
            'error': 'method_not_allowed',
          });
          return true;
        }
        final body = await _readBody(request);
        final input = body == null ? null : _parseProposal(body);
        if (input == null) {
          await _respond(request.response, HttpStatus.badRequest, {
            'error': 'invalid_request',
          });
          return true;
        }
        final result = await _service.createProposal(
          courierAccountId: claims.accountId,
          orderId: orderId,
          deliveryUnitId: unitId,
          expectedOrderVersion: input['expectedOrderVersion']! as int,
          expectedUnitVersion: input['expectedUnitVersion']! as int,
          sourceLineKey: input['sourceLineKey']! as String,
          expectedActualRevision: input['expectedActualRevision']! as int,
          changeKind: input['changeKind']! as String,
          proposedProductId: input['proposedProductId'] as int?,
          proposedQuantity: input['proposedQuantity'] as int?,
          idempotencyKey: input['idempotencyKey']! as String,
        );
        await _respond(request.response, HttpStatus.created, result);
        return true;
      }
      if (customer != null) {
        if (claims.principalKind != SessionPrincipalKind.customer ||
            claims.accountId <= 0) {
          await _respond(request.response, HttpStatus.unauthorized, {
            'error': 'unauthorized',
          });
          return true;
        }
        if (request.method != 'GET') {
          await _respond(request.response, HttpStatus.methodNotAllowed, {
            'error': 'method_not_allowed',
          });
          return true;
        }
        final proposals = await _service.listForCustomer(
          customerAccountId: claims.accountId,
          orderId: int.parse(customer[1]!),
          deliveryUnitId: int.parse(customer[2]!),
        );
        await _respond(request.response, HttpStatus.ok, {
          'proposals': proposals,
        });
        return true;
      }
      if (decision != null) {
        if (claims.principalKind != SessionPrincipalKind.customer ||
            claims.accountId <= 0) {
          await _respond(request.response, HttpStatus.unauthorized, {
            'error': 'unauthorized',
          });
          return true;
        }
        if (request.method != 'POST') {
          await _respond(request.response, HttpStatus.methodNotAllowed, {
            'error': 'method_not_allowed',
          });
          return true;
        }
        final body = await _readBody(request);
        if (body == null ||
            body.length != 2 ||
            body['expectedProposalRevision'] is! int ||
            body['idempotencyKey'] is! String) {
          await _respond(request.response, HttpStatus.badRequest, {
            'error': 'invalid_request',
          });
          return true;
        }
        final result = await _service.decide(
          customerAccountId: claims.accountId,
          orderId: int.parse(decision[1]!),
          deliveryUnitId: int.parse(decision[2]!),
          proposalId: int.parse(decision[3]!),
          expectedProposalRevision: body['expectedProposalRevision'] as int,
          decision: decision[4] == 'approve' ? 'approved' : 'rejected',
          idempotencyKey: body['idempotencyKey'] as String,
        );
        await _respond(request.response, HttpStatus.ok, result);
        return true;
      }
      return false;
    } on CustomerPurchaseChangeAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
    } on CustomerPurchaseChangeNotFoundException catch (error) {
      await _respond(request.response, HttpStatus.notFound, {
        'error': error.code,
      });
    } on CustomerPurchaseChangeConflictException catch (error) {
      await _respond(request.response, HttpStatus.conflict, {
        'error': error.code,
      });
    } on CustomerPurchaseChangeValidationException catch (error) {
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

  static Map<String, Object?>? _parseProposal(Map<String, dynamic> body) {
    const required = {
      'expectedOrderVersion',
      'expectedUnitVersion',
      'sourceLineKey',
      'expectedActualRevision',
      'changeKind',
      'idempotencyKey',
    };
    const allowed = {...required, 'proposedProductId', 'proposedQuantity'};
    if (!body.keys.toSet().containsAll(required) ||
        body.keys.any((key) => !allowed.contains(key)) ||
        body['expectedOrderVersion'] is! int ||
        body['expectedUnitVersion'] is! int ||
        body['sourceLineKey'] is! String ||
        body['expectedActualRevision'] is! int ||
        body['changeKind'] is! String ||
        body['idempotencyKey'] is! String ||
        (body.containsKey('proposedProductId') &&
            body['proposedProductId'] is! int) ||
        (body.containsKey('proposedQuantity') &&
            body['proposedQuantity'] is! int))
      return null;
    return Map<String, Object?>.from(body);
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
    int status,
    Map<String, Object?> body,
  ) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.write(jsonEncode(body));
    await response.close();
  }
}
