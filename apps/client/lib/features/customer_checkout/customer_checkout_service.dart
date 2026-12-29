import 'dart:math';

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
    this.coupon,
  });

  final int quoteId;
  final DateTime createdAtUtc;
  final String currency;
  final List<CustomerCheckoutQuoteLine> itemLines;
  final BigInt itemSubtotalMinor;
  final BigInt deliveryFeeMinor;
  final BigInt discountMinor;
  final BigInt totalMinor;
  final CustomerCheckoutCoupon? coupon;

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
    final rawCoupon = snapshot['coupon'];
    final coupon = rawCoupon == null
        ? null
        : CustomerCheckoutCoupon.fromJson(rawCoupon, quoteCurrency: currency);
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
      coupon: coupon,
    );
  }
}

final class CustomerCheckoutCoupon {
  const CustomerCheckoutCoupon({
    required this.code,
    required this.couponId,
    required this.promotionVersionId,
    required this.customerDiscountMinor,
    required this.currency,
  });

  final String code;
  final int couponId;
  final int promotionVersionId;
  final BigInt customerDiscountMinor;
  final String currency;

  factory CustomerCheckoutCoupon.fromJson(
    Object? value, {
    required Object? quoteCurrency,
  }) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'code',
          'couponId',
          'promotionVersionId',
          'customerDiscountMinor',
          'currency',
        }).isNotEmpty ||
        value.keys.toSet().length != 5 ||
        value['code'] is! String ||
        (value['code'] as String).trim().isEmpty ||
        value['couponId'] is! int ||
        (value['couponId'] as int) <= 0 ||
        value['promotionVersionId'] is! int ||
        (value['promotionVersionId'] as int) <= 0 ||
        value['customerDiscountMinor'] is! String ||
        value['currency'] != quoteCurrency ||
        !const {'USD', 'LBP'}.contains(value['currency'])) {
      throw const ApiProtocolException();
    }
    return CustomerCheckoutCoupon(
      code: value['code'] as String,
      couponId: value['couponId'] as int,
      promotionVersionId: value['promotionVersionId'] as int,
      customerDiscountMinor: _positiveMinor(value['customerDiscountMinor']),
      currency: value['currency'] as String,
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

final class CustomerCheckoutDeliveryTiming {
  const CustomerCheckoutDeliveryTiming.immediate()
    : mode = 'immediate',
      scheduledAtLocal = null,
      timezone = null;

  const CustomerCheckoutDeliveryTiming.scheduled({
    required this.scheduledAtLocal,
    required this.timezone,
  }) : mode = 'scheduled';

  final String mode;
  final String? scheduledAtLocal;
  final String? timezone;

  Map<String, Object?> toJson() => switch (mode) {
    'immediate' => const {'mode': 'immediate'},
    'scheduled' => {
      'mode': 'scheduled',
      'scheduledAtLocal': scheduledAtLocal,
      'timezone': timezone,
    },
    _ => throw const ApiProtocolException(),
  };

  void validate() {
    if (mode == 'immediate') return;
    if (mode != 'scheduled' ||
        timezone != 'Asia/Beirut' ||
        scheduledAtLocal == null ||
        !_validLocalDateTime(scheduledAtLocal!)) {
      throw const ApiProtocolException();
    }
  }
}

final class CustomerCheckoutConfirmedOrder {
  const CustomerCheckoutConfirmedOrder({
    required this.orderId,
    required this.status,
    required this.quoteId,
    required this.deliveryUnitId,
    required this.amountMinor,
    required this.currency,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.deliveryTiming,
    required this.createdAtUtc,
    required this.idempotentReplay,
    this.snapshot,
  });

  final int orderId;
  final String status;
  final int quoteId;
  final int deliveryUnitId;
  final BigInt amountMinor;
  final String currency;
  final String paymentMethod;
  final String paymentStatus;
  final Map<String, dynamic> deliveryTiming;
  final DateTime createdAtUtc;
  final bool idempotentReplay;
  final Map<String, dynamic>? snapshot;

  factory CustomerCheckoutConfirmedOrder.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'order',
          'idempotentReplay',
        }).isNotEmpty ||
        value['order'] is! Map<String, dynamic> ||
        value['idempotentReplay'] is! bool) {
      throw const ApiProtocolException();
    }
    final order = value['order'] as Map<String, dynamic>;
    if (order.keys.toSet().difference(const {
          'orderId',
          'status',
          'quoteId',
          'deliveryUnitId',
          'amountMinor',
          'currency',
          'paymentMethod',
          'paymentStatus',
          'deliveryTiming',
          'createdAtUtc',
          'snapshot',
        }).isNotEmpty ||
        order['orderId'] is! int ||
        (order['orderId'] as int) <= 0 ||
        order['status'] != 'confirmed' ||
        order['quoteId'] is! int ||
        (order['quoteId'] as int) <= 0 ||
        order['deliveryUnitId'] is! int ||
        (order['deliveryUnitId'] as int) <= 0 ||
        order['amountMinor'] is! String ||
        !const {'USD', 'LBP'}.contains(order['currency']) ||
        order['paymentMethod'] != 'cash_on_delivery' ||
        order['paymentStatus'] != 'unpaid' ||
        order['deliveryTiming'] is! Map<String, dynamic> ||
        order['createdAtUtc'] is! String ||
        (order['snapshot'] != null &&
            order['snapshot'] is! Map<String, dynamic>)) {
      throw const ApiProtocolException();
    }
    final createdAtText = order['createdAtUtc'] as String;
    final createdAt = DateTime.tryParse(createdAtText);
    if (createdAt == null || !createdAt.isUtc || !createdAtText.endsWith('Z')) {
      throw const ApiProtocolException();
    }
    final timing = order['deliveryTiming'] as Map<String, dynamic>;
    if (timing['mode'] == 'immediate') {
      if (timing.keys.toSet().difference(const {'mode'}).isNotEmpty) {
        throw const ApiProtocolException();
      }
    } else if (timing['mode'] == 'scheduled') {
      if (timing.keys.toSet().difference(const {
            'mode',
            'scheduledAtUtc',
            'scheduledAtLocal',
            'timezone',
          }).isNotEmpty ||
          timing['scheduledAtUtc'] is! String ||
          timing['scheduledAtLocal'] is! String ||
          timing['timezone'] != 'Asia/Beirut' ||
          !_validLocalDateTime(timing['scheduledAtLocal'] as String)) {
        throw const ApiProtocolException();
      }
      final scheduledAtText = timing['scheduledAtUtc'] as String;
      final scheduledAt = DateTime.tryParse(scheduledAtText);
      if (scheduledAt == null ||
          !scheduledAt.isUtc ||
          !scheduledAtText.endsWith('Z')) {
        throw const ApiProtocolException();
      }
    } else {
      throw const ApiProtocolException();
    }
    return CustomerCheckoutConfirmedOrder(
      orderId: order['orderId'] as int,
      status: order['status'] as String,
      quoteId: order['quoteId'] as int,
      deliveryUnitId: order['deliveryUnitId'] as int,
      amountMinor: _nonnegativeMinor(order['amountMinor']),
      currency: order['currency'] as String,
      paymentMethod: order['paymentMethod'] as String,
      paymentStatus: order['paymentStatus'] as String,
      deliveryTiming: Map.unmodifiable(timing),
      createdAtUtc: createdAt,
      idempotentReplay: value['idempotentReplay'] as bool,
      snapshot: order['snapshot'] == null
          ? null
          : Map.unmodifiable(order['snapshot'] as Map<String, dynamic>),
    );
  }
}

