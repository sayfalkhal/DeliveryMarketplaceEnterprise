import 'package:delivery_marketplace_client/core/network/api_client.dart';

const _currencies = {'USD', 'LBP'};
const _changeKinds = {'quantity', 'replacement', 'unavailable'};
const _proposalStatuses = {'pending', 'approved', 'rejected', 'superseded'};

final class PurchaseChangeQuoteLine {
  const PurchaseChangeQuoteLine({
    required this.nameAr,
    required this.nameEn,
    required this.quantity,
    required this.lineSubtotalMinor,
    required this.currency,
  });

  final String? nameAr;
  final String? nameEn;
  final int? quantity;
  final String lineSubtotalMinor;
  final String currency;

  factory PurchaseChangeQuoteLine.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'storeId',
          'branchId',
          'productId',
          'nameAr',
          'nameEn',
          'quantity',
          'originalUnitPriceMinor',
          'effectiveUnitPriceMinor',
          'sourceCurrency',
          'lineSubtotalMinor',
          'currency',
          'priceFingerprint',
          'fxRateVersionId',
          'lineType',
          'customLineId',
          'storeName',
          'description',
          'imageId',
          'unitPriceMinor',
          'priceRevision',
        }).isNotEmpty ||
        (value['nameAr'] != null && value['nameAr'] is! String) ||
        (value['nameEn'] != null && value['nameEn'] is! String) ||
        (value['quantity'] != null &&
            (value['quantity'] is! int || (value['quantity'] as int) <= 0)) ||
        value['lineSubtotalMinor'] is! String ||
        !_isMinor(value['lineSubtotalMinor'] as String) ||
        value['currency'] is! String ||
        !_currencies.contains(value['currency'])) {
      throw const ApiProtocolException();
    }
    return PurchaseChangeQuoteLine(
      nameAr: value['nameAr'] as String?,
      nameEn: value['nameEn'] as String?,
      quantity: value['quantity'] as int?,
      lineSubtotalMinor: value['lineSubtotalMinor'] as String,
      currency: value['currency'] as String,
    );
  }
}

/// The public B05 quote is immutable and server-computed. Prices remain
/// strings in minor units and never pass through floating point.
final class PurchaseChangeQuote {
  const PurchaseChangeQuote({
    required this.currency,
    required this.itemLines,
    required this.itemSubtotalMinor,
    required this.deliveryFeeMinor,
    required this.discountMinor,
    required this.totalMinor,
  });

  final String currency;
  final List<PurchaseChangeQuoteLine> itemLines;
  final String itemSubtotalMinor;
  final String deliveryFeeMinor;
  final String discountMinor;
  final String totalMinor;

  factory PurchaseChangeQuote.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'currency',
          'itemLines',
          'deliveryFeeLines',
          'promotions',
          'itemSubtotalMinor',
          'deliveryFeeMinor',
          'discountMinor',
          'totalMinor',
          'loyaltyPointsBalance',
          'coupon',
          'sourceVersions',
        }).isNotEmpty ||
        value['currency'] is! String ||
        !_currencies.contains(value['currency']) ||
        value['itemLines'] is! List ||
        value['deliveryFeeLines'] is! List ||
        value['promotions'] is! List ||
        !_minorField(value['itemSubtotalMinor']) ||
        !_minorField(value['deliveryFeeMinor']) ||
        !_minorField(value['discountMinor']) ||
        !_minorField(value['totalMinor']) ||
        !_minorField(value['loyaltyPointsBalance']) ||
        (value['coupon'] != null && value['coupon'] is! Map) ||
        value['sourceVersions'] is! Map) {
      throw const ApiProtocolException();
    }
    final lines = (value['itemLines'] as List)
        .map(PurchaseChangeQuoteLine.fromJson)
        .toList(growable: false);
    return PurchaseChangeQuote(
      currency: value['currency'] as String,
      itemLines: List.unmodifiable(lines),
      itemSubtotalMinor: value['itemSubtotalMinor'] as String,
      deliveryFeeMinor: value['deliveryFeeMinor'] as String,
      discountMinor: value['discountMinor'] as String,
      totalMinor: value['totalMinor'] as String,
    );
  }
}

