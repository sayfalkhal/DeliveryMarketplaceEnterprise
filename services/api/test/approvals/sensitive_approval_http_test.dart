import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/accounts/admin/admin_account_management_service.dart';
import 'package:delivery_marketplace_api/accounts/employee_credentials_repository.dart';
import 'package:delivery_marketplace_api/accounts/eligibility/account_eligibility_policy.dart';
import 'package:delivery_marketplace_api/approvals/sensitive_approval_service.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/auth/otp/customer_otp_challenges.dart';
import 'package:delivery_marketplace_api/auth/otp/otp_service.dart';
import 'package:delivery_marketplace_api/auth/otp_transport/otp_transport.dart';
import 'package:delivery_marketplace_api/auth/password/password_hasher.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_policy.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_policy.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_service.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/server.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _approvalPath = '/api/admin/approvals';
const _otpHmacKey = 't027-test-only-otp-hmac-key-at-least-32-bytes';
const _staffRateKey = 't027-test-only-staff-rate-key-at-least-32-bytes';
const _operationKey = 'test.approval.operation';
const _resourceKey = 'test.approval.resource';

void main() {
  test(
    'approval request, review, no-op, concurrency, and audit are fail-closed',
    () async {
      final settings = _connectionSettings(Platform.environment);
      final connection = await _connectOrFail(settings);
      Connection? secondConnection;
      HttpServer? approvalServer;
      HttpServer? secondApprovalServer;
      HttpServer? unconfiguredServer;
      HttpClient? client;
      final schema =
          't027_approval_${pid}_${DateTime.now().microsecondsSinceEpoch}';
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

        await connection.execute('''
          CREATE TABLE approval_target_fixture (
            record_key TEXT PRIMARY KEY,
            state TEXT NOT NULL
          )
        ''');
        await connection.execute(
          Sql.named('''
            INSERT INTO approval_target_fixture (record_key, state)
            VALUES (@recordKey, @state)
          '''),
          parameters: {'recordKey': 'fixture-record', 'state': 'unchanged'},
        );

        final accounts = AccountRepository(connection);
        final requester = await accounts.createAccount(
          roleKey: 'admin',
          status: 't027-test-staff-active',
        );
        final reviewer = await accounts.createAccount(
          roleKey: 'supervisor',
          status: 't027-test-staff-active',
        );
        final deniedReviewer = await accounts.createAccount(
          roleKey: 'supervisor',
          status: 't027-test-staff-active',
        );
        final deniedRequester = await accounts.createAccount(
          roleKey: 'admin',
          status: 't027-test-staff-active',
        );
        final customer = await accounts.createAccount(
          roleKey: 'customer',
          status: 't027-test-customer-active',
        );
        await connection.execute(
          Sql.named('''
            UPDATE accounts
            SET phone_number = @phone
            WHERE account_id = @accountId
          '''),
          parameters: {
            'phone': '+15552700005',
            'accountId': customer.accountId,
          },
        );

        final customerPolicy = AccountEligibilityPolicy.fromEnvironment(
          const {'CUSTOMER_ELIGIBLE_STATUS_KEYS': 't027-test-customer-active'},
        );
        final staffPolicy = EmployeeAuthenticationPolicy.fromEnvironment(
          const {
            'EMPLOYEE_ELIGIBLE_STATUS_KEYS': 't027-test-staff-active',
            'STAFF_LOGIN_MAX_ATTEMPTS': '4',
            'STAFF_LOGIN_WINDOW_SECONDS': '900',
            'STAFF_LOGIN_RATE_LIMIT_KEY': _staffRateKey,
          },
        );
        final approvalPolicy = _SyntheticApprovalPolicy(
          requesterAccountIds: {requester.accountId},
          reviewerAccountIds: {reviewer.accountId},
          operationKeys: {_operationKey},
          resourceKeys: {_resourceKey},
        );

        final requesterSession = await _createEmployeeSession(
          connection,
          requester.accountId,
          customerPolicy,
          staffPolicy,
        );
        final reviewerSession = await _createEmployeeSession(
          connection,
          reviewer.accountId,
          customerPolicy,
          staffPolicy,
        );
        final deniedReviewerSession = await _createEmployeeSession(
          connection,
          deniedReviewer.accountId,
          customerPolicy,
          staffPolicy,
        );
        final deniedRequesterSession = await _createEmployeeSession(
          connection,
          deniedRequester.accountId,
          customerPolicy,
          staffPolicy,
        );
        final customerSessions = SessionService(
          connection: connection,
          auditEvents: AuditEventStore(connection),
          policy: SessionPolicy.fromEnvironment(const {
            'SESSION_TTL_SECONDS': '600',
          }),
          customerEligibilityPolicy: customerPolicy,
          employeeEligibilityPolicy: staffPolicy,
        );
        final customerSession = await customerSessions.createSession(
          customer: VerifiedCustomerPhone(
            accountId: customer.accountId,
            phoneNumber: '+15552700005',
          ),
        );

        approvalServer = await _startServer(
          connection: connection,
          customerPolicy: customerPolicy,
          staffPolicy: staffPolicy,
          approvalPolicy: approvalPolicy,
        );
        secondApprovalServer = await _startServer(
          connection: secondConnection,
          customerPolicy: customerPolicy,
          staffPolicy: staffPolicy,
          approvalPolicy: approvalPolicy,
        );
        unconfiguredServer = await _startServer(
          connection: connection,
          customerPolicy: customerPolicy,
          staffPolicy: staffPolicy,
          approvalPolicy: null,
        );
        client = HttpClient();

        final unconfigured = await _send(
          client,
          unconfiguredServer.port,
          'POST',
          _approvalPath,
          requesterSession.token,
          body: {
            'operationKey': _operationKey,
            'targetResourceKey': _resourceKey,
            'targetRecordKey': 'fixture-record',
          },
        );
        expect(unconfigured.statusCode, HttpStatus.notFound);

        final deniedRequest = await _send(
          client,
          approvalServer.port,
          'POST',
          _approvalPath,
          deniedRequesterSession.token,
          body: {
            'operationKey': _operationKey,
            'targetResourceKey': _resourceKey,
            'targetRecordKey': 'fixture-record',
          },
        );
        expect(deniedRequest.statusCode, HttpStatus.forbidden);

        final unapprovedOperation = await _send(
          client,
          approvalServer.port,
          'POST',
          _approvalPath,
          requesterSession.token,
          body: {
            'operationKey': 'test.unapproved.operation',
            'targetResourceKey': _resourceKey,
            'targetRecordKey': 'fixture-record',
          },
        );
        expect(unapprovedOperation.statusCode, HttpStatus.forbidden);

        final bodyWithPayload = await _send(
          client,
          approvalServer.port,
          'POST',
          _approvalPath,
          requesterSession.token,
          body: {
            'operationKey': _operationKey,
            'targetResourceKey': _resourceKey,
            'targetRecordKey': 'fixture-record',
            'payload': 'fixture-sensitive-payload',
          },
        );
        expect(bodyWithPayload.statusCode, HttpStatus.badRequest);

        final firstRequest = await _requestApproval(
          client,
          approvalServer.port,
          requesterSession.token,
          recordKey: 'fixture-record',
        );
        expect(firstRequest.statusCode, HttpStatus.created);
        final firstId = firstRequest.jsonBody['approvalId'] as int;

        final pendingList = await _send(
          client,
          approvalServer.port,
          'GET',
          _approvalPath,
          reviewerSession.token,
        );
        expect(pendingList.statusCode, HttpStatus.ok);
        final pendingRequests =
            (pendingList.jsonBody['requests'] as List<dynamic>)
                .cast<Map<String, dynamic>>();
        expect(pendingRequests, hasLength(1));
        expect(pendingRequests.single['approvalId'], firstId);
        expect(pendingRequests.single['operationKey'], _operationKey);
        expect(pendingRequests.single['targetResourceKey'], _resourceKey);
        expect(pendingRequests.single['targetRecordKey'], 'fixture-record');
        expect(pendingRequests.single.keys.toSet(), {
          'approvalId',
          'operationKey',
          'targetResourceKey',
          'targetRecordKey',
          'requesterAccountId',
          'requestedAt',
        });
        expect(pendingList.body, isNot(contains('fixture-sensitive-payload')));

        final deniedList = await _send(
          client,
          approvalServer.port,
          'GET',
          _approvalPath,
          deniedReviewerSession.token,
        );
        expect(deniedList.statusCode, HttpStatus.forbidden);
        final customerList = await _send(
          client,
          approvalServer.port,
          'GET',
          _approvalPath,
          customerSession!.token,
        );
        expect(customerList.statusCode, HttpStatus.unauthorized);
        final noBearer = await _send(
          client,
          approvalServer.port,
          'GET',
          _approvalPath,
          null,
        );
        expect(noBearer.statusCode, HttpStatus.unauthorized);

        final invalidDecision = await _send(
          client,
          approvalServer.port,
          'POST',
          '$_approvalPath/$firstId/review',
          reviewerSession.token,
          body: {'decision': 'approve', 'extra': 'ignored'},
        );
        expect(invalidDecision.statusCode, HttpStatus.badRequest);

        final rejected = await _send(
          client,
          approvalServer.port,
          'POST',
          '$_approvalPath/$firstId/review',
          reviewerSession.token,
          body: {'decision': 'reject'},
        );
        expect(rejected.statusCode, HttpStatus.ok);
        final duplicateReject = await _send(
          client,
          approvalServer.port,
          'POST',
          '$_approvalPath/$firstId/review',
          reviewerSession.token,
          body: {'decision': 'reject'},
        );
        expect(duplicateReject.statusCode, HttpStatus.conflict);

        final secondRequest = await _requestApproval(
          client,
          approvalServer.port,
          requesterSession.token,
          recordKey: 'fixture-record',
        );
        expect(secondRequest.statusCode, HttpStatus.created);
        final secondId = secondRequest.jsonBody['approvalId'] as int;
        final deniedReview = await _send(
          client,
          approvalServer.port,
          'POST',
          '$_approvalPath/$secondId/review',
          deniedReviewerSession.token,
          body: {'decision': 'approve'},
        );
        expect(deniedReview.statusCode, HttpStatus.forbidden);
        final approved = await _send(
          client,
          approvalServer.port,
          'POST',
          '$_approvalPath/$secondId/review',
          reviewerSession.token,
          body: {'decision': 'approve'},
        );
        expect(approved.statusCode, HttpStatus.ok);
        final duplicateApprove = await _send(
          client,
          approvalServer.port,
          'POST',
          '$_approvalPath/$secondId/review',
          reviewerSession.token,
          body: {'decision': 'approve'},
        );
        expect(duplicateApprove.statusCode, HttpStatus.conflict);

        final concurrentRequest = await _requestApproval(
          client,
          approvalServer.port,
          requesterSession.token,
          recordKey: 'fixture-record',
        );
        expect(concurrentRequest.statusCode, HttpStatus.created);
        final concurrentId = concurrentRequest.jsonBody['approvalId'] as int;
        final concurrentResults = await Future.wait([
          _send(
            client,
            approvalServer.port,
            'POST',
            '$_approvalPath/$concurrentId/review',
            reviewerSession.token,
            body: {'decision': 'approve'},
          ),
          _send(
            client,
            secondApprovalServer.port,
            'POST',
            '$_approvalPath/$concurrentId/review',
            reviewerSession.token,
            body: {'decision': 'reject'},
          ),
        ]);
        expect(
          concurrentResults.map((result) => result.statusCode).toSet(),
          {HttpStatus.ok, HttpStatus.conflict},
        );

        final atomicityRequest = await _requestApproval(
          client,
          approvalServer.port,
          requesterSession.token,
          recordKey: 'fixture-record',
        );
        expect(atomicityRequest.statusCode, HttpStatus.created);
        final atomicityId = atomicityRequest.jsonBody['approvalId'] as int;

        await connection.execute('''
          CREATE FUNCTION t027_reject_approval_decision_audit()
          RETURNS TRIGGER
          LANGUAGE plpgsql
          AS $t027$
          BEGIN
            IF NEW.operation_key = 'admin.approval.review'
               AND NEW.result_key IN ('approved', 'rejected') THEN
              RAISE EXCEPTION 'fixture approval audit insert rejected';
            END IF;
            RETURN NEW;
          END;
          $t027$
        ''');
        await connection.execute('''
          CREATE TRIGGER t027_reject_approval_decision_audit
          BEFORE INSERT ON audit_events
          FOR EACH ROW
          EXECUTE FUNCTION t027_reject_approval_decision_audit()
        ''');

        final failedAtomicReview = await _send(
          client,
          approvalServer.port,
          'POST',
          '$_approvalPath/$atomicityId/review',
          reviewerSession.token,
          body: {'decision': 'approve'},
        );
        expect(failedAtomicReview.statusCode, HttpStatus.internalServerError);
        final pendingAfterAuditFailure = await connection.execute(
          Sql.named('''
            SELECT status, reviewer_account_id, review_audit_event_id
            FROM sensitive_approval_requests
            WHERE approval_id = @approvalId
          '''),
          parameters: {'approvalId': atomicityId},
        );
        expect(pendingAfterAuditFailure.single[0], 'pending');
        expect(pendingAfterAuditFailure.single[1], isNull);
        expect(pendingAfterAuditFailure.single[2], isNull);

        await connection.execute(
          'DROP TRIGGER t027_reject_approval_decision_audit ON audit_events',
        );
        await connection.execute(
          'DROP FUNCTION t027_reject_approval_decision_audit()',
        );
        final rejectedAfterRetry = await _send(
          client,
          approvalServer.port,
          'POST',
          '$_approvalPath/$atomicityId/review',
          reviewerSession.token,
          body: {'decision': 'reject'},
        );
        expect(rejectedAfterRetry.statusCode, HttpStatus.ok);

        final targetRows = await connection.execute(
          Sql.named('''
            SELECT state
            FROM approval_target_fixture
            WHERE record_key = @recordKey
          '''),
          parameters: {'recordKey': 'fixture-record'},
        );
        expect(targetRows.single[0], 'unchanged');

        final approvalAuditLinks = await connection.execute('''
          SELECT r.approval_id, r.status, r.request_audit_event_id,
                 request_event.operation_key, request_event.result_key,
                 r.review_audit_event_id, review_event.operation_key,
                 review_event.result_key
          FROM sensitive_approval_requests AS r
          INNER JOIN audit_events AS request_event
            ON request_event.event_id = r.request_audit_event_id
          LEFT JOIN audit_events AS review_event
            ON review_event.event_id = r.review_audit_event_id
          ORDER BY r.approval_id
        ''');
        expect(approvalAuditLinks, hasLength(4));
        for (final row in approvalAuditLinks) {
          expect(row[3], 'admin.approval.request');
          expect(row[4], 'success');
        }
        expect(approvalAuditLinks[0][1], 'rejected');
        expect(approvalAuditLinks[0][6], 'admin.approval.review');
        expect(approvalAuditLinks[0][7], 'rejected');
        expect(approvalAuditLinks[1][1], 'approved');
        expect(approvalAuditLinks[1][7], 'approved');
        expect(
          ['approved', 'rejected'].contains(approvalAuditLinks[2][1]),
          isTrue,
        );
        expect(
          ['approved', 'rejected'].contains(approvalAuditLinks[2][7]),
          isTrue,
        );
        expect(approvalAuditLinks[3][1], 'rejected');
        expect(approvalAuditLinks[3][7], 'rejected');

        final failedReviewAudits = await connection.execute(
          Sql.named('''
            SELECT result_key
            FROM audit_events
            WHERE operation_key = @operation
              AND result_key = @result
          '''),
          parameters: {
            'operation': 'admin.approval.review',
            'result': 'failure',
          },
        );
        expect(failedReviewAudits.length, greaterThanOrEqualTo(3));

        final columns = await connection.execute('''
          SELECT column_name
          FROM information_schema.columns
          WHERE table_schema = current_schema()
            AND table_name = 'sensitive_approval_requests'
          ORDER BY ordinal_position
        ''');
        expect(
          columns.map((row) => row[0] as String).toList(),
          [
            'approval_id',
            'operation_key',
            'target_resource_key',
            'target_record_key',
            'requester_account_id',
            'requested_at',
            'request_audit_event_id',
            'status',
            'reviewer_account_id',
            'reviewed_at',
            'review_audit_event_id',
          ],
        );
      } finally {
        client?.close(force: true);
        await approvalServer?.close(force: true);
        await secondApprovalServer?.close(force: true);
        await unconfiguredServer?.close(force: true);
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

Future<HttpServer> _startServer({
  required Connection connection,
  required AccountEligibilityPolicy customerPolicy,
  required EmployeeAuthenticationPolicy staffPolicy,
  required ApprovalPolicy? approvalPolicy,
}) async {
  final auditEvents = AuditEventStore(connection);
  final sessionService = SessionService(
    connection: connection,
    auditEvents: auditEvents,
    policy: SessionPolicy.fromEnvironment(const {
      'SESSION_TTL_SECONDS': '600',
    }),
    customerEligibilityPolicy: customerPolicy,
    employeeEligibilityPolicy: staffPolicy,
  );
  final otpService = CustomerOtpService(
    auditEvents: auditEvents,
    challenges: CustomerOtpChallenges(
      connection: connection,
      auditEvents: auditEvents,
      hmacKey: utf8.encode(_otpHmacKey),
      eligibilityPolicy: customerPolicy,
      now: DateTime.now,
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
  final passwordHasher = Argon2idPasswordHasher();
  final employeeAuth = EmployeeAuthenticationService(
    auditEvents: auditEvents,
    credentials: EmployeeCredentialsRepository(connection),
    passwordHasher: passwordHasher,
    policy: staffPolicy,
    sessions: sessionService,
    clock: DateTime.now,
  );
  final adminService = AdminAccountManagementService(
    connection: connection,
    auditEventStore: auditEvents,
    authorization: AuthorizationService(
      AuthorizationRepository(connection),
    ),
    employeeCredentialsRepository: EmployeeCredentialsRepository(connection),
    employeeAuthenticationPolicy: staffPolicy,
    passwordHasher: passwordHasher,
    roleScreenKey: 't027.unused.roles',
    roleResourceKey: 't027.unused.role-resource',
    accountScreenKey: 't027.unused.accounts',
    accountResourceKey: 't027.unused.account-resource',
  );
  final approvals = approvalPolicy == null
      ? null
      : SensitiveApprovalService(
          connection: connection,
          policy: approvalPolicy,
          auditEvents: auditEvents,
        );
  return startApiServer(
    customerOtpService: otpService,
    sessionService: sessionService,
    employeeAuthenticationService: employeeAuth,
    adminAccountManagementService: adminService,
    sensitiveApprovalService: approvals,
    address: InternetAddress.loopbackIPv4,
    port: 0,
  );
}

Future<SessionTokenReceipt> _createEmployeeSession(
  Connection connection,
  int accountId,
  AccountEligibilityPolicy customerPolicy,
  EmployeeAuthenticationPolicy staffPolicy,
) async {
  final sessions = SessionService(
    connection: connection,
    auditEvents: AuditEventStore(connection),
    policy: SessionPolicy.fromEnvironment(const {
      'SESSION_TTL_SECONDS': '600',
    }),
    customerEligibilityPolicy: customerPolicy,
    employeeEligibilityPolicy: staffPolicy,
  );
  return (await sessions.createEmployeeSession(accountId: accountId))!;
}

Future<_HttpResult> _requestApproval(
  HttpClient client,
  int port,
  String token, {
  required String recordKey,
}) => _send(
  client,
  port,
  'POST',
  _approvalPath,
  token,
  body: {
    'operationKey': _operationKey,
    'targetResourceKey': _resourceKey,
    'targetRecordKey': recordKey,
  },
);

Future<_HttpResult> _send(
  HttpClient client,
  int port,
  String method,
  String path,
  String? token, {
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(
    method,
    Uri.parse('http://127.0.0.1:$port$path'),
  );
  if (token != null) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  }
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close();
  final responseText = await utf8.decoder.bind(response).join();
  final Object? decoded = responseText.isEmpty ? null : jsonDecode(responseText);
  return _HttpResult(
    response.statusCode,
    responseText,
    decoded is Map<String, dynamic> ? decoded : const <String, dynamic>{},
  );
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

final class _SyntheticApprovalPolicy implements ApprovalPolicy {
  const _SyntheticApprovalPolicy({
    required this.requesterAccountIds,
    required this.reviewerAccountIds,
    required this.operationKeys,
    required this.resourceKeys,
  });

  final Set<int> requesterAccountIds;
  final Set<int> reviewerAccountIds;
  final Set<String> operationKeys;
  final Set<String> resourceKeys;

  @override
  Future<bool> canRequest({
    required int requesterAccountId,
    required String operationKey,
    required String targetResourceKey,
    required String targetRecordKey,
  }) async =>
      requesterAccountIds.contains(requesterAccountId) &&
      operationKeys.contains(operationKey) &&
      resourceKeys.contains(targetResourceKey) &&
      targetRecordKey.trim().isNotEmpty;

  @override
  Future<bool> canListPending({required int reviewerAccountId}) async =>
      reviewerAccountIds.contains(reviewerAccountId);

  @override
  Future<bool> canViewRequest({
    required int reviewerAccountId,
    required ApprovalRequest request,
  }) async =>
      reviewerAccountIds.contains(reviewerAccountId) &&
      operationKeys.contains(request.operationKey) &&
      resourceKeys.contains(request.targetResourceKey);

  @override
  Future<bool> canReview({
    required int reviewerAccountId,
    required ApprovalRequest request,
  }) async =>
      reviewerAccountIds.contains(reviewerAccountId) &&
      operationKeys.contains(request.operationKey) &&
      resourceKeys.contains(request.targetResourceKey);
}

final class _NoopOtpTransport implements OtpTransport {
  @override
  Future<void> sendCode({
    required String phoneNumber,
    required String code,
  }) async {}
}

final class _FixedOtpCodeGenerator implements OtpCodeGenerator {
  @override
  String generate({required int length}) => List.filled(length, '1').join();
}

class _HttpResult {
  const _HttpResult(this.statusCode, this.body, this.jsonBody);

  final int statusCode;
  final String body;
  final Map<String, dynamic> jsonBody;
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