final class CustomerCheckoutPricingLine {
  const CustomerCheckoutPricingLine({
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

  factory CustomerCheckoutPricingLine.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['customLineId'] is! int ||
        (value['customLineId'] as int) <= 0 ||
        !const {'awaiting_price', 'priced'}.contains(value['pricingStatus'])) {
      throw const ApiProtocolException();
    }
    final status = value['pricingStatus'] as String;
    if (status == 'awaiting_price') {
      if (value.keys.toSet().difference(const {
        'customLineId',
        'pricingStatus',
        'priceRevision',
      }).isNotEmpty) {
        throw const ApiProtocolException();
      }
      final revision = value['priceRevision'];
      if (revision is! int || revision < 0) {
        throw const ApiProtocolException();
      }
      return CustomerCheckoutPricingLine(
        customLineId: value['customLineId'] as int,
        pricingStatus: status,
        priceRevision: revision,
      );
    }
    if (value.keys.toSet().difference(const {
          'customLineId',
          'pricingStatus',
          'unitPriceMinor',
          'currency',
          'priceRevision',
          'pricedAtUtc',
        }).isNotEmpty ||
        value['unitPriceMinor'] is! String ||
        value['currency'] is! String ||
        value['priceRevision'] is! int ||
        (value['priceRevision'] as int) <= 0 ||
        value['pricedAtUtc'] is! String ||
        !const {'USD', 'LBP'}.contains(value['currency'])) {
      throw const ApiProtocolException();
    }
    final price = _positiveMinor(value['unitPriceMinor']);
    final pricedAt = DateTime.tryParse(value['pricedAtUtc'] as String);
    if (pricedAt == null || !pricedAt.isUtc) {
      throw const ApiProtocolException();
    }
    return CustomerCheckoutPricingLine(
      customLineId: value['customLineId'] as int,
      pricingStatus: status,
      unitPriceMinor: price,
      currency: value['currency'] as String,
      priceRevision: value['priceRevision'] as int,
      pricedAtUtc: pricedAt,
    );
  }
}

