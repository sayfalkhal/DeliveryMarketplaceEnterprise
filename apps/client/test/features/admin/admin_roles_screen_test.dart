import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/admin_accounts/admin_roles_screen.dart';
import 'package:delivery_marketplace_client/features/admin_accounts/admin_accounts_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets(
    'creates and renames dynamic roles, edits manageable grants, and protects system roles',
    (tester) async {
      final calls = <({String method, String path, String body})>[];
      var created = false;
      final http = FakeApiHttpClient((method, uri, headers, body) {
        calls.add((method: method, path: uri.path, body: body));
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
                if (created)
                  {
                    'roleId': 9,
                    'roleKey': 'dispatcher',
                    'displayName': 'Dispatcher',
                    'isSystemRole': false,
                    'isStaffRole': true,
                  },
              ],
            },
          );
        }
        if (uri.path == '/api/admin/permissions' && method == 'GET') {
          return (
            statusCode: HttpStatus.ok,
            body: {
              'permissions': [
                {
                  'permissionId': 10,
                  'screenKey': 'admin.accounts',
                  'actionKey': 'view',
                },
                {
                  'permissionId': 11,
                  'screenKey': 'admin.accounts',
                  'actionKey': 'edit',
                },
              ],
            },
          );
        }
        if (uri.path == '/api/admin/roles/7/permissions' && method == 'GET') {
          return (statusCode: HttpStatus.ok, body: {'permissions': []});
        }
        if (uri.path == '/api/admin/roles/9/permissions' && method == 'GET') {
          return (statusCode: HttpStatus.ok, body: {'permissions': []});
        }
        if (uri.path == '/api/admin/roles' && method == 'POST') {
          created = true;
          return (statusCode: HttpStatus.created, body: {'roleId': 9});
        }
        return (statusCode: HttpStatus.ok, body: <String, Object?>{});
      });
      final api = ApiClient(
        baseUri: Uri.parse('http://fixture.test/'),
        tokenStore: _MemoryTokenStore(),
        httpClient: http,
      );
      try {
        await tester.pumpWidget(
          _app(
            AdminRolesScreen(
              service: AdminAccountsService(api),
              canCreateRole: true,
              canRenameRole: true,
              canManageRolePermissions: true,
              manageableGrantKeys: const {
                'admin.accounts/view',
                'admin.roles/edit',
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('admin-role-1')), findsOneWidget);
        expect(find.byKey(const Key('admin-role-7')), findsOneWidget);
        expect(find.byKey(const Key('admin-create-role-card')), findsOneWidget);
        await tester.tap(find.byKey(const Key('admin-role-expansion-1')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('admin-role-name-1')), findsNothing);
        expect(find.byKey(const Key('admin-save-grants-1')), findsNothing);

        await tester.enterText(
          find.byKey(const Key('admin-role-key')),
          'dispatcher',
        );
        await tester.enterText(
          find.byKey(const Key('admin-role-display-name')),
          'Dispatcher',
        );
        await tester.tap(find.byKey(const Key('admin-create-role')));
        await tester.pumpAndSettle();
        final createCall = calls.singleWhere((call) => call.method == 'POST');
        expect(
          createCall.body,
          '{"roleKey":"dispatcher","displayName":"Dispatcher"}',
        );
        expect(find.byKey(const Key('admin-role-9')), findsOneWidget);

        await tester.tap(find.byKey(const Key('admin-role-expansion-7')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('admin-role-name-7')));
        await tester.enterText(
          find.byKey(const Key('admin-role-name-7')),
          'Delivery Driver',
        );
        await tester.ensureVisible(
          find.byKey(const Key('admin-rename-role-7')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('admin-rename-role-7')));
        await tester.pumpAndSettle();
        final renameCall = calls.singleWhere((call) => call.method == 'PATCH');
        expect(renameCall.path, '/api/admin/roles/7');
        expect(renameCall.body, '{"displayName":"Delivery Driver"}');

        final manageable = tester.widget<CheckboxListTile>(
          find.byKey(const Key('admin-role-grant-7-10')),
        );
        final unmanageable = tester.widget<CheckboxListTile>(
          find.byKey(const Key('admin-role-grant-7-11')),
        );
        expect(manageable.onChanged, isNotNull);
        expect(unmanageable.onChanged, isNull);
        await tester.ensureVisible(
          find.byKey(const Key('admin-role-grant-7-10')),
        );
        await tester.tap(find.byKey(const Key('admin-role-grant-7-10')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('admin-save-grants-7')),
        );
        await tester.tap(find.byKey(const Key('admin-save-grants-7')));
        await tester.pumpAndSettle();
        final saveCall = calls.singleWhere((call) => call.method == 'PUT');
        expect(saveCall.path, '/api/admin/roles/7/permissions');
        expect(jsonDecode(saveCall.body), {
          'permissionIds': [10],
        });
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );

  testWidgets(
    'does not expose role or permission mutations without edit grants',
    (tester) async {
      final http = FakeApiHttpClient((method, uri, headers, body) {
        if (uri.path == '/api/admin/roles') {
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
              ],
            },
          );
        }
        return (statusCode: HttpStatus.ok, body: {'permissions': []});
      });
      final api = ApiClient(
        baseUri: Uri.parse('http://fixture.test/'),
        tokenStore: _MemoryTokenStore(),
        httpClient: http,
      );
      try {
        await tester.pumpWidget(
          _app(
            AdminRolesScreen(
              service: AdminAccountsService(api),
              canCreateRole: false,
              canRenameRole: false,
              canManageRolePermissions: false,
              manageableGrantKeys: const {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('admin-create-role-card')), findsNothing);
        await tester.tap(find.byKey(const Key('admin-role-expansion-1')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('admin-role-name-1')), findsNothing);
        expect(find.byKey(const Key('admin-rename-role-1')), findsNothing);
        expect(find.byKey(const Key('admin-save-grants-1')), findsNothing);
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );
}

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
