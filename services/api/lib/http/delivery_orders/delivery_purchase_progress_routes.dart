import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/delivery_orders/delivery_purchase_progress_service.dart';
import 'package:delivery_marketplace_api/delivery_orders/delivery_order_execution_service.dart';

final class DeliveryPurchaseProgressRoutes {
  const DeliveryPurchaseProgressRoutes(this._service);

  static final _checklistPath = RegExp(
    r'^/api/delivery/orders/([0-9]+)/units/([0-9]+)/purchase-checklist$',
  );
  static final _visitPath = RegExp(
    r'^/api/delivery/orders/([0-9]+)/units/([0-9]+)/purchase-checklist/stores/([0-9]+)/branches/([0-9]+)/visit$',
  );
  static final _actualPath = RegExp(
    r'^/api/delivery/orders/([0-9]+)/units/([0-9]+)/purchase-checklist/lines/(catalog:[1-9][0-9]*)$',
  );

  final DeliveryPurchaseProgressService _service;

  bool matches(HttpRequest request) {
    final method = request.method;
    final path = request.uri.path;
    return (method == 'GET' && _checklistPath.hasMatch(path)) ||
        (method == 'PUT' &&
            (_visitPath.hasMatch(path) || _actualPath.hasMatch(path)));
  }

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
      final checklistMatch = _checklistPath.firstMatch(request.uri.path);
      if (checklistMatch != null) {
        final orderId = _positivePathInt(checklistMatch.group(1));
        final unitId = _positivePathInt(checklistMatch.group(2));
        if (orderId == null || unitId == null) {
          await _badRequest(request.response);
          return true;
        }
        final checklist = await _service.readChecklist(
          courierAccountId: claims.accountId,
          orderId: orderId,
          deliveryUnitId: unitId,
        );
        await _respond(request.response, HttpStatus.ok, checklist.toJson());
        return true;
      }

      final visitMatch = _visitPath.firstMatch(request.uri.path);
      if (visitMatch != null) {
        final orderId = _positivePathInt(visitMatch.group(1));
        final unitId = _positivePathInt(visitMatch.group(2));
        final storeId = _positivePathInt(visitMatch.group(3));
        final branchId = _positivePathInt(visitMatch.group(4));
        final body = await _readObject(request);
        if (orderId == null ||
            unitId == null ||
            storeId == null ||
            branchId == null ||
            body == null ||
            !_hasOnly(body, {
              'visited',
              'expectedOrderVersion',
              'expectedUnitVersion',
              'idempotencyKey',
            }) ||
            body['visited'] != true ||
            body['expectedOrderVersion'] is! int ||
            body['expectedUnitVersion'] is! int ||
            body['idempotencyKey'] is! String) {
          await _badRequest(request.response);
          return true;
        }
        final visit = await _service.recordBranchVisit(
          courierAccountId: claims.accountId,
          orderId: orderId,
          deliveryUnitId: unitId,
          storeId: storeId,
          branchId: branchId,
          expectedOrderVersion: body['expectedOrderVersion'] as int,
          expectedUnitVersion: body['expectedUnitVersion'] as int,
          idempotencyKey: body['idempotencyKey'] as String,
        );
        await _respond(request.response, HttpStatus.ok, {
          'visit': visit.toJson(),
        });
        return true;
      }

      final actualMatch = _actualPath.firstMatch(request.uri.path);
      if (actualMatch != null) {
        final orderId = _positivePathInt(actualMatch.group(1));
        final unitId = _positivePathInt(actualMatch.group(2));
        final lineKey = actualMatch.group(3)!;
        final body = await _readObject(request);
        if (orderId == null ||
            unitId == null ||
            body == null ||
            !_hasOnly(body, {
              'expectedOrderVersion',
              'expectedUnitVersion',
              'expectedActualRevision',
              'actualQuantity',
              'actualUnitPriceMinor',
              'currency',
              'idempotencyKey',
            }) ||
            body['expectedOrderVersion'] is! int ||
            body['expectedUnitVersion'] is! int ||
            body['expectedActualRevision'] is! int ||
            body['actualQuantity'] is! int ||
            (body['actualUnitPriceMinor'] != null &&
                body['actualUnitPriceMinor'] is! String) ||
            (body['currency'] != null && body['currency'] is! String) ||
            body['idempotencyKey'] is! String) {
          await _badRequest(request.response);
          return true;
        }
        final result = await _service.recordLineActual(
          courierAccountId: claims.accountId,
          orderId: orderId,
          deliveryUnitId: unitId,
          sourceLineKey: lineKey,
          expectedOrderVersion: body['expectedOrderVersion'] as int,
          expectedUnitVersion: body['expectedUnitVersion'] as int,
          expectedActualRevision: body['expectedActualRevision'] as int,
          actualQuantity: body['actualQuantity'] as int,
          actualUnitPriceMinor: body['actualUnitPriceMinor'] as String?,
          currency: body['currency'] as String?,
          idempotencyKey: body['idempotencyKey'] as String,
        );
        await _respond(request.response, HttpStatus.ok, result.toJson());
        return true;
      }
      return false;
    } on DeliveryPurchaseProgressValidationException {
      await _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
    } on DeliveryPurchaseProgressAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
    } on DeliveryPurchaseProgressNotFoundException {
      await _respond(request.response, HttpStatus.notFound, {
        'error': 'order_or_unit_not_found',
      });
    } on DeliveryPurchaseProgressConflictException catch (error) {
      await _respond(request.response, HttpStatus.conflict, {
        'error': error.code,
      });
    } on DeliveryOrderExecutionAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
    } on DeliveryOrderExecutionNotFoundException {
      await _respond(request.response, HttpStatus.notFound, {
        'error': 'order_or_unit_not_found',
      });
    } on DeliveryOrderExecutionConflictException catch (error) {
      await _respond(request.response, HttpStatus.conflict, {
        'error': error.code,
      });
    } on DeliveryOrderExecutionValidationException {
      await _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
    } catch (_) {
      await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
    return true;
  }

  static Future<Map<String, Object?>?> _readObject(HttpRequest request) async {
    try {
      final text = await request
          .cast<List<int>>()
          .transform(utf8.decoder)
          .join();
      if (text.length > 65536) return null;
      final decoded = jsonDecode(text);
      return decoded is Map ? Map<String, Object?>.from(decoded) : null;
    } on FormatException {
      return null;
    }
  }

  static bool _hasOnly(Map<String, Object?> value, Set<String> keys) =>
      value.keys.every(keys.contains);

  static int? _positivePathInt(String? value) {
    if (value == null || !RegExp(r'^[1-9][0-9]{0,18}$').hasMatch(value)) {
      return null;
    }
    final parsed = int.tryParse(value);
    return parsed != null && parsed <= 0x7fffffffffffffff ? parsed : null;
  }

  static Future<void> _badRequest(HttpResponse response) =>
      _respond(response, HttpStatus.badRequest, {'error': 'invalid_request'});

  static Future<void> _respond(
    HttpResponse response,
    int status,
    Map<String, Object?> body,
  ) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.headers.set('cache-control', 'no-store');
    response.write(jsonEncode(body));
    await response.close();
  }
}