final class CustomerCheckoutPricingRequest {
  const CustomerCheckoutPricingRequest({
    required this.requestId,
    required this.status,
    required this.revision,
    required this.customerCartVersion,
    required this.customerAddressId,
    required this.reportCurrency,
    required this.customLines,
    required this.createdAtUtc,
    required this.idempotentReplay,
  });

  final int requestId;
  final String status;
  final int revision;
  final int customerCartVersion;
  final int customerAddressId;
  final String reportCurrency;
  final List<CustomerCheckoutPricingLine> customLines;
  final DateTime createdAtUtc;
  final bool idempotentReplay;

  bool get priced => status == 'priced_waiting_for_customer_quote';

  factory CustomerCheckoutPricingRequest.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'pricingRequest',
          'idempotentReplay',
        }).isNotEmpty ||
        value['pricingRequest'] is! Map<String, dynamic> ||
        (value.containsKey('idempotentReplay') &&
            value['idempotentReplay'] is! bool)) {
      throw const ApiProtocolException();
    }
    final request = value['pricingRequest'] as Map<String, dynamic>;
    if (request.keys.toSet().difference(const {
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
        request['requestId'] is! int ||
        (request['requestId'] as int) <= 0 ||
        !const {
          'pending_pricing',
          'priced_waiting_for_customer_quote',
          'converted_to_order',
        }.contains(request['status']) ||
        request['revision'] is! int ||
        (request['revision'] as int) < 0 ||
        request['customerCartVersion'] is! int ||
        (request['customerCartVersion'] as int) < 0 ||
        request['customerAddressId'] is! int ||
        (request['customerAddressId'] as int) <= 0 ||
        !const {'USD', 'LBP'}.contains(request['reportCurrency']) ||
        request['customLines'] is! List ||
        request['createdAtUtc'] is! String ||
        (request['updatedAtUtc'] != null &&
            request['updatedAtUtc'] is! String)) {
      throw const ApiProtocolException();
    }
    final rawLines = request['customLines'] as List;
    final lines = rawLines
        .map(CustomerCheckoutPricingLine.fromJson)
        .toList(growable: false);
    if (lines.isEmpty ||
        lines.map((line) => line.customLineId).toSet().length != lines.length) {
      throw const ApiProtocolException();
    }
    final status = request['status'] as String;
    if ((status == 'pending_pricing' &&
            lines.any(
              (line) => !const {
                'awaiting_price',
                'priced',
              }.contains(line.pricingStatus),
            )) ||
        (status != 'pending_pricing' &&
            lines.any((line) => line.pricingStatus != 'priced'))) {
      throw const ApiProtocolException();
    }
    final createdAtText = request['createdAtUtc'] as String;
    final createdAt = DateTime.tryParse(createdAtText);
    final updatedAt = request['updatedAtUtc'] is String
        ? DateTime.tryParse(request['updatedAtUtc'] as String)
        : null;
    if (createdAt == null ||
        !createdAt.isUtc ||
        !createdAtText.endsWith('Z') ||
        (request['updatedAtUtc'] is String &&
            !(request['updatedAtUtc'] as String).endsWith('Z')) ||
        (updatedAt != null && !updatedAt.isUtc)) {
      throw const ApiProtocolException();
    }
    return CustomerCheckoutPricingRequest(
      requestId: request['requestId'] as int,
      status: status,
      revision: request['revision'] as int,
      customerCartVersion: request['customerCartVersion'] as int,
      customerAddressId: request['customerAddressId'] as int,
      reportCurrency: request['reportCurrency'] as String,
      customLines: List.unmodifiable(lines),
      createdAtUtc: createdAt,
      idempotentReplay: value['idempotentReplay'] as bool? ?? false,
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
    String? couponCode,
    int? pricingRequestId,
    int? pricingRequestRevision,
  }) async {
    if (expectedCartVersion < 0 ||
        customerAddressId <= 0 ||
        !const {'USD', 'LBP'}.contains(reportCurrency) ||
        ((pricingRequestId == null) != (pricingRequestRevision == null)) ||
        (pricingRequestId != null && pricingRequestId <= 0) ||
        (pricingRequestRevision != null && pricingRequestRevision < 0) ||
        (couponCode != null &&
            (couponCode.trim().isEmpty || couponCode.trim().length > 128))) {
      throw const ApiProtocolException();
    }
    final response = await _api.postJson('/api/customer/checkout/quote', {
      'expectedCartVersion': expectedCartVersion,
      'customerAddressId': customerAddressId,
      'reportCurrency': reportCurrency,
      'optionalCustomerFeeAccepted': false,
      if (couponCode != null && couponCode.trim().isNotEmpty)
        'couponCode': couponCode.trim(),
      if (pricingRequestId != null) 'pricingRequestId': pricingRequestId,
      if (pricingRequestRevision != null)
        'pricingRequestRevision': pricingRequestRevision,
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

  Future<CustomerCheckoutConfirmedOrder> confirmOrder({
    required int quoteId,
    required int expectedCartVersion,
    required int customerAddressId,
    required int settingsRevision,
    required String paymentMethod,
    required String paymentCurrency,
    required CustomerCheckoutDeliveryTiming deliveryTiming,
    required String idempotencyKey,
    int? pricingRequestId,
    int? pricingRequestRevision,
  }) async {
    if (quoteId <= 0 ||
        expectedCartVersion < 0 ||
        customerAddressId <= 0 ||
        settingsRevision < 0 ||
        paymentMethod != 'cash_on_delivery' ||
        !const {'USD', 'LBP'}.contains(paymentCurrency) ||
        !RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch(idempotencyKey) ||
        ((pricingRequestId == null) != (pricingRequestRevision == null)) ||
        (pricingRequestId != null && pricingRequestId <= 0) ||
        (pricingRequestRevision != null && pricingRequestRevision < 0)) {
      throw const ApiProtocolException();
    }
    deliveryTiming.validate();
    final response = await _api.postJson('/api/customer/checkout/confirm', {
      'quoteId': quoteId,
      'expectedCartVersion': expectedCartVersion,
      'customerAddressId': customerAddressId,
      'settingsRevision': settingsRevision,
      'paymentMethod': paymentMethod,
      'paymentCurrency': paymentCurrency,
      'deliveryTiming': deliveryTiming.toJson(),
      'idempotencyKey': idempotencyKey,
      if (pricingRequestId != null) 'pricingRequestId': pricingRequestId,
      if (pricingRequestRevision != null)
        'pricingRequestRevision': pricingRequestRevision,
    }, authenticated: true);
    return CustomerCheckoutConfirmedOrder.fromJson(response);
  }

  Future<CustomerCheckoutPricingRequest> requestCustomItemPricing({
    required int expectedCartVersion,
    required int customerAddressId,
    required String reportCurrency,
    required List<int> customLineIds,
    required String idempotencyKey,
  }) async {
    if (expectedCartVersion < 0 ||
        customerAddressId <= 0 ||
        !const {'USD', 'LBP'}.contains(reportCurrency) ||
        customLineIds.isEmpty ||
        customLineIds.any((id) => id <= 0) ||
        customLineIds.toSet().length != customLineIds.length ||
        !_isCheckoutUuid(idempotencyKey)) {
      throw const ApiProtocolException();
    }
    final response = await _api.postJson(
      '/api/customer/checkout/pricing-requests',
      {
        'expectedCartVersion': expectedCartVersion,
        'customerAddressId': customerAddressId,
        'reportCurrency': reportCurrency,
        'customLineIds': customLineIds,
        'idempotencyKey': idempotencyKey,
      },
      authenticated: true,
    );
    return CustomerCheckoutPricingRequest.fromJson(response);
  }

  Future<CustomerCheckoutPricingRequest> readCustomItemPricingRequest(
    int requestId,
  ) async {
    if (requestId <= 0) throw const ApiProtocolException();
    final response = await _api.getJson(
      '/api/customer/checkout/pricing-requests/$requestId',
      authenticated: true,
    );
    return CustomerCheckoutPricingRequest.fromJson(response);
  }
}

String createCheckoutIdempotencyKey() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
      '${hex.substring(20)}';
}

bool _isCheckoutUuid(String value) => RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
).hasMatch(value);

bool _validLocalDateTime(String value) {
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})$')
      .firstMatch(value);
  if (match == null) return false;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final hour = int.parse(match.group(4)!);
  final minute = int.parse(match.group(5)!);
  if (month < 1 || month > 12 || hour > 23 || minute > 59) return false;
  final date = DateTime(year, month, day);
  return date.year == year && date.month == month && date.day == day;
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

BigInt _positiveMinor(Object? value) {
  final minor = _nonnegativeMinor(value);
  if (minor <= BigInt.zero) throw const ApiProtocolException();
  return minor;
}
