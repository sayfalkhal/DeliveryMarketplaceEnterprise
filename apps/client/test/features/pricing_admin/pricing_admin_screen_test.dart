import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/pricing_admin/pricing_admin_screen.dart';
import 'package:delivery_marketplace_client/features/pricing_admin/pricing_admin_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets('pricing view is read-only until request-approval permission', (
    tester,
  ) async {
    final calls =
        <({String method, String path, Map<String, dynamic>? body})>[];
    var pending = false;
    final http = FakeApiHttpClient((method, uri, headers, rawBody) {
      final body = rawBody.isEmpty
          ? null
          : jsonDecode(rawBody) as Map<String, dynamic>;
      calls.add((method: method, path: uri.path, body: body));
      if (method == 'GET' && uri.path == '/api/admin/pricing/fees/versions') {
        return (
          statusCode: HttpStatus.ok,
          body: {
            'versions': [
              {
                'deliveryFeeVersionId': 42,
                'state': pending ? 'pending' : 'draft',
                'approvalId': pending ? 19 : null,
                'currency': 'USD',
                'regionKey': 'fixture-region',
              },
            ],
          },
        );
      }
      if (method == 'POST' && uri.path.endsWith('/42/approval')) {
        pending = true;
        return (
          statusCode: HttpStatus.ok,
          body: {
            'version': {
              'deliveryFeeVersionId': 42,
              'state': 'pending',
              'approvalId': 19,
            },
          },
        );
      }
      return (
        statusCode: HttpStatus.forbidden,
        body: {'error': 'fixture-denied'},
      );
    });
    final api = _api(http);
    try {
      await tester.pumpWidget(
        _app(
          AdminPricingScreen(
            service: AdminPricingService(api),
            canViewFees: true,
          ),
          locale: const Locale('ar'),
          size: const Size(350, 750),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pricing-fees-version-42')), findsOneWidget);
      expect(find.byKey(const Key('pricing-fees-create')), findsNothing);
      expect(
        find.byKey(const Key('pricing-request-approval-42')),
        findsNothing,
      );
      expect(
        Directionality.of(
          tester.element(find.byKey(const Key('pricing-fees-list'))),
        ),
        TextDirection.rtl,
      );

      await tester.pumpWidget(
        _app(
          AdminPricingScreen(
            service: AdminPricingService(api),
            canViewFees: true,
            canRequestFeesApproval: true,
          ),
          locale: const Locale('en'),
          size: const Size(1280, 850),
          dark: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('pricing-request-approval-42')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('pricing-request-approval-42')));
      await tester.pumpAndSettle();
      expect(
        calls.any(
          (call) =>
              call.method == 'POST' &&
              call.path == '/api/admin/pricing/fees/versions/42/approval' &&
              call.body?.isEmpty == true,
        ),
        isTrue,
      );
      expect(find.textContaining('19'), findsWidgets);
      expect(
        find.byKey(const Key('pricing-request-approval-42')),
        findsNothing,
      );
      expect(find.byKey(const Key('pricing-activate-42')), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });

  testWidgets(
    'pricing API errors show localized retry without backend details',
    (tester) async {
      final http = FakeApiHttpClient(
        (method, uri, headers, body) => (
          statusCode: HttpStatus.forbidden,
          body: {'error': 'fixture-secret-detail'},
        ),
      );
      final api = _api(http);
      try {
        await tester.pumpWidget(
          _app(
            AdminPricingScreen(
              service: AdminPricingService(api),
              canViewFx: true,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('fixture-secret-detail'), findsNothing);
        expect(find.textContaining('Retry'), findsWidgets);
        expect(tester.takeException(), isNull);
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );
}

Widget _app(
  Widget home, {
  Locale locale = const Locale('en'),
  bool dark = false,
  Size size = const Size(900, 700),
}) => MaterialApp(
  locale: locale,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: dark ? ThemeData.dark() : ThemeData.light(),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(size: size),
      child: home,
    ),
  ),
);

ApiClient _api(FakeApiHttpClient http) => ApiClient(
  baseUri: Uri.parse('https://fixture.invalid/'),
  tokenStore: _FixtureTokenStore(),
  httpClient: http,
);

final class _FixtureTokenStore implements SessionTokenStore {
  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-pricing-employee-session',
    sessionId: 48,
    expiresAt: DateTime.utc(2030),
    principalKind: SessionPrincipalKind.employee,
  );

  @override
  Future<void> write(StoredSessionToken session) async {}

  @override
  Future<void> clear() async {}
}
