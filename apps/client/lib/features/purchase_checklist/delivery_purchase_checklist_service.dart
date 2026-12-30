import 'package:delivery_marketplace_client/core/network/api_client.dart';

const _currencies = {'USD', 'LBP'};

final class DeliveryPurchaseOriginalPrice {
  const DeliveryPurchaseOriginalPrice({
    required this.currency,
    required this.originalUnitPriceMinor,
    required this.effectiveUnitPriceMinor,
  });

  final String currency;
  final String originalUnitPriceMinor;
  final String effectiveUnitPriceMinor;

  factory DeliveryPurchaseOriginalPrice.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'currency',
          'originalUnitPriceMinor',
          'effectiveUnitPriceMinor',
        }).isNotEmpty ||
        value['currency'] is! String ||
        !_currencies.contains(value['currency']) ||
        value['originalUnitPriceMinor'] is! String ||
        !_isUnsignedInteger(value['originalUnitPriceMinor'] as String) ||
        value['effectiveUnitPriceMinor'] is! String ||
        !_isUnsignedInteger(value['effectiveUnitPriceMinor'] as String)) {
      throw const ApiProtocolException();
    }
    return DeliveryPurchaseOriginalPrice(
      currency: value['currency'] as String,
      originalUnitPriceMinor: value['originalUnitPriceMinor'] as String,
      effectiveUnitPriceMinor: value['effectiveUnitPriceMinor'] as String,
    );
  }
}

final class DeliveryPurchaseActual {
  const DeliveryPurchaseActual({
    required this.quantity,
    required this.unitPriceMinor,
    required this.currency,
    required this.revision,
    required this.updatedAtUtc,
  });

  final int quantity;
  final String? unitPriceMinor;
  final String? currency;
  final int revision;
  final DateTime updatedAtUtc;

  factory DeliveryPurchaseActual.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'quantity',
          'unitPriceMinor',
          'currency',
          'revision',
          'updatedAtUtc',
        }).isNotEmpty ||
        value['quantity'] is! int ||
        (value['quantity'] as int) < 0 ||
        (value['unitPriceMinor'] != null &&
            (value['unitPriceMinor'] is! String ||
                !_isUnsignedInteger(value['unitPriceMinor'] as String))) ||
        (value['currency'] != null &&
            (value['currency'] is! String ||
                !_currencies.contains(value['currency']))) ||
        value['revision'] is! int ||
        (value['revision'] as int) < 1 ||
        value['updatedAtUtc'] is! String) {
      throw const ApiProtocolException();
    }
    if ((value['quantity'] as int) == 0 &&
            (value['unitPriceMinor'] != null || value['currency'] != null) ||
        (value['quantity'] as int) > 0 &&
            (value['unitPriceMinor'] == null || value['currency'] == null)) {
      throw const ApiProtocolException();
    }
    final updated = DateTime.tryParse(value['updatedAtUtc'] as String);
    if (updated == null ||
        !updated.isUtc ||
        !(value['updatedAtUtc'] as String).endsWith('Z')) {
      throw const ApiProtocolException();
    }
    return DeliveryPurchaseActual(
      quantity: value['quantity'] as int,
      unitPriceMinor: value['unitPriceMinor'] as String?,
      currency: value['currency'] as String?,
      revision: value['revision'] as int,
      updatedAtUtc: updated,
    );
  }
}

final class DeliveryPurchaseChecklistLine {
  const DeliveryPurchaseChecklistLine({
    required this.lineKey,
    required this.productId,
    required this.productNameAr,
    required this.productNameEn,
    required this.customerNote,
    required this.requestedQuantity,
    required this.allocatedQuantity,
    required this.originalPrices,
    required this.actual,
    required this.requiresCustomerApproval,
  });

  final String lineKey;
  final int productId;
  final String productNameAr;
  final String productNameEn;
  final String customerNote;
  final int requestedQuantity;
  final int allocatedQuantity;
  final List<DeliveryPurchaseOriginalPrice> originalPrices;
  final DeliveryPurchaseActual? actual;
  final bool requiresCustomerApproval;

