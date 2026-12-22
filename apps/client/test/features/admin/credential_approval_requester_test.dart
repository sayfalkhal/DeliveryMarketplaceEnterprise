import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/admin_accounts/admin_accounts_service.dart';
import 'package:delivery_marketplace_client/features/admin_accounts/admin_accounts_screen.dart';
import 'package:delivery_marketplace_client/features/approvals/approvals_screen.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets(
    'requester can set password only after owned request is approved',
    (tester) async {
      var status = 'pending';
      final calls = <({String method, String path, String body})>[];
      final http = FakeApiHttpClient((method, uri, headers, body) {
        calls.add((method: method, path: uri.path, body: body));
        if (uri.path == '/api/admin/approvals/mine') {
          return (
            statusCode: HttpStatus.ok,
            body: {
              'requests': [
                {
                  'approvalId': 73,
                  'status': status,
                  'operationKey': 'admin.account.credentials.set',
                  'targetAccountId': 42,
                  'username': 'fixture.staff',
                  'requestedAt': '2035-01-01T12:00:00Z',
                  'reviewerAccountId': status == 'pending' ? null : 8,
                  'reviewedAt': status == 'pending'
                      ? null
                      : '2035-01-02T12:00:00Z',
                },
              ],
            },
          );
        }
        if (uri.path == '/api/admin/accounts/42/credentials' &&
            method == 'PUT') {
          status = 'consumed';
          return (statusCode: HttpStatus.noContent, body: <String, Object?>{});
        }
        return (statusCode: HttpStatus.forbidden, body: {'error': 'forbidden'});
      });
      final api = _api(http);
      try {
        await tester.pumpWidget(
          _app(
            ApprovalsScreen(
              key: const ValueKey('pending'),
              apiClient: api,
              canViewPending: false,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Waiting for a reviewer.'), findsOneWidget);
        expect(find.byKey(const Key('approval-password-73')), findsNothing);
        expect(find.byKey(const Key('approval-set-password-73')), findsNothing);

        status = 'approved';
        await tester.pumpWidget(
          _app(
            ApprovalsScreen(
              key: const ValueKey('approved'),
              apiClient: api,
              canViewPending: false,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('fixture.staff'), findsOneWidget);
        expect(find.byKey(const Key('approval-password-73')), findsOneWidget);
        expect(
          find.byKey(const Key('approval-set-password-73')),
          findsOneWidget,
        );
        expect(find.text('fixture-secret-password'), findsNothing);

        await tester.enterText(
          find.byKey(const Key('approval-password-73')),
          'fixture-secret-password',
        );
        await tester.tap(find.byKey(const Key('approval-set-password-73')));
        await tester.pumpAndSettle();
        expect(find.text('Credentials updated.'), findsOneWidget);
        expect(status, 'consumed');
        final credentialCall = calls.singleWhere(
          (call) => call.path == '/api/admin/accounts/42/credentials',
        );
        expect(credentialCall.method, 'PUT');
        expect(credentialCall.body, contains('fixture-secret-password'));
        expect(credentialCall.body, contains('"approvalId":73'));
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );

  testWidgets('credential approval request sends username without password', (
    tester,
  ) async {
    final requests = <({String path, String body})>[];
    final http = FakeApiHttpClient((method, uri, headers, body) {
      requests.add((path: uri.path, body: body));
      return (statusCode: HttpStatus.created, body: {'approvalId': 74});
    });
    final api = _api(http);
    try {
      final reference = await AdminAccountsService(api)
          .requestCredentialApproval(
            targetAccountId: 42,
            username: 'fixture.staff',
          );
      expect(reference, 74);
      expect(
        requests.single.path,
        '/api/admin/accounts/42/credentials/approval',
      );
      expect(requests.single.body, '{"username":"fixture.staff"}');
      expect(requests.single.body, isNot(contains('password')));
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });

  testWidgets('reviewer sees nonsecret intent without credential material', (
    tester,
  ) async {
    final http = FakeApiHttpClient((method, uri, headers, body) {
      if (uri.path == '/api/admin/approvals') {
        return (
          statusCode: HttpStatus.ok,
          body: {
            'requests': [
              {
                'approvalId': 75,
                'operationKey': 'admin.account.credentials.set',
                'targetResourceKey': 'account',
                'targetRecordKey': '42',
                'requesterAccountId': 9,
                'operationParameters': {
                  'username': 'fixture.next-user',
                  'password': 'must-not-be-shown',
                  'passwordHash': 'must-not-be-shown-either',
                  'token': 'not-a-token-field-to-render',
                },
              },
            ],
          },
        );
      }
      return (statusCode: HttpStatus.ok, body: {'requests': []});
    });
    final api = _api(http);
    try {
      await tester.pumpWidget(
        _app(ApprovalsScreen(apiClient: api, canReview: false)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('fixture.next-user'), findsOneWidget);
      expect(find.text('must-not-be-shown'), findsNothing);
      expect(find.text('must-not-be-shown-either'), findsNothing);
      expect(find.text('not-a-token-field-to-render'), findsNothing);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('approval-approve-75')))
            .onPressed,
        isNull,
      );
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });

  testWidgets('desktop account table keeps credential request reachable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final http = FakeApiHttpClient((method, uri, headers, body) {
      if (uri.path == '/api/admin/accounts' && method == 'GET') {
        return (
          statusCode: HttpStatus.ok,
          body: {
            'accounts': [
              {
                'accountId': 42,
                'status': 'staff-ready',
                'roleId': 7,
                'roleKey': 'staff',
                'roleName': 'Staff',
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
            canRequestCredentialApproval: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('admin-accounts-table')), findsOneWidget);
      expect(
        find.byKey(const Key('admin-credential-username-42')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('admin-request-credential-approval-42')),
        findsOneWidget,
      );
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });

  testWidgets('empty scoped account list still exposes authorized creation', (
    tester,
  ) async {
    final http = FakeApiHttpClient((method, uri, headers, body) {
      if (uri.path == '/api/admin/accounts' && method == 'GET') {
        return (statusCode: HttpStatus.ok, body: {'accounts': []});
      }
      if (uri.path == '/api/admin/accounts/creation-options') {
        return (
          statusCode: HttpStatus.ok,
          body: {
            'statuses': ['staff-ready'],
            'roles': [
              {'roleId': 7, 'roleKey': 'staff', 'displayName': 'Staff'},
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
            canCreateAccounts: true,
            canViewRoles: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('admin-empty-account-create-list')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('admin-accounts-empty')), findsOneWidget);
      expect(
        find.byKey(const Key('admin-create-account-card')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('admin-create-account-role')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('admin-create-account-status')),
        findsOneWidget,
      );
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });

  test(
    'creation options and account creation use server-provided values',
    () async {
      final calls = <({String path, String body})>[];
      final http = FakeApiHttpClient((method, uri, headers, body) {
        calls.add((path: uri.path, body: body));
        if (uri.path == '/api/admin/accounts/creation-options') {
          return (
            statusCode: HttpStatus.ok,
            body: {
              'statuses': ['staff-ready'],
              'roles': [
                {'roleId': 7, 'roleKey': 'reviewer', 'displayName': 'Reviewer'},
              ],
            },
          );
        }
        return (
          statusCode: HttpStatus.created,
          body: {
            'accountId': 52,
            'status': 'staff-ready',
            'roleId': 7,
            'roleKey': 'reviewer',
            'roleName': 'Reviewer',
          },
        );
      });
      final api = _api(http);
      try {
        final service = AdminAccountsService(api);
        final options = await service.accountCreationOptions();
        expect(options.statuses, ['staff-ready']);
        expect(options.roles.single.roleId, 7);
        expect(options.roles.single.isStaffRole, isTrue);
        final account = await service.createStaffAccount(
          roleId: options.roles.single.roleId,
          status: options.statuses.single,
        );
        expect(account.accountId, 52);
        expect(calls.last.path, '/api/admin/accounts');
        expect(calls.last.body, '{"roleId":7,"status":"staff-ready"}');
        expect(calls.last.body, isNot(contains('password')));
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );
}

Widget _app(Widget home) => MaterialApp(
  locale: const Locale('en'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: home,
);

ApiClient _api(HttpClient http) => ApiClient(
  baseUri: Uri.parse('http://fixture.test/'),
  tokenStore: _MemorySessionTokenStore(),
  httpClient: http,
);

final class _MemorySessionTokenStore implements SessionTokenStore {
  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-session',
    sessionId: 1,
    expiresAt: DateTime.utc(2040),
    principalKind: SessionPrincipalKind.employee,
  );

  @override
  Future<void> write(StoredSessionToken session) async {}

  @override
  Future<void> clear() async {}
}
