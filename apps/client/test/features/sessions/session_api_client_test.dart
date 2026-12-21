import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../local_test_http_client.dart';

void main() {
  test(
    'calls session list and revoke endpoints with the stored bearer token',
    () async {
      final fixture = await _SessionApiFixture.start();
      final tokenStore = _MemorySessionTokenStore(_session());
      final httpClient = createLocalTestHttpClient();
      final apiClient = ApiClient(
        baseUri: Uri.parse('http://127.0.0.1:${fixture.server.port}/'),
        tokenStore: tokenStore,
        httpClient: httpClient,
      );
      try {
        final listed = await apiClient.getJson(
          '/api/sessions',
          authenticated: true,
        );
        expect(listed['sessions'], hasLength(2));

        final remoteRevocation = await apiClient.postJson(
          '/api/sessions/82/revoke',
          const {},
          authenticated: true,
        );
        final currentRevocation = await apiClient.postJson(
          '/api/sessions/81/revoke',
          const {},
          authenticated: true,
        );

        expect(remoteRevocation['revoked'], isTrue);
        expect(currentRevocation['revoked'], isTrue);
        expect(fixture.calls.map((call) => '${call.method} ${call.path}'), [
          'GET /api/sessions',
          'POST /api/sessions/82/revoke',
          'POST /api/sessions/81/revoke',
        ]);
        expect(
          fixture.calls.map((call) => call.authorization),
          everyElement('Bearer fixture-current-token'),
        );
        expect(tokenStore.value, isNotNull);
      } finally {
        apiClient.close(force: true);
        httpClient.close(force: true);
        await fixture.close();
      }
    },
  );

  test(
    'rejects expired local sessions without making an HTTP request',
    () async {
      final fixture = await _SessionApiFixture.start();
      final tokenStore = _MemorySessionTokenStore(
        _session(expiresAt: DateTime.utc(2020, 1, 1)),
      );
      final httpClient = createLocalTestHttpClient();
      final apiClient = ApiClient(
        baseUri: Uri.parse('http://127.0.0.1:${fixture.server.port}/'),
        tokenStore: tokenStore,
        httpClient: httpClient,
      );
      try {
        await expectLater(
          apiClient.getJson('/api/sessions', authenticated: true),
          throwsA(isA<SessionRequiredException>()),
        );

        expect(tokenStore.value, isNull);
        expect(fixture.calls, isEmpty);
      } finally {
        apiClient.close(force: true);
        httpClient.close(force: true);
        await fixture.close();
      }
    },
  );

  test('surfaces server-side unauthorized session responses', () async {
    final fixture = await _SessionApiFixture.start(
      sessionsStatusCode: HttpStatus.unauthorized,
    );
    final tokenStore = _MemorySessionTokenStore(_session());
    final httpClient = createLocalTestHttpClient();
    final apiClient = ApiClient(
      baseUri: Uri.parse('http://127.0.0.1:${fixture.server.port}/'),
      tokenStore: tokenStore,
      httpClient: httpClient,
    );
    try {
      await expectLater(
        apiClient.getJson('/api/sessions', authenticated: true),
        throwsA(
          isA<ApiClientException>()
              .having((error) => error.statusCode, 'statusCode', 401)
              .having((error) => error.code, 'code', 'unauthorized'),
        ),
      );
      expect(fixture.calls.single.path, '/api/sessions');
      expect(tokenStore.value, isNotNull);
    } finally {
      apiClient.close(force: true);
      httpClient.close(force: true);
      await fixture.close();
    }
  });
}

StoredSessionToken _session({DateTime? expiresAt}) => StoredSessionToken(
  token: 'fixture-current-token',
  sessionId: 81,
  expiresAt: expiresAt ?? DateTime.utc(2030, 2, 3, 4, 5, 6),
  principalKind: SessionPrincipalKind.employee,
);

final class _SessionApiFixture {
  _SessionApiFixture._(this.server, this.sessionsStatusCode);

  final HttpServer server;
  final int sessionsStatusCode;
  final calls = <_SessionCall>[];

  static Future<_SessionApiFixture> start({
    int sessionsStatusCode = HttpStatus.ok,
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final fixture = _SessionApiFixture._(server, sessionsStatusCode);
    server.listen((request) => unawaited(fixture._handle(request)));
    return fixture;
  }

  Future<void> _handle(HttpRequest request) async {
    await utf8.decoder.bind(request).join();
    calls.add(
      _SessionCall(
        request.method,
        request.uri.path,
        request.headers.value(HttpHeaders.authorizationHeader),
      ),
    );

    if (request.headers.value(HttpHeaders.authorizationHeader) !=
        'Bearer fixture-current-token') {
      await _json(request.response, HttpStatus.unauthorized, {
        'error': 'unauthorized',
      });
      return;
    }
    if (request.method == 'GET' && request.uri.path == '/api/sessions') {
      if (sessionsStatusCode != HttpStatus.ok) {
        await _json(request.response, sessionsStatusCode, {
          'error': 'unauthorized',
        });
        return;
      }
      await _json(request.response, HttpStatus.ok, {
        'sessions': [
          {'sessionId': 81, 'deviceId': null},
          {'sessionId': 82, 'deviceId': 'Fixture tablet'},
        ],
      });
      return;
    }
    if (request.method == 'POST' &&
        RegExp(r'^/api/sessions/[0-9]+/revoke$').hasMatch(request.uri.path)) {
      await _json(request.response, HttpStatus.ok, {'revoked': true});
      return;
    }
    await _json(request.response, HttpStatus.notFound, {'error': 'not_found'});
  }

  Future<void> _json(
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

final class _SessionCall {
  const _SessionCall(this.method, this.path, this.authorization);

  final String method;
  final String path;
  final String? authorization;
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
