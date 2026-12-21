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
import 'package:delivery_marketplace_api/auth/sessions/session_policy.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_policy.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/server.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _otpHmacKey = 't024-test-only-otp-hmac-key-at-least-32-bytes';
const _staffRateKey = 't024-test-staff-rate-key-at-least-32-bytes';

void main() {
  test(
    'real employee HTTP auth keeps customer identity separate and rate limits',
    () async {
      final settings = _connectionSettings(Platform.environment);
      final connection = await _connectOrFail(settings);
      Connection? serviceConnection;
      Connection? parallelConnection;
      HttpServer? server;
      HttpServer? parallelServer;
      HttpClient? client;
      final schema =
          't024_staff_' + pid.toString() + '_' + DateTime.now().microsecondsSinceEpoch.toString();
      var schemaCreated = false;

      try {
        await connection.execute('CREATE SCHEMA "$schema"');
        schemaCreated = true;
        await connection.execute('SET search_path TO "$schema"');

        serviceConnection = await _connectOrFail(settings);
        await serviceConnection.execute('SET search_path TO "$schema"');
        await applyMigrations(
          connection: connection,
          migrationsDirectory: Directory('lib/database/migrations'),
        );

        final accounts = AccountRepository(connection);
        final employee = await accounts.createAccount(
          roleKey: 'admin',
          status: 'test-staff-active',
        );
        final ineligibleEmployee = await accounts.createAccount(
          roleKey: 'supervisor',
          status: 'test-staff-ineligible',
        );
        final customer = await accounts.createAccount(
          roleKey: 'customer',
          status: 'test-customer-active',
        );
        await connection.execute(
          Sql.named('''
            UPDATE accounts
            SET phone_number = @phone_number:text
            WHERE account_id = @account_id:int8
          '''),
          parameters: {
            'phone_number': '+15559990001',
            'account_id': customer.accountId,
          },
        );

        var now = DateTime.utc(2031, 2, 3, 4, 5, 6);
        final customerEligibility = AccountEligibilityPolicy.fromEnvironment(
          const {'CUSTOMER_ELIGIBLE_STATUS_KEYS': 'test-customer-active'},
        );
        final employeePolicy = EmployeeAuthenticationPolicy.fromEnvironment(
          const {
            'EMPLOYEE_ELIGIBLE_STATUS_KEYS': 'test-staff-active',
            'STAFF_LOGIN_MAX_ATTEMPTS': '4',
            'STAFF_LOGIN_WINDOW_SECONDS': '900',
            'STAFF_LOGIN_RATE_LIMIT_KEY': _staffRateKey,
          },
        );
        final sessions = SessionService(
          connection: serviceConnection,
          policy: SessionPolicy.fromEnvironment(const {
            'SESSION_TTL_SECONDS': '60',
          }),
          customerEligibilityPolicy: customerEligibility,
          employeeEligibilityPolicy: employeePolicy,
          clock: () => now,
        );
        final hasher = Argon2idPasswordHasher();
        const staffPassword = 'test-only-employee-password';
        const staffUsername = 'Fixture.Employee.Exact';
        final staffHash = await hasher.hash(staffPassword);
        expect(staffHash.startsWith(String.fromCharCode(36) + 'argon2id' + String.fromCharCode(36)), isTrue);
        expect(staffHash, isNot(contains(staffPassword)));

        final credentials = EmployeeCredentialsRepository(connection);
        expect(
          await credentials.createForAccount(
            accountId: employee.accountId,
            username: staffUsername,
            passwordHash: staffHash,
          ),
          isTrue,
        );
        final ineligiblePassword = 'test-only-ineligible-password';
        final ineligibleHash = await hasher.hash(ineligiblePassword);
        expect(
          await credentials.createForAccount(
            accountId: ineligibleEmployee.accountId,
            username: 'fixture.employee.ineligible',
            passwordHash: ineligibleHash,
          ),
          isTrue,
        );

        final otpTransport = _RecordingOtpTransport();
        final customerOtpService = CustomerOtpService(
          challenges: CustomerOtpChallenges(
            connection: connection,
            hmacKey: utf8.encode(_otpHmacKey),
            eligibilityPolicy: customerEligibility,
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
          codeGenerator: _SingleCodeGenerator('123456'),
        );
        final employeeAuthenticationService = EmployeeAuthenticationService(
          credentials: EmployeeCredentialsRepository(serviceConnection),
          passwordHasher: hasher,
          policy: employeePolicy,
          sessions: sessions,
          clock: () => now,
        );

        server = await startApiServer(
          customerOtpService: customerOtpService,
          sessionService: sessions,
          employeeAuthenticationService: employeeAuthenticationService,
          port: 0,
          address: InternetAddress.loopbackIPv4,
        );

        // A second server uses a separate PostgreSQL connection so concurrent
        // rate-limit requests exercise database reservation/locking in parallel.
        parallelConnection = await _connectOrFail(settings);
        await parallelConnection.execute('SET search_path TO "$schema"');
        final parallelSessions = SessionService(
          connection: parallelConnection,
          policy: SessionPolicy.fromEnvironment(const {
            'SESSION_TTL_SECONDS': '60',
          }),
          customerEligibilityPolicy: customerEligibility,
          employeeEligibilityPolicy: employeePolicy,
          clock: () => now,
        );
        final parallelEmployeeAuthentication =
            EmployeeAuthenticationService(
              credentials: EmployeeCredentialsRepository(parallelConnection),
              passwordHasher: hasher,
              policy: employeePolicy,
              sessions: parallelSessions,
              clock: () => now,
            );
        parallelServer = await startApiServer(
          customerOtpService: customerOtpService,
          sessionService: parallelSessions,
          employeeAuthenticationService: parallelEmployeeAuthentication,
          port: 0,
          address: InternetAddress.loopbackIPv4,
        );

        final httpClient = HttpClient();
        client = httpClient;
        final baseUri = Uri(
          scheme: 'http',
          host: server.address.address,
          port: server.port,
        );
        final parallelBaseUri = Uri(
          scheme: 'http',
          host: parallelServer.address.address,
          port: parallelServer.port,
        );

        final employeeLogin = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/auth/login',
          body: {
            'username': staffUsername,
            'password': staffPassword,
            // An untrusted body accountId must not select the session actor.
            'accountId': customer.accountId,
          },
        );
        expect(employeeLogin.statusCode, HttpStatus.ok);
        final employeeResponseText = jsonEncode(employeeLogin.jsonBody);
        expect(employeeLogin.jsonBody['accountId'], isNull);
        expect(employeeResponseText, isNot(contains(staffPassword)));
        expect(employeeResponseText, isNot(contains(staffHash)));
        final employeeToken = employeeLogin.jsonBody['token'] as String;
        final employeeSessionId = employeeLogin.jsonBody['sessionId'] as int;

        final adminIdentity = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/admin/auth/me',
          bearerToken: employeeToken,
        );
        expect(adminIdentity.statusCode, HttpStatus.ok);
        expect(adminIdentity.jsonBody['accountId'], employee.accountId);
        expect(adminIdentity.jsonBody['sessionId'], employeeSessionId);

        final employeeOnCustomerIdentity = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/me',
          bearerToken: employeeToken,
        );
        expect(employeeOnCustomerIdentity.statusCode, HttpStatus.unauthorized);

        final employeeSessions = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/sessions',
          bearerToken: employeeToken,
        );
        expect(employeeSessions.statusCode, HttpStatus.ok);
        expect(
          (employeeSessions.jsonBody['sessions'] as List<dynamic>).map(
            (item) => (item as Map<String, dynamic>)['sessionId'],
          ),
          contains(employeeSessionId),
        );

        final wrongPassword = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/auth/login',
          body: {'username': staffUsername, 'password': 'wrong-test-password'},
        );
        final wrongCaseUsername = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/auth/login',
          body: {
            'username': staffUsername.toLowerCase(),
            'password': staffPassword,
          },
        );
        expect(wrongPassword.statusCode, HttpStatus.unauthorized);
        expect(wrongCaseUsername.statusCode, HttpStatus.unauthorized);
        expect(wrongPassword.jsonBody, {'error': 'unauthorized'});
        expect(wrongCaseUsername.jsonBody, wrongPassword.jsonBody);
        for (final response in [wrongPassword, wrongCaseUsername]) {
          final responseText = jsonEncode(response.jsonBody);
          expect(responseText, isNot(contains(staffUsername)));
          expect(responseText, isNot(contains(staffPassword)));
          expect(responseText, isNot(contains(staffHash)));
        }

        final ineligibleLogin = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/auth/login',
          body: {
            'username': 'fixture.employee.ineligible',
            'password': ineligiblePassword,
          },
        );
        expect(ineligibleLogin.statusCode, HttpStatus.unauthorized);
        expect(ineligibleLogin.jsonBody, wrongPassword.jsonBody);
        expect(jsonEncode(ineligibleLogin.jsonBody), isNot(contains(ineligibleHash)));

        final customerOtp = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/auth/request-otp',
          body: {'phoneNumber': '+15559990001'},
        );
        expect(customerOtp.statusCode, HttpStatus.ok);
        expect(jsonEncode(customerOtp.jsonBody), isNot(contains('123456')));
        expect(jsonEncode(customerOtp.jsonBody), isNot(contains('code_hmac')));
        final customerLogin = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/auth/verify',
          body: {
            'challengeId': customerOtp.jsonBody['challengeId'],
            'code': otpTransport.sentCodes.single,
          },
        );
        expect(customerLogin.statusCode, HttpStatus.ok);
        final customerToken = customerLogin.jsonBody['token'] as String;
        final customerOnAdminIdentity = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/admin/auth/me',
          bearerToken: customerToken,
        );
        expect(customerOnAdminIdentity.statusCode, HttpStatus.unauthorized);
        final customerIdentity = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/me',
          bearerToken: customerToken,
        );
        expect(customerIdentity.statusCode, HttpStatus.ok);

        // Changing a customer's role does not upgrade the OTP-issued session.
        final adminRole = await connection.execute(
          Sql.named('SELECT role_id FROM roles WHERE role_key = @role_key'),
          parameters: {'role_key': 'admin'},
        );
        await connection.execute(
          Sql.named('''
            UPDATE accounts SET role_id = @role_id:int8
            WHERE account_id = @account_id:int8
          '''),
          parameters: {
            'role_id': adminRole.single[0] as int,
            'account_id': customer.accountId,
          },
        );
        final changedCustomerOnAdminIdentity = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/admin/auth/me',
          bearerToken: customerToken,
        );
        expect(
          changedCustomerOnAdminIdentity.statusCode,
          HttpStatus.unauthorized,
        );

        // No direct sensitive account-management mutation is enabled in T024.
        final directSensitiveMutation = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/accounts/' + customer.accountId.toString() + '/status',
          bearerToken: employeeToken,
          body: {
            'accountId': customer.accountId,
            'status': 'test-staff-active',
          },
        );
        expect(directSensitiveMutation.statusCode, HttpStatus.notFound);
        expect(jsonEncode(directSensitiveMutation.jsonBody), isNot(contains(staffHash)));

        await connection.execute(
          Sql.named('''
            UPDATE accounts SET status = 'test-staff-ineligible'
            WHERE account_id = @account_id:int8
          '''),
          parameters: {'account_id': employee.accountId},
        );
        final ineligibleExistingSession = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/admin/auth/me',
          bearerToken: employeeToken,
        );
        expect(ineligibleExistingSession.statusCode, HttpStatus.unauthorized);
        await connection.execute(
          Sql.named('''
            UPDATE accounts SET status = 'test-staff-active'
            WHERE account_id = @account_id:int8
          '''),
          parameters: {'account_id': employee.accountId},
        );

        final revoke = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/sessions/' + employeeSessionId.toString() + '/revoke',
          bearerToken: employeeToken,
        );
        expect(revoke.statusCode, HttpStatus.ok);
        final revokedEmployee = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/admin/auth/me',
          bearerToken: employeeToken,
        );
        expect(revokedEmployee.statusCode, HttpStatus.unauthorized);

        // Failed attempts are reserved atomically before Argon2 work, so a
        // concurrent burst cannot exceed the externally configured limit.
        final throttledAccount = await accounts.createAccount(
          roleKey: 'admin',
          status: 'test-staff-active',
        );
        const throttledUsername = 'fixture.employee.throttled';
        const throttledPassword = 'test-only-throttled-password';
        final throttledHash = await hasher.hash(throttledPassword);
        expect(
          await credentials.createForAccount(
            accountId: throttledAccount.accountId,
            username: throttledUsername,
            passwordHash: throttledHash,
          ),
          isTrue,
        );
        final failures = await Future.wait(
          List.generate(
            6,
            (index) => _send(
              httpClient,
              index.isEven ? baseUri : parallelBaseUri,
              'POST',
              '/api/admin/auth/login',
              body: {'username': throttledUsername, 'password': 'wrong'},
            ),
          ),
        );
        expect(
          failures.every(
            (response) =>
                response.statusCode == HttpStatus.unauthorized &&
                response.jsonBody == {'error': 'unauthorized'},
          ),
          isTrue,
        );
        final blockedCorrectPassword = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/auth/login',
          body: {
            'username': throttledUsername,
            'password': throttledPassword,
          },
        );
        expect(blockedCorrectPassword.statusCode, HttpStatus.unauthorized);
        expect(blockedCorrectPassword.jsonBody, wrongPassword.jsonBody);

        final expectedDigest = Hmac(
          sha256,
          utf8.encode(_staffRateKey),
        ).convert(utf8.encode(throttledUsername)).toString();
        final attempts = await connection.execute(
          Sql.named('''
            SELECT username_hmac
            FROM staff_login_attempts
            WHERE encode(username_hmac, 'hex') = @digest
          '''),
          parameters: {'digest': expectedDigest},
        );
        expect(attempts, hasLength(4));
        for (final row in attempts) {
          expect(List<int>.from(row[0] as List), hasLength(32));
        }

        final expiryLogin = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/auth/login',
          body: {'username': staffUsername, 'password': staffPassword},
        );
        expect(expiryLogin.statusCode, HttpStatus.ok);
        final expiresAt = DateTime.parse(
          expiryLogin.jsonBody['expiresAt'] as String,
        );
        now = expiresAt;
        final expiredEmployee = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/admin/auth/me',
          bearerToken: expiryLogin.jsonBody['token'] as String,
        );
        expect(expiredEmployee.statusCode, HttpStatus.unauthorized);
      } finally {
        client?.close(force: true);
        await server?.close(force: true);
        await parallelServer?.close(force: true);
        try {
          if (schemaCreated) {
            await connection.execute('DROP SCHEMA "$schema" CASCADE');
          }
        } finally {
          await closePostgresConnection(connection);
          if (serviceConnection != null) {
            await closePostgresConnection(serviceConnection);
          }
          if (parallelConnection != null) {
            await closePostgresConnection(parallelConnection);
          }
        }
      }
    },
  );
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

