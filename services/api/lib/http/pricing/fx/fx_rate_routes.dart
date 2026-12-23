import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/pricing/fx/fx_rate_service.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';

final class FxRateRoutes {
  FxRateRoutes(this._service);

  static const _versionsPath = '/api/admin/pricing/fx/versions';
  static const _convertPath = '/api/admin/pricing/fx/convert';
  static const _approvalPath =
      r'^/api/admin/pricing/fx/versions/([0-9]+)/approval$';
  static const _activatePath =
      r'^/api/admin/pricing/fx/versions/([0-9]+)/activate$';

  final FxRateService _service;

  bool matches(HttpRequest request) {
    final path = request.uri.path;
    final method = request.method;
    return (path == _versionsPath && const {'GET', 'POST'}.contains(method)) ||
        (path == _convertPath && method == 'POST') ||
        (RegExp(_approvalPath).hasMatch(path) && method == 'POST') ||
        (RegExp(_activatePath).hasMatch(path) && method == 'POST');
  }

  Future<void> handle(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    if (!matches(request)) return await _notFound(request.response);
    if (request.uri.queryParametersAll.isNotEmpty) {
      return await _invalid(request.response);
    }
    try {
      if (request.method == 'GET' && request.uri.path == _versionsPath) {
        final versions = await _service.list(actorAccountId: actorAccountId);
        return await _respond(request.response, HttpStatus.ok, {
          'versions': [for (final version in versions) version.toJson()],
        });
      }
      if (request.method == 'POST' && request.uri.path == _versionsPath) {
        final body = await _readJsonObject(request);
        final policy = body == null ? null : _policyFromBody(body);
        final effectiveFromValue = body?['effectiveFrom'];
        final effectiveFrom =
            effectiveFromValue is String &&
                RegExp(r'(?:Z|[+-][0-9]{2}:[0-9]{2})$')
                    .hasMatch(effectiveFromValue)
            ? DateTime.tryParse(effectiveFromValue)
            : null;
        if (body == null ||
            body.keys.toSet().length != 8 ||
            !body.keys.toSet().containsAll({
              'sourceCurrency',
              'targetCurrency',
              'rateNumerator',
              'rateDenominator',
              'marginNumerator',
              'marginDenominator',
              'roundingMode',
              'effectiveFrom',
            }) ||
            policy == null ||
            effectiveFrom == null) {
          return await _invalid(request.response);
        }
        final version = await _service.createDraft(
          actorAccountId: actorAccountId,
          policy: policy,
          effectiveFrom: effectiveFrom,
        );
        return await _respond(request.response, HttpStatus.created, {
          'version': version.toJson(),
        });
      }
      final approvalMatch = RegExp(_approvalPath).firstMatch(request.uri.path);
      if (request.method == 'POST' && approvalMatch != null) {
        final body = await _readJsonObject(request);
        final versionId = int.tryParse(approvalMatch.group(1)!);
        if (body == null || body.isNotEmpty || versionId == null) {
          return await _invalid(request.response);
        }
        final version = await _service.requestApproval(
          actorAccountId: actorAccountId,
          versionId: versionId,
        );
        return await _respond(request.response, HttpStatus.ok, {
          'version': version.toJson(),
        });
      }
      final activateMatch = RegExp(_activatePath).firstMatch(request.uri.path);
      if (request.method == 'POST' && activateMatch != null) {
        final body = await _readJsonObject(request);
        final versionId = int.tryParse(activateMatch.group(1)!);
        final approvalId = body?['approvalId'];
        if (body == null ||
            body.keys.toSet().length != 1 ||
            !body.containsKey('approvalId') ||
            versionId == null ||
            approvalId is! int) {
          return await _invalid(request.response);
        }
        final version = await _service.activate(
          actorAccountId: actorAccountId,
          versionId: versionId,
          approvalId: approvalId,
        );
        return await _respond(request.response, HttpStatus.ok, {
          'version': version.toJson(),
        });
      }
      if (request.method == 'POST' && request.uri.path == _convertPath) {
        final body = await _readJsonObject(request);
        final versionId = body?['versionId'];
        final sourceMinor = body?['sourceMinor'];
        if (body == null ||
            body.keys.toSet().length != 2 ||
            !body.keys.toSet().containsAll({'versionId', 'sourceMinor'}) ||
            versionId is! int ||
            sourceMinor is! int) {
          return await _invalid(request.response);
        }
        final conversion = await _service.convert(
          actorAccountId: actorAccountId,
          versionId: versionId,
          sourceMinor: sourceMinor,
        );
        return await _respond(
          request.response,
          HttpStatus.ok,
          conversion.toJson(),
        );
      }
      return await _notFound(request.response);
    } on FxRateAuthorizationException {
      return await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
    } on FxRateValidationException {
      return await _invalid(request.response);
    } on FxRateNotFoundException {
      return await _notFound(request.response);
    } on FxRateConflictException {
      return await _respond(request.response, HttpStatus.conflict, {
        'error': 'conflict',
      });
    } on FormatException {
      return await _invalid(request.response);
    } catch (_) {
      return await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
  }

  static FxMoneyPolicy? _policyFromBody(Map<String, dynamic> body) {
    final source = body['sourceCurrency'];
    final target = body['targetCurrency'];
    final rounding = body['roundingMode'];
    final rateNumerator = _exactInteger(body['rateNumerator'], positive: true);
    final rateDenominator = _exactInteger(
      body['rateDenominator'],
      positive: true,
    );
    final marginNumerator = _exactInteger(body['marginNumerator']);
    final marginDenominator = _exactInteger(
      body['marginDenominator'],
      positive: true,
    );
    if (source is! String || target is! String || rounding is! String) {
      return null;
    }
    if (rateNumerator == null ||
        rateDenominator == null ||
        marginNumerator == null ||
        marginDenominator == null) {
      return null;
    }
    try {
      return FxMoneyPolicy(
        sourceCurrency: FxCurrency.values.byName(source),
        targetCurrency: FxCurrency.values.byName(target),
        rateNumerator: rateNumerator,
        rateDenominator: rateDenominator,
        marginNumerator: marginNumerator,
        marginDenominator: marginDenominator,
        roundingMode: FxRoundingMode.values.byName(rounding),
      );
    } on ArgumentError {
      return null;
    }
  }

  static BigInt? _exactInteger(Object? value, {bool positive = false}) {
    if (value is! String) return null;
    final pattern = positive
        ? RegExp(r'^[1-9][0-9]*$')
        : RegExp(r'^(?:0|[1-9][0-9]*|-[1-9][0-9]*)$');
    if (!pattern.hasMatch(value)) return null;
    return BigInt.tryParse(value);
  }

  static Future<Map<String, dynamic>?> _readJsonObject(
    HttpRequest request,
  ) async {
    try {
      final bytes = <int>[];
      await for (final chunk in request) {
        bytes.addAll(chunk);
        if (bytes.length > 65536) return null;
      }
      if (bytes.isEmpty) return <String, dynamic>{};
      final decoded = jsonDecode(utf8.decode(bytes));
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  static Future<void> _invalid(HttpResponse response) =>
      _respond(response, HttpStatus.badRequest, {'error': 'invalid_request'});

  static Future<void> _notFound(HttpResponse response) =>
      _respond(response, HttpStatus.notFound, {'error': 'not_found'});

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
