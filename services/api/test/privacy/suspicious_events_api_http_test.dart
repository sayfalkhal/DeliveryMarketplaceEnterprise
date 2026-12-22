import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/accounts/employee_credentials_repository.dart';
import 'package:delivery_marketplace_api/accounts/eligibility/account_eligibility_policy.dart';
import 'package:delivery_marketplace_api/accounts/admin/admin_account_management_service.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/auth/otp/customer_otp_challenges.dart';
import 'package:delivery_marketplace_api/auth/otp/otp_service.dart';
import 'package:delivery_marketplace_api/auth/otp_transport/otp_transport.dart';
import 'package:delivery_marketplace_api/auth/password/password_hasher.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_policy.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_policy.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_service.dart';
import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/server.dart';
import 'package:delivery_marketplace_api/security/privacy/suspicious_event_policy.dart';
import 'package:delivery_marketplace_api/security/privacy/suspicious_events_api.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _otpHmacKey = 't026-privacy-test-only-otp-hmac-key-32-bytes';
const _staffRateKey = 't026-privacy-test-only-staff-rate-key-32-bytes';
const _suspiciousPath = SuspiciousEventsApi.path;

void main() {
  group('Suspicious event policy', () {
    test('requires explicit nonempty keys and classifies only configured keys', () {
      expect(
        () => SuspiciousEventPolicy.fromEnvironment(const {}),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => SuspiciousEventPolicy.fromEnvironment(const {
          'SUSPICIOUS_AUDIT_OPERATION_KEYS': '',
        }),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => SuspiciousEventPolicy.fromEnvironment(const {
          'SUSPICIOUS_AUDIT_OPERATION_KEYS': 'auth.employee.login,',
        }),
        throwsA(isA<FormatException>()),
      );

      final loginOnly = SuspiciousEventPolicy.fromEnvironment(const {
        'SUSPICIOUS_AUDIT_OPERATION_KEYS': 'auth.employee.login',
      });
      expect(loginOnly.classifies('auth.employee.login'), isTrue);
      expect(loginOnly.classifies('auth.customer.otp.verify'), isFalse);

      final otpOnly = SuspiciousEventPolicy.fromEnvironment(const {
        'SUSPICIOUS_AUDIT_OPERATION_KEYS': 'auth.customer.otp.verify',
      });
      expect(otpOnly.classifies('auth.employee.login'), isFalse);
      expect(otpOnly.classifies('auth.customer.otp.verify'), isTrue);
    });
  });

  test('HTTP listing is configured, scoped, privacy-safe, and read-only', () async {
    final settings = _connectionSettings(Platform.environment);
    final connection = await _connectOrFail(settings);
    HttpServer? server;
    HttpClient? client;
    var schemaCreated = false;
    final schema =
        't026_privacy_${pid}_${DateTime.now().microsecondsSinceEpoch}';

    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );

      final accounts = AccountRepository(connection);
      final reviewer = await accounts.createAccount(
        roleKey: 'admin',
        status: 'test-staff-active',
      );
      final unprivileged = await accounts.createAccount(
        roleKey: 'supervisor',
        status: 'test-staff-active',
      );
      final emptyReviewer = await accounts.createAccount(
        roleKey: 'admin',
        status: 'test-staff-active',
      );
      final customer = await accounts.createAccount(
        roleKey: 'customer',
        status: 'test-eligible',
      );
      await connection.execute(
        Sql.named('''
          UPDATE accounts
          SET phone_number = @phone
          WHERE account_id = @accountId
        '''),
        parameters: {
          'phone': '+15552600003',
          'accountId': customer.accountId,
        },
      );

      const reviewScreen = 't026.security.review';
      const eventResource = 't026.audit.event';
      final permissionRows = await connection.execute(
        Sql.named('''
          INSERT INTO permissions (screen_key, action_key)
          VALUES (@screen, @action)
          RETURNING permission_id
        '''),
        parameters: {
          'screen': reviewScreen,
          'action': AuthorizationAction.view.name,
        },
      );
      final reviewerRole = await connection.execute(
        Sql.named('SELECT role_id FROM accounts WHERE account_id = @accountId'),
        parameters: {'accountId': reviewer.accountId},
      );
      await connection.execute(
        Sql.named('''
          INSERT INTO role_permission_grants (role_id, permission_id)
          VALUES (@roleId, @permissionId)
        '''),
        parameters: {
          'roleId': reviewerRole.single[0] as int,
          'permissionId': permissionRows.single[0] as int,
        },
      );

      final audit = AuditEventStore(connection);
      final visibleEvent = await audit.append(
        actorAccountId: reviewer.accountId,
        operationKey: 'auth.employee.login',
        resultKey: 'failure',
      );
      final unclassifiedEvent = await audit.append(
        actorAccountId: reviewer.accountId,
        operationKey: 'auth.customer.otp.verify',
        resultKey: 'success',
      );
      final outsideEvent = await audit.append(
        actorAccountId: reviewer.accountId,
        operationKey: 'auth.employee.login',
        resultKey: 'success',
      );
      await _grantEventScope(
        connection,
        accountId: reviewer.accountId,
        resourceKey: eventResource,
        eventId: visibleEvent.eventId,
      );
      await _grantEventScope(
        connection,
        accountId: reviewer.accountId,
        resourceKey: eventResource,
        eventId: unclassifiedEvent.eventId,
      );
      await _grantEventScope(
        connection,
        accountId: unprivileged.accountId,
        resourceKey: eventResource,
        eventId: visibleEvent.eventId,
      );
      await _grantEventScope(
        connection,
        accountId: reviewer.accountId,
        resourceKey: eventResource,
        eventId: 9223372036854770000,
      );

      final now = DateTime.utc(2030, 1, 2, 3, 4, 5);
      final customerPolicy = AccountEligibilityPolicy.fromEnvironment(
        const {'CUSTOMER_ELIGIBLE_STATUS_KEYS': 'test-eligible'},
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
        connection: connection,
        auditEvents: AuditEventStore(connection),
        policy: SessionPolicy.fromEnvironment(const {
          'SESSION_TTL_SECONDS': '600',
        }),
        customerEligibilityPolicy: customerPolicy,
        employeeEligibilityPolicy: employeePolicy,
        clock: () => now,
      );
      final reviewerSession = await sessions.createEmployeeSession(
        accountId: reviewer.accountId,
      );
      final unprivilegedSession = await sessions.createEmployeeSession(
        accountId: unprivileged.accountId,
      );
      final emptyReviewerSession = await sessions.createEmployeeSession(
        accountId: emptyReviewer.accountId,
      );
      final customerSession = await sessions.createSession(
        customer: VerifiedCustomerPhone(
          accountId: customer.accountId,
          phoneNumber: '+15552600003',
        ),
      );
      expect(reviewerSession, isNotNull);
      expect(unprivilegedSession, isNotNull);
      expect(emptyReviewerSession, isNotNull);
      expect(customerSession, isNotNull);

      final otpService = CustomerOtpService(
        auditEvents: AuditEventStore(connection),
        challenges: CustomerOtpChallenges(
          connection: connection,
          auditEvents: AuditEventStore(connection),
          hmacKey: utf8.encode(_otpHmacKey),
          eligibilityPolicy: customerPolicy,
          now: () => now,
        ),
        transport: _NoopOtpTransport(),
        policy: OtpPolicy.fromEnvironment(const {
          'OTP_VALIDITY_SECONDS': '120',
          'OTP_MAX_ATTEMPTS': '3',
          'OTP_CODE_LENGTH': '6',
          'OTP_RESEND_WINDOW_SECONDS': '600',
          'OTP_RESEND_MAX_REQUESTS': '5',
        }),
        codeGenerator: _FixedOtpCodeGenerator(),
      );
      final employeeService = EmployeeAuthenticationService(
        credentials: EmployeeCredentialsRepository(connection),
        auditEvents: AuditEventStore(connection),
        passwordHasher: Argon2idPasswordHasher(),
        policy: employeePolicy,
        sessions: sessions,
        clock: () => now,
      );
      final authorization = AuthorizationService(
        AuthorizationRepository(connection),
      );
      final adminService = AdminAccountManagementService(
        connection: connection,
        auditEventStore: AuditEventStore(connection),
        authorization: authorization,
        employeeCredentialsRepository: EmployeeCredentialsRepository(connection),
        employeeAuthenticationPolicy: employeePolicy,
        passwordHasher: Argon2idPasswordHasher(),
        roleScreenKey: 't026.unused.roles',
        roleResourceKey: 't026.unused.role-record',
        accountScreenKey: 't026.unused.accounts',
        accountResourceKey: 't026.unused.account-record',
      );
      final api = SuspiciousEventsApi(
        connection: connection,
        auditEvents: AuditEventStore(connection),
        authorization: authorization,
        policy: SuspiciousEventPolicy.fromEnvironment(const {
          'SUSPICIOUS_AUDIT_OPERATION_KEYS': 'auth.employee.login',
        }),
        reviewScreenKey: reviewScreen,
        eventResourceKey: eventResource,
      );
      server = await startApiServer(
        customerOtpService: otpService,
        sessionService: sessions,
        employeeAuthenticationService: employeeService,
        adminAccountManagementService: adminService,
        suspiciousEventsApi: api,
        allowInsecureHttpForTests: true,
        address: InternetAddress.loopbackIPv4,
        port: 0,
      );
      client = HttpClient();

      final visible = await _request(
        client,
        server.port,
        'GET',
        _suspiciousPath,
        reviewerSession!.token,
      );
      expect(visible.statusCode, HttpStatus.ok);
      final visibleJson = jsonDecode(visible.body) as Map<String, dynamic>;
      final visibleEvents = visibleJson['events'] as List<dynamic>;
      expect(visibleEvents, hasLength(1));
      final eventJson = visibleEvents.single as Map<String, dynamic>;
      expect(eventJson.keys.toSet(), {
        'eventId',
        'actorAccountId',
        'subjectAccountId',
        'operationKey',
        'occurredAt',
        'resultKey',
      });
      expect(eventJson['eventId'], visibleEvent.eventId);
      expect(eventJson['operationKey'], 'auth.employee.login');
      expect(eventJson['resultKey'], 'failure');
      expect(visible.body, isNot(contains('123456')));
      expect(visible.body, isNot(contains(reviewerSession.token)));

      final byId = await _request(
        client,
        server.port,
        'GET',
        '$_suspiciousPath?eventId=${visibleEvent.eventId}',
        reviewerSession.token,
      );
      expect(byId.statusCode, HttpStatus.ok);
      expect(
        (jsonDecode(byId.body) as Map<String, dynamic>)['event'],
        isA<Map<String, dynamic>>(),
      );

      final outsideScope = await _request(
        client,
        server.port,
        'GET',
        '$_suspiciousPath?eventId=${outsideEvent.eventId}',
        reviewerSession.token,
      );
      expect(outsideScope.statusCode, HttpStatus.forbidden);
      final absentButScoped = await _request(
        client,
        server.port,
        'GET',
        '$_suspiciousPath?eventId=9223372036854770000',
        reviewerSession.token,
      );
      expect(absentButScoped.statusCode, HttpStatus.notFound);
      final classifiedOutOfPolicy = await _request(
        client,
        server.port,
        'GET',
        '$_suspiciousPath?eventId=${unclassifiedEvent.eventId}',
        reviewerSession.token,
      );
      expect(classifiedOutOfPolicy.statusCode, HttpStatus.notFound);

      final deniedView = await _request(
        client,
        server.port,
        'GET',
        _suspiciousPath,
        unprivilegedSession!.token,
      );
      expect(deniedView.statusCode, HttpStatus.forbidden);
      final empty = await _request(
        client,
        server.port,
        'GET',
        _suspiciousPath,
        emptyReviewerSession!.token,
      );
      expect(empty.statusCode, HttpStatus.ok);
      expect((jsonDecode(empty.body) as Map<String, dynamic>)['events'], isEmpty);
      final customerResponse = await _request(
        client,
        server.port,
        'GET',
        _suspiciousPath,
        customerSession!.token,
      );
      expect(customerResponse.statusCode, HttpStatus.unauthorized);
      final missingBearer = await _request(
        client,
        server.port,
        'GET',
        _suspiciousPath,
        null,
      );
      expect(missingBearer.statusCode, HttpStatus.unauthorized);

      for (final method in ['PUT', 'DELETE']) {
        final deniedMutation = await _request(
          client,
          server.port,
          method,
          '$_suspiciousPath?eventId=${visibleEvent.eventId}',
          reviewerSession.token,
        );
        expect(deniedMutation.statusCode, HttpStatus.methodNotAllowed);
      }

      final originalRows = await connection.execute(
        Sql.named('''
          SELECT event_id, result_key
          FROM audit_events
          WHERE event_id IN (@visibleId, @unclassifiedId, @outsideId)
          ORDER BY event_id
        '''),
        parameters: {
          'visibleId': visibleEvent.eventId,
          'unclassifiedId': unclassifiedEvent.eventId,
          'outsideId': outsideEvent.eventId,
        },
      );
      expect(originalRows, hasLength(3));
      expect(
        originalRows.singleWhere((row) => row[0] == visibleEvent.eventId)[1],
        'failure',
      );
      expect(
        originalRows.singleWhere((row) => row[0] == unclassifiedEvent.eventId)[1],
        'success',
      );
      expect(
        originalRows.singleWhere((row) => row[0] == outsideEvent.eventId)[1],
        'success',
      );
      final readAuditRows = await connection.execute(
        Sql.named('''
          SELECT actor_account_id, subject_account_id, operation_key, result_key
          FROM audit_events
          WHERE operation_key = @operation
        '''),
        parameters: {'operation': SuspiciousEventsApi.auditOperationKey},
      );
      expect(readAuditRows, isNotEmpty);
      expect(
        readAuditRows.every((row) => ['success', 'failure', 'denied'].contains(row[3])),
        isTrue,
      );
      expect(readAuditRows.toString(), isNot(contains(reviewerSession.token)));
      expect(readAuditRows.toString(), isNot(contains(customerSession.token)));
    } finally {
      client?.close(force: true);
      await server?.close(force: true);
      try {
        if (schemaCreated) {
          await connection.execute('DROP SCHEMA "$schema" CASCADE');
        }
      } finally {
        await closePostgresConnection(connection);
      }
    }
  });
}

