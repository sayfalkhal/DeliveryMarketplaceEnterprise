import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/auth/auth_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../local_test_http_client.dart';

void main() {
  late _AuthApiFixture fixture;
  late _MemorySessionTokenStore tokenStore;
  late HttpClient httpClient;
  late ApiClient apiClient;
  late AuthService authService;

  setUp(() async {
    fixture = await _AuthApiFixture.start();
    tokenStore = _MemorySessionTokenStore();
    httpClient = createLocalTestHttpClient();
    apiClient = ApiClient(
      baseUri: Uri.parse('http://127.0.0.1:${fixture.server.port}/'),
      tokenStore: tokenStore,
      httpClient: httpClient,
    );
    authService = AuthService(apiClient: apiClient, tokenStore: tokenStore);
  });

  tearDown(() async {
    apiClient.close(force: true);
    httpClient.close(force: true);
    await fixture.close();
  });

  test('requests a customer OTP challenge without storing a session', () async {
    final challenge = await authService.requestCustomerOtp('+15550001001');

    expect(challenge.challengeId, 41);
    expect(challenge.expiresAt, DateTime.utc(2030, 1, 2, 3, 4, 5));
    expect(fixture.calls.single.path, '/api/auth/request-otp');
    expect(fixture.calls.single.body, {'phoneNumber': '+15550001001'});
    expect(tokenStore.writes, isEmpty);
  });

  test(
    'rejects an incorrect customer OTP and stores only successful sessions',
    () async {
      await expectLater(
        authService.verifyCustomerOtp(challengeId: 41, code: '000000'),
        throwsA(
          isA<ApiClientException>()
              .having((error) => error.statusCode, 'statusCode', 401)
              .having((error) => error.code, 'code', 'unauthorized'),
        ),
      );
      expect(tokenStore.writes, isEmpty);

      final session = await authService.verifyCustomerOtp(
        challengeId: 41,
        code: '654321',
      );

      expect(fixture.calls[0].path, '/api/auth/verify');
      expect(fixture.calls[0].body, {'challengeId': 41, 'code': '000000'});
      expect(fixture.calls[1].body, {'challengeId': 41, 'code': '654321'});
      expect(session.principalKind, SessionPrincipalKind.customer);
      expect(session.sessionId, 72);
      expect(tokenStore.value, same(session));
      expect(tokenStore.writes, [same(session)]);
    },
  );

  test(
    'accepts employee credentials and rejects incorrect credentials',
    () async {
      await expectLater(
        authService.loginEmployee(
          username: 'fixture.employee',
          password: 'fixture-wrong-password',
        ),
        throwsA(
          isA<ApiClientException>()
              .having((error) => error.statusCode, 'statusCode', 401)
              .having((error) => error.code, 'code', 'unauthorized'),
        ),
      );
      expect(tokenStore.writes, isEmpty);

      final session = await authService.loginEmployee(
        username: 'fixture.employee',
        password: 'fixture-test-password',
      );

      expect(fixture.calls[0].path, '/api/admin/auth/login');
      expect(fixture.calls[0].body, {
        'username': 'fixture.employee',
        'password': 'fixture-wrong-password',
      });
      expect(fixture.calls[1].body, {
        'username': 'fixture.employee',
        'password': 'fixture-test-password',
      });
      expect(session.principalKind, SessionPrincipalKind.employee);
      expect(session.sessionId, 73);
      expect(tokenStore.value, same(session));
      expect(tokenStore.writes, [same(session)]);
    },
  );
}

final class _AuthApiFixture {
  _AuthApiFixture._(this.server);

  final HttpServer server;
  final calls = <_RecordedCall>[];

  static Future<_AuthApiFixture> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final fixture = _AuthApiFixture._(server);
    server.listen((request) => unawaited(fixture._handle(request)));
    return fixture;
  }

  Future<void> _handle(HttpRequest request) async {
    final bodyText = await utf8.decoder.bind(request).join();
    final body = jsonDecode(bodyText) as Map<String, dynamic>;
    calls.add(_RecordedCall(request.uri.path, body));

    if (request.uri.path == '/api/auth/request-otp') {
      await _json(request.response, HttpStatus.ok, {
        'challengeId': 41,
        'expiresAt': '2030-01-02T03:04:05Z',
      });
      return;
    }

    if (request.uri.path == '/api/auth/verify') {
      if (body['code'] != '654321') {
        await _json(request.response, HttpStatus.unauthorized, {
          'error': 'unauthorized',
        });
        return;
      }
      await _session(request.response, 'fixture-customer-token', 72);
      return;
    }

    if (request.uri.path == '/api/admin/auth/login') {
      if (body['username'] != 'fixture.employee' ||
          body['password'] != 'fixture-test-password') {
        await _json(request.response, HttpStatus.unauthorized, {
          'error': 'unauthorized',
        });
        return;
      }
      await _session(request.response, 'fixture-employee-token', 73);
      return;
    }

    await _json(request.response, HttpStatus.notFound, {'error': 'not_found'});
  }

  Future<void> _session(HttpResponse response, String token, int sessionId) =>
      _json(response, HttpStatus.ok, {
        'token': token,
        'sessionId': sessionId,
        'expiresAt': '2030-02-03T04:05:06Z',
      });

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

final class _RecordedCall {
  const _RecordedCall(this.path, this.body);

  final String path;
  final Map<String, dynamic> body;
}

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
  Future<void> clear() async {
    value = null;
  }
}
