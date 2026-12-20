import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/auth/otp/customer_otp_challenges.dart';
import 'package:delivery_marketplace_api/auth/otp/otp_service.dart';
import 'package:delivery_marketplace_api/auth/otp_transport/otp_transport.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_policy.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/server.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _otpHmacKey = 't024-test-only-otp-hmac-key-at-least-32-bytes';

void main() {
  group('Session policy', () {
    test('SESSION_TTL_SECONDS is required, positive, and has no default', () {
      expect(
        () => SessionPolicy.fromEnvironment(const {}),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => SessionPolicy.fromEnvironment(const {
          'SESSION_TTL_SECONDS': 'invalid',
        }),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => SessionPolicy.fromEnvironment(const {
          'SESSION_TTL_SECONDS': '0',
        }),
        throwsA(isA<FormatException>()),
      );
      expect(
        SessionPolicy.fromEnvironment(const {
          'SESSION_TTL_SECONDS': '60',
        }).ttl,
        const Duration(seconds: 60),
      );
    });
  });

  test(
    'HTTP authentication, rotation, listing, expiry, and revocation',
    () async {
      final settings = _connectionSettings(Platform.environment);
      final connection = await _connectOrFail(settings);
      Connection? secondConnection;
      HttpServer? server;
      HttpClient? httpClient;

      final schema =
          't024_sessions_${pid}_${DateTime.now().microsecondsSinceEpoch}';
      var schemaCreated = false;

      try {
        await connection.execute('CREATE SCHEMA "$schema"');
        schemaCreated = true;
        await connection.execute('SET search_path TO "$schema"');

        secondConnection = await _connectOrFail(settings);
        await secondConnection.execute('SET search_path TO "$schema"');

        await applyMigrations(
          connection: connection,
          migrationsDirectory: Directory('lib/database/migrations'),
        );

        final accounts = AccountRepository(connection);
        final owner = await accounts.createAccount(
          roleKey: 'customer',
          status: 'active',
        );
        final otherCustomer = await accounts.createAccount(
          roleKey: 'customer',
          status: 'active',
        );

        await _setPhoneNumber(connection, owner.accountId, '+15550000021');
        await _setPhoneNumber(
          connection,
          otherCustomer.accountId,
          '+15550000022',
        );

        var now = DateTime.utc(2030, 1, 2, 3, 4, 5);
        final otpTransport = _RecordingOtpTransport();
        final otpService = CustomerOtpService(
          challenges: CustomerOtpChallenges(
            connection: connection,
            hmacKey: utf8.encode(_otpHmacKey),
            now: () => now,
          ),
          transport: otpTransport,
          policy: OtpPolicy.fromEnvironment(const {
            'OTP_VALIDITY_SECONDS': '120',
            'OTP_MAX_ATTEMPTS': '3',
            'OTP_CODE_LENGTH': '6',
          }),
          codeGenerator: _SequenceCodeGenerator([
            '123456',
            '234567',
            '345678',
          ]),
        );
        final sessions = SessionService(
          connection: secondConnection,
          policy: SessionPolicy.fromEnvironment(const {
            'SESSION_TTL_SECONDS': '60',
          }),
          clock: () => now,
        );

        server = await startApiServer(
          customerOtpService: otpService,
          sessionService: sessions,
          port: 0,
          address: InternetAddress.loopbackIPv4,
        );
        httpClient = HttpClient();
        final baseUri = Uri(
          scheme: 'http',
          host: server.address.address,
          port: server.port,
        );

        final noBearer = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/me',
          deviceId: 'device-without-bearer',
        );
        expect(noBearer.statusCode, HttpStatus.unauthorized);

        final ownerOtp = await otpService.request(phoneNumber: '+15550000021');
        expect(ownerOtp, isNotNull);
        final ownerLogin = await _verifyOtp(
          httpClient,
          baseUri,
          challengeId: ownerOtp!.challengeId,
          code: otpTransport.sentCodes.last,
          deviceId: 'owner-device',
        );
        expect(ownerLogin.statusCode, HttpStatus.ok);

        var ownerToken = ownerLogin.jsonBody['token'] as String;
        var ownerSessionId = ownerLogin.jsonBody['sessionId'] as int;

        final tokenHashRows = await connection.execute(
          Sql.named('''
            SELECT token_hash
            FROM account_sessions
            WHERE session_id = @session_id:int8
          '''),
          parameters: {'session_id': ownerSessionId},
        );
        expect(tokenHashRows, hasLength(1));
        expect(
          List<int>.from(tokenHashRows.single[0] as List),
          sha256.convert(utf8.encode(ownerToken)).bytes,
        );

        final ownerMe = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/me',
          bearerToken: ownerToken,
        );
        expect(ownerMe.statusCode, HttpStatus.ok);
        expect(ownerMe.jsonBody['accountId'], owner.accountId);
        expect(ownerMe.jsonBody['sessionId'], ownerSessionId);

        final changedDeviceMetadata = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/me',
          bearerToken: ownerToken,
          deviceId: 'other-device-metadata',
        );
        expect(changedDeviceMetadata.statusCode, HttpStatus.ok);

        final initialRotate = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/sessions/current/rotate',
          bearerToken: ownerToken,
        );
        expect(initialRotate.statusCode, HttpStatus.ok);
        final rotatedToken = initialRotate.jsonBody['token'] as String;
        final rotatedSessionId = initialRotate.jsonBody['sessionId'] as int;
        expect(rotatedToken, isNot(ownerToken));
        expect(rotatedSessionId, isNot(ownerSessionId));

        final oldTokenAfterRotation = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/me',
          bearerToken: ownerToken,
        );
        expect(oldTokenAfterRotation.statusCode, HttpStatus.unauthorized);

        ownerToken = rotatedToken;
        ownerSessionId = rotatedSessionId;
        final rotatedTokenWorks = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/me',
          bearerToken: ownerToken,
        );
        expect(rotatedTokenWorks.statusCode, HttpStatus.ok);
        expect(rotatedTokenWorks.jsonBody['sessionId'], ownerSessionId);

        final ownerSessions = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/sessions',
          bearerToken: ownerToken,
        );
        expect(ownerSessions.statusCode, HttpStatus.ok);
        final listedOwnerSessions =
            ownerSessions.jsonBody['sessions'] as List<dynamic>;
        expect(
          listedOwnerSessions.map(
            (entry) => (entry as Map<String, dynamic>)['sessionId'],
          ),
          contains(ownerSessionId),
        );

        final otherOtp = await otpService.request(phoneNumber: '+15550000022');
        expect(otherOtp, isNotNull);
        final otherLogin = await _verifyOtp(
          httpClient,
          baseUri,
          challengeId: otherOtp!.challengeId,
          code: otpTransport.sentCodes.last,
        );
        expect(otherLogin.statusCode, HttpStatus.ok);
        final otherToken = otherLogin.jsonBody['token'] as String;

        final otherSessions = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/sessions',
          bearerToken: otherToken,
        );
        expect(otherSessions.statusCode, HttpStatus.ok);
        final listedOtherSessions =
            otherSessions.jsonBody['sessions'] as List<dynamic>;
        expect(
          listedOtherSessions.map(
            (entry) => (entry as Map<String, dynamic>)['sessionId'],
          ),
          isNot(contains(ownerSessionId)),
        );

        final crossAccountRevoke = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/sessions/$ownerSessionId/revoke',
          bearerToken: otherToken,
        );
        expect(crossAccountRevoke.statusCode, HttpStatus.forbidden);

        final ownerRevoke = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/sessions/$ownerSessionId/revoke',
          bearerToken: ownerToken,
        );
        expect(ownerRevoke.statusCode, HttpStatus.ok);
        expect(ownerRevoke.jsonBody['revoked'], isTrue);

        final revokedTokenUse = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/me',
          bearerToken: ownerToken,
        );
        expect(revokedTokenUse.statusCode, HttpStatus.unauthorized);

        final expiryOtp = await otpService.request(
          phoneNumber: '+15550000021',
        );
        expect(expiryOtp, isNotNull);
        final expiryLogin = await _verifyOtp(
          httpClient,
          baseUri,
          challengeId: expiryOtp!.challengeId,
          code: otpTransport.sentCodes.last,
        );
        expect(expiryLogin.statusCode, HttpStatus.ok);
        final expiryToken = expiryLogin.jsonBody['token'] as String;
        final expiryAt = DateTime.parse(
          expiryLogin.jsonBody['expiresAt'] as String,
        );

        now = expiryAt;
        final expiredTokenUse = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/me',
          bearerToken: expiryToken,
        );
        expect(expiredTokenUse.statusCode, HttpStatus.unauthorized);

        final expiredTokenRotation = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/sessions/current/rotate',
          bearerToken: expiryToken,
        );
        expect(expiredTokenRotation.statusCode, HttpStatus.unauthorized);
      } finally {
        httpClient?.close(force: true);
        await server?.close(force: true);
        try {
          if (schemaCreated) {
            await connection.execute('DROP SCHEMA "$schema" CASCADE');
          }
        } finally {
          await closePostgresConnection(connection);
          if (secondConnection != null) {
            await closePostgresConnection(secondConnection);
          }
        }
      }
    },
  );
}

