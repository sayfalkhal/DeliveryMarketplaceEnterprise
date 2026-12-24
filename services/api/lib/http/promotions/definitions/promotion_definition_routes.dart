import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_service.dart';

final class PromotionDefinitionRoutes {
  PromotionDefinitionRoutes(this._service);

  static const _basePath = '/api/admin/promotions/definitions';
  static const _versionsPath = '$_basePath/versions';
  static const _effectivePath = '$_basePath/effective';
  static const _versionPattern =
      r'^/api/admin/promotions/definitions/versions/([0-9]+)$';
  static const _approvalPattern =
      r'^/api/admin/promotions/definitions/versions/([0-9]+)/approval$';
  static const _activatePattern =
      r'^/api/admin/promotions/definitions/versions/([0-9]+)/activate$';
  static const _appendPattern =
      r'^/api/admin/promotions/definitions/([0-9]+)/versions$';

  static const _termKeys = <String>{
    'name',
    'kind',
    'scopeKind',
    'scopeRefId',
    'valueKind',
    'valueNumerator',
    'valueDenominator',
    'valueCurrency',
    'valueRoundingMode',
    'buyProductId',
    'buyQuantity',
    'getProductId',
    'getQuantity',
    'benefitKind',
    'benefitNumerator',
    'benefitDenominator',
    'benefitCurrency',
    'benefitRoundingMode',
    'enabled',
    'firstOrderEligibilityKey',
    'regionKey',
    'customerSegmentKeys',
    'minimumOrderMinor',
    'minimumOrderCurrency',
    'startsAtUtc',
    'includeStart',
    'endsAtUtc',
    'includeEnd',
    'fundingSource',
    'fundingStoreId',
    'combinationRule',
    'customerSegmentMatchMode',
    'fixedDiscountMultiplicity',
  };

  final PromotionDefinitionService _service;

  bool matches(HttpRequest request) {
    final path = request.uri.path;
    final method = request.method;
    return (path == _versionsPath && const {'GET', 'POST'}.contains(method)) ||
        (path == _effectivePath && method == 'GET') ||
        (RegExp(_versionPattern).hasMatch(path) && method == 'GET') ||
        (RegExp(_appendPattern).hasMatch(path) && method == 'POST') ||
        (RegExp(_approvalPattern).hasMatch(path) && method == 'POST') ||
        (RegExp(_activatePattern).hasMatch(path) && method == 'POST');
  }

