import 'package:delivery_marketplace_client/core/network/api_client.dart';

final class CustomerCheckoutOptions {
  const CustomerCheckoutOptions({
    required this.reportCurrencies,
    required this.paymentMethods,
    required this.deliveryTimingModes,
    required this.confirmationAvailable,
  });

  final List<String> reportCurrencies;
  final List<String> paymentMethods;
  final List<String> deliveryTimingModes;
  final bool confirmationAvailable;

  factory CustomerCheckoutOptions.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'supportedReportCurrencies',
          'paymentMethods',
          'deliveryTimingModes',
          'confirmationAvailable',
        }).isNotEmpty ||
        value['supportedReportCurrencies'] is! List ||
        value['paymentMethods'] is! List ||
        value['deliveryTimingModes'] is! List ||
        value['confirmationAvailable'] is! bool) {
      throw const ApiProtocolException();
    }
    final rawCurrencies = value['supportedReportCurrencies'] as List;
    final rawMethods = value['paymentMethods'] as List;
    final rawTimings = value['deliveryTimingModes'] as List;
    if (rawCurrencies.any((item) => item is! String) ||
        rawMethods.any((item) => item is! String) ||
        rawTimings.any((item) => item is! String)) {
      throw const ApiProtocolException();
    }
    final currencies = rawCurrencies.cast<String>();
    final methods = rawMethods.cast<String>();
    final timings = rawTimings.cast<String>();
    if (currencies.toSet().length != currencies.length ||
        currencies.any((item) => !const {'USD', 'LBP'}.contains(item)) ||
        methods.toSet().length != methods.length ||
        timings.toSet().length != timings.length) {
      throw const ApiProtocolException();
    }
    return CustomerCheckoutOptions(
      reportCurrencies: List.unmodifiable(currencies),
      paymentMethods: List.unmodifiable(methods),
      deliveryTimingModes: List.unmodifiable(timings),
      confirmationAvailable: value['confirmationAvailable'] as bool,
    );
  }
}

final class CustomerCheckoutQuoteLine {
  const CustomerCheckoutQuoteLine({
    required this.nameAr,
    required this.nameEn,
    required this.quantity,
    required this.lineSubtotalMinor,
    required this.currency,
  });

  final String nameAr;
  final String nameEn;
  final int quantity;
  final BigInt lineSubtotalMinor;
  final String currency;

  String name(String locale) => locale == 'ar' ? nameAr : nameEn;
}

final class CustomerCheckoutQuote {
  const CustomerCheckoutQuote({
    required this.quoteId,
    required this.createdAtUtc,
    required this.currency,
    required this.itemLines,
    required this.itemSubtotalMinor,
    required this.deliveryFeeMinor,
    required this.discountMinor,
    required this.totalMinor,
  });

  final int quoteId;
  final DateTime createdAtUtc;
  final String currency;
  final List<CustomerCheckoutQuoteLine> itemLines;
  final BigInt itemSubtotalMinor;
  final BigInt deliveryFeeMinor;
  final BigInt discountMinor;
  final BigInt totalMinor;

  factory CustomerCheckoutQuote.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['quoteId'] is! int ||
        (value['quoteId'] as int) <= 0 ||
        value['createdAtUtc'] is! String ||
        value['quote'] is! Map<String, dynamic>) {
      throw const ApiProtocolException();
    }
    final createdAt = DateTime.tryParse(value['createdAtUtc'] as String);
    final snapshot = value['quote'] as Map<String, dynamic>;
    final rawLines = snapshot['itemLines'];
    final currency = snapshot['currency'];
    if (createdAt == null ||
        !createdAt.isUtc ||
        !const {'USD', 'LBP'}.contains(currency) ||
        rawLines is! List) {
      throw const ApiProtocolException();
    }
    final lines = rawLines
        .map((raw) {
          if (raw is! Map<String, dynamic> ||
              raw['nameAr'] is! String ||
              raw['nameEn'] is! String ||
              (raw['nameAr'] as String).trim().isEmpty ||
              (raw['nameEn'] as String).trim().isEmpty ||
              raw['quantity'] is! int ||
              (raw['quantity'] as int) <= 0 ||
              raw['lineSubtotalMinor'] is! String ||
              raw['currency'] != currency) {
            throw const ApiProtocolException();
          }
          return CustomerCheckoutQuoteLine(
            nameAr: raw['nameAr'] as String,
            nameEn: raw['nameEn'] as String,
            quantity: raw['quantity'] as int,
            lineSubtotalMinor: _nonnegativeMinor(raw['lineSubtotalMinor']),
            currency: raw['currency'] as String,
          );
        })
        .toList(growable: false);
    return CustomerCheckoutQuote(
      quoteId: value['quoteId'] as int,
      createdAtUtc: createdAt,
      currency: currency as String,
      itemLines: List.unmodifiable(lines),
      itemSubtotalMinor: _nonnegativeMinor(snapshot['itemSubtotalMinor']),
      deliveryFeeMinor: _nonnegativeMinor(snapshot['deliveryFeeMinor']),
      discountMinor: _nonnegativeMinor(snapshot['discountMinor']),
      totalMinor: _nonnegativeMinor(snapshot['totalMinor']),
    );
  }
}