Future<void> _setPhoneNumber(
  Connection connection,
  int accountId,
  String phoneNumber,
) async {
  await connection.execute(
    Sql.named('''
      UPDATE accounts
      SET phone_number = @phone_number:text
      WHERE account_id = @account_id:int8
    '''),
    parameters: {
      'phone_number': phoneNumber,
      'account_id': accountId,
    },
  );
}

Future<_HttpResult> _verifyOtp(
  HttpClient client,
  Uri baseUri, {
  required int challengeId,
  required String code,
  String? deviceId,
}) {
  return _send(
    client,
    baseUri,
    'POST',
    '/api/auth/verify',
    deviceId: deviceId,
    body: {'challengeId': challengeId, 'code': code},
  );
}

Future<_HttpResult> _send(
  HttpClient client,
  Uri baseUri,
  String method,
  String path, {
  String? bearerToken,
  String? deviceId,
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(method, baseUri.resolve(path));
  if (bearerToken != null) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearerToken');
  }
  if (deviceId != null) {
    request.headers.set('X-Device-Id', deviceId);
  }
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }

  final response = await request.close();
  final responseText = await utf8.decoder.bind(response).join();
  final decoded = jsonDecode(responseText);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Expected a JSON object response.');
  }

  return _HttpResult(response.statusCode, decoded);
}

