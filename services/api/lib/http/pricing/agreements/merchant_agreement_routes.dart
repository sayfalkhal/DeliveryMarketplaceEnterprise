import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/pricing/merchant_agreements/merchant_agreement_models.dart';
import 'package:delivery_marketplace_api/pricing/merchant_agreements/merchant_agreement_service.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';

final class MerchantAgreementRoutes {
  MerchantAgreementRoutes(this._service);

  static const _versionsPath =
      '/api/admin/pricing/merchant-agreements/versions';
  static const _subscriptionsPath =
      '/api/admin/pricing/merchant-agreements/subscriptions/versions';
  static const _approvalPattern =
      r'^/api/admin/pricing/merchant-agreements/(versions|subscriptions/versions)/([0-9]+)/approval$';
  static const _activatePattern =
      r'^/api/admin/pricing/merchant-agreements/(versions|subscriptions/versions)/([0-9]+)/activate$';

  static const _agreementKeys = <String>{
    'storeId',
    'branchId',
    'scope',
    'kind',
    'amountNumerator',
    'amountDenominator',
    'currency',
    'roundingMode',
    'fxRateVersionId',
    'priority',
    'selectionPolicy',
    'invoiceBasisKey',
    'effectiveFromUtc',
    'includeEffectiveFrom',
    'effectiveUntilUtc',
    'includeEffectiveUntil',
  };

  static const _subscriptionKeys = <String>{
    'storeId',
    'feeMinor',
    'feeCurrency',
    'status',
    'effectiveFromUtc',
    'includeEffectiveFrom',
    'effectiveUntilUtc',
    'includeEffectiveUntil',
  };

  final MerchantAgreementService _service;

