import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/loyalty_admin/loyalty_programs_screen.dart';
import 'package:delivery_marketplace_client/features/loyalty_admin/loyalty_self_screen.dart';
import 'package:delivery_marketplace_client/features/loyalty_admin/loyalty_service.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/promotion_coupons_screen.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/promotion_coupons_service.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/promotion_definitions_screen.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/promotion_definitions_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets('promotion loading indicator remains until the API completes', (
    tester,
  ) async {
    final pending = Completer<FakeApiResponse>();
    final http = FakeApiHttpClient(
      (method, uri, headers, body) => pending.future,
    );
    final api = _api(http);
    try {
      await tester.pumpWidget(
        _app(
          PromotionDefinitionsScreen(
            service: PromotionDefinitionsService(api),
            canView: true,
            canCreate: false,
            canEdit: false,
          ),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const Key('promotion-definitions-loading')),
        findsOneWidget,
      );
      pending.complete((statusCode: HttpStatus.ok, body: {'versions': []}));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('promotion-definitions-empty')),
        findsOneWidget,
      );
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });

  testWidgets(
    'promotion definitions enforce view/edit controls and separate approval',
    (tester) async {
      final calls =
          <({String method, String path, Map<String, dynamic>? body})>[];
      var isPending = false;
      final http = FakeApiHttpClient((method, uri, headers, rawBody) {
        final body = rawBody.isEmpty
            ? null
            : jsonDecode(rawBody) as Map<String, dynamic>;
        calls.add((method: method, path: uri.path, body: body));
        if (method == 'GET')
          return (
            statusCode: HttpStatus.ok,
            body: {
              'versions': [
                {
                  'promotionVersionId': 71,
                  'versionNumber': 2,
                  'name': 'Fixture promotion',
                  'state': isPending ? 'pending' : 'draft',
                  'scopeKind': 'store',
                  'scopeRefId': 8,
                  'startsAtUtc': '2030-01-02T03:04:05Z',
                  'fundingSource': 'platform',
                },
              ],
            },
          );
        if (uri.path.endsWith('/approval')) {
          isPending = true;
          return (
            statusCode: HttpStatus.ok,
            body: {
              'version': {
                'promotionVersionId': 71,
                'state': 'pending',
                'approvalId': 18,
              },
            },
          );
        }
        if (uri.path == '/api/admin/promotions/definitions/versions')
          return (
            statusCode: HttpStatus.created,
            body: {
              'version': {'promotionVersionId': 71, 'state': 'draft'},
            },
          );
        return (statusCode: HttpStatus.forbidden, body: {'error': 'forbidden'});
      });
      final api = _api(http);
      try {
        await tester.pumpWidget(
          _app(
            PromotionDefinitionsScreen(
              service: PromotionDefinitionsService(api),
              canView: true,
              canCreate: false,
              canEdit: false,
            ),
            locale: const Locale('ar'),
            dark: true,
            size: const Size(350, 700),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('promotion-version-71')), findsOneWidget);
        expect(
          find.byKey(const Key('promotion-definition-create-json')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('promotion-request-approval-71')),
          findsNothing,
        );
        expect(
          Directionality.of(
            tester.element(find.byKey(const Key('promotion-definitions-list'))),
          ),
          TextDirection.rtl,
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          _app(
            PromotionDefinitionsScreen(
              service: PromotionDefinitionsService(api),
              canView: true,
              canCreate: true,
              canEdit: true,
            ),
            locale: const Locale('en'),
            size: const Size(1280, 800),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('promotion-definition-create-json')),
          jsonEncode(_promotionTerms()),
        );
        await tester.tap(find.byKey(const Key('promotion-definition-create')));
        await tester.pumpAndSettle();
        expect(
          calls.any(
            (call) =>
                call.method == 'POST' &&
                call.path == '/api/admin/promotions/definitions/versions' &&
                call.body.toString() == _promotionTerms().toString(),
          ),
          isTrue,
        );
        await tester.tap(
          find.byKey(const Key('promotion-request-approval-71')),
        );
        await tester.pumpAndSettle();
        expect(
          calls.any(
            (call) =>
                call.method == 'POST' &&
                call.path ==
                    '/api/admin/promotions/definitions/versions/71/approval' &&
                call.body?.isEmpty == true,
          ),
          isTrue,
        );
        expect(find.byKey(const Key('promotion-pending-71')), findsOneWidget);
        expect(find.byKey(const Key('promotion-activate-71')), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );

  testWidgets(
    'coupon UI shows usage and preview while rendering API denial generically',
    (tester) async {
      final calls =
          <({String method, String path, Map<String, dynamic>? body})>[];
      final http = FakeApiHttpClient((method, uri, headers, rawBody) {
        final body = rawBody.isEmpty
            ? null
            : jsonDecode(rawBody) as Map<String, dynamic>;
        calls.add((
          method: method,
          path: '${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}',
          body: body,
        ));
        if (method == 'GET' && uri.path == '/api/admin/promotions/coupons')
          return (
            statusCode: HttpStatus.ok,
            body: {
              'coupons': [
                {
                  'couponId': 4,
                  'code': 'FIXTURE',
                  'promotionVersionId': 71,
                  'enabled': true,
                  'startsAtUtc': '2030-01-02T03:04:05Z',
                  'usedCount': 1,
                  'reservedCount': 1,
                  'maximumUses': 3,
                },
              ],
            },
          );
        if (uri.path == '/api/admin/promotions/coupons/preview')
          return (
            statusCode: HttpStatus.ok,
            body: {
              'preview': {
                'status': 'valid',
                'usedCount': 1,
                'remainingUses': 1,
              },
            },
          );
        if (uri.path == '/api/admin/promotions/coupons/4/uses')
          return (
            statusCode: HttpStatus.ok,
            body: {
              'uses': [
                {
                  'operationReference': 'fixture-order',
                  'status': 'reserved',
                  'discountByCurrency': {'USD': '125'},
                },
              ],
            },
          );
        if (method == 'PATCH')
          return (
            statusCode: HttpStatus.forbidden,
            body: {'error': 'forbidden'},
          );
        return (statusCode: HttpStatus.notFound, body: {'error': 'not_found'});
      });
      final api = _api(http);
      try {
        await tester.pumpWidget(
          _app(
            PromotionCouponsScreen(
              service: PromotionCouponsService(api),
              canView: true,
              canCreate: false,
              canEdit: false,
            ),
            locale: const Locale('ar'),
            dark: true,
            size: const Size(360, 720),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('promotion-coupon-4')), findsOneWidget);
        expect(find.textContaining('1/3'), findsOneWidget);
        expect(find.byKey(const Key('coupon-enabled-4')), findsNothing);
        expect(find.byKey(const Key('coupon-promotion-version')), findsNothing);
        expect(
          Directionality.of(
            tester.element(find.byKey(const Key('promotion-coupons-list'))),
          ),
          TextDirection.rtl,
        );

        await tester.enterText(
          find.byKey(const Key('coupon-preview-code')),
          'FIXTURE',
        );
        await tester.tap(find.byKey(const Key('promotion-coupon-preview')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('coupon-preview-result')), findsOneWidget);
        await tester.tap(find.text('سجل الاستخدام').last);
        await tester.pumpAndSettle();
        expect(find.textContaining('fixture-order'), findsOneWidget);
        expect(find.textContaining('{USD: 125}'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );

  testWidgets(
    'loyalty admin approval and self screens remain read-only outside grants',
    (tester) async {
      final calls =
          <({String method, String path, Map<String, dynamic>? body})>[];
      final http = FakeApiHttpClient((method, uri, headers, rawBody) {
        final body = rawBody.isEmpty
            ? null
            : jsonDecode(rawBody) as Map<String, dynamic>;
        calls.add((method: method, path: uri.path, body: body));
        if (method == 'GET' && uri.path == '/api/admin/loyalty/programs')
          return (
            statusCode: HttpStatus.ok,
            body: {
              'programs': [
                {
                  'programVersionId': 6,
                  'versionNumber': 1,
                  'enabled': false,
                  'configuration': {'fixturePolicy': 'explicit'},
                },
              ],
            },
          );
        if (method == 'POST' && uri.path == '/api/admin/loyalty/programs')
          return (
            statusCode: HttpStatus.created,
            body: {
              'program': {'programVersionId': 7, 'enabled': false},
            },
          );
        if (method == 'PATCH' && uri.path == '/api/admin/loyalty/programs/6')
          return (
            statusCode: HttpStatus.forbidden,
            body: {
              'error': 'forbidden',
              'program': {'programVersionId': 6, 'enabled': body?['enabled']},
            },
          );
        if (uri.path == '/api/loyalty/me')
          return (
            statusCode: HttpStatus.ok,
            body: {
              'balance': {'points': '7300'},
            },
          );
        if (uri.path == '/api/loyalty/me/entries')
          return (
            statusCode: HttpStatus.ok,
            body: {
              'entries': [
                {
                  'kind': 'earn',
                  'pointsDelta': '100',
                  'balanceAfter': '7300',
                  'sourceReference': 'fixture-order',
                },
              ],
            },
          );
        return (statusCode: HttpStatus.notFound, body: {'error': 'not_found'});
      });
      final api = _api(http);
      try {
        await tester.pumpWidget(
          _app(
            LoyaltyProgramsScreen(
              service: LoyaltyAdminService(api),
              canView: true,
              canCreate: false,
              canEdit: true,
              canApprove: false,
            ),
            locale: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('loyalty-program-6')), findsOneWidget);
        expect(find.byKey(const Key('loyalty-program-enable-6')), findsNothing);
        expect(
          find.byKey(const Key('loyalty-program-create-json')),
          findsNothing,
        );

        await tester.pumpWidget(
          _app(
            LoyaltyProgramsScreen(
              service: LoyaltyAdminService(api),
              canView: true,
              canCreate: true,
              canEdit: true,
              canApprove: true,
            ),
            locale: const Locale('ar'),
            size: const Size(360, 720),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('loyalty-program-enable-6')),
          findsOneWidget,
        );
        expect(
          Directionality.of(
            tester.element(find.byKey(const Key('loyalty-programs-list'))),
          ),
          TextDirection.rtl,
        );
        await tester.enterText(
          find.byKey(const Key('loyalty-program-create-json')),
          '{"fixturePolicy":"explicit"}',
        );
        await tester.tap(find.byKey(const Key('loyalty-program-create')));
        await tester.pumpAndSettle();
        expect(
          calls.any(
            (call) =>
                call.method == 'POST' &&
                call.path == '/api/admin/loyalty/programs' &&
                jsonEncode(call.body) ==
                    '{"configuration":{"fixturePolicy":"explicit"}}',
          ),
          isTrue,
        );
        await tester.tap(find.byKey(const Key('loyalty-program-enable-6')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('loyalty-programs-error')), findsOneWidget);
        expect(find.textContaining('forbidden'), findsNothing);

        await tester.pumpWidget(
          _app(
            LoyaltySelfScreen(service: LoyaltyAdminService(api)),
            locale: const Locale('en'),
            dark: true,
            size: const Size(1280, 900),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('7300'), findsNWidgets(2));
        expect(find.textContaining('fixture-order'), findsOneWidget);
        expect(find.byType(FilledButton), findsNothing);
        expect(tester.takeException(), isNull);
        expect(
          calls
              .where((call) => call.path.startsWith('/api/loyalty/me'))
              .map((call) => call.method),
          everyElement('GET'),
        );
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );

  testWidgets(
    'promotion service load errors are localized and do not show backend detail',
    (tester) async {
      final http = FakeApiHttpClient(
        (method, uri, headers, body) => (
          statusCode: HttpStatus.forbidden,
          body: {'error': 'fixture-private-denial-detail'},
        ),
      );
      final api = _api(http);
      try {
        await tester.pumpWidget(
          _app(
            PromotionDefinitionsScreen(
              service: PromotionDefinitionsService(api),
              canView: true,
              canCreate: false,
              canEdit: false,
            ),
            locale: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('promotion-definitions-error')),
          findsOneWidget,
        );
        expect(
          find.textContaining('fixture-private-denial-detail'),
          findsNothing,
        );
        await tester.pumpWidget(
          _app(
            PromotionDefinitionsScreen(
              service: PromotionDefinitionsService(api),
              canView: true,
              canCreate: false,
              canEdit: false,
            ),
            locale: const Locale('ar'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          Directionality.of(
            tester.element(find.byKey(const Key('promotion-definitions-list'))),
          ),
          TextDirection.rtl,
        );
        expect(tester.takeException(), isNull);
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );
}

Map<String, Object?> _promotionTerms() => {
  'name': 'Fixture percentage promotion',
  'kind': 'discount',
  'scopeKind': 'store',
  'scopeRefId': 71,
  'valueKind': 'percentage',
  'valueNumerator': 'fixture-explicit-numerator',
  'valueDenominator': 'fixture-explicit-denominator',
  'valueCurrency': null,
  'enabled': true,
  'startsAtUtc': '2030-01-02T03:04:05Z',
  'fundingSource': 'platform',
  'combinationRule': 'nonCombinable',
};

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
    token: 'fixture-admin-session',
    sessionId: 49,
    expiresAt: DateTime.utc(2030),
    principalKind: SessionPrincipalKind.employee,
  );
  @override
  Future<void> write(StoredSessionToken session) async {}
  @override
  Future<void> clear() async {}
}