  factory DeliveryPurchaseChecklistLine.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'lineKey',
          'kind',
          'productId',
          'productNameAr',
          'productNameEn',
          'customerNote',
          'requestedQuantity',
          'allocatedQuantity',
          'originalPrices',
          'actual',
          'requiresCustomerApproval',
        }).isNotEmpty ||
        value['kind'] != 'catalog' ||
        value['lineKey'] is! String ||
        !(value['lineKey'] as String).startsWith('catalog:') ||
        value['productId'] is! int ||
        (value['productId'] as int) <= 0 ||
        value['productNameAr'] is! String ||
        value['productNameEn'] is! String ||
        value['customerNote'] is! String ||
        value['requestedQuantity'] is! int ||
        (value['requestedQuantity'] as int) < 1 ||
        value['allocatedQuantity'] is! int ||
        (value['allocatedQuantity'] as int) < 1 ||
        (value['allocatedQuantity'] as int) >
            (value['requestedQuantity'] as int) ||
        value['originalPrices'] is! List ||
        !value.containsKey('actual') ||
        value['requiresCustomerApproval'] is! bool) {
      throw const ApiProtocolException();
    }
    final prices = (value['originalPrices'] as List)
        .map(DeliveryPurchaseOriginalPrice.fromJson)
        .toList(growable: false);
    if (prices.isEmpty ||
        prices.map((price) => price.currency).toSet().length != prices.length) {
      throw const ApiProtocolException();
    }
    return DeliveryPurchaseChecklistLine(
      lineKey: value['lineKey'] as String,
      productId: value['productId'] as int,
      productNameAr: value['productNameAr'] as String,
      productNameEn: value['productNameEn'] as String,
      customerNote: value['customerNote'] as String,
      requestedQuantity: value['requestedQuantity'] as int,
      allocatedQuantity: value['allocatedQuantity'] as int,
      originalPrices: List.unmodifiable(prices),
      actual: value['actual'] == null
          ? null
          : DeliveryPurchaseActual.fromJson(value['actual']),
      requiresCustomerApproval: value['requiresCustomerApproval'] as bool,
    );
  }
}

final class DeliveryPurchaseChecklistBranch {
  const DeliveryPurchaseChecklistBranch({
    required this.storeId,
    required this.storeNameAr,
    required this.storeNameEn,
    required this.branchId,
    required this.branchAddress,
    required this.visitedAtUtc,
    required this.lines,
  });

  final int storeId;
  final String storeNameAr;
  final String storeNameEn;
  final int branchId;
  final String branchAddress;
  final DateTime? visitedAtUtc;
  final List<DeliveryPurchaseChecklistLine> lines;

  factory DeliveryPurchaseChecklistBranch.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'storeId',
          'storeNameAr',
          'storeNameEn',
          'branchId',
          'branchAddress',
          'visitedAtUtc',
          'lines',
        }).isNotEmpty ||
        value['storeId'] is! int ||
        (value['storeId'] as int) <= 0 ||
        value['storeNameAr'] is! String ||
        value['storeNameEn'] is! String ||
        value['branchId'] is! int ||
        (value['branchId'] as int) <= 0 ||
        value['branchAddress'] is! String ||
        !value.containsKey('visitedAtUtc') ||
        (value['visitedAtUtc'] != null && value['visitedAtUtc'] is! String) ||
        value['lines'] is! List) {
      throw const ApiProtocolException();
    }
    final visited = value['visitedAtUtc'] == null
        ? null
        : DateTime.tryParse(value['visitedAtUtc'] as String);
    if (value['visitedAtUtc'] != null &&
        (visited == null ||
            !visited.isUtc ||
            !(value['visitedAtUtc'] as String).endsWith('Z'))) {
      throw const ApiProtocolException();
    }
    final lines = (value['lines'] as List)
        .map(DeliveryPurchaseChecklistLine.fromJson)
        .toList(growable: false);
    if (lines.map((line) => line.lineKey).toSet().length != lines.length) {
      throw const ApiProtocolException();
    }
    return DeliveryPurchaseChecklistBranch(
      storeId: value['storeId'] as int,
      storeNameAr: value['storeNameAr'] as String,
      storeNameEn: value['storeNameEn'] as String,
      branchId: value['branchId'] as int,
      branchAddress: value['branchAddress'] as String,
      visitedAtUtc: visited,
      lines: List.unmodifiable(lines),
    );
  }
}

final class DeliveryPurchaseUnresolvedLine {
  const DeliveryPurchaseUnresolvedLine({
    required this.lineKey,
    required this.sourceStoreName,
    required this.description,
    required this.requestedQuantity,
    required this.allocatedQuantity,
  });