final class PurchaseChangeActual {
  const PurchaseChangeActual({
    required this.quantity,
    required this.unitPriceMinor,
    required this.currency,
    required this.updatedAtUtc,
  });

  final int quantity;
  final String? unitPriceMinor;
  final String? currency;
  final DateTime updatedAtUtc;

  factory PurchaseChangeActual.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'quantity',
          'unitPriceMinor',
          'currency',
          'updatedAtUtc',
        }).isNotEmpty ||
        value['quantity'] is! int ||
        (value['quantity'] as int) < 0 ||
        (value['unitPriceMinor'] != null &&
            (value['unitPriceMinor'] is! String ||
                !_isMinor(value['unitPriceMinor'] as String))) ||
        (value['currency'] != null &&
            (value['currency'] is! String ||
                !_currencies.contains(value['currency']))) ||
        (value['quantity'] == 0 &&
            (value['unitPriceMinor'] != null || value['currency'] != null)) ||
        (value['quantity'] != 0 &&
            (value['unitPriceMinor'] == null || value['currency'] == null)) ||
        value['updatedAtUtc'] is! String) {
      throw const ApiProtocolException();
    }
    final updated = _utc(value['updatedAtUtc']);
    return PurchaseChangeActual(
      quantity: value['quantity'] as int,
      unitPriceMinor: value['unitPriceMinor'] as String?,
      currency: value['currency'] as String?,
      updatedAtUtc: updated,
    );
  }
}

final class PurchaseChangeSource {
  const PurchaseChangeSource({
    required this.storeId,
    required this.storeNameAr,
    required this.storeNameEn,
    required this.branchId,
    required this.branchAddress,
    required this.productId,
    required this.productNameAr,
    required this.productNameEn,
    required this.requestedQuantity,
    this.allocatedQuantity,
  });

  final int storeId;
  final String storeNameAr;
  final String storeNameEn;
  final int branchId;
  final String branchAddress;
  final int productId;
  final String productNameAr;
  final String productNameEn;
  final int requestedQuantity;
  final int? allocatedQuantity;

  factory PurchaseChangeSource.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'storeId',
          'storeNameAr',
          'storeNameEn',
          'branchId',
          'branchAddress',
          'productId',
          'productNameAr',
          'productNameEn',
          'requestedQuantity',
          'allocatedQuantity',
        }).isNotEmpty ||
        value['storeId'] is! int ||
        (value['storeId'] as int) <= 0 ||
        value['storeNameAr'] is! String ||
        value['storeNameEn'] is! String ||
        value['branchId'] is! int ||
        (value['branchId'] as int) <= 0 ||
        value['branchAddress'] is! String ||
        value['productId'] is! int ||
        (value['productId'] as int) <= 0 ||
        value['productNameAr'] is! String ||
        value['productNameEn'] is! String ||
        value['requestedQuantity'] is! int ||
        (value['requestedQuantity'] as int) < 1 ||
        (value['allocatedQuantity'] != null &&
            (value['allocatedQuantity'] is! int ||
                (value['allocatedQuantity'] as int) < 1))) {
      throw const ApiProtocolException();
    }
    return PurchaseChangeSource(
      storeId: value['storeId'] as int,
      storeNameAr: value['storeNameAr'] as String,
      storeNameEn: value['storeNameEn'] as String,
      branchId: value['branchId'] as int,
      branchAddress: value['branchAddress'] as String,
      productId: value['productId'] as int,
      productNameAr: value['productNameAr'] as String,
      productNameEn: value['productNameEn'] as String,
      requestedQuantity: value['requestedQuantity'] as int,
      allocatedQuantity: value['allocatedQuantity'] as int?,
    );
  }
}

