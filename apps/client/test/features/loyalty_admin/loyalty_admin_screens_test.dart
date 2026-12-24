import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/loyalty_admin/loyalty_programs_screen.dart';
import 'package:delivery_marketplace_client/features/loyalty_admin/loyalty_self_screen.dart';
import 'package:delivery_marketplace_client/features/loyalty_admin/loyalty_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets('view alone is read-only and does not add program writes', (
    tester,
  ) async {
    final calls = <String>[];
    final http = FakeApiHttpClient((method, uri, headers, body) {
      calls.add('${method.toUpperCase()} ${uri.path}');
      return (statusCode: HttpStatus.ok, body: {'programs': []});
    });
    final api = _api(http);
    try {
      await tester.pumpWidget(
        _app(
          LoyaltyProgramsScreen(
            key: const ValueKey('approval-loyalty-screen'),
            service: LoyaltyAdminService(api),
            canView: true,
            canCreate: false,
            canEdit: false,
            canApprove: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, ['GET /api/admin/loyalty/programs']);
      expect(
        find.byKey(const Key('loyalty-program-create-json')),
        findsNothing,
      );
      expect(find.byKey(const Key('loyalty-program-create')), findsNothing);
      expect(find.byKey(const Key('loyalty-program-enable-6')), findsNothing);
      expect(find.byKey(const Key('loyalty-program-disable-6')), findsNothing);
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });

  testWidgets('approval enables only; edit disables only; denial is generic', (
    tester,
  ) async {
    final calls =
        <({String method, String path, Map<String, dynamic>? body})>[];
    var enabled = false;
    final http = FakeApiHttpClient((method, uri, headers, rawBody) {
      final body = rawBody.isEmpty
          ? null
          : jsonDecode(rawBody) as Map<String, dynamic>;
      calls.add((method: method, path: uri.path, body: body));
      if (method == 'GET') {
        return (
          statusCode: HttpStatus.ok,
          body: {
            'programs': [
              {
                'programVersionId': 6,
                'versionNumber': 1,
                'enabled': enabled,
                'createdAtUtc': '2030-01-02T03:04:05Z',
                'configuration': {'fixturePolicy': 'explicit'},
              },
            ],
          },
        );
      }
      if (method == 'PATCH' && uri.path == '/api/admin/loyalty/programs/6') {
        if (body?['enabled'] == true) {
          return (
            statusCode: HttpStatus.forbidden,
            body: {'error': 'private backend denial'},
          );
        }
        enabled = false;
        return (
          statusCode: HttpStatus.ok,
          body: {
            'program': {'programVersionId': 6, 'enabled': false},
          },
        );
      }
      return (statusCode: HttpStatus.notFound, body: {'error': 'not_found'});
    });
    final api = _api(http);
    try {
      await tester.pumpWidget(
        _app(
          LoyaltyProgramsScreen(
            key: const ValueKey('approval-loyalty-screen'),
            service: LoyaltyAdminService(api),
            canView: true,
            canCreate: false,
            canEdit: false,
            canApprove: true,
          ),
          locale: const Locale('ar'),
          size: const Size(350, 750),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('loyalty-program-enable-6')), findsOneWidget);
      expect(find.byKey(const Key('loyalty-program-disable-6')), findsNothing);
      expect(
        Directionality.of(
          tester.element(find.byKey(const Key('loyalty-programs-list'))),
        ),
        TextDirection.rtl,
      );
      await tester.tap(find.byKey(const Key('loyalty-program-enable-6')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('loyalty-programs-error')), findsOneWidget);
      expect(find.textContaining('private backend denial'), findsNothing);
      expect(calls.where((call) => call.method == 'PATCH').single.body, {
        'enabled': true,
      });

      enabled = true;
      calls.clear();
      await tester.pumpWidget(
        _app(
          LoyaltyProgramsScreen(
            key: const ValueKey('editable-loyalty-screen'),
            service: LoyaltyAdminService(api),
            canView: true,
            canCreate: false,
            canEdit: true,
            canApprove: false,
          ),
          locale: const Locale('en'),
          size: const Size(1200, 850),
          dark: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('loyalty-program-enable-6')), findsNothing);
      expect(
        find.byKey(const Key('loyalty-program-disable-6')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('loyalty-program-disable-6')));
      await tester.pumpAndSettle();
      expect(calls.where((call) => call.method == 'PATCH').single.body, {
        'enabled': false,
      });
      expect(find.byKey(const Key('loyalty-program-enabled-6')), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });

  testWidgets('self balance and history call only customer-scoped read APIs', (
    tester,
  ) async {
    final calls = <String>[];
    final http = FakeApiHttpClient((method, uri, headers, body) {
      calls.add(
        '${method.toUpperCase()} ${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}',
      );
      if (uri.path == '/api/loyalty/me') {
        return (
          statusCode: HttpStatus.ok,
          body: {
            'balance': {'points': '7300'},
          },
        );
      }
      if (uri.path == '/api/loyalty/me/entries') {
        return (
          statusCode: HttpStatus.ok,
          body: {
            'entries': [
              {
                'kind': 'earn',
                'pointsDelta': '100',
                'balanceAfter': '7300',
                'sourceReference': 'fixture-order-a',
                'occurredAtUtc': '2030-01-02T03:04:05Z',
              },
            ],
          },
        );
      }
      return (statusCode: HttpStatus.forbidden, body: {'error': 'forbidden'});
    });
    final api = _api(http);
    try {
      await tester.pumpWidget(
        _app(
          LoyaltySelfScreen(service: LoyaltyAdminService(api)),
          locale: const Locale('en'),
          dark: true,
          size: const Size(1200, 850),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('loyalty-self-balance')), findsOneWidget);
      expect(find.text('7300'), findsNWidgets(2));
      expect(find.textContaining('fixture-order-a'), findsOneWidget);
      expect(calls, [
        'GET /api/loyalty/me',
        'GET /api/loyalty/me/entries?limit=50',
      ]);
      expect(calls.every((call) => call.startsWith('GET ')), isTrue);
      expect(find.byType(FilledButton), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });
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
    token: 'fixture-loyalty-customer-session',
    sessionId: 51,
    expiresAt: DateTime.utc(2030),
    principalKind: SessionPrincipalKind.customer,
  );

  @override
  Future<void> write(StoredSessionToken session) async {}

  @override
  Future<void> clear() async {}
}
