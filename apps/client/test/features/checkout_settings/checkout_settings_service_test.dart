import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/checkout_settings/checkout_settings_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  test('reads and saves explicit checkout policy settings', () async {
    final calls =
        <
          ({
            String method,
            String path,
            String body,
            Map<String, String> headers,
          })
        >[];
    final initial = _settings(revision: 0);
    final active = _settings(
      revision: 5,
      currencies: ['LBP', 'USD'],
      immediate: true,
      scheduled: true,
      windows: [
        {'weekday': 1, 'startLocal': '09:00', 'endLocal': '12:00'},
        {'weekday': 5, 'startLocal': '14:00', 'endLocal': '17:30'},
      ],
      minimumLeadMinutes: 75,
      maximumBookingDays: 12,
      customPolicy: 'pending_pricing',
    );
    final http = FakeApiHttpClient((method, uri, headers, body) {
      calls.add((method: method, path: uri.path, body: body, headers: headers));
      if (method == 'GET' && uri.path == '/api/admin/checkout/settings') {
        return (statusCode: HttpStatus.ok, body: {'settings': initial});
      }
      if (method == 'PUT' && uri.path == '/api/admin/checkout/settings') {
        return (statusCode: HttpStatus.ok, body: {'settings': active});
      }
      return (statusCode: HttpStatus.notFound, body: {'error': 'not_found'});
    });
    final api = _api(http);
    try {
      final service = CheckoutSettingsService(api);
      final loaded = await service.readSettings();
      expect(loaded.revision, 0);
      expect(loaded.cashOnDeliveryCurrencies, isEmpty);
      expect(loaded.immediateEnabled, isFalse);
      expect(loaded.scheduledEnabled, isFalse);
      expect(loaded.minimumLeadMinutes, isNull);
      expect(loaded.maximumBookingDays, isNull);
      expect(
        loaded.unknownCustomItemPolicy,
        UnknownCustomItemPolicy.blockConfirmation,
      );

      final saved = await service.saveSettings(
        CheckoutPolicySettings(
          revision: loaded.revision,
          cashOnDeliveryCurrencies: const {'USD', 'LBP'},
          immediateEnabled: true,
          scheduledEnabled: true,
          timezone: 'Asia/Beirut',
          windows: const [
            CheckoutDeliveryWindow(
              weekday: 1,
              startLocal: '09:00',
              endLocal: '12:00',
            ),
            CheckoutDeliveryWindow(
              weekday: 5,
              startLocal: '14:00',
              endLocal: '17:30',
            ),
          ],
          minimumLeadMinutes: 75,
          maximumBookingDays: 12,
          unknownCustomItemPolicy: UnknownCustomItemPolicy.pendingPricing,
        ),
      );
      expect(saved.revision, 5);
      expect(saved.cashOnDeliveryCurrencies, {'USD', 'LBP'});
      expect(
        saved.unknownCustomItemPolicy,
        UnknownCustomItemPolicy.pendingPricing,
      );
      expect(calls.map((call) => '${call.method} ${call.path}'), [
        'GET /api/admin/checkout/settings',
        'PUT /api/admin/checkout/settings',
      ]);
      expect(
        calls.first.headers[HttpHeaders.authorizationHeader.toLowerCase()],
        'Bearer fixture-checkout-settings-session',
      );
      final putBody = jsonDecode(calls.last.body) as Map<String, dynamic>;
      expect(putBody['expectedRevision'], 0);
      expect(putBody['settings'], {
        'payment': {
          'cashOnDeliveryCurrencies': ['LBP', 'USD'],
        },
        'delivery': {
          'immediateEnabled': true,
          'scheduledEnabled': true,
          'timezone': 'Asia/Beirut',
          'windows': [
            {'weekday': 1, 'startLocal': '09:00', 'endLocal': '12:00'},
            {'weekday': 5, 'startLocal': '14:00', 'endLocal': '17:30'},
          ],
          'minimumLeadMinutes': 75,
          'maximumBookingDays': 12,
        },
        'customItemPricingPolicy': 'pending_pricing',
      });
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });

  test('rejects invalid settings locally without sending a request', () async {
    var requests = 0;
    final http = FakeApiHttpClient((method, uri, headers, body) {
      requests++;
      return (
        statusCode: HttpStatus.ok,
        body: {'settings': _settings(revision: 1)},
      );
    });
    final api = _api(http);
    try {
      final service = CheckoutSettingsService(api);
      final invalid = CheckoutPolicySettings(
        revision: 0,
        cashOnDeliveryCurrencies: const {'EUR'},
        immediateEnabled: false,
        scheduledEnabled: true,
        timezone: 'Asia/Beirut',
        windows: const [
          CheckoutDeliveryWindow(
            weekday: 1,
            startLocal: '22:00',
            endLocal: '24:00',
          ),
        ],
        minimumLeadMinutes: null,
        maximumBookingDays: null,
        unknownCustomItemPolicy: UnknownCustomItemPolicy.pendingPricing,
      );
      await expectLater(
        service.saveSettings(invalid),
        throwsA(isA<ApiProtocolException>()),
      );
      expect(requests, 0);
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });

  test('rejects malformed or unsupported settings from the API', () {
    for (final value in [
      null,
      {},
      _settings(revision: -1),
      _settings(revision: 1, currencies: ['EUR']),
      _settings(revision: 1, customPolicy: 'unreviewed'),
      _settings(
        revision: 1,
        windows: [
          {'weekday': 8, 'startLocal': '09:00', 'endLocal': '12:00'},
        ],
      ),
    ]) {
      expect(
        () => CheckoutPolicySettings.fromJson(value),
        throwsA(isA<ApiProtocolException>()),
      );
    }
  });
}

Map<String, dynamic> _settings({
  required int revision,
  List<String> currencies = const [],
  bool immediate = false,
  bool scheduled = false,
  List<Map<String, Object?>> windows = const [],
  int? minimumLeadMinutes,
  int? maximumBookingDays,
  String customPolicy = 'block_confirmation',
}) => {
  'revision': revision,
  'payment': {'cashOnDeliveryCurrencies': currencies},
  'delivery': {
    'immediateEnabled': immediate,
    'scheduledEnabled': scheduled,
    'timezone': 'Asia/Beirut',
    'windows': windows,
    'minimumLeadMinutes': minimumLeadMinutes,
    'maximumBookingDays': maximumBookingDays,
  },
  'customItemPricingPolicy': customPolicy,
};

ApiClient _api(FakeApiHttpClient http) => ApiClient(
  baseUri: Uri.parse('https://fixture.invalid/'),
  tokenStore: _FixtureTokenStore(),
  httpClient: http,
);

final class _FixtureTokenStore implements SessionTokenStore {
  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-checkout-settings-session',
    sessionId: 64,
    expiresAt: DateTime.utc(2030),
    principalKind: SessionPrincipalKind.employee,
  );

  @override
  Future<void> clear() async {}

  @override
  Future<void> write(StoredSessionToken session) async {}
}
