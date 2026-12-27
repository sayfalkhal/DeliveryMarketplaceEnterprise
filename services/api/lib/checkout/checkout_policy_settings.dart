import 'dart:convert';

enum CheckoutCustomItemPricingPolicy { block_confirmation, pending_pricing }

/// A locally configured delivery window. Weekdays use ISO-8601 (Monday=1).
final class CheckoutDeliveryWindow {
  const CheckoutDeliveryWindow({
    required this.weekday,
    required this.startLocal,
    required this.endLocal,
  });

  final int weekday;
  final String startLocal;
  final String endLocal;

  Map<String, Object?> toJson() => {
    'weekday': weekday,
    'startLocal': startLocal,
    'endLocal': endLocal,
  };

  static CheckoutDeliveryWindow? fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.length != 3 ||
        !value.keys.toSet().containsAll({
          'weekday',
          'startLocal',
          'endLocal',
        })) {
      return null;
    }
    final weekday = value['weekday'];
    final startLocal = value['startLocal'];
    final endLocal = value['endLocal'];
    if (weekday is! int ||
        weekday < 1 ||
        weekday > 7 ||
        startLocal is! String ||
        endLocal is! String ||
        !_validLocalTime(startLocal) ||
        !_validLocalTime(endLocal) ||
        _localMinutes(startLocal) >= _localMinutes(endLocal)) {
      return null;
    }
    return CheckoutDeliveryWindow(
      weekday: weekday,
      startLocal: startLocal,
      endLocal: endLocal,
    );
  }

  static bool _validLocalTime(String value) =>
      RegExp(r'^(?:[01][0-9]|2[0-3]):[0-5][0-9]$').hasMatch(value);

  static int _localMinutes(String value) {
    final parts = value.split(':');
    return int.parse(parts[0]) * 60 + int.parse(parts[1]);
  }
}

final class CheckoutPolicySettings {
  const CheckoutPolicySettings({
    required this.revision,
    required this.cashOnDeliveryCurrencies,
    required this.immediateEnabled,
    required this.scheduledEnabled,
    required this.timezone,
    required this.windows,
    required this.minimumLeadMinutes,
    required this.maximumBookingDays,
    required this.customItemPricingPolicy,
  });

  static const timezoneKey = 'Asia/Beirut';
  static const resourceKey = 'checkout.policy.settings';
  static const recordKey = 'global';
  static const screenKey = 'admin.checkout.settings';

  final int revision;
  final List<String> cashOnDeliveryCurrencies;
  final bool immediateEnabled;
  final bool scheduledEnabled;
  final String timezone;
  final List<CheckoutDeliveryWindow> windows;
  final int? minimumLeadMinutes;
  final int? maximumBookingDays;
  final CheckoutCustomItemPricingPolicy customItemPricingPolicy;

  bool get scheduledConfigurationComplete =>
      windows.isNotEmpty &&
      minimumLeadMinutes != null &&
      minimumLeadMinutes! >= 0 &&
      maximumBookingDays != null &&
      maximumBookingDays! > 0;

  bool get effectiveScheduledEnabled =>
      scheduledEnabled && scheduledConfigurationComplete;

  Map<String, Object?> toJson({bool includeRevision = true}) => {
    if (includeRevision) 'revision': revision,
    'payment': {'cashOnDeliveryCurrencies': cashOnDeliveryCurrencies},
    'delivery': {
      'immediateEnabled': immediateEnabled,
      'scheduledEnabled': scheduledEnabled,
      'timezone': timezone,
      'windows': [for (final window in windows) window.toJson()],
      'minimumLeadMinutes': minimumLeadMinutes,
      'maximumBookingDays': maximumBookingDays,
    },
    'customItemPricingPolicy': customItemPricingPolicy.name,
  };

  Map<String, Object?> toCustomerOptions() => {
    'settingsRevision': revision,
    'paymentMethods': cashOnDeliveryCurrencies.isEmpty
        ? <String>[]
        : <String>['cash_on_delivery'],
    'paymentCurrencies': cashOnDeliveryCurrencies,
    'deliveryTimingModes': [
      if (immediateEnabled) 'immediate',
      if (effectiveScheduledEnabled) 'scheduled',
    ],
    'deliverySchedule': {
      'timezone': timezone,
      'windows': effectiveScheduledEnabled
          ? [for (final window in windows) window.toJson()]
          : <Map<String, Object?>>[],
      'minimumLeadMinutes': effectiveScheduledEnabled
          ? minimumLeadMinutes
          : null,
      'maximumBookingDays': effectiveScheduledEnabled
          ? maximumBookingDays
          : null,
    },
    // Until T058 ships the audited employee pricing and customer reapproval
    // flow, a stored pending-pricing selection must not look active to clients.
    'customItemPricingPolicy':
        CheckoutCustomItemPricingPolicy.block_confirmation.name,
    'confirmationAvailable': false,
  };

  String toStorageJson() => jsonEncode(toJson(includeRevision: false));

  CheckoutPolicySettings withRevision(int value) => CheckoutPolicySettings(
    revision: value,
    cashOnDeliveryCurrencies: cashOnDeliveryCurrencies,
    immediateEnabled: immediateEnabled,
    scheduledEnabled: scheduledEnabled,
    timezone: timezone,
    windows: windows,
    minimumLeadMinutes: minimumLeadMinutes,
    maximumBookingDays: maximumBookingDays,
    customItemPricingPolicy: customItemPricingPolicy,
  );