final class PurchaseChangeDecisionSummary {
  const PurchaseChangeDecisionSummary({
    required this.decision,
    required this.occurredAtUtc,
  });

  final String decision;
  final DateTime occurredAtUtc;

  factory PurchaseChangeDecisionSummary.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'decision',
          'occurredAtUtc',
        }).isNotEmpty ||
        !const {'approved', 'rejected'}.contains(value['decision']) ||
        value['occurredAtUtc'] is! String) {
      throw const ApiProtocolException();
    }
    return PurchaseChangeDecisionSummary(
      decision: value['decision'] as String,
      occurredAtUtc: _utc(value['occurredAtUtc']),
    );
  }
}

final class PurchaseChangeProposal {
  const PurchaseChangeProposal({
    required this.proposalId,
    required this.proposalRevision,
    required this.sourceLineKey,
    required this.actualRevision,
    required this.actual,
    required this.source,
    required this.changeKind,
    required this.proposedProductId,
    required this.proposedQuantity,
    required this.quoteId,
    required this.quote,
    required this.status,
    required this.decision,
    required this.requiresCustomerApproval,
    required this.createdAtUtc,
  });

  final int proposalId;
  final int proposalRevision;
  final String sourceLineKey;
  final int actualRevision;
  final PurchaseChangeActual actual;
  final PurchaseChangeSource source;
  final String changeKind;
  final int? proposedProductId;
  final int? proposedQuantity;
  final int quoteId;
  final PurchaseChangeQuote quote;
  final String status;
  final PurchaseChangeDecisionSummary? decision;
  final bool requiresCustomerApproval;
  final DateTime createdAtUtc;

  factory PurchaseChangeProposal.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'proposalId',
          'proposalRevision',
          'sourceLineKey',
          'actualRevision',
          'actual',
          'source',
          'changeKind',
          'proposedProductId',
          'proposedQuantity',
          'quoteId',
          'quote',
          'status',
          'decision',
          'requiresCustomerApproval',
          'createdAtUtc',
        }).isNotEmpty ||
        value['proposalId'] is! int ||
        (value['proposalId'] as int) <= 0 ||
        value['proposalRevision'] is! int ||
        (value['proposalRevision'] as int) <= 0 ||
        value['sourceLineKey'] is! String ||
        !RegExp(r'^(catalog|custom):[1-9][0-9]*$')
            .hasMatch(value['sourceLineKey'] as String) ||
        value['actualRevision'] is! int ||
        (value['actualRevision'] as int) < 0 ||
        value['changeKind'] is! String ||
        !_changeKinds.contains(value['changeKind']) ||
        (value['proposedProductId'] != null &&
            (value['proposedProductId'] is! int ||
                (value['proposedProductId'] as int) <= 0)) ||
        (value['proposedQuantity'] != null &&
            (value['proposedQuantity'] is! int ||
                (value['proposedQuantity'] as int) < 0)) ||
        value['quoteId'] is! int ||
        (value['quoteId'] as int) <= 0 ||
        value['status'] is! String ||
        !_proposalStatuses.contains(value['status']) ||
        (value['decision'] != null && value['decision'] is! Map) ||
        value['requiresCustomerApproval'] != true ||
        value['createdAtUtc'] is! String) {
      throw const ApiProtocolException();
    }
    final createdAt = DateTime.tryParse(value['createdAtUtc'] as String);
    if (createdAt == null ||
        !createdAt.isUtc ||
        !(value['createdAtUtc'] as String).endsWith('Z')) {
      throw const ApiProtocolException();
    }
    return PurchaseChangeProposal(
      proposalId: value['proposalId'] as int,
      proposalRevision: value['proposalRevision'] as int,
      sourceLineKey: value['sourceLineKey'] as String,
      actualRevision: value['actualRevision'] as int,
      actual: PurchaseChangeActual.fromJson(value['actual']),
      source: PurchaseChangeSource.fromJson(value['source']),
      changeKind: value['changeKind'] as String,
      proposedProductId: value['proposedProductId'] as int?,
      proposedQuantity: value['proposedQuantity'] as int?,
      quoteId: value['quoteId'] as int,
      quote: PurchaseChangeQuote.fromJson(value['quote']),
      status: value['status'] as String,
      decision: value['decision'] == null
          ? null
          : PurchaseChangeDecisionSummary.fromJson(value['decision']),
      requiresCustomerApproval: value['requiresCustomerApproval'] as bool,
      createdAtUtc: createdAt,
    );
  }

  factory PurchaseChangeProposal.fromResponse(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {'proposal'}).isNotEmpty ||
        !value.containsKey('proposal')) {
      throw const ApiProtocolException();
    }
    return PurchaseChangeProposal.fromJson(value['proposal']);
  }
}

