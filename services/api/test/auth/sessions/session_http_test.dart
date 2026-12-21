import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/accounts/employee_credentials_repository.dart';
import 'package:delivery_marketplace_api/accounts/eligibility/account_eligibility_policy.dart';
import 'package:delivery_marketplace_api/auth/otp/customer_otp_challenges.dart';
import 'package:delivery_marketplace_api/auth/otp/otp_service.dart';
import 'package:delivery_marketplace_api/auth/otp_transport/otp_transport.dart';
import 'package:delivery_marketplace_api/auth/password/password_hasher.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_policy.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_service.dart';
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
          status: 'test-eligible',
        );
        final otherCustomer = await accounts.createAccount(
          roleKey: 'customer',
          status: 'test-eligible',
        );
        final ineligibleCustomer = await accounts.createAccount(
          roleKey: 'customer',
          status: 'test-ineligible',
        );

        await _setPhoneNumber(connection, owner.accountId, '+15550000021');
        await _setPhoneNumber(
          connection,
          otherCustomer.accountId,
          '+15550000022',
        );
        await _setPhoneNumber(
          connection,
          ineligibleCustomer.accountId,
          '+15550000023',
        );

        var now = DateTime.utc(2030, 1, 2, 3, 4, 5);
        final otpTransport = _RecordingOtpTransport();
        final eligibilityPolicy = AccountEligibilityPolicy.fromEnvironment(
          const {'CUSTOMER_ELIGIBLE_STATUS_KEYS': 'test-eligible'},
        );
        final otpService = CustomerOtpService(
          challenges: CustomerOtpChallenges(
            connection: connection,
            hmacKey: utf8.encode(_otpHmacKey),
            eligibilityPolicy: eligibilityPolicy,
            now: () => now,
          ),
          transport: otpTransport,
          policy: OtpPolicy.fromEnvironment(const {
            'OTP_VALIDITY_SECONDS': '120',
            'OTP_MAX_ATTEMPTS': '3',
            'OTP_CODE_LENGTH': '6',
            'OTP_RESEND_WINDOW_SECONDS': '600',
            'OTP_RESEND_MAX_REQUESTS': '5',
          }),
          codeGenerator: _SequenceCodeGenerator([
            '123456',
            '234567',
            '345678',
            '456789',
            '567890',
            '678901',
          ]),
        );
        final sessions = SessionService(
          connection: secondConnection,
          policy: SessionPolicy.fromEnvironment(const {
            'SESSION_TTL_SECONDS': '60',
          }),
          customerEligibilityPolicy: eligibilityPolicy,
          employeeEligibilityPolicy: EmployeeAuthenticationPolicy.fromEnvironment(
            const {
              'EMPLOYEE_ELIGIBLE_STATUS_KEYS': 'test-staff-active',
              'STAFF_LOGIN_MAX_ATTEMPTS': '4',
              'STAFF_LOGIN_WINDOW_SECONDS': '900',
              'STAFF_LOGIN_RATE_LIMIT_KEY':
                  't024-test-staff-rate-key-at-least-32-bytes',
            },
          ),
          clock: () => now,
        );

        final employeeAuthenticationService = EmployeeAuthenticationService(
          credentials: EmployeeCredentialsRepository(secondConnection),
          passwordHasher: Argon2idPasswordHasher(),
          policy: EmployeeAuthenticationPolicy.fromEnvironment(const {
            'EMPLOYEE_ELIGIBLE_STATUS_KEYS': 'test-staff-active',
            'STAFF_LOGIN_MAX_ATTEMPTS': '4',
            'STAFF_LOGIN_WINDOW_SECONDS': '900',
            'STAFF_LOGIN_RATE_LIMIT_KEY':
                't024-test-staff-rate-key-at-least-32-bytes',
          }),
          sessions: sessions,
          clock: () => now,
        );

        server = await startApiServer(
          customerOtpService: otpService,
          sessionService: sessions,
          employeeAuthenticationService: employeeAuthenticationService,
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

        final sentBeforeIneligibleRequest = otpTransport.sentCodes.length;
        final ineligibleRequest = await _requestOtp(
          httpClient,
          baseUri,
          '+15550000023',
        );
        expect(ineligibleRequest.statusCode, HttpStatus.unauthorized);
        expect(ineligibleRequest.jsonBody, {'error': 'unauthorized'});
        final ineligibleResponse = jsonEncode(ineligibleRequest.jsonBody);
        expect(ineligibleResponse, isNot(contains('123456')));
        expect(ineligibleResponse, isNot(contains('code_hmac')));
        expect(otpTransport.sentCodes.length, sentBeforeIneligibleRequest);

        otpTransport.failOnCode = '234567';
        final transportFailure = await _requestOtp(
          httpClient,
          baseUri,
          '+15550000021',
        );
        expect(transportFailure.statusCode, HttpStatus.internalServerError);
        expect(transportFailure.jsonBody, {'error': 'internal_server_error'});
        final transportFailureText = jsonEncode(transportFailure.jsonBody);
        expect(transportFailureText, isNot(contains('234567')));
        expect(transportFailureText, isNot(contains('HMAC')));
        expect(otpTransport.sentCodes.length, sentBeforeIneligibleRequest);
        otpTransport.failOnCode = null;

        final ownerOtpRequest = await _requestOtp(
          httpClient,
          baseUri,
          '+15550000021',
        );
        expect(ownerOtpRequest.statusCode, HttpStatus.ok);
        final ownerOtpResponse = jsonEncode(ownerOtpRequest.jsonBody);
        expect(ownerOtpResponse, isNot(contains('234567')));
        expect(ownerOtpResponse, isNot(contains('code_hmac')));
        expect(ownerOtpResponse, isNot(contains('HMAC')));

        await _setAccountStatus(connection, owner.accountId, 'test-ineligible');
        final deniedVerification = await _verifyOtp(
          httpClient,
          baseUri,
          challengeId: ownerOtpRequest.jsonBody['challengeId'] as int,
          code: otpTransport.sentCodes.last,
          deviceId: 'owner-device',
        );
        expect(deniedVerification.statusCode, HttpStatus.unauthorized);
        expect(deniedVerification.jsonBody, {'error': 'unauthorized'});
        expect(
          jsonEncode(deniedVerification.jsonBody),
          isNot(contains(otpTransport.sentCodes.last)),
        );
        expect(
          jsonEncode(deniedVerification.jsonBody),
          isNot(contains('HMAC')),
        );
        final sessionsAfterDeniedVerification = await connection.execute(
          Sql.named('''
            SELECT COUNT(*)
            FROM account_sessions
            WHERE account_id = @account_id:int8
          '''),
          parameters: {'account_id': owner.accountId},
        );
        expect(sessionsAfterDeniedVerification.single[0], 0);

        await _setAccountStatus(connection, owner.accountId, 'test-eligible');
        final freshOwnerOtpRequest = await _requestOtp(
          httpClient,
          baseUri,
          '+15550000021',
        );
        expect(freshOwnerOtpRequest.statusCode, HttpStatus.ok);
        expect(
          jsonEncode(freshOwnerOtpRequest.jsonBody),
          isNot(contains(otpTransport.sentCodes.last)),
        );
        expect(
          jsonEncode(freshOwnerOtpRequest.jsonBody),
          isNot(contains('code_hmac')),
        );
        final ownerLogin = await _verifyOtp(
          httpClient,
          baseUri,
          challengeId: freshOwnerOtpRequest.jsonBody['challengeId'] as int,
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

        await _setAccountStatus(connection, owner.accountId, 'test-ineligible');
        final originalSessionCount = await _sessionCount(
          connection,
          owner.accountId,
        );
        final staleOtpSession = await sessions.createSession(
          customer: VerifiedCustomerPhone(
            accountId: owner.accountId,
            phoneNumber: '+15550000021',
          ),
          deviceId: 'stale-otp-device',
        );
        expect(staleOtpSession, isNull);
        expect(
          await _sessionCount(connection, owner.accountId),
          originalSessionCount,
          reason: 'An ineligible account must not receive another session.',
        );

        final deniedDirectRotation = await sessions.rotateSession(
          sessionId: ownerSessionId,
          accountId: owner.accountId,
          principalKind: SessionPrincipalKind.customer,
        );
        expect(deniedDirectRotation, isNull);
        expect(
          await _sessionCount(connection, owner.accountId),
          originalSessionCount,
          reason: 'A denied rotation must not insert a replacement session.',
        );

        final ineligibleMe = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/me',
          bearerToken: ownerToken,
        );
        expect(ineligibleMe.statusCode, HttpStatus.unauthorized);
        final ineligibleRotation = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/sessions/current/rotate',
          bearerToken: ownerToken,
        );
        expect(ineligibleRotation.statusCode, HttpStatus.unauthorized);
        expect(
          await _sessionCount(connection, owner.accountId),
          originalSessionCount,
        );

        await _setAccountStatus(connection, owner.accountId, 'test-eligible');
        final restoredOwnerAccess = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/me',
          bearerToken: ownerToken,
        );
        expect(restoredOwnerAccess.statusCode, HttpStatus.ok);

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

        final otherOtp = await _requestOtp(
          httpClient,
          baseUri,
          '+15550000022',
        );
        expect(otherOtp.statusCode, HttpStatus.ok);
        expect(
          jsonEncode(otherOtp.jsonBody),
          isNot(contains(otpTransport.sentCodes.last)),
        );
        expect(jsonEncode(otherOtp.jsonBody), isNot(contains('code_hmac')));
        final otherLogin = await _verifyOtp(
          httpClient,
          baseUri,
          challengeId: otherOtp.jsonBody['challengeId'] as int,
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

        final adminRoleRows = await connection.execute(
          Sql.named('SELECT role_id FROM roles WHERE role_key = @role_key'),
          parameters: {'role_key': 'admin'},
        );
        expect(adminRoleRows, hasLength(1));
        await connection.execute(
          Sql.named('''
            UPDATE accounts
            SET role_id = @role_id:int8
            WHERE account_id = @account_id:int8
          '''),
          parameters: {
            'role_id': adminRoleRows.single[0] as int,
            'account_id': otherCustomer.accountId,
          },
        );
        final roleChangedAccess = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/me',
          bearerToken: otherToken,
        );
        expect(roleChangedAccess.statusCode, HttpStatus.unauthorized);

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

        final expiryOtp = await _requestOtp(
          httpClient,
          baseUri,
          '+15550000021',
        );
        expect(expiryOtp.statusCode, HttpStatus.ok);
        expect(
          jsonEncode(expiryOtp.jsonBody),
          isNot(contains(otpTransport.sentCodes.last)),
        );
        final expiryLogin = await _verifyOtp(
          httpClient,
          baseUri,
          challengeId: expiryOtp.jsonBody['challengeId'] as int,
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

        // Employee authentication uses the production Argon2id hasher and the
        // same PostgreSQL-backed repository/session services as the HTTP route.
        const staffUsername = 'fixture.staff.exact';
        const staffPassword = 'test-only-staff-password-never-a-production-secret';
        final staffAccount = await accounts.createAccount(
          roleKey: 'admin',
          status: 'test-staff-active',
        );
        final staffHasher = Argon2idPasswordHasher();
        final staffPasswordHash = await staffHasher.hash(staffPassword);
        expect(staffPasswordHash, startsWith(r'\$argon2id\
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

Future<int> _sessionCount(Connection connection, int accountId) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT COUNT(*)
      FROM account_sessions
      WHERE account_id = @account_id:int8
    '''),
    parameters: {'account_id': accountId},
  );
  return rows.single[0] as int;
}

Future<void> _setAccountStatus(
  Connection connection,
  int accountId,
  String status,
) {
  return connection.execute(
    Sql.named('''
      UPDATE accounts
      SET status = @status:text
      WHERE account_id = @account_id:int8
    '''),
    parameters: {'status': status, 'account_id': accountId},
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

Future<_HttpResult> _requestOtp(
  HttpClient client,
  Uri baseUri,
  String phoneNumber,
) {
  return _send(
    client,
    baseUri,
    'POST',
    '/api/auth/request-otp',
    body: {'phoneNumber': phoneNumber},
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
  String? failOnCode;

  @override
  Future<void> sendCode({
    required String phoneNumber,
    required String code,
  }) async {
    if (code == failOnCode) {
      throw StateError('test-only delivery failure carrying $code');
    }
    sentCodes.add(code);
  }
}
));
        expect(staffPasswordHash, isNot(contains(staffPassword)));
        final credentials = EmployeeCredentialsRepository(connection);
        expect(
          await credentials.createForAccount(
            accountId: staffAccount.accountId,
            username: staffUsername,
            passwordHash: staffPasswordHash,
          ),
          isTrue,
        );

        final storedCredentialRows = await connection.execute(
          Sql.named('''
            SELECT username, password_hash
            FROM account_credentials
            WHERE account_id = @account_id:int8
          '''),
          parameters: {'account_id': staffAccount.accountId},
        );
        expect(storedCredentialRows, hasLength(1));
        expect(storedCredentialRows.single[0], staffUsername);
        expect(storedCredentialRows.single[1], staffPasswordHash);
        expect(storedCredentialRows.single[1], isNot(staffPassword));

        final staffLogin = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/auth/login',
          body: {
            'username': staffUsername,
            'password': staffPassword,
            // This untrusted field must never select the authenticated actor.
            'accountId': owner.accountId,
          },
        );
        expect(staffLogin.statusCode, HttpStatus.ok);
        final staffLoginText = jsonEncode(staffLogin.jsonBody);
        expect(staffLogin.jsonBody['accountId'], isNull);
        expect(staffLoginText, isNot(contains(staffPassword)));
        expect(staffLoginText, isNot(contains(staffPasswordHash)));
        final staffToken = staffLogin.jsonBody['token'] as String;
        final staffSessionId = staffLogin.jsonBody['sessionId'] as int;

        final employeeMe = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/admin/auth/me',
          bearerToken: staffToken,
        );
        expect(employeeMe.statusCode, HttpStatus.ok);
        expect(employeeMe.jsonBody['accountId'], staffAccount.accountId);
        expect(employeeMe.jsonBody['sessionId'], staffSessionId);

        final employeeCannotUseCustomerIdentity = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/me',
          bearerToken: staffToken,
        );
        expect(
          employeeCannotUseCustomerIdentity.statusCode,
          HttpStatus.unauthorized,
        );

        final employeeSessions = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/sessions',
          bearerToken: staffToken,
        );
        expect(employeeSessions.statusCode, HttpStatus.ok);
        final listedEmployeeSessionIds =
            (employeeSessions.jsonBody['sessions'] as List<dynamic>)
                .map((entry) => (entry as Map<String, dynamic>)['sessionId'])
                .toList();
        expect(listedEmployeeSessionIds, contains(staffSessionId));

        final wrongPassword = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/auth/login',
          body: {'username': staffUsername, 'password': 'wrong-test-password'},
        );
        final wrongUsername = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/auth/login',
          body: {'username': staffUsername.toLowerCase(), 'password': staffPassword},
        );
        expect(wrongPassword.statusCode, HttpStatus.unauthorized);
        expect(wrongUsername.statusCode, HttpStatus.unauthorized);
        expect(wrongPassword.jsonBody, {'error': 'unauthorized'});
        expect(wrongUsername.jsonBody, wrongPassword.jsonBody);
        for (final response in [wrongPassword, wrongUsername]) {
          final responseText = jsonEncode(response.jsonBody);
          expect(responseText, isNot(contains(staffPassword)));
          expect(responseText, isNot(contains(staffPasswordHash)));
          expect(responseText, isNot(contains(staffUsername)));
        }

        final ineligibleStaff = await accounts.createAccount(
          roleKey: 'supervisor',
          status: 'test-staff-ineligible',
        );
        final ineligibleHash = await staffHasher.hash('test-only-ineligible-password');
        expect(
          await credentials.createForAccount(
            accountId: ineligibleStaff.accountId,
            username: 'fixture.staff.ineligible',
            passwordHash: ineligibleHash,
          ),
          isTrue,
        );
        final ineligibleStaffLogin = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/auth/login',
          body: {
            'username': 'fixture.staff.ineligible',
            'password': 'test-only-ineligible-password',
          },
        );
        expect(ineligibleStaffLogin.statusCode, HttpStatus.unauthorized);
        expect(ineligibleStaffLogin.jsonBody, wrongPassword.jsonBody);
        expect(
          jsonEncode(ineligibleStaffLogin.jsonBody),
          isNot(contains(ineligibleHash)),
        );

        // A customer OTP session remains a customer principal after its role
        // changes, so it cannot reach the employee identity route.
        final changedCustomerToken = otherToken;
        final customerTokenOnAdminRoute = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/admin/auth/me',
          bearerToken: changedCustomerToken,
        );
        expect(
          customerTokenOnAdminRoute.statusCode,
          HttpStatus.unauthorized,
        );

        // The unapproved T027 account-management surface remains unavailable.
        final directSensitiveMutation = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/accounts/${owner.accountId}/status',
          bearerToken: staffToken,
          body: {'accountId': owner.accountId, 'status': 'test-staff-active'},
        );
        expect(directSensitiveMutation.statusCode, HttpStatus.notFound);
        expect(
          jsonEncode(directSensitiveMutation.jsonBody),
          isNot(contains(staffPasswordHash)),
        );

        final revokedEmployeeSession = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/sessions/$staffSessionId/revoke',
          bearerToken: staffToken,
        );
        expect(revokedEmployeeSession.statusCode, HttpStatus.ok);
        final revokedEmployeeMe = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/admin/auth/me',
          bearerToken: staffToken,
        );
        expect(revokedEmployeeMe.statusCode, HttpStatus.unauthorized);

        // Concurrent failures are bounded atomically and retain no raw
        // usernames; once the configured limit is reached even correct
        // credentials fail with the same generic response.
        const throttledUsername = 'fixture.staff.throttled';
        final throttledAccount = await accounts.createAccount(
          roleKey: 'admin',
          status: 'test-staff-active',
        );
        final throttledPassword = 'test-only-throttled-password';
        final throttledHash = await staffHasher.hash(throttledPassword);
        expect(
          await credentials.createForAccount(
            accountId: throttledAccount.accountId,
            username: throttledUsername,
            passwordHash: throttledHash,
          ),
          isTrue,
        );
        final concurrentFailures = await Future.wait(
          List.generate(
            5,
            (_) => _send(
              httpClient,
              baseUri,
              'POST',
              '/api/admin/auth/login',
              body: {'username': throttledUsername, 'password': 'wrong'},
            ),
          ),
        );
        expect(
          concurrentFailures.every(
            (response) =>
                response.statusCode == HttpStatus.unauthorized &&
                response.jsonBody == {'error': 'unauthorized'},
          ),
          isTrue,
        );
        final throttledSuccessAttempt = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/auth/login',
          body: {
            'username': throttledUsername,
            'password': throttledPassword,
          },
        );
        expect(throttledSuccessAttempt.statusCode, HttpStatus.unauthorized);
        expect(throttledSuccessAttempt.jsonBody, wrongPassword.jsonBody);

        final throttledUsernameDigest = Hmac(
          sha256,
          utf8.encode('t024-test-staff-rate-key-at-least-32-bytes'),
        ).convert(utf8.encode(throttledUsername)).toString();
        final hmacRows = await connection.execute(
          Sql.named('''
            SELECT username_hmac
            FROM staff_login_failures
            WHERE encode(username_hmac, 'hex') = @digest
          '''),
          parameters: {'digest': throttledUsernameDigest},
        );
        expect(hmacRows, hasLength(4));
        for (final row in hmacRows) {
          final storedDigest = List<int>.from(row[0] as List);
          expect(storedDigest, hasLength(32));
          expect(storedDigest, isNot(utf8.encode(throttledUsername)));
        }
        final credentialColumns = await connection.execute(
          Sql.named('''
            SELECT column_name
            FROM information_schema.columns
            WHERE table_schema = current_schema()
              AND table_name = 'staff_login_failures'
          '''),
        );
        expect(
          credentialColumns.map((row) => row[0] as String),
          containsAll(['username_hmac', 'attempted_at']),
        );
        expect(
          credentialColumns.map((row) => row[0] as String),
          isNot(contains('username')),
        );

        await _setAccountStatus(
          connection,
          staffAccount.accountId,
          'test-staff-ineligible',
        );
        final newlyIneligibleSession = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/admin/auth/me',
          bearerToken: staffToken,
        );
        expect(newlyIneligibleSession.statusCode, HttpStatus.unauthorized);
        await _setAccountStatus(
          connection,
          staffAccount.accountId,
          'test-staff-active',
        );

        final expiryLogin = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/auth/login',
          body: {'username': staffUsername, 'password': staffPassword},
        );
        expect(expiryLogin.statusCode, HttpStatus.ok);
        final expiryStaffToken = expiryLogin.jsonBody['token'] as String;
        final staffExpiresAt = DateTime.parse(
          expiryLogin.jsonBody['expiresAt'] as String,
        );
        now = staffExpiresAt;
        final expiredEmployeeMe = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/admin/auth/me',
          bearerToken: expiryStaffToken,
        );
        expect(expiredEmployeeMe.statusCode, HttpStatus.unauthorized);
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

Future<int> _sessionCount(Connection connection, int accountId) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT COUNT(*)
      FROM account_sessions
      WHERE account_id = @account_id:int8
    '''),
    parameters: {'account_id': accountId},
  );
  return rows.single[0] as int;
}

Future<void> _setAccountStatus(
  Connection connection,
  int accountId,
  String status,
) {
  return connection.execute(
    Sql.named('''
      UPDATE accounts
      SET status = @status:text
      WHERE account_id = @account_id:int8
    '''),
    parameters: {'status': status, 'account_id': accountId},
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

Future<_HttpResult> _requestOtp(
  HttpClient client,
  Uri baseUri,
  String phoneNumber,
) {
  return _send(
    client,
    baseUri,
    'POST',
    '/api/auth/request-otp',
    body: {'phoneNumber': phoneNumber},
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
  String? failOnCode;

  @override
  Future<void> sendCode({
    required String phoneNumber,
    required String code,
  }) async {
    if (code == failOnCode) {
      throw StateError('test-only delivery failure carrying $code');
    }
    sentCodes.add(code);
  }
}
