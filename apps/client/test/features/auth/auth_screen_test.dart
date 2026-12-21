import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/auth/auth_screen.dart';
import 'package:delivery_marketplace_client/features/auth/auth_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets(
    'customer OTP screen shows loading and handles bad then good code',
    (tester) async {
      final fakeApi = _AuthApiFake();
      final tokenStore = _MemorySessionTokenStore();
      final httpClient = FakeApiHttpClient(fakeApi.handle);
      final apiClient = ApiClient(
        baseUri: Uri.parse('http://api.example.test/'),
        tokenStore: tokenStore,
        httpClient: httpClient,
      );
      final authenticated = <StoredSessionToken>[];
      try {
        await tester.pumpWidget(
          _app(
            AuthScreen(
              authService: AuthService(
                apiClient: apiClient,
                tokenStore: tokenStore,
              ),
              onAuthenticated: authenticated.add,
            ),
          ),
        );

        await tester.enterText(
          find.byKey(const Key('auth-phone-number')),
          '+15550001111',
        );
        final gate = Completer<FakeApiResponse>();
        fakeApi.nextResponseGate = gate;
        await tester.tap(find.byKey(const Key('auth-request-otp')));
        await tester.pump();
        expect(_buttonFor(tester, 'auth-request-otp').onPressed, isNull);
        expect(find.byKey(const Key('auth-info')), findsNothing);

        gate.complete(_otpResponse);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('auth-code')), findsOneWidget);
        expect(find.byKey(const Key('auth-info')), findsOneWidget);

        await tester.enterText(find.byKey(const Key('auth-code')), '000000');
        await tester.tap(find.byKey(const Key('auth-verify-otp')));
        await tester.pump();
        await tester.pumpAndSettle();
        expect(
          find.text('Sign in failed. Check your details and try again.'),
          findsOneWidget,
        );
        expect(authenticated, isEmpty);
        expect(tokenStore.writes, isEmpty);

        await tester.enterText(find.byKey(const Key('auth-code')), '654321');
        await tester.tap(find.byKey(const Key('auth-verify-otp')));
        await tester.pump();
        await tester.pumpAndSettle();
        expect(authenticated, hasLength(1));
        expect(
          authenticated.single.principalKind,
          SessionPrincipalKind.customer,
        );
        expect(tokenStore.value, same(authenticated.single));
        expect(find.byKey(const Key('auth-error')), findsNothing);
      } finally {
        apiClient.close(force: true);
        httpClient.close(force: true);
      }
    },
  );

  testWidgets(
    'employee password login handles errors without exposing details',
    (tester) async {
      final fakeApi = _AuthApiFake();
      final tokenStore = _MemorySessionTokenStore();
      final httpClient = FakeApiHttpClient(fakeApi.handle);
      final apiClient = ApiClient(
        baseUri: Uri.parse('http://api.example.test/'),
        tokenStore: tokenStore,
        httpClient: httpClient,
      );
      final authenticated = <StoredSessionToken>[];
      try {
        await tester.pumpWidget(
          _app(
            AuthScreen(
              authService: AuthService(
                apiClient: apiClient,
                tokenStore: tokenStore,
              ),
              onAuthenticated: authenticated.add,
            ),
          ),
        );
        await tester.tap(find.text('Employee'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('auth-username')),
          'fixture.employee',
        );
        await tester.enterText(
          find.byKey(const Key('auth-password')),
          'fixture-wrong-password',
        );
        await tester.tap(find.byKey(const Key('auth-employee-login')));
        await tester.pump();
        await tester.pumpAndSettle();

        expect(
          find.text('Sign in failed. Check your details and try again.'),
          findsOneWidget,
        );
        expect(find.text('unauthorized'), findsNothing);
        expect(authenticated, isEmpty);

        await tester.enterText(
          find.byKey(const Key('auth-password')),
          'fixture-test-password',
        );
        await tester.tap(find.byKey(const Key('auth-employee-login')));
        await tester.pump();
        await tester.pumpAndSettle();
        expect(authenticated, hasLength(1));
        expect(
          authenticated.single.principalKind,
          SessionPrincipalKind.employee,
        );
        expect(tokenStore.value, same(authenticated.single));
      } finally {
        apiClient.close(force: true);
        httpClient.close(force: true);
      }
    },
  );

  testWidgets('Arabic auth screen lays out in RTL and localizes controls', (
    tester,
  ) async {
    final fakeApi = _AuthApiFake();
    final tokenStore = _MemorySessionTokenStore();
    final httpClient = FakeApiHttpClient(fakeApi.handle);
    final apiClient = ApiClient(
      baseUri: Uri.parse('http://api.example.test/'),
      tokenStore: tokenStore,
      httpClient: httpClient,
    );
    try {
      await tester.pumpWidget(
        _app(
          AuthScreen(
            authService: AuthService(
              apiClient: apiClient,
              tokenStore: tokenStore,
            ),
            onAuthenticated: (_) {},
          ),
          locale: const Locale('ar'),
        ),
      );

      expect(find.text('تسجيل الدخول'), findsOneWidget);
      expect(find.text('عميل'), findsOneWidget);
      expect(find.text('رقم الهاتف'), findsOneWidget);
      expect(
        Directionality.of(
          tester.element(find.byKey(const Key('auth-phone-number'))),
        ),
        TextDirection.rtl,
      );
    } finally {
      apiClient.close(force: true);
      httpClient.close(force: true);
    }
  });
}

