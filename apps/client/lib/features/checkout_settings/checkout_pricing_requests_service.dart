import 'package:delivery_marketplace_client/core/network/api_client.dart';

final class CheckoutPricingQueueLine {
  const CheckoutPricingQueueLine({
    required this.customLineId,
    required this.pricingStatus,
    this.unitPriceMinor,
    this.currency,
    this.priceRevision,
    this.pricedAtUtc,
  });

  final int customLineId;
  final String pricingStatus;
  final BigInt? unitPriceMinor;
  final String? currency;
  final int? priceRevision;
  final DateTime? pricedAtUtc;

  factory CheckoutPricingQueueLine.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'customLineId',
          'pricingStatus',
          'unitPriceMinor',
          'currency',
          'priceRevision',
          'pricedAtUtc',
        }).isNotEmpty ||
        value['customLineId'] is! int ||
        (value['customLineId'] as int) <= 0 ||
        !const {'awaiting_price', 'priced'}.contains(value['pricingStatus'])) {
      throw const ApiProtocolException();
    }
    if (value['pricingStatus'] == 'awaiting_price') {
      if (value['unitPriceMinor'] != null ||
          value['currency'] != null ||
          value['priceRevision'] is! int ||
          (value['priceRevision'] as int) < 0 ||
          value['pricedAtUtc'] != null) {
        throw const ApiProtocolException();
      }
      return CheckoutPricingQueueLine(
        customLineId: value['customLineId'] as int,
        pricingStatus: 'awaiting_price',
        priceRevision: value['priceRevision'] as int,
      );
    }
    if (value['unitPriceMinor'] is! String ||
        value['currency'] is! String ||
        !const {'USD', 'LBP'}.contains(value['currency']) ||
        value['priceRevision'] is! int ||
        (value['priceRevision'] as int) <= 0 ||
        value['pricedAtUtc'] is! String) {
      throw const ApiProtocolException();
    }
    final amountText = value['unitPriceMinor'] as String;
    if (!RegExp(r'^[1-9][0-9]*$').hasMatch(amountText)) {
      throw const ApiProtocolException();
    }
    final pricedAt = DateTime.tryParse(value['pricedAtUtc'] as String);
    if (pricedAt == null || !pricedAt.isUtc) {
      throw const ApiProtocolException();
    }
    return CheckoutPricingQueueLine(
      customLineId: value['customLineId'] as int,
      pricingStatus: 'priced',
      unitPriceMinor: BigInt.parse(amountText),
      currency: value['currency'] as String,
      priceRevision: value['priceRevision'] as int,
      pricedAtUtc: pricedAt,
    );
  }
}

final class CheckoutPricingQueueRequest {
  const CheckoutPricingQueueRequest({
    required this.requestId,
    required this.status,
    required this.revision,
    required this.customerCartVersion,
    required this.customerAddressId,
    required this.reportCurrency,
    required this.customLines,
    required this.createdAtUtc,
    required this.updatedAtUtc,
  });

  final int requestId;
  final String status;
  final int revision;
  final int customerCartVersion;
  final int customerAddressId;
  final String reportCurrency;
  final List<CheckoutPricingQueueLine> customLines;
  final DateTime createdAtUtc;
  final DateTime updatedAtUtc;

  factory CheckoutPricingQueueRequest.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'requestId',
          'status',
          'revision',
          'customerCartVersion',
          'customerAddressId',
          'reportCurrency',
          'customLines',
          'createdAtUtc',
          'updatedAtUtc',
        }).isNotEmpty ||
        value['requestId'] is! int ||
        (value['requestId'] as int) <= 0 ||
        !const {
          'pending_pricing',
          'priced_waiting_for_customer_quote',
        }.contains(value['status']) ||
        value['revision'] is! int ||
        (value['revision'] as int) < 0 ||
        value['customerCartVersion'] is! int ||
        (value['customerCartVersion'] as int) < 0 ||
        value['customerAddressId'] is! int ||
        (value['customerAddressId'] as int) <= 0 ||
        !const {'USD', 'LBP'}.contains(value['reportCurrency']) ||
        value['customLines'] is! List ||
        value['createdAtUtc'] is! String ||
        value['updatedAtUtc'] is! String) {
      throw const ApiProtocolException();
    }
    final lines = (value['customLines'] as List)
        .map(CheckoutPricingQueueLine.fromJson)
        .toList(growable: false);
    final ids = lines.map((line) => line.customLineId).toSet();
    if (lines.isEmpty || ids.length != lines.length) {
      throw const ApiProtocolException();
    }
    final status = value['status'] as String;
    if (status == 'priced_waiting_for_customer_quote' &&
        lines.any((line) => line.pricingStatus != 'priced')) {
      throw const ApiProtocolException();
    }
    final created = DateTime.tryParse(value['createdAtUtc'] as String);
    final updated = DateTime.tryParse(value['updatedAtUtc'] as String);
    if (created == null ||
        !created.isUtc ||
        !(value['createdAtUtc'] as String).endsWith('Z') ||
        updated == null ||
        !updated.isUtc ||
        !(value['updatedAtUtc'] as String).endsWith('Z')) {
      throw const ApiProtocolException();
    }
    return CheckoutPricingQueueRequest(
      requestId: value['requestId'] as int,
      status: status,
      revision: value['revision'] as int,
      customerCartVersion: value['customerCartVersion'] as int,
      customerAddressId: value['customerAddressId'] as int,
      reportCurrency: value['reportCurrency'] as String,
      customLines: List.unmodifiable(lines),
      createdAtUtc: created,
      updatedAtUtc: updated,
    );
  }
}

final class CheckoutPricingRequestsService {
  const CheckoutPricingRequestsService(this._apiClient);

  final ApiClient _apiClient;

  Future<List<CheckoutPricingQueueRequest>> listPending() async {
    final response = await _apiClient.getJson(
      '/api/admin/checkout/pricing-requests?status=pending_pricing',
      authenticated: true,
    );
    final rawRequests = response['requests'];
    if (rawRequests is! List) throw const ApiProtocolException();
    final requests = rawRequests
        .map(CheckoutPricingQueueRequest.fromJson)
        .toList(growable: false);
    if (requests.map((request) => request.requestId).toSet().length !=
            requests.length ||
        requests.any((request) => request.status != 'pending_pricing')) {
      throw const ApiProtocolException();
    }
    return List.unmodifiable(requests);
  }

  Future<CheckoutPricingQueueRequest> setCustomItemPrice({
    required int requestId,
    required int customLineId,
    required int expectedRevision,
    required String unitPriceMinor,
    required String currency,
  }) async {
    if (requestId <= 0 ||
        customLineId <= 0 ||
        expectedRevision < 0 ||
        !RegExp(r'^[1-9][0-9]*$').hasMatch(unitPriceMinor) ||
        !const {'USD', 'LBP'}.contains(currency)) {
      throw const ApiProtocolException();
    }
    final response = await _apiClient.putJson(
      '/api/admin/checkout/pricing-requests/$requestId/items/$customLineId/price',
      {
        'expectedRevision': expectedRevision,
        'unitPriceMinor': unitPriceMinor,
        'currency': currency,
      },
      authenticated: true,
    );
    return CheckoutPricingQueueRequest.fromJson(response['pricingRequest']);
  }
}
