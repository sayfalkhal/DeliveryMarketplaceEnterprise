import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/authorizations/admin_shell.dart';
import 'package:delivery_marketplace_client/features/authorizations/authorization_grant.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets('shows only destinations with exact view grants', (tester) async {
    final calls = <String>[];
    final http = FakeApiHttpClient((method, uri, headers, body) {
      calls.add('${method.toUpperCase()} ${uri.path}');
      if (uri.path == '/api/admin/security/suspicious-events') {
        return (statusCode: HttpStatus.ok, body: {'events': []});
      }
      return (statusCode: HttpStatus.forbidden, body: {'error': 'forbidden'});
    });
    final api = ApiClient(
      baseUri: Uri.parse('http://fixture.test/'),
      tokenStore: _MemoryTokenStore(),
      httpClient: http,
    );
    try {
      await tester.pumpWidget(
        _app(
          AdminShell(
            apiClient: api,
            tokenStore: _MemoryTokenStore(),
            initialGrants: const {
              AuthorizationGrant(
                screenKey: 'admin.audit.suspicious_events',
                actionKey: 'view',
              ),
            },
            onSignedOut: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('admin-nav-audit')), findsOneWidget);
      expect(find.byKey(const Key('admin-nav-approvals')), findsNothing);
      expect(
        find.text('Choose an authorized administration area.'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('admin-nav-audit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('admin-audit-route')), findsOneWidget);
      expect(calls, ['GET /api/admin/security/suspicious-events']);
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });

  testWidgets(
    'promotion, coupon, and loyalty routes require exact view grants',
    (tester) async {
      Future<void> check({
        required String screenKey,
        required String navKey,
        required String routeKey,
        required String endpoint,
        required String actionKey,
        required bool visible,
      }) async {
        final calls = <String>[];
        final http = FakeApiHttpClient((method, uri, headers, body) {
          calls.add('${method.toUpperCase()} ${uri.path}');
          if (uri.path == '/api/admin/checkout/settings') {
            return (
              statusCode: HttpStatus.ok,
              body: {
                'settings': {
                  'revision': 0,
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
                },
              },
            );
          }
          if (uri.path == endpoint) {
            final rowsKey = screenKey == 'admin.promotions.definitions'
                ? 'versions'
                : screenKey == 'admin.pricing.fx'
                ? 'versions'
                : screenKey == 'admin.promotions.coupons'
                ? 'coupons'
                : 'programs';
            return (statusCode: HttpStatus.ok, body: {rowsKey: []});
          }
          return (
            statusCode: HttpStatus.forbidden,
            body: {'error': 'forbidden'},
          );
        });
        final store = _MemoryTokenStore();
        final api = ApiClient(
          baseUri: Uri.parse('http://fixture.test/'),
          tokenStore: store,
          httpClient: http,
        );
        try {
          await tester.pumpWidget(
            _app(
              AdminShell(
                key: ValueKey('$screenKey-$actionKey-$visible'),
                apiClient: api,
                tokenStore: store,
                initialGrants: {
                  const AuthorizationGrant(
                    screenKey: 'admin.audit.suspicious_events',
                    actionKey: 'view',
                  ),
                  AuthorizationGrant(
                    screenKey: screenKey,
                    actionKey: actionKey,
                  ),
                },
                onSignedOut: (_) {},
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(Key(navKey)),
            visible ? findsOneWidget : findsNothing,
          );
          expect(calls, isEmpty);
          if (visible) {
            await tester.tap(find.byKey(Key(navKey)));
            await tester.pumpAndSettle();
            expect(find.byKey(Key(routeKey)), findsOneWidget);
            expect(calls, ['GET $endpoint']);
            if (screenKey == 'admin.checkout.settings' && actionKey == 'view') {
              expect(
                find.byKey(const Key('checkout-settings-save')),
                findsNothing,
                reason: 'A view grant must not expose an edit action.',
              );
              expect(
                find.byKey(const Key('checkout-payment-USD')),
                findsOneWidget,
              );
            }
          }
        } finally {
          api.close(force: true);
          http.close(force: true);
        }
      }

      for (final entry in [
        (
          key: 'admin.pricing.fx',
          nav: 'admin-nav-pricing',
          route: 'admin-pricing-route',
          endpoint: '/api/admin/pricing/fx/versions',
        ),
        (
          key: 'admin.promotions.definitions',
          nav: 'admin-nav-promotions',
          route: 'admin-promotion-definitions-route',
          endpoint: '/api/admin/promotions/definitions/versions',
        ),
        (
          key: 'admin.promotions.coupons',
          nav: 'admin-nav-coupons',
          route: 'admin-promotion-coupons-route',
          endpoint: '/api/admin/promotions/coupons',
        ),
        (
          key: 'admin.loyalty.programs',
          nav: 'admin-nav-loyalty',
          route: 'admin-loyalty-programs-route',
          endpoint: '/api/admin/loyalty/programs',
        ),
        (
          key: 'admin.checkout.settings',
          nav: 'admin-nav-checkoutSettings',
          route: 'admin-checkout-settings-route',
          endpoint: '/api/admin/checkout/settings',
        ),
      ]) {
        await check(
          screenKey: entry.key,
          navKey: entry.nav,
          routeKey: entry.route,
          endpoint: entry.endpoint,
          actionKey: 'add',
          visible: false,
        );
        await check(
          screenKey: entry.key,
          navKey: entry.nav,
          routeKey: entry.route,
          endpoint: entry.endpoint,
          actionKey: 'view',
          visible: true,
        );
        if (entry.key == 'admin.checkout.settings') {
          await check(
            screenKey: entry.key,
            navKey: entry.nav,
            routeKey: entry.route,
            endpoint: entry.endpoint,
            actionKey: 'edit',
            visible: false,
          );
        }
      }
    },
  );

  testWidgets('stores navigation requires a store or category view grant', (
    tester,
  ) async {
    Future<void> check(Set<AuthorizationGrant> grants, bool visible) async {
      final calls = <String>[];
      final http = FakeApiHttpClient((method, uri, headers, body) {
        calls.add('${method.toUpperCase()} ${uri.path}');
        if (uri.path == '/api/admin/stores') {
          return (statusCode: HttpStatus.ok, body: {'stores': []});
        }
        if (uri.path == '/api/admin/store-categories') {
          return (statusCode: HttpStatus.ok, body: {'categories': []});
        }
        return (statusCode: HttpStatus.ok, body: {'events': []});
      });
      final store = _MemoryTokenStore();
      final api = ApiClient(
        baseUri: Uri.parse('http://fixture.test/'),
        tokenStore: store,
        httpClient: http,
      );
      try {
        await tester.pumpWidget(
          _app(
            AdminShell(
              key: ValueKey('stores-grant-${grants.hashCode}'),
              apiClient: api,
              tokenStore: store,
              initialGrants: {
                const AuthorizationGrant(
                  screenKey: 'admin.audit.suspicious_events',
                  actionKey: 'view',
                ),
                ...grants,
              },
              onSignedOut: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Stores'), visible ? findsOneWidget : findsNothing);
        expect(
          calls.where((call) => call.endsWith('/api/admin/stores')),
          isEmpty,
        );
        if (visible) {
          await tester.tap(find.text('Stores'));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('admin-stores-route')), findsOneWidget);
          expect(
            calls,
            contains(
              grants.any((grant) => grant.allows('admin.stores', 'view'))
                  ? 'GET /api/admin/stores'
                  : 'GET /api/admin/store-categories',
            ),
          );
        }
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    }

    await check({
      const AuthorizationGrant(screenKey: 'admin.stores', actionKey: 'add'),
    }, false);
    await check({
      const AuthorizationGrant(screenKey: 'admin.stores', actionKey: 'edit'),
    }, false);
    await check({
      const AuthorizationGrant(screenKey: 'admin.stores', actionKey: 'view'),
    }, true);
    await check({
      const AuthorizationGrant(
        screenKey: 'admin.store_categories',
        actionKey: 'view',
      ),
    }, true);
  });

  testWidgets(
    'accounts editors can open requester approval history without pending access',
    (tester) async {
      final calls = <String>[];
      final http = FakeApiHttpClient((method, uri, headers, body) {
        calls.add('${method.toUpperCase()} ${uri.path}');
        if (uri.path == '/api/admin/approvals/mine') {
          return (
            statusCode: HttpStatus.ok,
            body: {
              'requests': [
                {
                  'approvalId': 88,
                  'status': 'pending',
                  'operationKey': 'admin.account.credentials.set',
                  'targetAccountId': 42,
                  'username': 'staff.next',
                  'requestedAt': '2035-01-01T12:00:00Z',
                  'reviewerAccountId': null,
                  'reviewedAt': null,
                },
              ],
            },
          );
        }
        return (statusCode: HttpStatus.forbidden, body: {'error': 'forbidden'});
      });
      final store = _MemoryTokenStore();
      final api = ApiClient(
        baseUri: Uri.parse('http://fixture.test/'),
        tokenStore: store,
        httpClient: http,
      );
      try {
        await tester.pumpWidget(
          _app(
            AdminShell(
              apiClient: api,
              tokenStore: store,
              initialGrants: const {
                AuthorizationGrant(
                  screenKey: 'admin.accounts',
                  actionKey: 'view',
                ),
                AuthorizationGrant(
                  screenKey: 'admin.accounts',
                  actionKey: 'edit',
                ),
              },
              onSignedOut: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('admin-nav-approvals')), findsOneWidget);
        await tester.tap(find.byKey(const Key('admin-nav-approvals')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('admin-approvals-route')), findsOneWidget);
        expect(find.byKey(const Key('my-approval-88')), findsOneWidget);
        expect(calls, ['GET /api/admin/approvals/mine']);
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );

  testWidgets(
    'approval grant opens pending requests and enables review actions',
    (tester) async {
      final calls = <String>[];
      final http = FakeApiHttpClient((method, uri, headers, body) {
        calls.add('${method.toUpperCase()} ${uri.path}');
        if (uri.path == '/api/admin/approvals') {
          return (
            statusCode: HttpStatus.ok,
            body: {
              'requests': [
                {
                  'approvalId': 91,
                  'operationKey': 'admin.account.credentials.set',
                  'targetResourceKey': 'accounts',
                  'targetRecordKey': '44',
                  'requesterAccountId': 12,
                  'status': 'pending',
                },
              ],
            },
          );
        }
        return (statusCode: HttpStatus.forbidden, body: {'error': 'forbidden'});
      });
      final store = _MemoryTokenStore();
      final api = ApiClient(
        baseUri: Uri.parse('http://fixture.test/'),
        tokenStore: store,
        httpClient: http,
      );
      try {
        await tester.pumpWidget(
          _app(
            AdminShell(
              apiClient: api,
              tokenStore: store,
              initialGrants: const {
                AuthorizationGrant(
                  screenKey: 'admin.approvals',
                  actionKey: 'approve',
                ),
              },
              onSignedOut: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('admin-nav-approvals')), findsOneWidget);
        await tester.tap(find.byKey(const Key('admin-nav-approvals')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('admin-approvals-route')), findsOneWidget);
        expect(find.byKey(const Key('approval-approve-91')), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('approval-approve-91')),
              )
              .onPressed,
          isNotNull,
        );
        expect(calls, [
          'GET /api/admin/approvals',
          'GET /api/admin/approvals/mine',
        ]);
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );

  testWidgets(
    'loads grants from the API and lays out in RTL on narrow screens',
    (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final calls = <String>[];
      final http = FakeApiHttpClient((method, uri, headers, body) {
        calls.add('${method.toUpperCase()} ${uri.path}');
        if (uri.path == '/api/admin/auth/permissions') {
          return (
            statusCode: HttpStatus.ok,
            body: {
              'permissions': [
                {'screenKey': 'admin.approvals', 'actionKey': 'view'},
              ],
            },
          );
        }
        return (
          statusCode: HttpStatus.ok,
          body: {
            'requests': [
              {
                'approvalId': 17,
                'operationKey': 'admin.account.credentials.set',
                'targetResourceKey': 'accounts',
                'targetRecordKey': '44',
                'requesterAccountId': 12,
              },
            ],
          },
        );
      });
      final store = _MemoryTokenStore();
      final api = ApiClient(
        baseUri: Uri.parse('http://fixture.test/'),
        tokenStore: store,
        httpClient: http,
      );
      try {
        await tester.pumpWidget(
          _app(
            AdminShell(apiClient: api, tokenStore: store, onSignedOut: (_) {}),
            locale: const Locale('ar'),
          ),
        );
        await tester.pumpAndSettle();
        expect(calls, ['GET /api/admin/auth/permissions']);
        expect(find.byKey(const Key('admin-nav-approvals')), findsOneWidget);
        expect(
          tester
              .widget<Directionality>(find.byType(Directionality).first)
              .textDirection,
          TextDirection.rtl,
        );

        await tester.tap(find.byKey(const Key('admin-nav-approvals')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('admin-approvals-route')), findsOneWidget);
        expect(find.byKey(const Key('approvals-list')), findsOneWidget);
        expect(find.byKey(const Key('approval-approve-17')), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('approval-approve-17')),
              )
              .onPressed,
          isNull,
        );
        expect(calls, [
          'GET /api/admin/auth/permissions',
          'GET /api/admin/approvals',
          'GET /api/admin/approvals/mine',
        ]);
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );
}

Widget _app(Widget child, {Locale locale = const Locale('en')}) => MaterialApp(
  locale: locale,
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: child,
);

final class _MemoryTokenStore implements SessionTokenStore {
  static final _session = StoredSessionToken(
    token: 'fixture-admin-token',
    sessionId: 77,
    expiresAt: DateTime.utc(2099),
    principalKind: SessionPrincipalKind.employee,
  );
  @override
  Future<StoredSessionToken?> read() async => _session;
  @override
  Future<void> write(StoredSessionToken token) async {}
  @override
  Future<void> clear() async {}
}
