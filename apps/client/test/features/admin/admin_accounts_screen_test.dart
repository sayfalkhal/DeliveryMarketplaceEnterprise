import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/admin_accounts/admin_accounts_screen.dart';
import 'package:delivery_marketplace_client/features/admin_accounts/admin_accounts_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets(
    'shows scoped accounts and only offers dynamic role assignments',
    (tester) async {
      final calls = <({String method, String path, String body})>[];
      final http = FakeApiHttpClient((method, uri, headers, body) {
        calls.add((method: method, path: uri.path, body: body));
        if (uri.path == '/api/admin/accounts' && method == 'GET') {
          return (
            statusCode: HttpStatus.ok,
            body: {
              'accounts': [
                {
                  'accountId': 31,
                  'status': 'active',
                  'roleId': 1,
                  'roleKey': 'admin',
                  'roleName': 'Admin',
                },
              ],
            },
          );
        }
        if (uri.path == '/api/admin/roles' && method == 'GET') {
          return (
            statusCode: HttpStatus.ok,
            body: {
              'roles': [
                {
                  'roleId': 1,
                  'roleKey': 'admin',
                  'displayName': 'Admin',
                  'isSystemRole': true,
                  'isStaffRole': true,
                },
                {
                  'roleId': 7,
                  'roleKey': 'driver',
                  'displayName': 'Driver',
                  'isSystemRole': false,
                  'isStaffRole': true,
                },
              ],
            },
          );
        }
        if (uri.path == '/api/admin/roles/7/permissions') {
          return (
            statusCode: HttpStatus.ok,
            body: {
              'permissions': [
                {
                  'permissionId': 5,
                  'screenKey': 'admin.deliveries',
                  'actionKey': 'view',
                },
              ],
            },
          );
        }
        return (statusCode: HttpStatus.ok, body: <String, Object?>{});
      });
      final api = _api(http);
      try {
        await tester.pumpWidget(
          _app(
            AdminAccountsScreen(
              service: AdminAccountsService(api),
              canAssignRoles: true,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('admin-accounts-list')), findsOneWidget);
        expect(find.text('Admin'), findsWidgets);

        await tester.tap(find.byKey(const Key('admin-role-permissions-7')));
        await tester.pumpAndSettle();
        expect(find.text('admin.deliveries'), findsOneWidget);
        expect(calls.map((call) => call.path), [
          '/api/admin/accounts',
          '/api/admin/roles',
          '/api/admin/roles/7/permissions',
        ]);

        await tester.tap(find.byKey(const Key('admin-role-picker-31')));
        await tester.pumpAndSettle();
        expect(find.text('Driver'), findsWidgets);
        // System roles are selectable for assignment when returned by the
        // scoped server role list. One label is on the account card and one is
        // the Admin picker option.
        expect(find.text('Admin'), findsWidgets);
        await tester.tap(find.text('Driver').last);
        await tester.pumpAndSettle();
        final assign = tester.widget<FilledButton>(
          find.byKey(const Key('admin-assign-role-31')),
        );
        expect(assign.onPressed, isNotNull);
        await tester.tap(find.byKey(const Key('admin-assign-role-31')));
        await tester.pumpAndSettle();
        final assignment = calls.singleWhere((call) => call.method == 'PUT');
        expect(assignment.path, '/api/admin/accounts/31/role');
        expect(assignment.body, '{"roleId":7}');
        expect(
          find.byKey(const Key('admin-assignment-status')),
          findsOneWidget,
        );
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );

  testWidgets('shows generic denied state without backend error details', (
    tester,
  ) async {
    final http = FakeApiHttpClient(
      (method, uri, headers, body) =>
          (statusCode: HttpStatus.forbidden, body: {'error': 'scope_denied'}),
    );
    final api = _api(http);
    try {
      await tester.pumpWidget(
        _app(
          AdminAccountsScreen(
            service: AdminAccountsService(api),
            canAssignRoles: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Could not load accounts. Check your access and try again.'),
        findsOneWidget,
      );
      expect(find.textContaining('scope_denied'), findsNothing);
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });

  testWidgets(
    'searches, sorts and pages scoped accounts across desktop and narrow layouts',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final http = FakeApiHttpClient((method, uri, headers, body) {
        if (uri.path == '/api/admin/accounts') {
          return (
            statusCode: HttpStatus.ok,
            body: {
              'accounts': [
                for (var id = 1; id <= 12; id++)
                  {
                    'accountId': id,
                    'status': 'active',
                    'roleId': 7,
                    'roleKey': 'role-$id',
                    'roleName': 'Role $id',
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
            AdminAccountsScreen(
              service: AdminAccountsService(api),
              canAssignRoles: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('admin-accounts-table')), findsOneWidget);
        expect(find.text('Role 1'), findsOneWidget);
        expect(find.text('Role 10'), findsOneWidget);
        expect(find.text('Role 11'), findsNothing);

        await tester.tap(find.byKey(const Key('admin-account-next-page')));
        await tester.pumpAndSettle();
        expect(find.text('Role 11'), findsOneWidget);
        expect(find.text('Role 1'), findsNothing);

        await tester.tap(find.byKey(const Key('admin-account-previous-page')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('admin-account-sort-direction')));
        await tester.pumpAndSettle();
        expect(find.text('Role 12'), findsOneWidget);
        expect(find.text('Role 1'), findsNothing);

        await tester.enterText(
          find.byKey(const Key('admin-account-search')),
          '12',
        );
        await tester.pumpAndSettle();
        expect(find.text('Role 12'), findsOneWidget);
        expect(find.text('Role 11'), findsNothing);

        tester.view.physicalSize = const Size(420, 900);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('admin-accounts-table')), findsNothing);
        expect(find.byKey(const Key('admin-accounts-cards')), findsOneWidget);
        expect(find.byKey(const Key('admin-account-12')), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('admin-account-search')),
          '',
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('admin-account-12')), findsOneWidget);
        expect(find.byKey(const Key('admin-account-1')), findsNothing);
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );
}

ApiClient _api(HttpClient http) => ApiClient(
  baseUri: Uri.parse('http://fixture.test/'),
  tokenStore: _MemoryTokenStore(),
  httpClient: http,
);

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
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
