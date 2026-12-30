import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/delivery_orders/delivery_unit_split_service.dart';

final class DeliveryUnitSplitRoutes {
  const DeliveryUnitSplitRoutes(this._service);

  static const settingsPath = '/api/admin/delivery-unit-split/settings';
  static final _previewPath = RegExp(
    r'^/api/admin/orders/([0-9]+)/split-preview$',
  );
  static final _splitPath = RegExp(r'^/api/admin/orders/([0-9]+)/split$');
  static const _maximumBodyBytes = 262144;

  final DeliveryUnitSplitService _service;

  bool matches(HttpRequest request) =>
      (request.uri.path == settingsPath &&
          const {'GET', 'PUT'}.contains(request.method)) ||
      (request.method == 'GET' && _previewPath.hasMatch(request.uri.path)) ||
      (request.method == 'POST' && _splitPath.hasMatch(request.uri.path));

  Future<bool> handle(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    if (!matches(request)) return false;
    if (request.uri.queryParametersAll.isNotEmpty) {
      await _invalid(request.response);
      return true;
    }
    try {
      if (request.uri.path == settingsPath) {
        if (request.method == 'GET') {
          final settings = await _service.readSettings(
            actorAccountId: actorAccountId,
          );
          await _respond(request.response, HttpStatus.ok, {
            'settings': settings.toJson(),
          });
          return true;
        }
        final body = await _readJsonObject(request);
        if (body == null ||
            !_hasExactKeys(body, const {'expectedRevision', 'enabled'}) ||
            body['expectedRevision'] is! int ||
            body['enabled'] is! bool) {
          await _invalid(request.response);
          return true;
        }
        final settings = await _service.updateSettings(
          actorAccountId: actorAccountId,
          expectedRevision: body['expectedRevision'] as int,
          enabled: body['enabled'] as bool,
        );
        await _respond(request.response, HttpStatus.ok, {
          'settings': settings.toJson(),
        });
        return true;
      }

      if (_previewPath.hasMatch(request.uri.path)) {
        final orderId = _orderId(_previewPath, request.uri.path);
        if (orderId == null) {
          await _invalid(request.response);
          return true;
        }
        final preview = await _service.preview(
          actorAccountId: actorAccountId,
          orderId: orderId,
        );
        await _respond(request.response, HttpStatus.ok, {'preview': preview});
        return true;
      }

      final orderId = _orderId(_splitPath, request.uri.path);
      if (orderId == null) {
        await _invalid(request.response);
        return true;
      }
      final body = await _readJsonObject(request);
      final splitRequest = body == null ? null : _splitRequest(body);
      if (splitRequest == null) {
        await _invalid(request.response);
        return true;
      }
      final result = await _service.split(
        actorAccountId: actorAccountId,
        orderId: orderId,
        request: splitRequest,
      );
      await _respond(request.response, HttpStatus.ok, {'split': result});
      return true;
    } on DeliveryUnitSplitAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
    } on DeliveryUnitSplitNotFoundException {
      await _respond(request.response, HttpStatus.notFound, {
        'error': 'order_not_found',
      });
    } on DeliveryUnitSplitValidationException {
      await _invalid(request.response);
    } on DeliveryUnitSplitConflictException catch (error) {
      await _respond(request.response, HttpStatus.conflict, {
        'error': error.code,
      });
    } on DeliveryUnitSplitUnavailableException {
      await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'split_settings_unavailable',
      });
    } catch (_) {
      await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
    return true;
  }

  static DeliveryUnitSplitRequest? _splitRequest(Map<String, dynamic> body) {
    if (!_hasExactKeys(body, const {
      'expectedOrderVersion',
      'expectedSettingsRevision',
      'sourceDeliveryUnitId',
      'expectedSourceUnitVersion',
      'idempotencyKey',
      'groups',
    })) {
      return null;
    }
    if (body['expectedOrderVersion'] is! int ||
        body['expectedSettingsRevision'] is! int ||
        body['sourceDeliveryUnitId'] is! int ||
        body['expectedSourceUnitVersion'] is! int ||
        body['idempotencyKey'] is! String ||
        body['groups'] is! List) {
      return null;
    }
    final rawGroups = body['groups'] as List;
    final groups = <DeliveryUnitSplitGroup>[];
    for (final rawGroup in rawGroups) {
      if (rawGroup is! Map<String, dynamic> ||
          !_hasExactKeys(rawGroup, const {'lines'}) ||
          rawGroup['lines'] is! List) {
        return null;
      }
      final lines = <DeliveryUnitSplitLineAllocation>[];
      for (final rawLine in rawGroup['lines'] as List) {
        if (rawLine is! Map<String, dynamic> ||
            !_hasExactKeys(rawLine, const {'lineId', 'quantity'}) ||
            rawLine['lineId'] is! String ||
            rawLine['quantity'] is! int) {
          return null;
        }
        lines.add(
          DeliveryUnitSplitLineAllocation(
            lineId: rawLine['lineId'] as String,
            quantity: rawLine['quantity'] as int,
          ),
        );
      }
      groups.add(DeliveryUnitSplitGroup(lines: lines));
    }
    return DeliveryUnitSplitRequest(
      expectedOrderVersion: body['expectedOrderVersion'] as int,
      expectedSettingsRevision: body['expectedSettingsRevision'] as int,
      sourceDeliveryUnitId: body['sourceDeliveryUnitId'] as int,
      expectedSourceUnitVersion: body['expectedSourceUnitVersion'] as int,
      idempotencyKey: body['idempotencyKey'] as String,
      groups: groups,
    );
  }

  static int? _orderId(RegExp pattern, String path) {
    final value = int.tryParse(pattern.firstMatch(path)!.group(1)!);
    return value != null && value > 0 ? value : null;
  }

  static bool _hasExactKeys(Map<String, dynamic> value, Set<String> expected) =>
      value.length == expected.length &&
      value.keys.toSet().containsAll(expected);

  static Future<Map<String, dynamic>?> _readJsonObject(
    HttpRequest request,
  ) async {
    try {
      final bytes = <int>[];
      await for (final chunk in request) {
        bytes.addAll(chunk);
        if (bytes.length > _maximumBodyBytes) return null;
      }
      final decoded = jsonDecode(utf8.decode(bytes));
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
    Map<String, Object?> body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.write(jsonEncode(body));
    await response.close();
  }
}