final class PurchaseChangeDecision {
  const PurchaseChangeDecision({
    required this.proposalId,
    required this.proposalRevision,
    required this.decision,
    required this.occurredAtUtc,
  });

  final int proposalId;
  final int proposalRevision;
  final String decision;
  final DateTime occurredAtUtc;

  factory PurchaseChangeDecision.fromResponse(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {'decision'}).isNotEmpty ||
        value['decision'] is! Map<String, dynamic>) {
      throw const ApiProtocolException();
    }
    final decision = value['decision'] as Map<String, dynamic>;
    if (decision.keys.toSet().difference(const {
          'proposalId',
          'proposalRevision',
          'decision',
          'occurredAtUtc',
        }).isNotEmpty ||
        decision['proposalId'] is! int ||
        (decision['proposalId'] as int) <= 0 ||
        decision['proposalRevision'] is! int ||
        (decision['proposalRevision'] as int) <= 0 ||
        !const {'approved', 'rejected'}.contains(decision['decision']) ||
        decision['occurredAtUtc'] is! String) {
      throw const ApiProtocolException();
    }
    final occurred = DateTime.tryParse(decision['occurredAtUtc'] as String);
    if (occurred == null ||
        !occurred.isUtc ||
        !(decision['occurredAtUtc'] as String).endsWith('Z')) {
      throw const ApiProtocolException();
    }
    return PurchaseChangeDecision(
      proposalId: decision['proposalId'] as int,
      proposalRevision: decision['proposalRevision'] as int,
      decision: decision['decision'] as String,
      occurredAtUtc: occurred,
    );
  }
}

final class PurchaseChangeApprovalService {
  const PurchaseChangeApprovalService(this._api);

  final ApiClient _api;

  Future<List<PurchaseChangeProposal>> listForCourier({
    required int orderId,
    required int deliveryUnitId,
  }) => _list(
    '/api/delivery/orders/$orderId/units/$deliveryUnitId/purchase-change-proposals',
    orderId,
    deliveryUnitId,
  );

  Future<List<PurchaseChangeProposal>> listForCustomer({
    required int orderId,
    required int deliveryUnitId,
  }) => _list(
    '/api/customer/orders/$orderId/units/$deliveryUnitId/purchase-change-proposals',
    orderId,
    deliveryUnitId,
  );

