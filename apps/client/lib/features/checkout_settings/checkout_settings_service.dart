import 'package:delivery_marketplace_client/core/network/api_client.dart';

enum UnknownCustomItemPolicy { blockConfirmation, pendingPricing }

final class CheckoutDeliveryWindow {
  const CheckoutDeliveryWindow({
    required this.weekday,
    required this.startLocal,
    required this.endLocal,
  });

  final int weekday;
  final String startLocal;
  final String endLocal;

  factory CheckoutDeliveryWindow.fromJson(Object? value) {
    if (value is! Map ||
        value['weekday'] is! int ||
        value['startLocal'] is! String ||
        value['endLocal'] is! String) {
      throw const ApiProtocolException();
    }
    return CheckoutDeliveryWindow(
      weekday: value['weekday'] as int,
      startLocal: value['startLocal'] as String,
      endLocal: value['endLocal'] as String,
    );
  }

  Map<String, Object?> toJson() => {
    'weekday': weekday,
    'startLocal': startLocal,
    'endLocal': endLocal,
  };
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
    required this.unknownCustomItemPolicy,
  });

  static const initial = CheckoutPolicySettings(
    revision: 0,
    cashOnDeliveryCurrencies: {},
    immediateEnabled: false,
    scheduledEnabled: false,
    timezone: 'Asia/Beirut',
    windows: [],
    minimumLeadMinutes: null,
    maximumBookingDays: null,
    unknownCustomItemPolicy: UnknownCustomItemPolicy.blockConfirmation,
  );

  final int revision;
  final Set<String> cashOnDeliveryCurrencies;
  final bool immediateEnabled;
  final bool scheduledEnabled;
  final String timezone;
  final List<CheckoutDeliveryWindow> windows;
  final int? minimumLeadMinutes;
  final int? maximumBookingDays;
  final UnknownCustomItemPolicy unknownCustomItemPolicy;

  factory CheckoutPolicySettings.fromJson(Object? value) {
    if (value is! Map ||
        value['revision'] is! int ||
        value['payment'] is! Map ||
        value['delivery'] is! Map) {
      throw const ApiProtocolException();
    }
    final payment = value['payment'] as Map;
    final delivery = value['delivery'] as Map;
    final currencies = payment['cashOnDeliveryCurrencies'];
    final windows = delivery['windows'];
    final policy = value['customItemPricingPolicy'];
    final minLead = delivery['minimumLeadMinutes'];
    final maxDays = delivery['maximumBookingDays'];
    if (currencies is! List ||
        currencies.any((currency) => currency is! String) ||
        delivery['immediateEnabled'] is! bool ||
        delivery['scheduledEnabled'] is! bool ||
        delivery['timezone'] is! String ||
        windows is! List ||
        (minLead != null && minLead is! int) ||
        (maxDays != null && maxDays is! int) ||
        policy is! String) {
      throw const ApiProtocolException();
    }
    final selectedCurrencies = currencies.cast<String>().toSet();
    if (selectedCurrencies.length != currencies.length ||
        selectedCurrencies.any((c) => !const {'USD', 'LBP'}.contains(c))) {
      throw const ApiProtocolException();
    }
    final parsedPolicy = switch (policy) {
      'block_confirmation' => UnknownCustomItemPolicy.blockConfirmation,
      'pending_pricing' => UnknownCustomItemPolicy.pendingPricing,
      _ => throw const ApiProtocolException(),
    };
    final settings = CheckoutPolicySettings(
      revision: value['revision'] as int,
      cashOnDeliveryCurrencies: selectedCurrencies,
      immediateEnabled: delivery['immediateEnabled'] as bool,
      scheduledEnabled: delivery['scheduledEnabled'] as bool,
      timezone: delivery['timezone'] as String,
      windows: windows.map(CheckoutDeliveryWindow.fromJson).toList(),
      minimumLeadMinutes: minLead as int?,
      maximumBookingDays: maxDays as int?,
      unknownCustomItemPolicy: parsedPolicy,
    );
    _validatePolicySettings(settings);
    return settings;
  }

  Map<String, Object?> toJson() => {
    'payment': {
      'cashOnDeliveryCurrencies': cashOnDeliveryCurrencies.toList()..sort(),
    },
    'delivery': {
      'immediateEnabled': immediateEnabled,
      'scheduledEnabled': scheduledEnabled,
      'timezone': timezone,
      'windows': windows.map((window) => window.toJson()).toList(),
      'minimumLeadMinutes': minimumLeadMinutes,
      'maximumBookingDays': maximumBookingDays,
    },
    'customItemPricingPolicy': switch (unknownCustomItemPolicy) {
      UnknownCustomItemPolicy.blockConfirmation => 'block_confirmation',
      UnknownCustomItemPolicy.pendingPricing => 'pending_pricing',
    },
  };
}

final class CheckoutSettingsService {
  const CheckoutSettingsService(this._apiClient);

  final ApiClient _apiClient;
  static const _path = '/api/admin/checkout/settings';

  Future<CheckoutPolicySettings> readSettings() async {
    final response = await _apiClient.getJson(_path, authenticated: true);
    return CheckoutPolicySettings.fromJson(response['settings']);
  }

  Future<CheckoutPolicySettings> saveSettings(
    CheckoutPolicySettings settings,
  ) async {
    _validate(settings);
    final response = await _apiClient.putJson(_path, {
      'expectedRevision': settings.revision,
      'settings': settings.toJson(),
    }, authenticated: true);
    return CheckoutPolicySettings.fromJson(response['settings']);
  }

  void _validate(CheckoutPolicySettings settings) {
    _validatePolicySettings(settings);
  }
}

void _validatePolicySettings(CheckoutPolicySettings settings) {
  if (settings.revision < 0 ||
      settings.timezone != 'Asia/Beirut' ||
      settings.cashOnDeliveryCurrencies.any(
        (currency) => !const {'USD', 'LBP'}.contains(currency),
      ) ||
      (settings.minimumLeadMinutes != null &&
          settings.minimumLeadMinutes! < 0) ||
      (settings.maximumBookingDays != null &&
          settings.maximumBookingDays! <= 0)) {
    throw const ApiProtocolException();
  }
  if (settings.scheduledEnabled &&
      (settings.windows.isEmpty ||
          settings.minimumLeadMinutes == null ||
          settings.maximumBookingDays == null)) {
    throw const ApiProtocolException();
  }
  final byWeekday = <int, List<(int, int)>>{};
  for (final window in settings.windows) {
    if (window.weekday < 1 ||
        window.weekday > 7 ||
        !_isValidLocalTime(window.startLocal) ||
        !_isValidLocalTime(window.endLocal) ||
        window.startLocal.compareTo(window.endLocal) >= 0) {
      throw const ApiProtocolException();
    }
    byWeekday.putIfAbsent(window.weekday, () => []).add((
      _minutesAfterMidnight(window.startLocal),
      _minutesAfterMidnight(window.endLocal),
    ));
  }
  for (final windows in byWeekday.values) {
    windows.sort((a, b) => a.$1.compareTo(b.$1));
    for (var index = 1; index < windows.length; index++) {
      if (windows[index].$1 < windows[index - 1].$2) {
        throw const ApiProtocolException();
      }
    }
  }
}

bool _isValidLocalTime(String value) =>
    RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(value);

int _minutesAfterMidnight(String value) {
  final hour = int.parse(value.substring(0, 2));
  final minute = int.parse(value.substring(3, 5));
  return hour * 60 + minute;
}
