import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/delivery_orders/delivery_assignment_service.dart';
import 'package:delivery_marketplace_api/delivery_orders/delivery_order_execution_service.dart';

final class DeliveryAssignmentRoutes {
  const DeliveryAssignmentRoutes(this._service);

  static const settingsPath = '/api/admin/delivery-assignment/settings';
  static final _offerPath = RegExp(
    r'^/api/admin/orders/([0-9]+)/delivery-units/([0-9]+)/offers$',
  );
  static final _expirePath = RegExp(
    r'^/api/admin/orders/([0-9]+)/delivery-units/([0-9]+)/offers/([A-Za-z0-9._:-]{1,200})/expire$',
  );
  static const courierOffersPath = '/api/delivery/offers';
  static final _respondPath = RegExp(
    r'^/api/delivery/orders/([0-9]+)/units/([0-9]+)/offers/([A-Za-z0-9._:-]{1,200})/(accept|reject)$',
  );

  final DeliveryAssignmentService _service;

  bool matches(HttpRequest request) {
    final path = request.uri.path;
    final method = request.method;
    return (path == settingsPath && (method == 'GET' || method == 'PUT')) ||
        (path == courierOffersPath && method == 'GET') ||
        (_offerPath.hasMatch(path) && method == 'POST') ||
        (_expirePath.hasMatch(path) && method == 'POST') ||
        (_respondPath.hasMatch(path) && method == 'POST');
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
      if (request.uri.path == settingsPath && request.method == 'GET') {
        final settings = await _service.readSettings(
          actorAccountId: claims.accountId,
        );
        await _respond(request.response, HttpStatus.ok, {
          'settings': settings.toJson(),
        });
        return true;
      }
      if (request.uri.path == settingsPath && request.method == 'PUT') {
        final body = await _readObject(request);
        if (body == null ||
            !_hasOnly(body, {'expectedRevision', 'timeoutSeconds'}) ||
            body['expectedRevision'] is! int ||
            (body['timeoutSeconds'] != null &&
                body['timeoutSeconds'] is! int)) {
          await _badRequest(request.response);
          return true;
        }
        final settings = await _service.updateSettings(
          actorAccountId: claims.accountId,
          expectedRevision: body['expectedRevision'] as int,
          timeoutSeconds: body['timeoutSeconds'] as int?,
        );
        await _respond(request.response, HttpStatus.ok, {
          'settings': settings.toJson(),
        });
        return true;
      }
      if (request.uri.path == courierOffersPath && request.method == 'GET') {
        final offers = await _service.listOffers(
          courierAccountId: claims.accountId,
        );
        await _respond(request.response, HttpStatus.ok, {
          'offers': [for (final offer in offers) offer.toJson()],
        });
        return true;
      }

      final offerMatch = _offerPath.firstMatch(request.uri.path);
      if (offerMatch != null) {
        final orderId = _positivePathInt(offerMatch.group(1));
        final unitId = _positivePathInt(offerMatch.group(2));
        final body = await _readObject(request);
        if (orderId == null ||
            unitId == null ||
            body == null ||
            !_hasOnly(body, {
              'targetAccountId',
              'expectedOrderVersion',
              'expectedUnitVersion',
              'expectedOrderStatus',
              'expectedUnitStatus',
              'idempotencyKey',
              'operationReference',
            }) ||
            body['targetAccountId'] is! int ||
            body['expectedOrderVersion'] is! int ||
            body['expectedUnitVersion'] is! int ||
            body['expectedOrderStatus'] is! String ||
            body['expectedUnitStatus'] is! String ||
            body['idempotencyKey'] is! String ||
            body['operationReference'] is! String) {
          await _badRequest(request.response);
          return true;
        }
        final offer = await _service.offer(
          actorAccountId: claims.accountId,
          orderId: orderId,
          deliveryUnitId: unitId,
          targetAccountId: body['targetAccountId'] as int,
          expectedOrderVersion: body['expectedOrderVersion'] as int,
          expectedUnitVersion: body['expectedUnitVersion'] as int,
          expectedOrderStatus: body['expectedOrderStatus'] as String,
          expectedUnitStatus: body['expectedUnitStatus'] as String,
          idempotencyKey: body['idempotencyKey'] as String,
          operationReference: body['operationReference'] as String,
        );
        await _respond(request.response, HttpStatus.ok, {
          'offer': offer.toJson(),
        });
        return true;
      }

      final expireMatch = _expirePath.firstMatch(request.uri.path);
      if (expireMatch != null) {
        final orderId = _positivePathInt(expireMatch.group(1));
        final unitId = _positivePathInt(expireMatch.group(2));
        final offerReference = expireMatch.group(3)!;
        final body = await _readObject(request);
        if (orderId == null ||
            unitId == null ||
            body == null ||
            !_hasOnly(body, {
              'expectedOrderVersion',
              'expectedUnitVersion',
              'expectedOrderStatus',
              'expectedUnitStatus',
              'idempotencyKey',
            }) ||
            body['expectedOrderVersion'] is! int ||
            body['expectedUnitVersion'] is! int ||
            body['expectedOrderStatus'] is! String ||
            body['expectedUnitStatus'] is! String ||
            body['idempotencyKey'] is! String) {
          await _badRequest(request.response);
          return true;
        }
        final transition = await _service.expire(
          actorAccountId: claims.accountId,
          orderId: orderId,
          deliveryUnitId: unitId,
          offerReference: offerReference,
          expectedOrderVersion: body['expectedOrderVersion'] as int,
          expectedUnitVersion: body['expectedUnitVersion'] as int,
          expectedOrderStatus: body['expectedOrderStatus'] as String,
          expectedUnitStatus: body['expectedUnitStatus'] as String,
          idempotencyKey: body['idempotencyKey'] as String,
        );
        await _respond(request.response, HttpStatus.ok, {
          'transition': transition.toJson(),
        });
        return true;
      }

      final respondMatch = _respondPath.firstMatch(request.uri.path);
      if (respondMatch != null) {
        final orderId = _positivePathInt(respondMatch.group(1));
        final unitId = _positivePathInt(respondMatch.group(2));
        final offerReference = respondMatch.group(3)!;
        final accept = respondMatch.group(4) == 'accept';
        final body = await _readObject(request);
        if (orderId == null ||
            unitId == null ||
            body == null ||
            !_hasOnly(body, {
              'expectedOrderVersion',
              'expectedUnitVersion',
              'expectedOrderStatus',
              'expectedUnitStatus',
              'idempotencyKey',
            }) ||
            body['expectedOrderVersion'] is! int ||
            body['expectedUnitVersion'] is! int ||
            body['expectedOrderStatus'] is! String ||
            body['expectedUnitStatus'] is! String ||
            body['idempotencyKey'] is! String) {
          await _badRequest(request.response);
          return true;
        }
        final transition = await _service.respond(
          courierAccountId: claims.accountId,
          orderId: orderId,
          deliveryUnitId: unitId,
          offerReference: offerReference,
          accept: accept,
          expectedOrderVersion: body['expectedOrderVersion'] as int,
          expectedUnitVersion: body['expectedUnitVersion'] as int,
          expectedOrderStatus: body['expectedOrderStatus'] as String,
          expectedUnitStatus: body['expectedUnitStatus'] as String,
          idempotencyKey: body['idempotencyKey'] as String,
        );
        await _respond(request.response, HttpStatus.ok, {
          'transition': transition.toJson(),
        });
        return true;
      }
      return false;
    } on DeliveryAssignmentValidationException {
      await _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
    } on DeliveryAssignmentAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
    } on DeliveryAssignmentIneligibleException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'courier_not_eligible',
      });
    } on DeliveryAssignmentEligibilityUnavailableException {
      await _respond(request.response, HttpStatus.serviceUnavailable, {
        'error': 'eligibility_unavailable',
      });
    } on DeliveryAssignmentPolicyNotConfiguredException {
      await _respond(request.response, HttpStatus.conflict, {
        'error': 'offer_timeout_not_configured',
      });
    } on DeliveryAssignmentConflictException catch (error) {
      await _respond(request.response, HttpStatus.conflict, {
        'error': error.code,
      });
    } on DeliveryOrderExecutionNotFoundException {
      await _respond(request.response, HttpStatus.notFound, {
        'error': 'order_or_unit_not_found',
      });
    } on DeliveryOrderExecutionAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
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

  static bool _hasOnly(Map<String, Object?> body, Set<String> fields) =>
      body.keys.toSet().difference(fields).isEmpty &&
      fields.every(body.containsKey);

  static int? _positivePathInt(String? value) {
    final parsed = int.tryParse(value ?? '');
    return parsed != null && parsed > 0 ? parsed : null;
  }

  static Future<void> _badRequest(HttpResponse response) =>
      _respond(response, HttpStatus.badRequest, {'error': 'invalid_request'});

  static Future<void> _respond(
    HttpResponse response,
    int statusCode,
    Map<String, Object?> body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.write(jsonEncode(body));
    await response.close();
  }
}