  final String lineKey;
  final String sourceStoreName;
  final String? description;
  final int requestedQuantity;
  final int allocatedQuantity;

  factory DeliveryPurchaseUnresolvedLine.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'lineKey',
          'kind',
          'sourceStoreName',
          'description',
          'requestedQuantity',
          'allocatedQuantity',
          'reason',
        }).isNotEmpty ||
        value['kind'] != 'custom' ||
        value['reason'] != 'store_branch_and_price_unknown' ||
        value['lineKey'] is! String ||
        !(value['lineKey'] as String).startsWith('custom:') ||
        value['sourceStoreName'] is! String ||
        !value.containsKey('description') ||
        (value['description'] != null && value['description'] is! String) ||
        value['requestedQuantity'] is! int ||
        (value['requestedQuantity'] as int) < 1 ||
        value['allocatedQuantity'] is! int ||
        (value['allocatedQuantity'] as int) < 1) {
      throw const ApiProtocolException();
    }
    return DeliveryPurchaseUnresolvedLine(
      lineKey: value['lineKey'] as String,
      sourceStoreName: value['sourceStoreName'] as String,
      description: value['description'] as String?,
      requestedQuantity: value['requestedQuantity'] as int,
      allocatedQuantity: value['allocatedQuantity'] as int,
    );
  }
}

final class DeliveryPurchaseChecklist {
  const DeliveryPurchaseChecklist({
    required this.orderId,
    required this.deliveryUnitId,
    required this.orderVersion,
    required this.unitVersion,
    required this.orderStatus,
    required this.unitStatus,
    required this.branches,
    required this.unresolvedLines,
  });

  final int orderId;
  final int deliveryUnitId;
  final int orderVersion;
  final int unitVersion;
  final String orderStatus;
  final String unitStatus;
  final List<DeliveryPurchaseChecklistBranch> branches;
  final List<DeliveryPurchaseUnresolvedLine> unresolvedLines;

  factory DeliveryPurchaseChecklist.fromResponse(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'orderId',
          'deliveryUnitId',
          'orderVersion',
          'unitVersion',
          'orderStatus',
          'unitStatus',
          'stores',
          'unresolvedLines',
        }).isNotEmpty ||
        value['orderId'] is! int ||
        (value['orderId'] as int) <= 0 ||
        value['deliveryUnitId'] is! int ||
        (value['deliveryUnitId'] as int) <= 0 ||
        value['orderVersion'] is! int ||
        (value['orderVersion'] as int) < 0 ||
        value['unitVersion'] is! int ||
        (value['unitVersion'] as int) < 0 ||
        value['orderStatus'] is! String ||
        value['unitStatus'] is! String ||
        value['stores'] is! List ||
        value['unresolvedLines'] is! List) {
      throw const ApiProtocolException();
    }
    final branches = (value['stores'] as List)
        .map(DeliveryPurchaseChecklistBranch.fromJson)
        .toList(growable: false);
    final unresolved = (value['unresolvedLines'] as List)
        .map(DeliveryPurchaseUnresolvedLine.fromJson)
        .toList(growable: false);
    final branchKeys = branches
        .map((branch) => '${branch.storeId}:${branch.branchId}')
        .toSet();
    final allKeys = [
      ...branches.expand((branch) => branch.lines.map((line) => line.lineKey)),
      ...unresolved.map((line) => line.lineKey),
    ];
    if (branchKeys.length != branches.length ||
        allKeys.toSet().length != allKeys.length) {
      throw const ApiProtocolException();
    }
    return DeliveryPurchaseChecklist(
      orderId: value['orderId'] as int,
      deliveryUnitId: value['deliveryUnitId'] as int,
      orderVersion: value['orderVersion'] as int,
      unitVersion: value['unitVersion'] as int,
      orderStatus: value['orderStatus'] as String,
      unitStatus: value['unitStatus'] as String,
      branches: List.unmodifiable(branches),
      unresolvedLines: List.unmodifiable(unresolved),
    );
  }
}

final class DeliveryPurchaseActualUpdate {
  const DeliveryPurchaseActualUpdate({
    required this.actual,
    required this.requiresCustomerApproval,
  });

  final DeliveryPurchaseActual actual;
  final bool requiresCustomerApproval;