  bool matches(HttpRequest request) {
    final path = request.uri.path;
    final method = request.method;
    return (path == _versionsPath && const {'GET', 'POST'}.contains(method)) ||
        (path == _subscriptionsPath &&
            const {'GET', 'POST'}.contains(method)) ||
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
        final input = body == null ? null : _agreementFromBody(body);
        if (input == null) return await _invalid(request.response);
        final version = await _service.createDraft(
          actorAccountId: actorAccountId,
          storeId: input.storeId,
          scope: input.scope,
          branchId: input.branchId,
          kind: input.kind,
          amountNumerator: input.amountNumerator,
          amountDenominator: input.amountDenominator,
          currency: input.currency,
          roundingMode: input.roundingMode,
          fxRateVersionId: input.fxRateVersionId,
          priority: input.priority,
          selectionPolicy: input.selectionPolicy,
          invoiceBasisKey: input.invoiceBasisKey,
          effectiveFromUtc: input.effectiveFromUtc,
          includeEffectiveFrom: input.includeEffectiveFrom,
          effectiveUntilUtc: input.effectiveUntilUtc,
          includeEffectiveUntil: input.includeEffectiveUntil,
        );
        return await _respond(request.response, HttpStatus.created, {
          'version': version.toJson(),
        });
      }
      if (path == _subscriptionsPath && request.method == 'GET') {
        final query = request.uri.queryParametersAll;
        if (query.length != 1 ||
            query.keys.single != 'storeId' ||
            query['storeId']?.length != 1) {
          return await _invalid(request.response);
        }
        final storeId = _positiveInt(query['storeId']!.single);
        if (storeId == null) return await _invalid(request.response);
        final versions = await _service.listSubscriptions(
          actorAccountId: actorAccountId,
          storeId: storeId,
        );
        return await _respond(request.response, HttpStatus.ok, {
          'versions': [for (final version in versions) version.toJson()],
        });
      }
      if (path == _subscriptionsPath && request.method == 'POST') {
        if (request.uri.queryParametersAll.isNotEmpty) {
          return await _invalid(request.response);
        }
        final body = await _readJsonObject(request);
        final input = body == null ? null : _subscriptionFromBody(body);
        if (input == null) return await _invalid(request.response);
        final version = await _service.createSubscriptionDraft(
          actorAccountId: actorAccountId,
          storeId: input.storeId,
          status: input.status,
          feeMinor: input.feeMinor,
          feeCurrency: input.feeCurrency,
          effectiveFromUtc: input.effectiveFromUtc,
          includeEffectiveFrom: input.includeEffectiveFrom,
          effectiveUntilUtc: input.effectiveUntilUtc,
          includeEffectiveUntil: input.includeEffectiveUntil,
        );
        return await _respond(request.response, HttpStatus.created, {
          'version': version.toJson(),
        });
      }
      final approval = RegExp(_approvalPattern).firstMatch(path);
      if (approval != null && request.method == 'POST') {
        final body = await _readJsonObject(request);
        final versionId = _positiveInt(approval.group(2)!);
        if (body == null || body.isNotEmpty || versionId == null) {
          return await _invalid(request.response);
        }
        final isSubscription = approval.group(1) == 'subscriptions/versions';
        final responseJson = isSubscription
            ? (await _service.requestSubscriptionApproval(
                actorAccountId: actorAccountId,
                versionId: versionId,
              )).toJson()
            : (await _service.requestApproval(
                actorAccountId: actorAccountId,
                versionId: versionId,
              )).toJson();
        return await _respond(request.response, HttpStatus.ok, {
          'version': responseJson,
        });
      }
      final activate = RegExp(_activatePattern).firstMatch(path);
      if (activate != null && request.method == 'POST') {
        final body = await _readJsonObject(request);
        final versionId = _positiveInt(activate.group(2)!);
        final approvalId = body?['approvalId'];
        if (body == null ||
            !_hasExactKeys(body, const {'approvalId'}) ||
            versionId == null ||
            approvalId is! int ||
            approvalId <= 0) {
          return await _invalid(request.response);
        }
        final isSubscription = activate.group(1) == 'subscriptions/versions';
        final responseJson = isSubscription
            ? (await _service.activateSubscription(
                actorAccountId: actorAccountId,
                versionId: versionId,
                approvalId: approvalId,
              )).toJson()
            : (await _service.activate(
                actorAccountId: actorAccountId,
                versionId: versionId,
                approvalId: approvalId,
              )).toJson();
        return await _respond(request.response, HttpStatus.ok, {
          'version': responseJson,
        });
      }
      return await _notFound(request.response);
    } on MerchantAgreementAuthorizationException {
      return await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
    } on MerchantAgreementNotFoundException {
      return await _notFound(request.response);
    } on MerchantAgreementConflictException {
      return await _respond(request.response, HttpStatus.conflict, {
        'error': 'conflict',
      });
    } on MerchantAgreementValidationException {
      return await _invalid(request.response);
    } on MerchantAgreementCalculationException {
      return await _respond(request.response, HttpStatus.unprocessableEntity, {
        'error': 'invalid_agreement',
      });
    } on FormatException {
      return await _invalid(request.response);
    } catch (_) {
      return await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
  }

  static _AgreementDraft? _agreementFromBody(Map<String, dynamic> body) {
    if (!_hasExactKeys(body, _agreementKeys)) return null;
    final storeId = body['storeId'];
    final branchId = body['branchId'];
    final scope = _enumValue(MerchantAgreementScope.values, body['scope']);
    final kind = _enumValue(MerchantAgreementKind.values, body['kind']);
    final amountNumerator = _bigInt(body['amountNumerator']);
    final amountDenominator = _bigInt(body['amountDenominator']);
    final currency = _enumValue(FxCurrency.values, body['currency']);
    final roundingMode = _enumValue(
      FxRoundingMode.values,
      body['roundingMode'],
    );
    final fxRateVersionId = body['fxRateVersionId'];
    final priority = body['priority'];
    final selectionPolicy = _enumValue(
      MerchantAgreementSelectionPolicy.values,
      body['selectionPolicy'],
    );
    final invoiceBasisKey = body['invoiceBasisKey'];
    final effectiveFromUtc = _dateTime(body['effectiveFromUtc']);
    final includeEffectiveFrom = body['includeEffectiveFrom'];
    final effectiveUntilUtc = _nullableDateTime(body['effectiveUntilUtc']);
    final includeEffectiveUntil = body['includeEffectiveUntil'];
    if (storeId is! int ||
        storeId <= 0 ||
        (branchId != null && (branchId is! int || branchId <= 0)) ||
        scope == null ||
        kind == null ||
        amountNumerator == null ||
        amountDenominator == null ||
        currency == null ||
        roundingMode == null ||
        (fxRateVersionId != null &&
            (fxRateVersionId is! int || fxRateVersionId <= 0)) ||
        (priority != null && priority is! int) ||
        selectionPolicy == null ||
        (invoiceBasisKey != null && invoiceBasisKey is! String) ||
        effectiveFromUtc == null ||
        includeEffectiveFrom is! bool ||
        (body['effectiveUntilUtc'] != null && effectiveUntilUtc == null) ||
        !_validEndInterval(effectiveUntilUtc, includeEffectiveUntil)) {
      return null;
    }
    return _AgreementDraft(
      storeId: storeId,
      branchId: branchId as int?,
      scope: scope,
      kind: kind,
      amountNumerator: amountNumerator,
      amountDenominator: amountDenominator,
      currency: currency,
      roundingMode: roundingMode,
      fxRateVersionId: fxRateVersionId as int?,
      priority: priority as int?,
      selectionPolicy: selectionPolicy,
      invoiceBasisKey: invoiceBasisKey as String?,
      effectiveFromUtc: effectiveFromUtc,
      includeEffectiveFrom: includeEffectiveFrom,
      effectiveUntilUtc: effectiveUntilUtc,
      includeEffectiveUntil: includeEffectiveUntil as bool?,
    );
  }

  static _SubscriptionDraft? _subscriptionFromBody(Map<String, dynamic> body) {
    if (!_hasExactKeys(body, _subscriptionKeys)) return null;
    final storeId = body['storeId'];
    final feeMinor = _nullableBigInt(body['feeMinor']);
    final feeCurrency = body['feeCurrency'] == null
        ? null
        : _enumValue(FxCurrency.values, body['feeCurrency']);
    final status = _enumValue(
      MerchantSubscriptionStatus.values,
      body['status'],
    );
    final effectiveFromUtc = _dateTime(body['effectiveFromUtc']);
    final includeEffectiveFrom = body['includeEffectiveFrom'];
    final effectiveUntilUtc = _nullableDateTime(body['effectiveUntilUtc']);
    final includeEffectiveUntil = body['includeEffectiveUntil'];
    if (storeId is! int ||
        storeId <= 0 ||
        status == null ||
        ((body['feeMinor'] != null) && feeMinor == null) ||
        (body['feeCurrency'] != null && feeCurrency == null) ||
        effectiveFromUtc == null ||
        includeEffectiveFrom is! bool ||
        (body['effectiveUntilUtc'] != null && effectiveUntilUtc == null) ||
        !_validEndInterval(effectiveUntilUtc, includeEffectiveUntil)) {
      return null;
    }
    return _SubscriptionDraft(
      storeId: storeId,
      status: status,
      feeMinor: feeMinor,
      feeCurrency: feeCurrency,
      effectiveFromUtc: effectiveFromUtc,
      includeEffectiveFrom: includeEffectiveFrom,
      effectiveUntilUtc: effectiveUntilUtc,
      includeEffectiveUntil: includeEffectiveUntil as bool?,
    );
  }

  static bool _hasExactKeys(Map<String, dynamic> value, Set<String> expected) =>
      value.length == expected.length &&
      value.keys.toSet().containsAll(expected);

  static bool _validEndInterval(DateTime? until, Object? includeUntil) =>
      until == null ? includeUntil == null : includeUntil is bool;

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

