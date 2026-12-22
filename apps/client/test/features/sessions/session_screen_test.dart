import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/sessions/session_screen.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets('lists sessions, revokes another session, and logs out current', (
    tester,
  ) async {
    final fakeApi = _SessionApiFake();
    final tokenStore = _MemorySessionTokenStore(_currentSession);
    final httpClient = FakeApiHttpClient(fakeApi.handle);
    final apiClient = ApiClient(
      baseUri: Uri.parse('http://api.example.test/'),
      tokenStore: tokenStore,
      httpClient: httpClient,
    );
    final signedOut = <StoredSessionToken>[];
    try {
      await tester.pumpWidget(
        _app(
          SessionScreen(
            apiClient: apiClient,
            tokenStore: tokenStore,
            onSignedOut: signedOut.add,
          ),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.text('This device'), findsOneWidget);
      expect(find.text('Fixture tablet'), findsOneWidget);
      expect(find.byKey(const Key('session-revoke-82')), findsOneWidget);

      await tester.tap(find.byKey(const Key('session-revoke-82')));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.text('Fixture tablet'), findsNothing);
      expect(find.text('This device'), findsOneWidget);
      expect(find.text('Session signed out.'), findsOneWidget);
      expect(tokenStore.value, same(_currentSession));
      expect(signedOut, isEmpty);
      expect(fakeApi.calls.map((call) => call.path), [
        '/api/sessions',
        '/api/sessions/82/revoke',
      ]);

      await tester.tap(find.byKey(const Key('session-logout')));
      await tester.pump();
      await _pumpAsyncUi(tester);

      expect(fakeApi.calls.last.path, '/api/sessions/81/revoke');
      expect(tokenStore.value, isNull);
      expect(signedOut, [same(_currentSession)]);
    } finally {
      apiClient.close(force: true);
      httpClient.close(force: true);
    }
  });

  testWidgets('clears an expired stored session and returns to sign-in', (
    tester,
  ) async {
    final fakeApi = _SessionApiFake(
      sessionsStatusCode: HttpStatus.unauthorized,
    );
    final expired = StoredSessionToken(
      token: 'fixture-expired-token',
      sessionId: 81,
      expiresAt: DateTime.utc(2020, 1, 1),
      principalKind: SessionPrincipalKind.customer,
    );
    final tokenStore = _MemorySessionTokenStore(expired);
    final httpClient = FakeApiHttpClient(fakeApi.handle);
    final apiClient = ApiClient(
      baseUri: Uri.parse('http://api.example.test/'),
      tokenStore: tokenStore,
      httpClient: httpClient,
    );
    final signedOut = <StoredSessionToken>[];
    try {
      await tester.pumpWidget(
        _app(
          SessionScreen(
            apiClient: apiClient,
            tokenStore: tokenStore,
            onSignedOut: signedOut.add,
          ),
        ),
      );
      await _pumpAsyncUi(tester);

      expect(fakeApi.calls, isEmpty);
      expect(tokenStore.value, isNull);
      expect(signedOut, [same(expired)]);
      expect(find.byKey(const Key('session-error')), findsNothing);
    } finally {
      apiClient.close(force: true);
      httpClient.close(force: true);
    }
  });

  testWidgets('clears a session rejected by the server as unauthorized', (
    tester,
  ) async {
    final fakeApi = _SessionApiFake(
      sessionsStatusCode: HttpStatus.unauthorized,
    );
    final tokenStore = _MemorySessionTokenStore(_currentSession);
    final httpClient = FakeApiHttpClient(fakeApi.handle);
    final apiClient = ApiClient(
      baseUri: Uri.parse('http://api.example.test/'),
      tokenStore: tokenStore,
      httpClient: httpClient,
    );
    final signedOut = <StoredSessionToken>[];
    try {
      await tester.pumpWidget(
        _app(
          SessionScreen(
            apiClient: apiClient,
            tokenStore: tokenStore,
            onSignedOut: signedOut.add,
          ),
        ),
      );
      await _pumpAsyncUi(tester);

      expect(fakeApi.calls.map((call) => call.path), ['/api/sessions']);
      expect(tokenStore.value, isNull);
      expect(signedOut, [same(_currentSession)]);
      expect(find.byKey(const Key('session-error')), findsNothing);
    } finally {
      apiClient.close(force: true);
      httpClient.close(force: true);
    }
  });

  testWidgets(
    'shows a generic recoverable error when session list is unavailable',
    (tester) async {
      final fakeApi = _SessionApiFake(
        sessionsStatusCode: HttpStatus.serviceUnavailable,
      );
      final tokenStore = _MemorySessionTokenStore(_currentSession);
      final httpClient = FakeApiHttpClient(fakeApi.handle);
      final apiClient = ApiClient(
        baseUri: Uri.parse('http://api.example.test/'),
        tokenStore: tokenStore,
        httpClient: httpClient,
      );
      try {
        await tester.pumpWidget(
          _app(
            SessionScreen(
              apiClient: apiClient,
              tokenStore: tokenStore,
              onSignedOut: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('session-error')), findsOneWidget);
        expect(find.text('service_unavailable'), findsNothing);
        expect(tokenStore.value, same(_currentSession));
      } finally {
        apiClient.close(force: true);
        httpClient.close(force: true);
      }
    },
  );

  testWidgets('Arabic session screen uses RTL layout and localized labels', (
    tester,
  ) async {
    final fakeApi = _SessionApiFake();
    final tokenStore = _MemorySessionTokenStore(_currentSession);
    final httpClient = FakeApiHttpClient(fakeApi.handle);
    final apiClient = ApiClient(
      baseUri: Uri.parse('http://api.example.test/'),
      tokenStore: tokenStore,
      httpClient: httpClient,
    );
    try {
      await tester.pumpWidget(
        _app(
          SessionScreen(
            apiClient: apiClient,
            tokenStore: tokenStore,
            onSignedOut: (_) {},
          ),
          locale: const Locale('ar'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('الجلسات'), findsOneWidget);
      expect(find.text('هذا الجهاز'), findsOneWidget);
      expect(
        Directionality.of(
          tester.element(find.byKey(const Key('session-list'))),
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

Future<void> _pumpAsyncUi(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
}

final _currentSession = StoredSessionToken(
  token: 'fixture-current-token',
  sessionId: 81,
  expiresAt: DateTime.utc(2030, 2, 3, 4, 5, 6),
  principalKind: SessionPrincipalKind.employee,
);

final class _SessionApiFake {
  _SessionApiFake({this.sessionsStatusCode = HttpStatus.ok});

  final int sessionsStatusCode;
  final calls = <({String method, String path, Map<String, dynamic> body})>[];
  final sessions = <Map<String, Object?>>[
    {
      'sessionId': 81,
      'deviceId': null,
      'createdAt': '2030-01-01T00:00:00Z',
      'expiresAt': '2030-02-03T04:05:06Z',
      'revokedAt': null,
    },
    {
      'sessionId': 82,
      'deviceId': 'Fixture tablet',
      'createdAt': '2030-01-02T00:00:00Z',
      'expiresAt': '2030-02-04T04:05:06Z',
      'revokedAt': null,
    },
  ];

  Future<FakeApiResponse> handle(
    String method,
    Uri uri,
    Map<String, String> headers,
    String bodyText,
  ) async {
    final body = bodyText.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(bodyText) as Map<String, dynamic>;
    calls.add((method: method, path: uri.path, body: body));
    if (headers[HttpHeaders.authorizationHeader.toLowerCase()] !=
        'Bearer ${_currentSession.token}') {
      return (
        statusCode: HttpStatus.unauthorized,
        body: {'error': 'unauthorized'},
      );
    }

    if (method == 'GET' && uri.path == '/api/sessions') {
      if (sessionsStatusCode != HttpStatus.ok) {
        return (
          statusCode: sessionsStatusCode,
          body: {'error': 'service_unavailable'},
        );
      }
      return (statusCode: HttpStatus.ok, body: {'sessions': sessions});
    }

    final match = RegExp(r'^/api/sessions/([0-9]+)/revoke$')
        .firstMatch(uri.path);
    if (method == 'POST' && match != null) {
      final sessionId = int.parse(match.group(1)!);
      sessions.removeWhere((session) => session['sessionId'] == sessionId);
      return (statusCode: HttpStatus.ok, body: {'revoked': true});
    }

    return (statusCode: HttpStatus.notFound, body: {'error': 'not_found'});
  }
}

final class _MemorySessionTokenStore implements SessionTokenStore {
  _MemorySessionTokenStore(this.value);

  StoredSessionToken? value;

  @override
  Future<StoredSessionToken?> read() async => value;

  @override
  Future<void> write(StoredSessionToken session) async => value = session;

  @override
  Future<void> clear() async => value = null;
}