  factory DeliveryPurchaseActualUpdate.fromResponse(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'actual',
          'requiresCustomerApproval',
        }).isNotEmpty ||
        value['requiresCustomerApproval'] is! bool) {
      throw const ApiProtocolException();
    }
    return DeliveryPurchaseActualUpdate(
      actual: DeliveryPurchaseActual.fromJson(value['actual']),
      requiresCustomerApproval: value['requiresCustomerApproval'] as bool,
    );
  }
}

final class DeliveryPurchaseChecklistService {
  const DeliveryPurchaseChecklistService(this._apiClient);

  final ApiClient _apiClient;

  Future<DeliveryPurchaseChecklist> load({
    required int orderId,
    required int deliveryUnitId,
  }) async {
    _validateIds(orderId, deliveryUnitId);
    final response = await _apiClient.getJson(
      '/api/delivery/orders/$orderId/units/$deliveryUnitId/purchase-checklist',
      authenticated: true,
    );
    final checklist = DeliveryPurchaseChecklist.fromResponse(response);
    if (checklist.orderId != orderId ||
        checklist.deliveryUnitId != deliveryUnitId) {
      throw const ApiProtocolException();
    }
    return checklist;
  }

  Future<void> markVisited({
    required int orderId,
    required int deliveryUnitId,
    required int storeId,
    required int branchId,
    required int expectedOrderVersion,
    required int expectedUnitVersion,
    required String idempotencyKey,
  }) async {
    _validateMutation(
      orderId,
      deliveryUnitId,
      expectedOrderVersion,
      expectedUnitVersion,
      idempotencyKey,
    );
    if (storeId <= 0 || branchId <= 0) throw const ApiProtocolException();
    await _apiClient.putJson(
      '/api/delivery/orders/$orderId/units/$deliveryUnitId/purchase-checklist/stores/$storeId/branches/$branchId/visit',
      {
        'visited': true,
        'expectedOrderVersion': expectedOrderVersion,
        'expectedUnitVersion': expectedUnitVersion,
        'idempotencyKey': idempotencyKey,
      },
      authenticated: true,
    );
  }

  Future<DeliveryPurchaseActualUpdate> recordActual({
    required int orderId,
    required int deliveryUnitId,
    required String lineKey,
    required int expectedOrderVersion,
    required int expectedUnitVersion,
    required int expectedActualRevision,
    required int actualQuantity,
    required String? actualUnitPriceMinor,
    required String? currency,
    required String idempotencyKey,
  }) async {
    _validateMutation(
      orderId,
      deliveryUnitId,
      expectedOrderVersion,
      expectedUnitVersion,
      idempotencyKey,
    );
    if (!lineKey.startsWith('catalog:') ||
        actualQuantity < 0 ||
        expectedActualRevision < 0 ||
        (actualQuantity > 0 &&
            (actualUnitPriceMinor == null ||
                !_isUnsignedInteger(actualUnitPriceMinor))) ||
        (actualQuantity == 0 && actualUnitPriceMinor != null) ||
        (actualQuantity > 0 &&
            (currency == null || !_currencies.contains(currency))) ||
        (actualQuantity == 0 && currency != null)) {
      throw const ApiProtocolException();
    }
    final response = await _apiClient.putJson(
      '/api/delivery/orders/$orderId/units/$deliveryUnitId/purchase-checklist/lines/${Uri.encodeComponent(lineKey)}',
      {
        'expectedOrderVersion': expectedOrderVersion,
        'expectedUnitVersion': expectedUnitVersion,
        'expectedActualRevision': expectedActualRevision,
        'actualQuantity': actualQuantity,
        'actualUnitPriceMinor': actualUnitPriceMinor,
        'currency': currency,
        'idempotencyKey': idempotencyKey,
      },
      authenticated: true,
    );
    return DeliveryPurchaseActualUpdate.fromResponse(response);
  }

  static void _validateIds(int orderId, int unitId) {
    if (orderId <= 0 || unitId <= 0) throw const ApiProtocolException();
  }

  static void _validateMutation(
    int orderId,
    int unitId,
    int orderVersion,
    int unitVersion,
    String idempotencyKey,
  ) {
    _validateIds(orderId, unitId);
    if (orderVersion < 0 ||
        unitVersion < 0 ||
        idempotencyKey.trim().isEmpty ||
        idempotencyKey.length > 200) {
      throw const ApiProtocolException();
    }
  }
}

bool _isUnsignedInteger(String value) =>
    RegExp(r'^(0|[1-9][0-9]*)$').hasMatch(value);
