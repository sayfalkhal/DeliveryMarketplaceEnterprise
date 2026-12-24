import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_models.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_repository.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_service.dart';

final class PromotionCouponRoutes {
  PromotionCouponRoutes(this._service);

  static const _basePath = '/api/admin/promotions/coupons';
  static const _previewPath = '$_basePath/preview';
  static const _couponPattern = r'^/api/admin/promotions/coupons/([0-9]+)$';
  static const _usesPattern = r'^/api/admin/promotions/coupons/([0-9]+)/uses$';
  static const _maximumBodyBytes = 8192;

  final PromotionCouponService _service;

  bool matches(HttpRequest request) {
    final path = request.uri.path;
    final method = request.method;
    return (path == _basePath && const {'GET', 'POST'}.contains(method)) ||
        (path == _previewPath && method == 'GET') ||
        (RegExp(_usesPattern).hasMatch(path) && method == 'GET') ||
        (RegExp(_couponPattern).hasMatch(path) &&
            const {'GET', 'PATCH'}.contains(method));
  }

  Future<void> handle(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    if (!matches(request)) return await _notFound(request.response);
    try {
      final path = request.uri.path;
      if (path == _basePath && request.method == 'GET') {
        if (request.uri.queryParametersAll.isNotEmpty) {
          return await _invalid(request.response);
        }
        final coupons = await _service.list(actorAccountId);
        return await _respond(request.response, HttpStatus.ok, {
          'coupons': [for (final coupon in coupons) coupon.toJson()],
        });
      }
      if (path == _basePath && request.method == 'POST') {
        if (request.uri.queryParametersAll.isNotEmpty) {
          return await _invalid(request.response);
        }
        final body = await _readJsonObject(request);
        final terms = body == null ? null : _termsFromBody(body);
        if (terms == null) return await _invalid(request.response);
        final coupon = await _service.create(actorAccountId, terms);
        return await _respond(request.response, HttpStatus.created, {
          'coupon': coupon.toJson(),
        });
      }
      if (path == _previewPath && request.method == 'GET') {
        final query = request.uri.queryParametersAll;
        if (query.length != 2 ||
            !query.containsKey('code') ||
            !query.containsKey('atUtc') ||
            query['code']?.length != 1 ||
            query['atUtc']?.length != 1) {
          return await _invalid(request.response);
        }
        final code = query['code']!.single;
        final atUtc = _parseUtcDateTime(query['atUtc']!.single);
        if (code.trim().isEmpty || atUtc == null) {
          return await _invalid(request.response);
        }
        final preview = await _service.preview(actorAccountId, code, atUtc);
        return await _respond(request.response, HttpStatus.ok, {
          'preview': preview.toJson(),
        });
      }
      final usesMatch = RegExp(_usesPattern).firstMatch(path);
      if (usesMatch != null && request.method == 'GET') {
        final couponId = _positiveInt(usesMatch.group(1)!);
        if (couponId == null || request.uri.queryParametersAll.isNotEmpty) {
          return await _invalid(request.response);
        }
        final uses = await _service.listUses(actorAccountId, couponId);
        return await _respond(request.response, HttpStatus.ok, {
          'uses': [for (final use in uses) use.toJson()],
        });
      }
      final couponMatch = RegExp(_couponPattern).firstMatch(path);
      if (couponMatch != null) {
        final couponId = _positiveInt(couponMatch.group(1)!);
        if (couponId == null || request.uri.queryParametersAll.isNotEmpty) {
          return await _invalid(request.response);
        }
        if (request.method == 'GET') {
          final coupon = await _service.get(actorAccountId, couponId);
          return await _respond(request.response, HttpStatus.ok, {
            'coupon': coupon.toJson(),
          });
        }
        final body = await _readJsonObject(request);
        final enabled = body?['enabled'];
        if (body == null ||
            !_hasExactKeys(body, const {'enabled'}) ||
            enabled is! bool) {
          return await _invalid(request.response);
        }
        final coupon = await _service.setEnabled(
          actorAccountId,
          couponId,
          enabled,
        );
        return await _respond(request.response, HttpStatus.ok, {
          'coupon': coupon.toJson(),
        });
      }
      return await _notFound(request.response);
    } on PromotionCouponAuthorizationException {
      return await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
    } on PromotionCouponNotFoundException {
      return await _notFound(request.response);
    } on PromotionCouponConflictException {
      return await _respond(request.response, HttpStatus.conflict, {
        'error': 'conflict',
      });
    } on PromotionCouponPromotionInactiveException {
      return await _respond(request.response, HttpStatus.conflict, {
        'error': 'promotion_inactive',
      });
    } on PromotionCouponValidationException {
      return await _invalid(request.response);
    } on FormatException {
      return await _invalid(request.response);
    } catch (_) {
      return await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
  }

  static PromotionCouponTerms? _termsFromBody(Map<String, dynamic> body) {
    if (!_hasExactKeys(body, const {
      'promotionVersionId',
      'code',
      'enabled',
      'startsAtUtc',
      'endsAtUtc',
      'maximumUses',
    })) {
      return null;
    }
    final promotionVersionId = body['promotionVersionId'];
    final code = body['code'];
    final enabled = body['enabled'];
    final startsAtUtcText = body['startsAtUtc'];
    final endsAtUtcText = body['endsAtUtc'];
    final maximumUses = body['maximumUses'];
    if (promotionVersionId is! int ||
        promotionVersionId <= 0 ||
        code is! String ||
        code.trim().isEmpty ||
        enabled is! bool ||
        startsAtUtcText is! String ||
        (endsAtUtcText != null && endsAtUtcText is! String) ||
        (maximumUses != null && (maximumUses is! int || maximumUses <= 0))) {
      return null;
    }
    final startsAtUtc = _parseUtcDateTime(startsAtUtcText);
    final endsAtUtc = endsAtUtcText == null
        ? null
        : _parseUtcDateTime(endsAtUtcText as String);
    if (startsAtUtc == null || (endsAtUtcText != null && endsAtUtc == null)) {
      return null;
    }
    return PromotionCouponTerms(
      promotionVersionId: promotionVersionId,
      code: code,
      enabled: enabled,
      startsAtUtc: startsAtUtc,
      endsAtUtc: endsAtUtc,
      maximumUses: maximumUses as int?,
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

  static DateTime? _parseUtcDateTime(String value) {
    if (!RegExp(r'(?:Z|[+-][0-9]{2}:[0-9]{2})$').hasMatch(value)) {
      return null;
    }
    final parsed = DateTime.tryParse(value);
    return parsed?.toUtc();
  }

  static Future<void> _invalid(HttpResponse response) =>
      _respond(response, HttpStatus.badRequest, {'error': 'invalid_request'});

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
