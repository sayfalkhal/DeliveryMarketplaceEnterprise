import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_service.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';

final class DeliveryFeeRoutes {
  DeliveryFeeRoutes(this._service);

  static const _versionsPath = '/api/admin/pricing/fees/versions';
  static const _approvalPath =
      r'^/api/admin/pricing/fees/versions/([0-9]+)/approval$';
  static const _activatePath =
      r'^/api/admin/pricing/fees/versions/([0-9]+)/activate$';
  static const _versionKeys = <String>{
    'fxRateVersionId',
    'currency',
    'regionKey',
    'effectiveFrom',
    'aggregationPolicy',
    'rules',
  };
  static const _ruleKeys = <String>{
    'ruleOrder',
    'component',
    'enabled',
    'kind',
    'amountMinorNumerator',
    'amountMinorDenominator',
    'currency',
    'roundingMode',
    'unitKey',
    'priorityOrder',
    'lowerBoundNumerator',
    'lowerBoundDenominator',
    'upperBoundNumerator',
    'upperBoundDenominator',
    'includeLowerBound',
    'includeUpperBound',
    'regionKey',
    'windowStartUtc',
    'windowEndUtc',
    'includeWindowStart',
    'includeWindowEnd',
  };

  final DeliveryFeeService _service;

  bool matches(HttpRequest request) {
    final path = request.uri.path;
    final method = request.method;
    return (path == _versionsPath && const {'GET', 'POST'}.contains(method)) ||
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
        final parsed = body == null ? null : _draftFromBody(body);
        if (parsed == null) return await _invalid(request.response);
        final version = await _service.createDraft(
          actorAccountId: actorAccountId,
          fxRateVersionId: parsed.fxRateVersionId,
          currency: parsed.currency,
          regionKey: parsed.regionKey,
          effectiveFrom: parsed.effectiveFrom,
          aggregationPolicy: parsed.aggregationPolicy,
          rules: parsed.rules,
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
      return await _notFound(request.response);
    } on DeliveryFeeAuthorizationException {
      return await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
    } on DeliveryFeeNotFoundException {
      return await _notFound(request.response);
    } on DeliveryFeeConflictException {
      return await _respond(request.response, HttpStatus.conflict, {
        'error': 'conflict',
      });
    } on DeliveryFeeValidationException {
      return await _invalid(request.response);
    } on DeliveryFeeCalculationException {
      return await _respond(request.response, HttpStatus.unprocessableEntity, {
        'error': 'invalid_fee_policy',
      });
    } on FormatException {
      return await _invalid(request.response);
    } catch (_) {
      return await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
  }

  static _DraftRequest? _draftFromBody(Map<String, dynamic> body) {
    if (!_hasExactKeys(body, _versionKeys)) return null;
    final fxRateVersionId = body['fxRateVersionId'];
    final currencyName = body['currency'];
    final regionKey = body['regionKey'];
    final effectiveFromText = body['effectiveFrom'];
    final aggregationName = body['aggregationPolicy'];
    final rawRules = body['rules'];
    if (fxRateVersionId is! int ||
        fxRateVersionId <= 0 ||
        currencyName is! String ||
        regionKey is! String ||
        regionKey.trim().isEmpty ||
        effectiveFromText is! String ||
        aggregationName is! String ||
        rawRules is! List) {
      return null;
    }
    final effectiveFrom = _parseUtcDateTime(effectiveFromText);
    final currency = _enumValue(FxCurrency.values, currencyName);
    final aggregationPolicy = _enumValue(
      DeliveryFeeAggregationPolicy.values,
      aggregationName,
    );
    if (effectiveFrom == null ||
        currency == null ||
        aggregationPolicy == null) {
      return null;
    }
    final rules = <DeliveryFeeRule>[];
    for (final value in rawRules) {
      if (value is! Map<String, dynamic> || !_hasExactKeys(value, _ruleKeys)) {
        return null;
      }
      rules.add(DeliveryFeeRule.fromJson(value));
    }
    return _DraftRequest(
      fxRateVersionId: fxRateVersionId,
      currency: currency,
      regionKey: regionKey,
      effectiveFrom: effectiveFrom,
      aggregationPolicy: aggregationPolicy,
      rules: List.unmodifiable(rules),
    );
  }

  static bool _hasExactKeys(Map<String, dynamic> value, Set<String> expected) =>
      value.length == expected.length &&
      value.keys.toSet().containsAll(expected);

  static DateTime? _parseUtcDateTime(String value) {
    if (!RegExp(r'(?:Z|[+-][0-9]{2}:[0-9]{2})$').hasMatch(value)) return null;
    return DateTime.tryParse(value)?.toUtc();
  }

  static T? _enumValue<T extends Enum>(List<T> values, String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  static Future<Map<String, dynamic>?> _readJsonObject(
    HttpRequest request,
  ) async {
    try {
      final bytes = <int>[];
      await for (final chunk in request) {
        bytes.addAll(chunk);
        if (bytes.length > 262144) return null;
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

final class _DraftRequest {
  const _DraftRequest({
    required this.fxRateVersionId,
    required this.currency,
    required this.regionKey,
    required this.effectiveFrom,
    required this.aggregationPolicy,
    required this.rules,
  });

  final int fxRateVersionId;
  final FxCurrency currency;
  final String regionKey;
  final DateTime effectiveFrom;
  final DeliveryFeeAggregationPolicy aggregationPolicy;
  final List<DeliveryFeeRule> rules;
}
