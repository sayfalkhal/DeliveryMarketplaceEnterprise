import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/promotions/customer/customer_offer_models.dart';
import 'package:delivery_marketplace_api/promotions/customer/customer_promotion_segment_service.dart';

final class CustomerPromotionSegmentRoutes {
  CustomerPromotionSegmentRoutes(this._service);

  static const _path = '/api/admin/customer-promotion-segments';
  static final _memberPath = RegExp(
    r'^/api/admin/customer-promotion-segments/([a-z][a-z0-9._-]{0,63})/members/([0-9]+)$',
  );
  static const _maximumBodyBytes = 4096;

  final CustomerPromotionSegmentService _service;

  bool matches(HttpRequest request) =>
      (request.uri.path == _path &&
          const {'GET', 'POST'}.contains(request.method)) ||
      (_memberPath.hasMatch(request.uri.path) &&
          const {'POST', 'DELETE'}.contains(request.method));

  Future<void> handle(
    HttpRequest request, {
    required SessionClaims claims,
  }) async {
    if (!matches(request))
      return await _respond(request.response, HttpStatus.notFound, {
        'error': 'not_found',
      });
    if (claims.principalKind != SessionPrincipalKind.employee) {
      return await _respond(request.response, HttpStatus.unauthorized, {
        'error': 'unauthorized',
      });
    }
    try {
      if (request.method == 'GET') {
        if (request.uri.queryParametersAll.isNotEmpty) {
          return await _badRequest(request.response);
        }
        final segments = await _service.list(actorAccountId: claims.accountId);
        return await _respond(request.response, HttpStatus.ok, {
          'segments': [for (final segment in segments) segment.segmentKey],
        });
      }
      if (request.uri.path == _path && request.method == 'POST') {
        if (request.uri.queryParametersAll.isNotEmpty) {
          return await _badRequest(request.response);
        }
        final body = await _readObject(request);
        final key = body?['segmentKey'];
        if (body == null || body.length != 1 || key is! String) {
          return await _badRequest(request.response);
        }
        await _service.create(
          actorAccountId: claims.accountId,
          segmentKey: key,
        );
        return await _respond(request.response, HttpStatus.created, {
          'segmentKey': key,
        });
      }
      if (request.uri.queryParametersAll.isNotEmpty ||
          !await _isEmptyBody(request)) {
        return await _badRequest(request.response);
      }
      final match = _memberPath.firstMatch(request.uri.path)!;
      final segmentKey = match.group(1)!;
      final customerAccountId = int.tryParse(match.group(2)!);
      if (customerAccountId == null || customerAccountId <= 0) {
        return await _badRequest(request.response);
      }
      if (request.method == 'POST') {
        await _service.addMember(
          actorAccountId: claims.accountId,
          segmentKey: segmentKey,
          customerAccountId: customerAccountId,
        );
      } else {
        await _service.removeMember(
          actorAccountId: claims.accountId,
          segmentKey: segmentKey,
          customerAccountId: customerAccountId,
        );
      }
      return await _respond(request.response, HttpStatus.ok, {'updated': true});
    } on CustomerPromotionSegmentAuthorizationException {
      return await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
    } on CustomerPromotionSegmentNotFoundException {
      return await _respond(request.response, HttpStatus.notFound, {
        'error': 'not_found',
      });
    } on CustomerPromotionSegmentConflictException {
      return await _respond(request.response, HttpStatus.conflict, {
        'error': 'conflict',
      });
    } on CustomerOfferValidationException {
      return await _badRequest(request.response);
    } catch (_) {
      return await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
  }

  Future<Map<String, dynamic>?> _readObject(HttpRequest request) async {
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

  Future<bool> _isEmptyBody(HttpRequest request) async {
    if (request.contentLength > _maximumBodyBytes) return false;
    var hasBytes = false;
    var size = 0;
    await for (final chunk in request) {
      size += chunk.length;
      if (size > _maximumBodyBytes) return false;
      if (chunk.isNotEmpty) hasBytes = true;
    }
    return !hasBytes;
  }

  Future<void> _badRequest(HttpResponse response) =>
      _respond(response, HttpStatus.badRequest, {'error': 'invalid_request'});

  Future<void> _respond(HttpResponse response, int status, Object body) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.write(jsonEncode(body));
    await response.close();
  }
}