_ConnectionSettings _connectionSettings(Map<String, String> environment) {
  const requiredNames = ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD'];
  final missing = requiredNames.where((name) {
    final value = environment[name];
    return value == null || value.trim().isEmpty;
  });
  if (missing.isNotEmpty) {
    throw FormatException('Missing required PostgreSQL settings: ${missing.join(', ')}.');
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

Future<_HttpResult> _send(
  HttpClient client,
  Uri baseUri,
  String method,
  String path, {
  String? bearerToken,
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(method, baseUri.resolve(path));
  if (bearerToken != null) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearerToken');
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

final class _HttpResult {
  const _HttpResult(this.statusCode, this.jsonBody);
  final int statusCode;
  final Map<String, dynamic> jsonBody;
}

final class _SingleCodeGenerator implements OtpCodeGenerator {
  _SingleCodeGenerator(this.code);
  final String code;

  @override
  String generate({required int length}) {
    if (code.length != length) {
      throw StateError('Test OTP code length mismatch.');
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
));
        expect(staffHash, isNot(contains(staffPassword)));

        final credentials = EmployeeCredentialsRepository(connection);
        expect(
          await credentials.createForAccount(
            accountId: employee.accountId,
            username: staffUsername,
            passwordHash: staffHash,
          ),
          isTrue,
        );
        final ineligiblePassword = 'test-only-ineligible-password';
        final ineligibleHash = await hasher.hash(ineligiblePassword);
        expect(
          await credentials.createForAccount(
            accountId: ineligibleEmployee.accountId,
            username: 'fixture.employee.ineligible',
            passwordHash: ineligibleHash,
          ),
          isTrue,
        );

        final otpTransport = _RecordingOtpTransport();
        final customerOtpService = CustomerOtpService(
          challenges: CustomerOtpChallenges(
            connection: connection,
            hmacKey: utf8.encode(_otpHmacKey),
            eligibilityPolicy: customerEligibility,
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
          codeGenerator: _SingleCodeGenerator('123456'),
        );
        final employeeAuthenticationService = EmployeeAuthenticationService(
          credentials: EmployeeCredentialsRepository(serviceConnection),
          passwordHasher: hasher,
          policy: employeePolicy,
          sessions: sessions,
          clock: () => now,
        );

        server = await startApiServer(
          customerOtpService: customerOtpService,
          sessionService: sessions,
          employeeAuthenticationService: employeeAuthenticationService,
          port: 0,
          address: InternetAddress.loopbackIPv4,
        );

        // A second server uses a separate PostgreSQL connection so concurrent
        // rate-limit requests exercise database reservation/locking in parallel.
        parallelConnection = await _connectOrFail(settings);
        await parallelConnection.execute('SET search_path TO "$schema"');
        final parallelSessions = SessionService(
          connection: parallelConnection,
          policy: SessionPolicy.fromEnvironment(const {
            'SESSION_TTL_SECONDS': '60',
          }),
          customerEligibilityPolicy: customerEligibility,
          employeeEligibilityPolicy: employeePolicy,
          clock: () => now,
        );
        final parallelEmployeeAuthentication =
            EmployeeAuthenticationService(
              credentials: EmployeeCredentialsRepository(parallelConnection),
              passwordHasher: hasher,
              policy: employeePolicy,
              sessions: parallelSessions,
              clock: () => now,
            );
        parallelServer = await startApiServer(
          customerOtpService: customerOtpService,
          sessionService: parallelSessions,
          employeeAuthenticationService: parallelEmployeeAuthentication,
          port: 0,
          address: InternetAddress.loopbackIPv4,
        );

        final httpClient = HttpClient();
        client = httpClient;
        final baseUri = Uri(
          scheme: 'http',
          host: server.address.address,
          port: server.port,
        );
        final parallelBaseUri = Uri(
          scheme: 'http',
          host: parallelServer.address.address,
          port: parallelServer.port,
        );

        final employeeLogin = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/auth/login',
          body: {
            'username': staffUsername,
            'password': staffPassword,
            // An untrusted body accountId must not select the session actor.
            'accountId': customer.accountId,
          },
        );
        expect(employeeLogin.statusCode, HttpStatus.ok);
        final employeeResponseText = jsonEncode(employeeLogin.jsonBody);
        expect(employeeLogin.jsonBody['accountId'], isNull);
        expect(employeeResponseText, isNot(contains(staffPassword)));
        expect(employeeResponseText, isNot(contains(staffHash)));
        final employeeToken = employeeLogin.jsonBody['token'] as String;
        final employeeSessionId = employeeLogin.jsonBody['sessionId'] as int;

        final adminIdentity = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/admin/auth/me',
          bearerToken: employeeToken,
        );
        expect(adminIdentity.statusCode, HttpStatus.ok);
        expect(adminIdentity.jsonBody['accountId'], employee.accountId);
        expect(adminIdentity.jsonBody['sessionId'], employeeSessionId);

        final employeeOnCustomerIdentity = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/me',
          bearerToken: employeeToken,
        );
        expect(employeeOnCustomerIdentity.statusCode, HttpStatus.unauthorized);

        final employeeSessions = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/sessions',
          bearerToken: employeeToken,
        );
        expect(employeeSessions.statusCode, HttpStatus.ok);
        expect(
          (employeeSessions.jsonBody['sessions'] as List<dynamic>).map(
            (item) => (item as Map<String, dynamic>)['sessionId'],
          ),
          contains(employeeSessionId),
        );

        final wrongPassword = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/auth/login',
          body: {'username': staffUsername, 'password': 'wrong-test-password'},
        );
        final wrongCaseUsername = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/auth/login',
          body: {
            'username': staffUsername.toLowerCase(),
            'password': staffPassword,
          },
        );
        expect(wrongPassword.statusCode, HttpStatus.unauthorized);
        expect(wrongCaseUsername.statusCode, HttpStatus.unauthorized);
        expect(wrongPassword.jsonBody, {'error': 'unauthorized'});
        expect(wrongCaseUsername.jsonBody, wrongPassword.jsonBody);
        for (final response in [wrongPassword, wrongCaseUsername]) {
          final responseText = jsonEncode(response.jsonBody);
          expect(responseText, isNot(contains(staffUsername)));
          expect(responseText, isNot(contains(staffPassword)));
          expect(responseText, isNot(contains(staffHash)));
        }

        final ineligibleLogin = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/auth/login',
          body: {
            'username': 'fixture.employee.ineligible',
            'password': ineligiblePassword,
          },
        );
        expect(ineligibleLogin.statusCode, HttpStatus.unauthorized);
        expect(ineligibleLogin.jsonBody, wrongPassword.jsonBody);
        expect(jsonEncode(ineligibleLogin.jsonBody), isNot(contains(ineligibleHash)));

        final customerOtp = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/auth/request-otp',
          body: {'phoneNumber': '+15559990001'},
        );
        expect(customerOtp.statusCode, HttpStatus.ok);
        expect(jsonEncode(customerOtp.jsonBody), isNot(contains('123456')));
        expect(jsonEncode(customerOtp.jsonBody), isNot(contains('code_hmac')));
        final customerLogin = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/auth/verify',
          body: {
            'challengeId': customerOtp.jsonBody['challengeId'],
            'code': otpTransport.sentCodes.single,
          },
        );
        expect(customerLogin.statusCode, HttpStatus.ok);
        final customerToken = customerLogin.jsonBody['token'] as String;
        final customerOnAdminIdentity = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/admin/auth/me',
          bearerToken: customerToken,
        );
        expect(customerOnAdminIdentity.statusCode, HttpStatus.unauthorized);
        final customerIdentity = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/me',
          bearerToken: customerToken,
        );
        expect(customerIdentity.statusCode, HttpStatus.ok);

        // Changing a customer's role does not upgrade the OTP-issued session.
        final adminRole = await connection.execute(
          Sql.named('SELECT role_id FROM roles WHERE role_key = @role_key'),
          parameters: {'role_key': 'admin'},
        );
        await connection.execute(
          Sql.named('''
            UPDATE accounts SET role_id = @role_id:int8
            WHERE account_id = @account_id:int8
          '''),
          parameters: {
            'role_id': adminRole.single[0] as int,
            'account_id': customer.accountId,
          },
        );
        final changedCustomerOnAdminIdentity = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/admin/auth/me',
          bearerToken: customerToken,
        );
        expect(
          changedCustomerOnAdminIdentity.statusCode,
          HttpStatus.unauthorized,
        );

        // No direct sensitive account-management mutation is enabled in T024.
        final directSensitiveMutation = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/accounts/' + customer.accountId.toString() + '/status',
          bearerToken: employeeToken,
          body: {
            'accountId': customer.accountId,
            'status': 'test-staff-active',
          },
        );
        expect(directSensitiveMutation.statusCode, HttpStatus.notFound);
        expect(jsonEncode(directSensitiveMutation.jsonBody), isNot(contains(staffHash)));

        await connection.execute(
          Sql.named('''
            UPDATE accounts SET status = 'test-staff-ineligible'
            WHERE account_id = @account_id:int8
          '''),
          parameters: {'account_id': employee.accountId},
        );
        final ineligibleExistingSession = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/admin/auth/me',
          bearerToken: employeeToken,
        );
        expect(ineligibleExistingSession.statusCode, HttpStatus.unauthorized);
        await connection.execute(
          Sql.named('''
            UPDATE accounts SET status = 'test-staff-active'
            WHERE account_id = @account_id:int8
          '''),
          parameters: {'account_id': employee.accountId},
        );

        final revoke = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/sessions/' + employeeSessionId.toString() + '/revoke',
          bearerToken: employeeToken,
        );
        expect(revoke.statusCode, HttpStatus.ok);
        final revokedEmployee = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/admin/auth/me',
          bearerToken: employeeToken,
        );
        expect(revokedEmployee.statusCode, HttpStatus.unauthorized);

        // Failed attempts are reserved atomically before Argon2 work, so a
        // concurrent burst cannot exceed the externally configured limit.
        final throttledAccount = await accounts.createAccount(
          roleKey: 'admin',
          status: 'test-staff-active',
        );
        const throttledUsername = 'fixture.employee.throttled';
        const throttledPassword = 'test-only-throttled-password';
        final throttledHash = await hasher.hash(throttledPassword);
        expect(
          await credentials.createForAccount(
            accountId: throttledAccount.accountId,
            username: throttledUsername,
            passwordHash: throttledHash,
          ),
          isTrue,
        );
        final failures = await Future.wait(
          List.generate(
            6,
            (index) => _send(
              httpClient,
              index.isEven ? baseUri : parallelBaseUri,
              'POST',
              '/api/admin/auth/login',
              body: {'username': throttledUsername, 'password': 'wrong'},
            ),
          ),
        );
        expect(
          failures.every(
            (response) =>
                response.statusCode == HttpStatus.unauthorized &&
                response.jsonBody == {'error': 'unauthorized'},
          ),
          isTrue,
        );
        final blockedCorrectPassword = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/auth/login',
          body: {
            'username': throttledUsername,
            'password': throttledPassword,
          },
        );
        expect(blockedCorrectPassword.statusCode, HttpStatus.unauthorized);
        expect(blockedCorrectPassword.jsonBody, wrongPassword.jsonBody);

        final expectedDigest = Hmac(
          sha256,
          utf8.encode(_staffRateKey),
        ).convert(utf8.encode(throttledUsername)).toString();
        final attempts = await connection.execute(
          Sql.named('''
            SELECT username_hmac
            FROM staff_login_attempts
            WHERE encode(username_hmac, 'hex') = @digest
          '''),
          parameters: {'digest': expectedDigest},
        );
        expect(attempts, hasLength(4));
        for (final row in attempts) {
          expect(List<int>.from(row[0] as List), hasLength(32));
        }

        final expiryLogin = await _send(
          httpClient,
          baseUri,
          'POST',
          '/api/admin/auth/login',
          body: {'username': staffUsername, 'password': staffPassword},
        );
        expect(expiryLogin.statusCode, HttpStatus.ok);
        final expiresAt = DateTime.parse(
          expiryLogin.jsonBody['expiresAt'] as String,
        );
        now = expiresAt;
        final expiredEmployee = await _send(
          httpClient,
          baseUri,
          'GET',
          '/api/admin/auth/me',
          bearerToken: expiryLogin.jsonBody['token'] as String,
        );
        expect(expiredEmployee.statusCode, HttpStatus.unauthorized);
      } finally {
        client?.close(force: true);
        await server?.close(force: true);
        await parallelServer?.close(force: true);
        try {
          if (schemaCreated) {
            await connection.execute('DROP SCHEMA "$schema" CASCADE');
          }
        } finally {
          await closePostgresConnection(connection);
          if (serviceConnection != null) {
            await closePostgresConnection(serviceConnection);
          }
          if (parallelConnection != null) {
            await closePostgresConnection(parallelConnection);
          }
        }
      }
    },
  );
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

_ConnectionSettings _connectionSettings(Map<String, String> environment) {
  const requiredNames = ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD'];
  final missing = requiredNames.where((name) {
    final value = environment[name];
    return value == null || value.trim().isEmpty;
  });
  if (missing.isNotEmpty) {
    throw FormatException('Missing required PostgreSQL settings: ${missing.join(', ')}.');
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

Future<_HttpResult> _send(
  HttpClient client,
  Uri baseUri,
  String method,
  String path, {
  String? bearerToken,
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(method, baseUri.resolve(path));
  if (bearerToken != null) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearerToken');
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

final class _HttpResult {
  const _HttpResult(this.statusCode, this.jsonBody);
  final int statusCode;
  final Map<String, dynamic> jsonBody;
}

final class _SingleCodeGenerator implements OtpCodeGenerator {
  _SingleCodeGenerator(this.code);
  final String code;

  @override
  String generate({required int length}) {
    if (code.length != length) {
      throw StateError('Test OTP code length mismatch.');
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
