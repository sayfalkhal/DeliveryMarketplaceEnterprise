// ignore_for_file: deprecated_member_use
import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/checkout_settings/checkout_settings_screen.dart';
import 'package:delivery_marketplace_client/features/checkout_settings/checkout_settings_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets('view-only admin sees settings but cannot change or save them', (
    tester,
  ) async {
    final calls = <String>[];
    final http = FakeApiHttpClient((method, uri, headers, body) {
      calls.add('${method.toUpperCase()} ${uri.path}');
      if (method == 'GET' && uri.path == '/api/admin/checkout/settings') {
        return (statusCode: HttpStatus.ok, body: {'settings': _settings()});
      }
      return (statusCode: HttpStatus.forbidden, body: {'error': 'forbidden'});
    });
    final api = _api(http);
    try {
      await tester.pumpWidget(
        _app(
          CheckoutSettingsScreen(
            service: CheckoutSettingsService(api),
            canViewSettings: true,
          ),
          locale: const Locale('ar'),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, ['GET /api/admin/checkout/settings']);
      expect(
        Directionality.of(
          tester.element(find.byKey(const Key('checkout-settings-revision'))),
        ),
        TextDirection.rtl,
      );
      expect(
        find.byKey(const Key('checkout-settings-revision')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('checkout-settings-confirmation-unavailable')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('checkout-settings-save')), findsNothing);
      await _scrollTo(
        tester,
        find.byKey(const Key('checkout-payment-USD')),
      );
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const Key('checkout-payment-USD')),
            )
            .onChanged,
        isNull,
      );
      await _scrollTo(
        tester,
        find.byKey(const Key('checkout-immediate-enabled')),
      );
      expect(
        tester
            .widget<SwitchListTile>(
              find.byKey(const Key('checkout-immediate-enabled')),
            )
            .onChanged,
        isNull,
      );
      await _scrollTo(
        tester,
        find.byKey(const Key('unknown-price-pending')),
      );
      expect(
        tester
            .widget<RadioListTile<UnknownCustomItemPolicy>>(
              find.byKey(const Key('unknown-price-pending')),
            )
            .onChanged,
        isNull,
      );
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });

  testWidgets('edit grant saves independent settings with expected revision', (
    tester,
  ) async {
    final calls =
        <({String method, String path, Map<String, dynamic>? body})>[];
    final http = FakeApiHttpClient((method, uri, headers, rawBody) {
      final body = rawBody.isEmpty
          ? null
          : jsonDecode(rawBody) as Map<String, dynamic>;
      calls.add((method: method, path: uri.path, body: body));
      if (method == 'GET' && uri.path == '/api/admin/checkout/settings') {
        return (statusCode: HttpStatus.ok, body: {'settings': _settings()});
      }
      if (method == 'PUT' && uri.path == '/api/admin/checkout/settings') {
        final settings = body!['settings'] as Map<String, dynamic>;
        return (
          statusCode: HttpStatus.ok,
          body: {
            'settings': {...settings, 'revision': 1},
          },
        );
      }
      return (statusCode: HttpStatus.forbidden, body: {'error': 'forbidden'});
    });
    final api = _api(http);
    try {
      await tester.pumpWidget(
        _app(
          CheckoutSettingsScreen(
            service: CheckoutSettingsService(api),
            canViewSettings: true,
            canEditSettings: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.byKey(const Key('checkout-payment-LBP')));
      await tester.tap(find.byKey(const Key('checkout-payment-LBP')));
      await tester.pumpAndSettle();
      await _scrollTo(
        tester,
        find.byKey(const Key('checkout-immediate-enabled')),
      );
      await tester.tap(find.byKey(const Key('checkout-immediate-enabled')));
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.byKey(const Key('unknown-price-pending')));
      await tester.tap(find.byKey(const Key('unknown-price-pending')));
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.byKey(const Key('checkout-settings-save')));
      await tester.tap(find.byKey(const Key('checkout-settings-save')));
      await tester.pumpAndSettle();
      final list = find.byType(ListView);
      for (var index = 0; index < 8; index++) {
        await tester.drag(list, const Offset(0, 900));
        await tester.pumpAndSettle();
      }

      expect(calls.map((call) => '${call.method} ${call.path}'), [
        'GET /api/admin/checkout/settings',
        'PUT /api/admin/checkout/settings',
      ]);
      final body = calls.last.body!;
      expect(body['expectedRevision'], 0);
      final settings = body['settings'] as Map<String, dynamic>;
      expect(settings['payment'], {
        'cashOnDeliveryCurrencies': ['LBP'],
      });
      expect(
        (settings['delivery'] as Map<String, dynamic>)['immediateEnabled'],
        isTrue,
      );
      expect(
        (settings['delivery'] as Map<String, dynamic>)['scheduledEnabled'],
        isFalse,
      );
      expect(settings['customItemPricingPolicy'], 'pending_pricing');
      expect(
        find.byKey(const Key('checkout-settings-message')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('checkout-settings-message')),
            )
            .data,
        isNotEmpty,
      );
      expect(tester.takeException(), isNull);
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    240,
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 20,
  );
  await tester.pumpAndSettle();
}

Map<String, Object?> _settings({int revision = 0}) => {
  'revision': revision,
  'payment': {'cashOnDeliveryCurrencies': <String>[]},
  'delivery': {
    'immediateEnabled': false,
    'scheduledEnabled': false,
    'timezone': 'Asia/Beirut',
    'windows': <Object?>[],
    'minimumLeadMinutes': null,
    'maximumBookingDays': null,
  },
  'customItemPricingPolicy': 'block_confirmation',
};

Widget _app(Widget home, {Locale locale = const Locale('en')}) => MaterialApp(
  locale: locale,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

ApiClient _api(FakeApiHttpClient http) => ApiClient(
  baseUri: Uri.parse('https://fixture.invalid/'),
  tokenStore: _FixtureTokenStore(),
  httpClient: http,
);

final class _FixtureTokenStore implements SessionTokenStore {
  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-checkout-settings-session',
    sessionId: 69,
    expiresAt: DateTime.utc(2030),
    principalKind: SessionPrincipalKind.employee,
  );

  @override
  Future<void> clear() async {}

  @override
  Future<void> write(StoredSessionToken session) async {}
}