MaterialApp _app(Widget home, {Locale locale = const Locale('en')}) =>
    MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    );

FilledButton _buttonFor(WidgetTester tester, String key) =>
    tester.widget<FilledButton>(find.byKey(Key(key)));

final class _AuthApiFake {
  final calls = <({String method, String path, Map<String, dynamic> body})>[];
  Completer<FakeApiResponse>? nextResponseGate;

  Future<FakeApiResponse> handle(
    String method,
    Uri uri,
    Map<String, String> headers,
    String bodyText,
  ) async {
    final body = jsonDecode(bodyText) as Map<String, dynamic>;
    calls.add((method: method, path: uri.path, body: body));
    final gate = nextResponseGate;
    nextResponseGate = null;
    if (gate != null) return gate.future;

    if (uri.path == '/api/auth/request-otp') return _otpResponse;
    if (uri.path == '/api/auth/verify') {
      if (body['code'] != '654321') return _unauthorizedResponse;
      return _sessionResponse('fixture-customer-token', 72);
    }
    if (uri.path == '/api/admin/auth/login') {
      if (body['username'] != 'fixture.employee' ||
          body['password'] != 'fixture-test-password') {
        return _unauthorizedResponse;
      }
      return _sessionResponse('fixture-employee-token', 73);
    }
    return (statusCode: HttpStatus.notFound, body: {'error': 'not_found'});
  }
}

const _otpResponse = (
  statusCode: HttpStatus.ok,
  body: {'challengeId': 41, 'expiresAt': '2030-01-02T03:04:05Z'},
);

const _unauthorizedResponse = (
  statusCode: HttpStatus.unauthorized,
  body: {'error': 'unauthorized'},
);

FakeApiResponse _sessionResponse(String token, int sessionId) => (
  statusCode: HttpStatus.ok,
  body: {
    'token': token,
    'sessionId': sessionId,
    'expiresAt': '2030-02-03T04:05:06Z',
  },
);

final class _MemorySessionTokenStore implements SessionTokenStore {
  StoredSessionToken? value;
  final writes = <StoredSessionToken>[];

  @override
  Future<StoredSessionToken?> read() async => value;

  @override
  Future<void> write(StoredSessionToken session) async {
    value = session;
    writes.add(session);
  }

  @override
  Future<void> clear() async => value = null;
}
