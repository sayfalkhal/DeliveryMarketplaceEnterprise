import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/authorizations/admin_shell.dart';
import 'package:delivery_marketplace_client/features/authorizations/authorization_grant.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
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