_ConnectionSettings _connectionSettings(Map<String, String> environment) {
  const requiredNames = ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD'];
  final missingNames = requiredNames.where((name) {
    final value = environment[name];
    return value == null || value.trim().isEmpty;
  });
  if (missingNames.isNotEmpty) {
    throw FormatException(
      'Missing required PostgreSQL settings: ${missingNames.join(', ')}.',
    );
  }

  final rawPort = environment['PGPORT'];
  final port = rawPort == null ? 5432 : int.tryParse(rawPort);
  if (port == null || port < 1 || port > 65535) {
    throw const FormatException('PGPORT must be an integer from 1 to 65535.');
  }

  final sslMode = switch (environment['PGSSLMODE']) {
    null || 'require' => SslMode.require,
    'disable' => SslMode.disable,
    _ => throw const FormatException('PGSSLMODE must be require or disable.'),
  };

  return _ConnectionSettings(
    host: environment['PGHOST']!.trim(),
    port: port,
    database: environment['PGDATABASE']!.trim(),
    username: environment['PGUSER']!.trim(),
    password: environment['PGPASSWORD']!,
    sslMode: sslMode,
  );
}

Future<Connection> _connectOrFail(_ConnectionSettings settings) async {
  try {
    return await openPostgresConnection(
      host: settings.host,
      port: settings.port,
      database: settings.database,
      username: settings.username,
      password: settings.password,
      sslMode: settings.sslMode,
    );
  } catch (_) {
    throw StateError('PostgreSQL connection failed; verify PG* settings.');
  }
}

class _ConnectionSettings {
  const _ConnectionSettings({
    required this.host,
    required this.port,
    required this.database,
    required this.username,
    required this.password,
    required this.sslMode,
  });

  final String host;
  final int port;
  final String database;
  final String username;
  final String password;
  final SslMode sslMode;
}

final class _HttpResult {
  const _HttpResult(this.statusCode, this.jsonBody);

  final int statusCode;
  final Map<String, dynamic> jsonBody;
}

final class _SequenceCodeGenerator implements OtpCodeGenerator {
  _SequenceCodeGenerator(this._codes);

  final List<String> _codes;
  var _nextIndex = 0;

  @override
  String generate({required int length}) {
    if (_nextIndex >= _codes.length) {
      throw StateError('Test OTP code sequence was exhausted.');
    }
    final code = _codes[_nextIndex++];
    if (code.length != length) {
      throw StateError('Test OTP code has an unexpected length.');
    }
    return code;
  }
}

final class _RecordingOtpTransport implements OtpTransport {
  final List<String> sentCodes = [];

  @override
  Future<void> sendCode({
    required String phoneNumber,
    required String code,
  }) async {
    sentCodes.add(code);
  }
}