  Future<void> handle(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    if (!matches(request)) return await _notFound(request.response);
    try {
      final path = request.uri.path;
      if (path == _effectivePath && request.method == 'GET') {
        final query = request.uri.queryParametersAll;
        if (query.length != 1 ||
            query.keys.single != 'atUtc' ||
            query['atUtc']?.length != 1) {
          return await _invalid(request.response);
        }
        final atUtc = _parseUtcDateTime(query['atUtc']!.single);
        if (atUtc == null) return await _invalid(request.response);
        final versions = await _service.listEffective(
          actorAccountId: actorAccountId,
          atUtc: atUtc,
        );
        return await _respond(request.response, HttpStatus.ok, {
          'versions': [for (final version in versions) version.toJson()],
        });
      }
      if (path == _versionsPath && request.method == 'GET') {
        if (request.uri.queryParametersAll.isNotEmpty) {
          return await _invalid(request.response);
        }
        final versions = await _service.list(actorAccountId: actorAccountId);
        return await _respond(request.response, HttpStatus.ok, {
          'versions': [for (final version in versions) version.toJson()],
        });
      }
      if (path == _versionsPath && request.method == 'POST') {
        if (request.uri.queryParametersAll.isNotEmpty) {
          return await _invalid(request.response);
        }
        final body = await _readJsonObject(request);
        final terms = body == null ? null : _termsFromBody(body);
        if (terms == null) return await _invalid(request.response);
        final version = await _service.createVersion(
          actorAccountId: actorAccountId,
          terms: terms,
        );
        return await _respond(request.response, HttpStatus.created, {
          'version': version.toJson(),
        });
      }
      final versionMatch = RegExp(_versionPattern).firstMatch(path);
      if (versionMatch != null && request.method == 'GET') {
        if (request.uri.queryParametersAll.isNotEmpty) {
          return await _invalid(request.response);
        }
        final versionId = _positiveInt(versionMatch.group(1)!);
        if (versionId == null) return await _invalid(request.response);
        final version = await _service.get(
          actorAccountId: actorAccountId,
          versionId: versionId,
        );
        return await _respond(request.response, HttpStatus.ok, {
          'version': version.toJson(),
        });
      }
      final appendMatch = RegExp(_appendPattern).firstMatch(path);
      if (appendMatch != null && request.method == 'POST') {
        if (request.uri.queryParametersAll.isNotEmpty) {
          return await _invalid(request.response);
        }
        final promotionDefinitionId = _positiveInt(appendMatch.group(1)!);
        final body = await _readJsonObject(request);
        final terms = body == null ? null : _termsFromBody(body);
        if (promotionDefinitionId == null || terms == null) {
          return await _invalid(request.response);
        }
        final version = await _service.appendVersion(
          actorAccountId: actorAccountId,
          promotionDefinitionId: promotionDefinitionId,
          terms: terms,
        );
        return await _respond(request.response, HttpStatus.created, {
          'version': version.toJson(),
        });
      }
      final approvalMatch = RegExp(_approvalPattern).firstMatch(path);
      if (approvalMatch != null && request.method == 'POST') {
        final body = await _readJsonObject(request);
        final versionId = _positiveInt(approvalMatch.group(1)!);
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
      final activateMatch = RegExp(_activatePattern).firstMatch(path);
      if (activateMatch != null && request.method == 'POST') {
        final body = await _readJsonObject(request);
        final versionId = _positiveInt(activateMatch.group(1)!);
        final approvalId = body?['approvalId'];
        if (body == null ||
            !_hasExactKeys(body, const {'approvalId'}) ||
            versionId == null ||
            approvalId is! int ||
            approvalId <= 0) {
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
    } on PromotionDefinitionAuthorizationException {
      return await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
    } on PromotionDefinitionNotFoundException {
      return await _notFound(request.response);
    } on PromotionDefinitionConflictException {
      return await _respond(request.response, HttpStatus.conflict, {
        'error': 'conflict',
      });
    } on PromotionDefinitionValidationException {
      return await _invalid(request.response);
    } on FormatException {
      return await _invalid(request.response);
    } catch (_) {
      return await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
  }

  static PromotionDefinitionTerms? _termsFromBody(Map<String, dynamic> body) {
    final optionalPolicyKeys = {
      'customerSegmentMatchMode',
      'fixedDiscountMultiplicity',
    };
    final requiredTermKeys = _termKeys.difference(optionalPolicyKeys);
    if (!body.keys.toSet().containsAll(requiredTermKeys) ||
        body.keys.any((key) => !_termKeys.contains(key))) {
      return null;
    }
    final name = body['name'];
    final kind = _enumValue(PromotionKind.values, body['kind']);
    final scopeKind = _enumValue(PromotionScopeKind.values, body['scopeKind']);
    final scopeRefId = body['scopeRefId'];
    final valueKind = _nullableEnum(
      PromotionValueKind.values,
      body['valueKind'],
    );
    final valueNumerator = _nullableBigInt(body['valueNumerator']);
    final valueDenominator = _nullableBigInt(body['valueDenominator']);
    final valueCurrency = _nullableEnum(
      FxCurrency.values,
      body['valueCurrency'],
    );
    final valueRoundingMode = _nullableEnum(
      FxRoundingMode.values,
      body['valueRoundingMode'],
    );
    final buyProductId = body['buyProductId'];
    final buyQuantity = body['buyQuantity'];
    final getProductId = body['getProductId'];
    final getQuantity = body['getQuantity'];
    final benefitKind = _nullableEnum(
      PromotionBenefitKind.values,
      body['benefitKind'],
    );
    final benefitNumerator = _nullableBigInt(body['benefitNumerator']);
    final benefitDenominator = _nullableBigInt(body['benefitDenominator']);
    final benefitCurrency = _nullableEnum(
      FxCurrency.values,
      body['benefitCurrency'],
    );
    final benefitRoundingMode = _nullableEnum(
      FxRoundingMode.values,
      body['benefitRoundingMode'],
    );
    final enabled = body['enabled'];
    final firstOrderEligibilityKey = body['firstOrderEligibilityKey'];
    final regionKey = body['regionKey'];
    final rawSegments = body['customerSegmentKeys'];
    final minimumOrderMinor = _nullableBigInt(body['minimumOrderMinor']);
    final minimumOrderCurrency = _nullableEnum(
      FxCurrency.values,
      body['minimumOrderCurrency'],
    );
    final startsAtUtc = _dateTime(body['startsAtUtc']);
    final includeStart = body['includeStart'];
    final endsAtUtc = _nullableDateTime(body['endsAtUtc']);
    final includeEnd = body['includeEnd'];
    final fundingSource = _enumValue(
      PromotionFundingSource.values,
      body['fundingSource'],
    );
    final fundingStoreId = body['fundingStoreId'];
    final combinationRule = _enumValue(
      PromotionCombinationRule.values,
      body['combinationRule'],
    );
    final customerSegmentMatchMode =
        body.containsKey('customerSegmentMatchMode')
        ? _enumValue(
            PromotionSegmentMatchMode.values,
            body['customerSegmentMatchMode'],
          )
        : PromotionSegmentMatchMode.any;
    final fixedDiscountMultiplicity =
        body.containsKey('fixedDiscountMultiplicity')
        ? _enumValue(
            PromotionFixedDiscountMultiplicity.values,
            body['fixedDiscountMultiplicity'],
          )
        : PromotionFixedDiscountMultiplicity.perCart;

    if (name is! String ||
        name.trim().isEmpty ||
        kind == null ||
        scopeKind == null ||
        scopeRefId is! int ||
        scopeRefId <= 0 ||
        (body['valueKind'] != null && valueKind == null) ||
        (body['valueNumerator'] != null && valueNumerator == null) ||
        (body['valueDenominator'] != null && valueDenominator == null) ||
        (body['valueCurrency'] != null && valueCurrency == null) ||
        (body['valueRoundingMode'] != null && valueRoundingMode == null) ||
        (body['benefitKind'] != null && benefitKind == null) ||
        (body['benefitNumerator'] != null && benefitNumerator == null) ||
        (body['benefitDenominator'] != null && benefitDenominator == null) ||
        (body['benefitCurrency'] != null && benefitCurrency == null) ||
        (body['benefitRoundingMode'] != null && benefitRoundingMode == null) ||
        (body['minimumOrderMinor'] != null && minimumOrderMinor == null) ||
        (body['minimumOrderCurrency'] != null &&
            minimumOrderCurrency == null) ||
        (buyProductId != null && (buyProductId is! int || buyProductId <= 0)) ||
        (buyQuantity != null && (buyQuantity is! int || buyQuantity <= 0)) ||
        (getProductId != null && (getProductId is! int || getProductId <= 0)) ||
        (getQuantity != null && (getQuantity is! int || getQuantity <= 0)) ||
        enabled is! bool ||
        (firstOrderEligibilityKey != null &&
            firstOrderEligibilityKey is! String) ||
        (regionKey != null && regionKey is! String) ||
        rawSegments is! List ||
        rawSegments.any((value) => value is! String) ||
        startsAtUtc == null ||
        includeStart is! bool ||
        (body['endsAtUtc'] != null && endsAtUtc == null) ||
        !_validEndInterval(endsAtUtc, includeEnd) ||
        fundingSource == null ||
        (fundingStoreId != null &&
            (fundingStoreId is! int || fundingStoreId <= 0)) ||
        combinationRule == null ||
        customerSegmentMatchMode == null ||
        fixedDiscountMultiplicity == null) {
      return null;
    }
    return PromotionDefinitionTerms(
      name: name,
      kind: kind,
      scopeKind: scopeKind,
      scopeRefId: scopeRefId,
      valueKind: valueKind,
      valueNumerator: valueNumerator,
      valueDenominator: valueDenominator,
      valueCurrency: valueCurrency,
      valueRoundingMode: valueRoundingMode,
      buyProductId: buyProductId as int?,
      buyQuantity: buyQuantity as int?,
      getProductId: getProductId as int?,
      getQuantity: getQuantity as int?,
      benefitKind: benefitKind,
      benefitNumerator: benefitNumerator,
      benefitDenominator: benefitDenominator,
      benefitCurrency: benefitCurrency,
      benefitRoundingMode: benefitRoundingMode,
      enabled: enabled,
      firstOrderEligibilityKey: firstOrderEligibilityKey as String?,
      regionKey: regionKey as String?,
      customerSegmentKeys: List.unmodifiable(rawSegments.cast<String>()),
      minimumOrderMinor: minimumOrderMinor,
      minimumOrderCurrency: minimumOrderCurrency,
      startsAtUtc: startsAtUtc,
      includeStart: includeStart,
      endsAtUtc: endsAtUtc,
      includeEnd: includeEnd as bool?,
      fundingSource: fundingSource,
      fundingStoreId: fundingStoreId as int?,
      combinationRule: combinationRule,
      customerSegmentMatchMode: customerSegmentMatchMode,
      fixedDiscountMultiplicity: fixedDiscountMultiplicity,
    );
  }

  static bool _hasExactKeys(Map<String, dynamic> value, Set<String> expected) =>
      value.length == expected.length &&
      value.keys.toSet().containsAll(expected);

  static bool _validEndInterval(DateTime? end, Object? includeEnd) =>
      end == null ? includeEnd == null : includeEnd is bool;

  static BigInt? _bigInt(Object? value) {
    if (value is! String || !RegExp(r'^(0|[1-9][0-9]*)$').hasMatch(value)) {
      return null;
    }
    return BigInt.tryParse(value);
  }

  static BigInt? _nullableBigInt(Object? value) =>
      value == null ? null : _bigInt(value);

  static DateTime? _dateTime(Object? value) =>
      value is String ? _parseUtcDateTime(value) : null;

  static DateTime? _nullableDateTime(Object? value) =>
      value == null ? null : _dateTime(value);

  static DateTime? _parseUtcDateTime(String value) {
    if (!RegExp(r'(?:Z|[+-][0-9]{2}:[0-9]{2})$').hasMatch(value)) return null;
    return DateTime.tryParse(value)?.toUtc();
  }

  static int? _positiveInt(String value) {
    final result = int.tryParse(value);
    return result != null && result > 0 && result.toString() == value
        ? result
        : null;
  }

  static T? _enumValue<T extends Enum>(List<T> values, Object? value) {
    if (value is! String) return null;
    for (final candidate in values) {
      if (candidate.name == value) return candidate;
    }
    return null;
  }

  static T? _nullableEnum<T extends Enum>(List<T> values, Object? value) =>
      value == null ? null : _enumValue(values, value);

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