  Future<PurchaseChangeProposal> requestCourierProposal({
    required int orderId,
    required int deliveryUnitId,
    required int expectedOrderVersion,
    required int expectedUnitVersion,
    required String sourceLineKey,
    required int expectedActualRevision,
    required String changeKind,
    required int proposedQuantity,
    int? proposedProductId,
    required String idempotencyKey,
  }) async {
    _validateIds(orderId, deliveryUnitId);
    if (expectedOrderVersion < 0 ||
        expectedUnitVersion < 0 ||
        expectedActualRevision <= 0 ||
        !RegExp(r'^catalog:[1-9][0-9]*$').hasMatch(sourceLineKey) ||
        !const {
          'quantity',
          'unavailable',
          'replacement',
        }.contains(changeKind) ||
        proposedQuantity < 0 ||
        (changeKind == 'quantity' && proposedQuantity == 0) ||
        (changeKind == 'unavailable' &&
            (proposedQuantity != 0 || proposedProductId != null)) ||
        (changeKind == 'replacement' &&
            (proposedQuantity == 0 ||
                proposedProductId == null ||
                proposedProductId <= 0)) ||
        (changeKind != 'replacement' && proposedProductId != null) ||
        idempotencyKey.trim().isEmpty ||
        idempotencyKey.length > 200) {
      throw const ApiProtocolException();
    }
    final response = await _api.postJson(
      '/api/delivery/orders/$orderId/units/$deliveryUnitId/purchase-change-proposals',
      {
        'expectedOrderVersion': expectedOrderVersion,
        'expectedUnitVersion': expectedUnitVersion,
        'sourceLineKey': sourceLineKey,
        'expectedActualRevision': expectedActualRevision,
        'changeKind': changeKind,
        'proposedQuantity': proposedQuantity,
        if (proposedProductId != null) 'proposedProductId': proposedProductId,
        'idempotencyKey': idempotencyKey,
      },
      authenticated: true,
    );
    final proposal = PurchaseChangeProposal.fromResponse(response);
    if (proposal.sourceLineKey != sourceLineKey ||
        proposal.changeKind != changeKind ||
        proposal.actualRevision != expectedActualRevision ||
        proposal.proposedQuantity != proposedQuantity ||
        proposal.proposedProductId != proposedProductId) {
      throw const ApiProtocolException();
    }
    return proposal;
  }

  Future<PurchaseChangeDecision> decideForCustomer({
    required int orderId,
    required int deliveryUnitId,
    required PurchaseChangeProposal proposal,
    required bool approve,
    required String idempotencyKey,
  }) async {
    _validateIds(orderId, deliveryUnitId);
    if (proposal.status != 'pending' ||
        idempotencyKey.trim().isEmpty ||
        idempotencyKey.length > 200) {
      throw const ApiProtocolException();
    }
    final response = await _api.postJson(
      '/api/customer/orders/$orderId/units/$deliveryUnitId/purchase-change-proposals/${proposal.proposalId}/${approve ? 'approve' : 'reject'}',
      {
        'expectedProposalRevision': proposal.proposalRevision,
        'idempotencyKey': idempotencyKey,
      },
      authenticated: true,
    );
    final result = PurchaseChangeDecision.fromResponse(response);
    if (result.proposalId != proposal.proposalId ||
        result.proposalRevision != proposal.proposalRevision ||
        result.decision != (approve ? 'approved' : 'rejected')) {
      throw const ApiProtocolException();
    }
    return result;
  }

  Future<List<PurchaseChangeProposal>> _list(
    String path,
    int orderId,
    int deliveryUnitId,
  ) async {
    _validateIds(orderId, deliveryUnitId);
    final response = await _api.getJson(path, authenticated: true);
    if (response.keys.toSet().difference(const {'proposals'}).isNotEmpty ||
        response['proposals'] is! List) {
      throw const ApiProtocolException();
    }
    final proposals = (response['proposals'] as List)
        .map(PurchaseChangeProposal.fromJson)
        .toList(growable: false);
    final ids = proposals.map((item) => item.proposalId).toSet();
    if (ids.length != proposals.length) throw const ApiProtocolException();
    return List.unmodifiable(proposals);
  }

  static void _validateIds(int orderId, int unitId) {
    if (orderId <= 0 || unitId <= 0) throw const ApiProtocolException();
  }
}

bool _isMinor(String value) => RegExp(r'^(0|[1-9][0-9]*)$').hasMatch(value);

bool _minorField(Object? value) => value is String && _isMinor(value);

DateTime _utc(Object? value) {
  if (value is! String || !value.endsWith('Z')) {
    throw const ApiProtocolException();
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null || !parsed.isUtc) throw const ApiProtocolException();
  return parsed;
}