  static CheckoutPolicySettings failClosed() => const CheckoutPolicySettings(
    revision: 0,
    cashOnDeliveryCurrencies: [],
    immediateEnabled: false,
    scheduledEnabled: false,
    timezone: timezoneKey,
    windows: [],
    minimumLeadMinutes: null,
    maximumBookingDays: null,
    customItemPricingPolicy: CheckoutCustomItemPricingPolicy.block_confirmation,
  );

  static CheckoutPolicySettings? fromJson(Object? value, {int? revision}) {
    if (value is! Map<String, dynamic>) return null;
    if (value.length != 3 ||
        !value.keys.toSet().containsAll({
          'payment',
          'delivery',
          'customItemPricingPolicy',
        })) {
      return null;
    }
    final payment = value['payment'];
    final delivery = value['delivery'];
    final policyName = value['customItemPricingPolicy'];
    if (payment is! Map<String, dynamic> ||
        payment.length != 1 ||
        !payment.containsKey('cashOnDeliveryCurrencies') ||
        delivery is! Map<String, dynamic> ||
        delivery.length != 6 ||
        !delivery.keys.toSet().containsAll({
          'immediateEnabled',
          'scheduledEnabled',
          'timezone',
          'windows',
          'minimumLeadMinutes',
          'maximumBookingDays',
        }) ||
        policyName is! String) {
      return null;
    }
    final rawCurrencies = payment['cashOnDeliveryCurrencies'];
    final immediateEnabled = delivery['immediateEnabled'];
    final scheduledEnabled = delivery['scheduledEnabled'];
    final timezone = delivery['timezone'];
    final rawWindows = delivery['windows'];
    final minimumLeadMinutes = delivery['minimumLeadMinutes'];
    final maximumBookingDays = delivery['maximumBookingDays'];
    final policy = _policy(policyName);
    if (rawCurrencies is! List ||
        immediateEnabled is! bool ||
        scheduledEnabled is! bool ||
        timezone != timezoneKey ||
        rawWindows is! List ||
        (minimumLeadMinutes != null && minimumLeadMinutes is! int) ||
        (maximumBookingDays != null && maximumBookingDays is! int) ||
        policy == null) {
      return null;
    }
    const supportedCurrencies = {'USD', 'LBP'};
    final currencies = <String>[];
    for (final currency in rawCurrencies) {
      if (currency is! String ||
          !supportedCurrencies.contains(currency) ||
          currencies.contains(currency)) {
        return null;
      }
      currencies.add(currency);
    }
    final windows = <CheckoutDeliveryWindow>[];
    for (final rawWindow in rawWindows) {
      final window = CheckoutDeliveryWindow.fromJson(rawWindow);
      if (window == null) return null;
      windows.add(window);
    }
    windows.sort((a, b) {
      final dayOrder = a.weekday.compareTo(b.weekday);
      return dayOrder != 0 ? dayOrder : a.startLocal.compareTo(b.startLocal);
    });
    for (var index = 1; index < windows.length; index++) {
      final previous = windows[index - 1];
      final current = windows[index];
      if (previous.weekday == current.weekday &&
          previous.endLocal.compareTo(current.startLocal) > 0) {
        return null;
      }
    }
    if (minimumLeadMinutes is int && minimumLeadMinutes < 0) return null;
    if (maximumBookingDays is int && maximumBookingDays <= 0) return null;
    final result = CheckoutPolicySettings(
      revision: revision ?? 0,
      cashOnDeliveryCurrencies: List.unmodifiable(currencies),
      immediateEnabled: immediateEnabled,
      scheduledEnabled: scheduledEnabled,
      timezone: timezoneKey,
      windows: List.unmodifiable(windows),
      minimumLeadMinutes: minimumLeadMinutes as int?,
      maximumBookingDays: maximumBookingDays as int?,
      customItemPricingPolicy: policy,
    );
    if (result.effectiveScheduledEnabled != scheduledEnabled &&
        scheduledEnabled) {
      return null;
    }
    return result;
  }

  static CheckoutCustomItemPricingPolicy? _policy(String name) {
    for (final value in CheckoutCustomItemPricingPolicy.values) {
      if (value.name == name) return value;
    }
    return null;
  }
}

abstract interface class CheckoutPolicySettingsReader {
  Future<CustomerCheckoutPolicyOptions> readCustomerOptions();
}

final class CustomerCheckoutPolicyOptions {
  const CustomerCheckoutPolicyOptions({
    required this.settingsRevision,
    required this.paymentMethods,
    required this.paymentCurrencies,
    required this.deliveryTimingModes,
    required this.deliverySchedule,
    required this.customItemPricingPolicy,
  });

  final int settingsRevision;
  final List<String> paymentMethods;
  final List<String> paymentCurrencies;
  final List<String> deliveryTimingModes;
  final Map<String, Object?> deliverySchedule;
  final CheckoutCustomItemPricingPolicy customItemPricingPolicy;

  Map<String, Object?> toJson() => {
    'settingsRevision': settingsRevision,
    'paymentMethods': paymentMethods,
    'paymentCurrencies': paymentCurrencies,
    'deliveryTimingModes': deliveryTimingModes,
    'deliverySchedule': deliverySchedule,
    'customItemPricingPolicy': customItemPricingPolicy.name,
    // T058 adds a validated confirmation route. Configuration alone never
    // makes a checkout order confirmable.
    'confirmationAvailable': false,
  };
}
