import 'package:delivery_marketplace_client/core/network/api_client.dart';

final class CustomerCheckoutOptions {
  const CustomerCheckoutOptions({
    required this.reportCurrencies,
    required this.paymentMethods,
    required this.paymentCurrencies,
    required this.deliveryTimingModes,
    required this.confirmationAvailable,
    required this.settingsRevision,
    required this.timezone,
    required this.windows,
    required this.minimumLeadMinutes,
    required this.maximumBookingDays,
    required this.customItemPricingPolicy,
  });

  final List<String> reportCurrencies;
  final List<String> paymentMethods;
  final List<String> paymentCurrencies;
  final List<String> deliveryTimingModes;
  final bool confirmationAvailable;
  final int settingsRevision;
  final String timezone;
  final List<CustomerCheckoutDeliveryWindow> windows;
  final int? minimumLeadMinutes;
  final int? maximumBookingDays;
  final String customItemPricingPolicy;

  factory CustomerCheckoutOptions.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'supportedReportCurrencies',
          'paymentMethods',
          'paymentCurrencies',
          'deliveryTimingModes',
          'deliverySchedule',
          'confirmationAvailable',
          'settingsRevision',
          'customItemPricingPolicy',
        }).isNotEmpty ||
        value['supportedReportCurrencies'] is! List ||
        value['paymentMethods'] is! List ||
        value['paymentCurrencies'] is! List ||
        value['deliveryTimingModes'] is! List ||
        value['deliverySchedule'] is! Map<String, dynamic> ||
        value['confirmationAvailable'] is! bool ||
        value['settingsRevision'] is! int ||
        value['customItemPricingPolicy'] is! String) {
      throw const ApiProtocolException();
    }
    final schedule = value['deliverySchedule'] as Map<String, dynamic>;
    if (schedule.keys.toSet().difference(const {
          'timezone',
          'windows',
          'minimumLeadMinutes',
          'maximumBookingDays',
        }).isNotEmpty ||
        schedule['timezone'] is! String ||
        schedule['windows'] is! List ||
        (schedule['minimumLeadMinutes'] != null &&
            schedule['minimumLeadMinutes'] is! int) ||
        (schedule['maximumBookingDays'] != null &&
            schedule['maximumBookingDays'] is! int)) {
      throw const ApiProtocolException();
    }
    final rawCurrencies = value['supportedReportCurrencies'] as List;
    final rawMethods = value['paymentMethods'] as List;
    final rawPaymentCurrencies = value['paymentCurrencies'] as List;
    final rawTimings = value['deliveryTimingModes'] as List;
    final rawWindows = schedule['windows'] as List;
    if (rawCurrencies.any((item) => item is! String) ||
        rawMethods.any((item) => item is! String) ||
        rawPaymentCurrencies.any((item) => item is! String) ||
        rawTimings.any((item) => item is! String)) {
      throw const ApiProtocolException();
    }
    final currencies = rawCurrencies.cast<String>();
    final methods = rawMethods.cast<String>();
    final paymentCurrencies = rawPaymentCurrencies.cast<String>();
    final timings = rawTimings.cast<String>();
    if (currencies.toSet().length != currencies.length ||
        currencies.any((item) => !const {'USD', 'LBP'}.contains(item)) ||
        methods.toSet().length != methods.length ||
        methods.any((item) => item != 'cash_on_delivery') ||
        paymentCurrencies.toSet().length != paymentCurrencies.length ||
        paymentCurrencies.any((item) => !const {'USD', 'LBP'}.contains(item)) ||
        methods.isEmpty != paymentCurrencies.isEmpty ||
        timings.toSet().length != timings.length ||
        timings.any(
          (item) => !const {'immediate', 'scheduled'}.contains(item),
        ) ||
        (value['settingsRevision'] as int) < 0 ||
        schedule['timezone'] != 'Asia/Beirut' ||
        !const {
          'block_confirmation',
          'pending_pricing',
        }.contains(value['customItemPricingPolicy']) ||
        ((schedule['minimumLeadMinutes'] as int?) != null &&
            (schedule['minimumLeadMinutes'] as int) < 0) ||
        ((schedule['maximumBookingDays'] as int?) != null &&
            (schedule['maximumBookingDays'] as int) <= 0)) {
      throw const ApiProtocolException();
    }
    final windows = rawWindows
        .map(CustomerCheckoutDeliveryWindow.fromJson)
        .toList(growable: false);
    final scheduledConfigured =
        timings.contains('scheduled') &&
        windows.isNotEmpty &&
        schedule['minimumLeadMinutes'] is int &&
        schedule['maximumBookingDays'] is int;
    if (timings.contains('scheduled') && !scheduledConfigured) {
      throw const ApiProtocolException();
    }
    final seenWindows = <String>{};
    final byWeekday = <int, List<CustomerCheckoutDeliveryWindow>>{};
    for (final window in windows) {
      if (!seenWindows.add(
        '${window.weekday}:${window.startLocal}:${window.endLocal}',
      )) {
        throw const ApiProtocolException();
      }
      byWeekday.putIfAbsent(window.weekday, () => []).add(window);
    }
    for (final dayWindows in byWeekday.values) {
      dayWindows.sort((a, b) => a.startLocal.compareTo(b.startLocal));
      for (var index = 1; index < dayWindows.length; index++) {
        if (dayWindows[index].startLocal.compareTo(
              dayWindows[index - 1].endLocal,
            ) <
            0) {
          throw const ApiProtocolException();
        }
      }
    }
    return CustomerCheckoutOptions(
      reportCurrencies: List.unmodifiable(currencies),
      paymentMethods: List.unmodifiable(methods),
      paymentCurrencies: List.unmodifiable(paymentCurrencies),
      deliveryTimingModes: List.unmodifiable(timings),
      confirmationAvailable: value['confirmationAvailable'] as bool,
      settingsRevision: value['settingsRevision'] as int,
      timezone: schedule['timezone'] as String,
      windows: List.unmodifiable(windows),
      minimumLeadMinutes: schedule['minimumLeadMinutes'] as int?,
      maximumBookingDays: schedule['maximumBookingDays'] as int?,
      customItemPricingPolicy: value['customItemPricingPolicy'] as String,
    );
  }
}

final class CustomerCheckoutDeliveryWindow {
  const CustomerCheckoutDeliveryWindow({
    required this.weekday,
    required this.startLocal,
    required this.endLocal,
  });

  final int weekday;
  final String startLocal;
  final String endLocal;

  factory CustomerCheckoutDeliveryWindow.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['weekday'] is! int ||
        (value['weekday'] as int) < 1 ||
        (value['weekday'] as int) > 7 ||
        value['startLocal'] is! String ||
        value['endLocal'] is! String ||
        !_validLocalTime(value['startLocal'] as String) ||
        !_validLocalTime(value['endLocal'] as String) ||
        (value['startLocal'] as String).compareTo(
              value['endLocal'] as String,
            ) >=
            0) {
      throw const ApiProtocolException();
    }
    return CustomerCheckoutDeliveryWindow(
      weekday: value['weekday'] as int,
      startLocal: value['startLocal'] as String,
      endLocal: value['endLocal'] as String,
    );
  }
}

bool _validLocalTime(String value) =>
    RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(value);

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