final class _AgreementDraft {
  const _AgreementDraft({
    required this.storeId,
    required this.branchId,
    required this.scope,
    required this.kind,
    required this.amountNumerator,
    required this.amountDenominator,
    required this.currency,
    required this.roundingMode,
    required this.fxRateVersionId,
    required this.priority,
    required this.selectionPolicy,
    required this.invoiceBasisKey,
    required this.effectiveFromUtc,
    required this.includeEffectiveFrom,
    required this.effectiveUntilUtc,
    required this.includeEffectiveUntil,
  });

  final int storeId;
  final int? branchId;
  final MerchantAgreementScope scope;
  final MerchantAgreementKind kind;
  final BigInt amountNumerator;
  final BigInt amountDenominator;
  final FxCurrency currency;
  final FxRoundingMode roundingMode;
  final int? fxRateVersionId;
  final int? priority;
  final MerchantAgreementSelectionPolicy selectionPolicy;
  final String? invoiceBasisKey;
  final DateTime effectiveFromUtc;
  final bool includeEffectiveFrom;
  final DateTime? effectiveUntilUtc;
  final bool? includeEffectiveUntil;
}

final class _SubscriptionDraft {
  const _SubscriptionDraft({
    required this.storeId,
    required this.status,
    required this.feeMinor,
    required this.feeCurrency,
    required this.effectiveFromUtc,
    required this.includeEffectiveFrom,
    required this.effectiveUntilUtc,
    required this.includeEffectiveUntil,
  });

  final int storeId;
  final MerchantSubscriptionStatus status;
  final BigInt? feeMinor;
  final FxCurrency? feeCurrency;
  final DateTime effectiveFromUtc;
  final bool includeEffectiveFrom;
  final DateTime? effectiveUntilUtc;
  final bool? includeEffectiveUntil;
}