Future<void> _grantEventScope(
  Connection connection, {
  required int accountId,
  required String resourceKey,
  required int eventId,
}) async {
  await connection.execute(
    Sql.named('''
      INSERT INTO account_resource_scopes (account_id, resource_key, record_key)
      VALUES (@accountId, @resourceKey, @recordKey)
    '''),
    parameters: {
      'accountId': accountId,
      'resourceKey': resourceKey,
      'recordKey': eventId.toString(),
    },
  );
}

Future<_HttpResult> _request(
  HttpClient client,
  int port,
  String method,
  String path,
  String? token,
) async {
  final request = await client.openUrl(method, Uri.parse('http://127.0.0.1:$port$path'));
  if (token != null) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  }
  if (method == 'PUT') {
    request.headers.contentType = ContentType.json;
    request.write('{}');
  }
  final response = await request.close();
  final body = await utf8.decoder.bind(response).join();
  return _HttpResult(response.statusCode, body);
}

class _HttpResult {
  const _HttpResult(this.statusCode, this.body);

  final int statusCode;
  final String body;
}

class _NoopOtpTransport implements OtpTransport {
  @override
  Future<void> sendCode({
    required String phoneNumber,
    required String code,
  }) async {}
}

class _FixedOtpCodeGenerator implements OtpCodeGenerator {
  @override
  String generate({required int length}) => List.filled(length, '1').join();
}

_ConnectionSettings _connectionSettings(Map<String, String> environment) {
  const requiredNames = ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD'];
  final missing = requiredNames.where((name) {
    final value = environment[name];
    return value == null || value.trim().isEmpty;
  });
  if (missing.isNotEmpty) {
    throw FormatException('Missing PostgreSQL settings: ${missing.join(', ')}.');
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
