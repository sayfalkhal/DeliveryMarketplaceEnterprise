import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/config/environment.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('employee identity sees only granted security screens', (
    tester,
  ) async {
    final fixture = await _IdentitySecurityFixture.start();
    final tokenStore = _MemorySessionTokenStore();
    final environment = EnvironmentConfig.fromMap({
      EnvironmentConfig.appEnvKey: 'test',
      EnvironmentConfig.apiBaseUrlKey:
          'http://127.0.0.1:${fixture.server.port}',
    });
    try {
      await tester.pumpWidget(
        DeliveryMarketplaceApp(
          environmentConfig: environment,
          locale: const Locale('en'),
          tokenStore: tokenStore,
        ),
      );
      await _settle(tester);

      await tester.tap(find.text('Employee'));
      await _settle(tester);
      await tester.enterText(
        find.byKey(const Key('auth-username')),
        'fixture.reviewer',
      );
      await tester.enterText(
        find.byKey(const Key('auth-password')),
        'fixture-only-password',
      );
      await tester.tap(find.byKey(const Key('auth-employee-login')));
      await _settle(tester);

      expect(tokenStore.value?.principalKind, SessionPrincipalKind.employee);
      expect(tokenStore.value?.token, 'fixture-session-token');
      expect(find.byKey(const Key('employee-admin-shell')), findsOneWidget);
      expect(find.byKey(const Key('admin-nav-roles')), findsOneWidget);
      expect(find.byKey(const Key('admin-nav-approvals')), findsOneWidget);
      expect(find.byKey(const Key('admin-nav-audit')), findsOneWidget);
      expect(find.byKey(const Key('admin-nav-accounts')), findsNothing);

      await tester.tap(find.byKey(const Key('admin-nav-roles')));
      await _settle(tester);
      expect(find.byKey(const Key('admin-roles-route')), findsOneWidget);
      expect(find.text('Reviewer role'), findsOneWidget);
      expect(find.byKey(const Key('admin-create-role')), findsNothing);

      await tester.tap(find.byKey(const Key('admin-nav-approvals')));
      await _settle(tester);
      expect(find.text('admin.account.credentials.set'), findsOneWidget);
      expect(find.text('fixture-only-password'), findsNothing);
      final approve = tester.widget<FilledButton>(
        find.byKey(const Key('approval-approve-501')),
      );
      expect(approve.onPressed, isNotNull);
      expect(find.byKey(const Key('approval-reject-501')), findsOneWidget);
      await tester.tap(find.byKey(const Key('approval-approve-501')));
      await _settle(tester);
      expect(find.text('Approval recorded.'), findsOneWidget);
      expect(
        fixture.calls.any(
          (call) =>
              call.method == 'POST' &&
              call.path == '/api/admin/approvals/501/review' &&
              call.body['decision'] == 'approve',
        ),
        isTrue,
      );

      await tester.tap(find.byKey(const Key('admin-nav-audit')));
      await _settle(tester);
      expect(find.text('admin.account.role.assign'), findsOneWidget);
      expect(find.text('fixture-only-password'), findsNothing);
      expect(find.text('fixture-secret-token'), findsNothing);
      expect(find.text('fixture-session-token'), findsNothing);

      await tester.tap(find.byKey(const Key('admin-nav-sessions')));
      await _settle(tester);
      expect(find.byKey(const Key('session-logout')), findsOneWidget);
      await tester.tap(find.byKey(const Key('session-logout')));
      await _settle(tester);
      expect(tokenStore.value, isNull);
      expect(find.byKey(const Key('auth-screen')), findsOneWidget);

      expect(
        fixture.calls.map((call) => '${call.method} ${call.path}'),
        containsAll([
          'POST /api/admin/auth/login',
          'GET /api/admin/auth/permissions',
          'GET /api/admin/roles',
          'GET /api/admin/approvals',
          'GET /api/admin/security/suspicious-events',
          'GET /api/sessions',
          'POST /api/sessions/91/revoke',
        ]),
      );
      expect(tester.takeException(), isNull);
    } finally {
      await fixture.close();
    }
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var attempt = 0; attempt < 12; attempt++) {
    await tester.pump(const Duration(milliseconds: 100));
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

final class _RecordedCall {
  const _RecordedCall(this.method, this.path, this.body);
  final String method;
  final String path;
  final Map<String, dynamic> body;
}

final class _IdentitySecurityFixture {
  _IdentitySecurityFixture._(this.server);
  final HttpServer server;
  final calls = <_RecordedCall>[];

  static Future<_IdentitySecurityFixture> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final fixture = _IdentitySecurityFixture._(server);
    server.listen((request) => unawaited(fixture._handle(request)));
    return fixture;
  }

  Future<void> _handle(HttpRequest request) async {
    final rawBody = await utf8.decoder.bind(request).join();
    final body = rawBody.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(rawBody) as Map<String, dynamic>;
    calls.add(_RecordedCall(request.method, request.uri.path, body));

    if (request.uri.path == '/api/admin/auth/login' &&
        request.method == 'POST') {
      if (body['username'] != 'fixture.reviewer' ||
          body['password'] != 'fixture-only-password') {
        await _respond(request.response, HttpStatus.unauthorized, {
          'error': 'unauthorized',
        });
      } else {
        await _respond(request.response, HttpStatus.ok, {
          'token': 'fixture-session-token',
          'sessionId': 91,
          'expiresAt': '2035-01-02T03:04:05Z',
        });
      }
      return;
    }

    if (!_authorized(request)) {
      await _respond(request.response, HttpStatus.unauthorized, {
        'error': 'unauthorized',
      });
      return;
    }

    switch ('${request.method} ${request.uri.path}') {
      case 'GET /api/admin/auth/permissions':
        await _respond(request.response, HttpStatus.ok, {
          'permissions': [
            {'screenKey': 'admin.roles', 'actionKey': 'view'},
            {'screenKey': 'admin.approvals', 'actionKey': 'view'},
            {'screenKey': 'admin.approvals', 'actionKey': 'approve'},
            {'screenKey': 'admin.audit.suspicious_events', 'actionKey': 'view'},
          ],
        });
      case 'GET /api/admin/roles':
        await _respond(request.response, HttpStatus.ok, {
          'roles': [
            {
              'roleId': 7,
              'roleKey': 'fixture.reviewer',
              'displayName': 'Reviewer role',
              'isSystemRole': false,
              'isStaffRole': true,
            },
          ],
        });
      case 'GET /api/admin/approvals':
        await _respond(request.response, HttpStatus.ok, {
          'requests': [
            {
              'approvalId': 501,
              'operationKey': 'admin.account.credentials.set',
              'targetResourceKey': 'account',
              'targetRecordKey': '42',
              'operationParameters': {
                'username': 'fixture.target',
                'expectedCredentialVersion': 3,
                'expectedRoleId': 7,
                'expectedAccountStatus': 'active',
              },
              'requesterAccountId': 21,
              'requestedAt': '2035-01-01T12:00:00Z',
            },
          ],
        });
      case 'POST /api/admin/approvals/501/review':
        await _respond(request.response, HttpStatus.ok, {'reviewed': true});
      case 'GET /api/admin/security/suspicious-events':
        await _respond(request.response, HttpStatus.ok, {
          'events': [
            {
              'eventId': 604,
              'actorAccountId': 21,
              'subjectAccountId': 42,
              'operationKey': 'admin.account.role.assign',
              'occurredAt': '2035-01-01T11:00:00Z',
              'resultKey': 'denied',
            },
          ],
        });
      case 'GET /api/sessions':
        await _respond(request.response, HttpStatus.ok, {
          'sessions': [
            {
              'sessionId': 91,
              'deviceId': null,
              'createdAt': '2035-01-01T10:00:00Z',
              'expiresAt': '2035-01-02T10:00:00Z',
              'revokedAt': null,
            },
          ],
        });
      case 'POST /api/sessions/91/revoke':
        await _respond(request.response, HttpStatus.ok, {'revoked': true});
      default:
        await _respond(request.response, HttpStatus.notFound, {
          'error': 'not_found',
        });
    }
  }

  bool _authorized(HttpRequest request) =>
      request.headers.value(HttpHeaders.authorizationHeader) ==
      'Bearer fixture-session-token';

  Future<void> _respond(
    HttpResponse response,
    int statusCode,
    Map<String, Object?> body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }

  Future<void> close() => server.close(force: true);
}

final class _MemorySessionTokenStore implements SessionTokenStore {
  StoredSessionToken? value;

  @override
  Future<StoredSessionToken?> read() async => value;

  @override
  Future<void> write(StoredSessionToken session) async => value = session;

  @override
  Future<void> clear() async => value = null;
}