final class CustomerCheckoutValidation {
  const CustomerCheckoutValidation({
    required this.status,
    required this.repriceRequired,
    required this.changedPublicVersionRefs,
  });

  final String status;
  final bool repriceRequired;
  final List<String> changedPublicVersionRefs;

  bool get isCurrent => status == 'current' && !repriceRequired;

  factory CustomerCheckoutValidation.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        !const {'current', 'stale'}.contains(value['status']) ||
        value['repriceRequired'] is! bool ||
        value['changedPublicVersionRefs'] is! List ||
        (value['changedPublicVersionRefs'] as List).any(
          (item) => item is! String,
        )) {
      throw const ApiProtocolException();
    }
    final status = value['status'] as String;
    final reprice = value['repriceRequired'] as bool;
    if ((status == 'current' && reprice) || (status == 'stale' && !reprice)) {
      throw const ApiProtocolException();
    }
    return CustomerCheckoutValidation(
      status: status,
      repriceRequired: reprice,
      changedPublicVersionRefs: List.unmodifiable(
        (value['changedPublicVersionRefs'] as List).cast<String>(),
      ),
    );
  }
}

final class CustomerCheckoutService {
  const CustomerCheckoutService(this._api);

  final ApiClient _api;

  Future<CustomerCheckoutOptions> readOptions() async =>
      CustomerCheckoutOptions.fromJson(
        await _api.getJson(
          '/api/customer/checkout/options',
          authenticated: true,
        ),
      );

  Future<CustomerCheckoutQuote> createQuote({
    required int expectedCartVersion,
    required int customerAddressId,
    required String reportCurrency,
  }) async {
    if (expectedCartVersion < 0 ||
        customerAddressId <= 0 ||
        !const {'USD', 'LBP'}.contains(reportCurrency)) {
      throw const ApiProtocolException();
    }
    final response = await _api.postJson('/api/customer/checkout/quote', {
      'expectedCartVersion': expectedCartVersion,
      'customerAddressId': customerAddressId,
      'reportCurrency': reportCurrency,
      'optionalCustomerFeeAccepted': false,
    }, authenticated: true);
    return CustomerCheckoutQuote.fromJson(response['quote']);
  }

  Future<CustomerCheckoutValidation> validateQuote({
    required int quoteId,
    required int expectedCartVersion,
    required int customerAddressId,
  }) async {
    if (quoteId <= 0 || expectedCartVersion < 0 || customerAddressId <= 0) {
      throw const ApiProtocolException();
    }
    final response = await _api.postJson(
      '/api/customer/checkout/quote/$quoteId/validate',
      {
        'expectedCartVersion': expectedCartVersion,
        'customerAddressId': customerAddressId,
      },
      authenticated: true,
    );
    return CustomerCheckoutValidation.fromJson(response['validation']);
  }
}

BigInt _nonnegativeMinor(Object? value) {
  if (value is! String || !RegExp(r'^(0|[1-9][0-9]*)$').hasMatch(value)) {
    throw const ApiProtocolException();
  }
  try {
    return BigInt.parse(value);
  } on FormatException {
    throw const ApiProtocolException();
  }
}
