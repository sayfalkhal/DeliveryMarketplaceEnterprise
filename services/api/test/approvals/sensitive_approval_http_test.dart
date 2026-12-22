import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/accounts/admin/admin_account_management_service.dart';
import 'package:delivery_marketplace_api/accounts/employee_credentials_repository.dart';
import 'package:delivery_marketplace_api/accounts/eligibility/account_eligibility_policy.dart';
import 'package:delivery_marketplace_api/approvals/sensitive_approval_service.dart';
import 'package:delivery_marketplace_api/approvals/database_approval_policy.dart';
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
import 'package:delivery_marketplace_api/http/api_server_tls_config.dart';
import 'package:delivery_marketplace_api/health/server.dart' as health;
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _approvalPath = '/api/admin/approvals';
const _otpHmacKey = 't027-test-only-otp-hmac-key-at-least-32-bytes';
const _staffRateKey = 't027-test-only-staff-rate-key-at-least-32-bytes';
const _operationKey = 'test.approval.operation';
const _resourceKey = 'test.approval.resource';
const _credentialApprovalAccountScreen = 't027.unused.accounts';
const _credentialApprovalResource = 't027.unused.account-resource';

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

        final customerPolicy = AccountEligibilityPolicy.fromEnvironment(const {
          'CUSTOMER_ELIGIBLE_STATUS_KEYS': 't027-test-customer-active',
        });
        final staffPolicy = EmployeeAuthenticationPolicy.fromEnvironment(const {
          'EMPLOYEE_ELIGIBLE_STATUS_KEYS': 't027-test-staff-active',
          'STAFF_LOGIN_MAX_ATTEMPTS': '4',
          'STAFF_LOGIN_WINDOW_SECONDS': '900',
          'STAFF_LOGIN_RATE_LIMIT_KEY': _staffRateKey,
        });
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
            'operationParameters': const <String, Object?>{},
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
            'operationParameters': const <String, Object?>{},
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
            'operationParameters': const <String, Object?>{},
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
            'operationParameters': const <String, Object?>{},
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
        final pendingBeforeReview = await connection.execute(
          Sql.named('''
            SELECT status, execution_audit_event_id, executed_at
            FROM sensitive_approval_requests
            WHERE approval_id = @approvalId
          '''),
          parameters: {'approvalId': firstId},
        );
        expect(pendingBeforeReview.single[0], 'pending');
        expect(pendingBeforeReview.single[1], isNull);
        expect(pendingBeforeReview.single[2], isNull);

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
          'operationParameters',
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
        final approvedWithoutExecution = await connection.execute(
          Sql.named('''
            SELECT status, execution_audit_event_id, executed_at
            FROM sensitive_approval_requests
            WHERE approval_id = @approvalId
          '''),
          parameters: {'approvalId': secondId},
        );
        expect(approvedWithoutExecution.single[0], 'approved');
        expect(approvedWithoutExecution.single[1], isNull);
        expect(approvedWithoutExecution.single[2], isNull);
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
        expect(concurrentResults.map((result) => result.statusCode).toSet(), {
          HttpStatus.ok,
          HttpStatus.conflict,
        });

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
          AS \$t027\$
          BEGIN
            IF NEW.operation_key = 'admin.approval.review'
               AND NEW.result_key IN ('approved', 'rejected') THEN
              RAISE EXCEPTION 'fixture approval audit insert rejected';
            END IF;
            RETURN NEW;
          END;
          \$t027\$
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
        expect(columns.map((row) => row[0] as String).toList(), [
          'approval_id',
          'operation_key',
          'target_resource_key',
          'target_record_key',
          'operation_parameters',
          'requester_account_id',
          'requested_at',
          'request_audit_event_id',
          'status',
          'reviewer_account_id',
          'reviewed_at',
          'review_audit_event_id',
          'execution_audit_event_id',
          'executed_at',
        ]);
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

  test('credential approval is target-bound, single-use, fail-closed, and revokes sessions', () async {
    final fixture = await _createCredentialApprovalFixture();
    final client = HttpClient();
    try {
      final requestPath =
          '/api/admin/accounts/${fixture.targetId}/credentials/approval';
      final credentialsPath =
          '/api/admin/accounts/${fixture.targetId}/credentials';

      final noApproval = await _send(
        client,
        fixture.server.port,
        'PUT',
        credentialsPath,
        fixture.requesterToken,
        body: {
          'username': 'fixture.t027.new-user',
          'password': 't027-never-log-this-password',
          'approvalId': 900001,
        },
      );
      expect(noApproval.statusCode, HttpStatus.conflict);
      expect(noApproval.body, isNot(contains('t027-never-log-this-password')));
      await fixture.expectOriginalCredential();

      final requested = await _send(
        client,
        fixture.server.port,
        'POST',
        requestPath,
        fixture.requesterToken,
        body: {'username': 'fixture.t027.new-user'},
      );
      expect(requested.statusCode, HttpStatus.created);
      expect(requested.body, isNot(contains('t027-never-log-this-password')));
      final approvalId = requested.jsonBody['approvalId'] as int;
      final storedIntent = await fixture.connection.execute(
        Sql.named('''
            SELECT operation_parameters
            FROM sensitive_approval_requests
            WHERE approval_id = @approvalId
          '''),
        parameters: {'approvalId': approvalId},
      );
      final intentValue = storedIntent.single[0];
      final intentText = intentValue is String
          ? intentValue
          : jsonEncode(intentValue);
      expect(intentText, contains('fixture.t027.new-user'));
      expect(intentText, isNot(contains('password')));
      expect(intentText, isNot(contains('hash')));

      final requesterSelfApproval = await _send(
        client,
        fixture.server.port,
        'POST',
        '$_approvalPath/$approvalId/review',
        fixture.requesterToken,
        body: {'decision': 'approve'},
      );
      expect(requesterSelfApproval.statusCode, HttpStatus.forbidden);
      final targetApproval = await _send(
        client,
        fixture.server.port,
        'POST',
        '$_approvalPath/$approvalId/review',
        fixture.targetToken,
        body: {'decision': 'approve'},
      );
      expect(targetApproval.statusCode, HttpStatus.forbidden);
      await fixture.expectOriginalCredential();

      final approved = await _send(
        client,
        fixture.server.port,
        'POST',
        '$_approvalPath/$approvalId/review',
        fixture.reviewerToken,
        body: {'decision': 'approve'},
      );
      expect(approved.statusCode, HttpStatus.ok);
      expect(approved.body, isNot(contains('t027-never-log-this-password')));

      final mismatch = await _send(
        client,
        fixture.server.port,
        'PUT',
        credentialsPath,
        fixture.requesterToken,
        body: {
          'username': 'fixture.t027.changed-after-approval',
          'password': 't027-never-log-this-password',
          'approvalId': approvalId,
        },
      );
      expect(mismatch.statusCode, HttpStatus.conflict);
      await fixture.expectOriginalCredential();

      final executed = await _send(
        client,
        fixture.server.port,
        'PUT',
        credentialsPath,
        fixture.requesterToken,
        body: {
          'username': 'fixture.t027.new-user',
          'password': 't027-never-log-this-password',
          'approvalId': approvalId,
        },
      );
      expect(executed.statusCode, HttpStatus.noContent);
      expect(executed.body, isNot(contains('t027-never-log-this-password')));

      final stored = await fixture.connection.execute(
        Sql.named('''
            SELECT username, password_hash, credential_version
            FROM account_credentials
            WHERE account_id = @targetId
          '''),
        parameters: {'targetId': fixture.targetId},
      );
      expect(stored.single[0], 'fixture.t027.new-user');
      expect(stored.single[1], isNot('t027-never-log-this-password'));
      expect(stored.single[2], 2);

      final consumed = await fixture.connection.execute(
        Sql.named('''
            SELECT status, execution_audit_event_id
            FROM sensitive_approval_requests
            WHERE approval_id = @approvalId
          '''),
        parameters: {'approvalId': approvalId},
      );
      expect(consumed.single[0], 'consumed');
      expect(consumed.single[1], isA<int>());

      final executionAudit = await fixture.connection.execute(
        Sql.named('''
            SELECT operation_key, result_key, to_jsonb(audit_events)::text
            FROM audit_events
            WHERE event_id = @eventId
          '''),
        parameters: {'eventId': consumed.single[1]},
      );
      expect(executionAudit.single[0], 'admin.account.credentials.set');
      expect(executionAudit.single[1], 'success');
      expect(
        executionAudit.single[2],
        isNot(contains('t027-never-log-this-password')),
      );
      final approvalStorage = await fixture.connection.execute(
        Sql.named('''
            SELECT to_jsonb(r)::text, to_jsonb(request_event)::text,
                   to_jsonb(review_event)::text, to_jsonb(execution_event)::text
            FROM sensitive_approval_requests AS r
            INNER JOIN audit_events AS request_event
              ON request_event.event_id = r.request_audit_event_id
            INNER JOIN audit_events AS review_event
              ON review_event.event_id = r.review_audit_event_id
            INNER JOIN audit_events AS execution_event
              ON execution_event.event_id = r.execution_audit_event_id
            WHERE r.approval_id = @approvalId
          '''),
        parameters: {'approvalId': approvalId},
      );
      expect(approvalStorage.single, hasLength(4));
      for (final storedValue in approvalStorage.single) {
        expect(storedValue, isNot(contains('t027-never-log-this-password')));
        expect(storedValue, isNot(contains('password_hash')));
        expect(storedValue, isNot(contains(stored.single[1] as String)));
      }
      final allAuditStorage = await fixture.connection.execute(
        'SELECT to_jsonb(event)::text FROM audit_events AS event',
      );
      for (final storedRow in allAuditStorage) {
        expect(
          storedRow.single,
          isNot(contains('t027-never-log-this-password')),
        );
        expect(storedRow.single, isNot(contains('password_hash')));
        expect(storedRow.single, isNot(contains(stored.single[1] as String)));
      }

      final retry = await _send(
        client,
        fixture.server.port,
        'PUT',
        credentialsPath,
        fixture.requesterToken,
        body: {
          'username': 'fixture.t027.new-user',
          'password': 't027-second-password',
          'approvalId': approvalId,
        },
      );
      expect(retry.statusCode, HttpStatus.conflict);
      expect(retry.body, isNot(contains('t027-never-log-this-password')));
      final targetAfterRevocation = await _send(
        client,
        fixture.server.port,
        'GET',
        '/api/admin/permissions',
        fixture.targetToken,
      );
      expect(targetAfterRevocation.statusCode, HttpStatus.unauthorized);
    } finally {
      client.close(force: true);
      await fixture.close();
    }
  });

  test('credential approval is invalidated when privilege, scope, or reviewer authority changes', () async {
    final fixture = await _createCredentialApprovalFixture();
    final client = HttpClient();
    try {
      final requestPath =
          '/api/admin/accounts/${fixture.targetId}/credentials/approval';
      final credentialsPath =
          '/api/admin/accounts/${fixture.targetId}/credentials';

      await _insertScope(
        fixture.connection,
        fixture.targetId,
        _credentialApprovalResource,
        'region:all',
      );
      final widerTargetRejectedBeforeRequest = await _send(
        client,
        fixture.server.port,
        'POST',
        requestPath,
        fixture.requesterToken,
        body: {'username': 'fixture.t027.unapproved-wider-target'},
      );
      expect(widerTargetRejectedBeforeRequest.statusCode, HttpStatus.forbidden);
      final noWiderTargetApproval = await fixture.connection.execute(
        Sql.named('''
            SELECT COUNT(*)
            FROM sensitive_approval_requests
            WHERE target_record_key = @targetKey
              AND operation_key = 'admin.account.credentials.set'
          '''),
        parameters: {'targetKey': fixture.targetId.toString()},
      );
      expect(noWiderTargetApproval.single[0], 0);
      await fixture.connection.execute(
        Sql.named('''
            DELETE FROM account_resource_scopes
            WHERE account_id = @targetId
              AND resource_key = @resourceKey AND record_key = 'region:all'
          '''),
        parameters: {
          'targetId': fixture.targetId,
          'resourceKey': _credentialApprovalResource,
        },
      );

      final requesterScopeRequest = await fixture.requestApproval(
        client,
        username: 'fixture.t027.requester-scope-before-review',
      );
      await fixture.connection.execute(
        Sql.named('''
            DELETE FROM account_resource_scopes
            WHERE account_id = @requesterId
              AND resource_key = @resourceKey AND record_key = @targetKey
          '''),
        parameters: {
          'requesterId': fixture.requesterId,
          'resourceKey': _credentialApprovalResource,
          'targetKey': fixture.targetId.toString(),
        },
      );
      final requesterScopeApproval = await fixture.review(
        client,
        requesterScopeRequest,
        fixture.reviewerToken,
        approve: true,
      );
      expect(requesterScopeApproval.statusCode, HttpStatus.forbidden);
      await fixture.expectOriginalCredential();
      await _insertScope(
        fixture.connection,
        fixture.requesterId,
        _credentialApprovalResource,
        fixture.targetId,
      );
      final requesterScopeReject = await fixture.review(
        client,
        requesterScopeRequest,
        fixture.reviewerToken,
        approve: false,
      );
      expect(requesterScopeReject.statusCode, HttpStatus.ok);

      final staleRoleRequest = await fixture.requestApproval(
        client,
        username: 'fixture.t027.stale-role',
      );
      await fixture.connection.execute(
        Sql.named('''
            UPDATE accounts SET role_id = @roleId
            WHERE account_id = @targetId
          '''),
        parameters: {
          'roleId': fixture.requesterRoleId,
          'targetId': fixture.targetId,
        },
      );
      final staleRoleReview = await fixture.review(
        client,
        staleRoleRequest,
        fixture.reviewerToken,
        approve: true,
      );
      expect(staleRoleReview.statusCode, HttpStatus.forbidden);
      final staleRoleVisible = await _send(
        client,
        fixture.server.port,
        'GET',
        _approvalPath,
        fixture.reviewerToken,
      );
      expect(
        (staleRoleVisible.jsonBody['requests'] as List).where(
          (row) => row['approvalId'] == staleRoleRequest,
        ),
        isNotEmpty,
      );
      final staleRoleRejected = await fixture.review(
        client,
        staleRoleRequest,
        fixture.reviewerToken,
        approve: false,
      );
      expect(staleRoleRejected.statusCode, HttpStatus.ok);
      await fixture.connection.execute(
        Sql.named('''
            UPDATE accounts SET role_id = @roleId
            WHERE account_id = @targetId
          '''),
        parameters: {
          'roleId': fixture.targetRoleId,
          'targetId': fixture.targetId,
        },
      );

      final staleVersionRequest = await fixture.requestApproval(
        client,
        username: 'fixture.t027.stale-version',
      );
      await fixture.connection.execute(
        Sql.named('''
            UPDATE account_credentials SET credential_version = 2
            WHERE account_id = @targetId
          '''),
        parameters: {'targetId': fixture.targetId},
      );
      final staleVersionReview = await fixture.review(
        client,
        staleVersionRequest,
        fixture.reviewerToken,
        approve: true,
      );
      expect(staleVersionReview.statusCode, HttpStatus.forbidden);
      final staleVersionRejected = await fixture.review(
        client,
        staleVersionRequest,
        fixture.reviewerToken,
        approve: false,
      );
      expect(staleVersionRejected.statusCode, HttpStatus.ok);
      await fixture.connection.execute(
        Sql.named('''
            UPDATE account_credentials SET credential_version = 1
            WHERE account_id = @targetId
          '''),
        parameters: {'targetId': fixture.targetId},
      );

      final requestForReviewer = await fixture.requestApproval(
        client,
        username: 'fixture.t027.stale-reviewer',
      );
      final staleReviewerId = requestForReviewer;
      final reviewerApprove = await fixture.review(
        client,
        staleReviewerId,
        fixture.reviewerToken,
        approve: true,
      );
      expect(reviewerApprove.statusCode, HttpStatus.ok);
      await fixture.connection.execute(
        Sql.named('''
            DELETE FROM role_permission_grants
            WHERE role_id = @roleId AND permission_id = @permissionId
          '''),
        parameters: {
          'roleId': fixture.reviewerRoleId,
          'permissionId': fixture.approvalPermissionId,
        },
      );
      final noLongerAuthorized = await _send(
        client,
        fixture.server.port,
        'PUT',
        credentialsPath,
        fixture.requesterToken,
        body: {
          'username': 'fixture.t027.stale-reviewer',
          'password': 't027-test-only-stale-reviewer',
          'approvalId': staleReviewerId,
        },
      );
      expect(noLongerAuthorized.statusCode, HttpStatus.forbidden);
      await fixture.expectOriginalCredential();
      await _grant(
        fixture.connection,
        fixture.reviewerRoleId,
        fixture.approvalPermissionId,
      );

      final requestForScope = await fixture.requestApproval(
        client,
        username: 'fixture.t027.stale-scope',
      );
      final approvedForScope = await fixture.review(
        client,
        requestForScope,
        fixture.reviewerToken,
        approve: true,
      );
      expect(approvedForScope.statusCode, HttpStatus.ok);
      await fixture.connection.execute(
        Sql.named('''
            DELETE FROM account_resource_scopes
            WHERE account_id = @reviewerId
              AND resource_key = @resourceKey AND record_key = @targetKey
          '''),
        parameters: {
          'reviewerId': fixture.reviewerId,
          'resourceKey': _credentialApprovalResource,
          'targetKey': fixture.targetId.toString(),
        },
      );
      final noLongerScoped = await _send(
        client,
        fixture.server.port,
        'PUT',
        credentialsPath,
        fixture.requesterToken,
        body: {
          'username': 'fixture.t027.stale-scope',
          'password': 't027-test-only-stale-scope',
          'approvalId': requestForScope,
        },
      );
      expect(noLongerScoped.statusCode, HttpStatus.forbidden);
      await fixture.expectOriginalCredential();
      await _insertScope(
        fixture.connection,
        fixture.reviewerId,
        _credentialApprovalResource,
        fixture.targetId,
      );

      final requestForRequesterScope = await fixture.requestApproval(
        client,
        username: 'fixture.t027.stale-requester-scope',
      );
      final approvedForRequesterScope = await fixture.review(
        client,
        requestForRequesterScope,
        fixture.reviewerToken,
        approve: true,
      );
      expect(approvedForRequesterScope.statusCode, HttpStatus.ok);
      await fixture.connection.execute(
        Sql.named('''
            DELETE FROM account_resource_scopes
            WHERE account_id = @requesterId
              AND resource_key = @resourceKey AND record_key = @targetKey
          '''),
        parameters: {
          'requesterId': fixture.requesterId,
          'resourceKey': _credentialApprovalResource,
          'targetKey': fixture.targetId.toString(),
        },
      );
      final requesterNoLongerScoped = await _send(
        client,
        fixture.server.port,
        'PUT',
        credentialsPath,
        fixture.requesterToken,
        body: {
          'username': 'fixture.t027.stale-requester-scope',
          'password': 't027-test-only-requester-scope',
          'approvalId': requestForRequesterScope,
        },
      );
      expect(requesterNoLongerScoped.statusCode, HttpStatus.forbidden);
      await fixture.expectOriginalCredential();
      await _insertScope(
        fixture.connection,
        fixture.requesterId,
        _credentialApprovalResource,
        fixture.targetId,
      );

      final highPrivilegeRequest = await fixture.requestApproval(
        client,
        username: 'fixture.t027.target-now-higher',
      );
      final highPrivilegeApproved = await fixture.review(
        client,
        highPrivilegeRequest,
        fixture.reviewerToken,
        approve: true,
      );
      expect(highPrivilegeApproved.statusCode, HttpStatus.ok);
      final elevatedPermissionId = await _insertPermission(
        fixture.connection,
        't027.target.extra',
        'view',
      );
      await _grant(
        fixture.connection,
        fixture.targetRoleId,
        elevatedPermissionId,
      );
      final higherPrivilegeDenied = await _send(
        client,
        fixture.server.port,
        'PUT',
        credentialsPath,
        fixture.requesterToken,
        body: {
          'username': 'fixture.t027.target-now-higher',
          'password': 't027-test-only-privileged-target',
          'approvalId': highPrivilegeRequest,
        },
      );
      expect(higherPrivilegeDenied.statusCode, HttpStatus.forbidden);
      await fixture.expectOriginalCredential();
      await fixture.connection.execute(
        Sql.named('''
            DELETE FROM role_permission_grants
            WHERE role_id = @roleId AND permission_id = @permissionId
          '''),
        parameters: {
          'roleId': fixture.targetRoleId,
          'permissionId': elevatedPermissionId,
        },
      );

      final widerTargetRequest = await fixture.requestApproval(
        client,
        username: 'fixture.t027.target-wider-scope',
      );
      final widerTargetApproved = await fixture.review(
        client,
        widerTargetRequest,
        fixture.reviewerToken,
        approve: true,
      );
      expect(widerTargetApproved.statusCode, HttpStatus.ok);
      await _insertScope(
        fixture.connection,
        fixture.targetId,
        _credentialApprovalResource,
        'region:all',
      );
      final widerTargetDenied = await _send(
        client,
        fixture.server.port,
        'PUT',
        credentialsPath,
        fixture.requesterToken,
        body: {
          'username': 'fixture.t027.target-wider-scope',
          'password': 't027-test-only-wider-scope',
          'approvalId': widerTargetRequest,
        },
      );
      expect(widerTargetDenied.statusCode, HttpStatus.forbidden);
      await fixture.expectOriginalCredential();
      await fixture.connection.execute(
        Sql.named('''
            DELETE FROM account_resource_scopes
            WHERE account_id = @targetId
              AND resource_key = @resourceKey AND record_key = 'region:all'
          '''),
        parameters: {
          'targetId': fixture.targetId,
          'resourceKey': _credentialApprovalResource,
        },
      );

      final rejectedRequest = await fixture.requestApproval(
        client,
        username: 'fixture.t027.rejected',
      );
      final rejected = await fixture.review(
        client,
        rejectedRequest,
        fixture.reviewerToken,
        approve: false,
      );
      expect(rejected.statusCode, HttpStatus.ok);
      final rejectedExecution = await _send(
        client,
        fixture.server.port,
        'PUT',
        credentialsPath,
        fixture.requesterToken,
        body: {
          'username': 'fixture.t027.rejected',
          'password': 't027-test-only-rejected',
          'approvalId': rejectedRequest,
        },
      );
      expect(rejectedExecution.statusCode, HttpStatus.conflict);
      await fixture.expectOriginalCredential();
      expect(requestPath, startsWith('/api/admin/accounts/'));

      for (final inactiveAccountId in [
        fixture.requesterId,
        fixture.targetId,
        fixture.reviewerId,
      ]) {
        final inactiveRequest = await fixture.requestApproval(
          client,
          username: 'fixture.t027.inactive-$inactiveAccountId',
        );
        final inactiveApproval = await fixture.review(
          client,
          inactiveRequest,
          fixture.reviewerToken,
          approve: true,
        );
        expect(inactiveApproval.statusCode, HttpStatus.ok);
        await fixture.connection.execute(
          Sql.named('''
              UPDATE accounts SET status = 't027-test-staff-inactive'
              WHERE account_id = @accountId
            '''),
          parameters: {'accountId': inactiveAccountId},
        );
        final blockedInactive = await _send(
          client,
          fixture.server.port,
          'PUT',
          credentialsPath,
          fixture.requesterToken,
          body: {
            'username': 'fixture.t027.inactive-$inactiveAccountId',
            'password': 't027-test-only-inactive',
            'approvalId': inactiveRequest,
          },
        );
        expect(blockedInactive.statusCode, isNot(HttpStatus.noContent));
        await fixture.connection.execute(
          Sql.named('''
              UPDATE accounts SET status = 't027-test-staff-active'
              WHERE account_id = @accountId
            '''),
          parameters: {'accountId': inactiveAccountId},
        );
        final currentCredential = await fixture.connection.execute(
          Sql.named('''
              SELECT username, password_hash
              FROM account_credentials
              WHERE account_id = @targetId
            '''),
          parameters: {'targetId': fixture.targetId},
        );
        expect(currentCredential.single[0], fixture.originalUsername);
        expect(currentCredential.single[1], fixture.originalPasswordHash);
      }
    } finally {
      client.close(force: true);
      await fixture.close();
    }
  });

  test(
    'concurrent credential requests consume one approved intent once',
    () async {
      final fixture = await _createCredentialApprovalFixture();
      final client = HttpClient();
      try {
        final approvalId = await fixture.requestApproval(
          client,
          username: 'fixture.t027.concurrent',
        );
        final review = await fixture.review(
          client,
          approvalId,
          fixture.reviewerToken,
          approve: true,
        );
        expect(review.statusCode, HttpStatus.ok);

        final targetPath =
            '/api/admin/accounts/${fixture.targetId}/credentials';
        final first = _send(
          client,
          fixture.server.port,
          'PUT',
          targetPath,
          fixture.requesterToken,
          body: {
            'username': 'fixture.t027.concurrent',
            'password': 't027-first-concurrent-password',
            'approvalId': approvalId,
          },
        );
        final second = _send(
          client,
          fixture.secondServer.port,
          'PUT',
          targetPath,
          fixture.requesterToken,
          body: {
            'username': 'fixture.t027.concurrent',
            'password': 't027-second-concurrent-password',
            'approvalId': approvalId,
          },
        );
        final results = await Future.wait([first, second]);
        expect(results.map((result) => result.statusCode).toSet(), {
          HttpStatus.noContent,
          HttpStatus.conflict,
        });
        final consumed = await fixture.connection.execute(
          Sql.named('''
          SELECT status, COUNT(*) OVER ()
          FROM sensitive_approval_requests
          WHERE approval_id = @approvalId
        '''),
          parameters: {'approvalId': approvalId},
        );
        expect(consumed.single[0], 'consumed');
        final credential = await fixture.connection.execute(
          Sql.named('''
          SELECT username, credential_version
          FROM account_credentials
          WHERE account_id = @targetId
        '''),
          parameters: {'targetId': fixture.targetId},
        );
        expect(credential.single[0], 'fixture.t027.concurrent');
        expect(credential.single[1], 2);
      } finally {
        client.close(force: true);
        await fixture.close();
      }
    },
  );

  test('TLS configuration rejects missing or invalid credentials', () async {
    expect(
      () => ApiServerTlsConfig.fromEnvironment(const {}),
      throwsA(isA<FormatException>()),
    );
    await expectLater(
      health.startServer(address: InternetAddress.loopbackIPv4, port: 0),
      throwsA(isA<StateError>()),
    );
    final directory = await Directory.systemTemp.createTemp('t027_tls_');
    try {
      final certificate = File('${directory.path}/certificate.pem');
      final privateKey = File('${directory.path}/private-key.pem');
      final config = ApiServerTlsConfig(
        certificateChainFile: certificate.path,
        privateKeyFile: privateKey.path,
      );
      expect(
        () => config.createSecurityContext(),
        throwsA(isA<FormatException>()),
      );
      await certificate.writeAsString('not a certificate');
      await privateKey.writeAsString('not a private key');
      await expectLater(
        health.startServer(
          address: InternetAddress.loopbackIPv4,
          port: 0,
          tlsConfig: config,
        ),
        throwsA(anything),
      );
      final firstMaterial = await _createTestTlsMaterial();
      final secondMaterial = await _createTestTlsMaterial();
      try {
        final mismatchedPair = ApiServerTlsConfig(
          certificateChainFile: firstMaterial.certificateFile.path,
          privateKeyFile: secondMaterial.config.privateKeyFile,
        );
        HttpServer? mismatchServer;
        try {
          mismatchServer = await health.startServer(
            address: InternetAddress.loopbackIPv4,
            port: 0,
            tlsConfig: mismatchedPair,
          );
        } catch (_) {
          // Invalid certificate/key pairs must fail before opening a listener.
        }
        if (mismatchServer != null) {
          await mismatchServer.close(force: true);
        }
        expect(mismatchServer, isNull);
      } finally {
        await firstMaterial.directory.delete(recursive: true);
        await secondMaterial.directory.delete(recursive: true);
      }
      final expired = await _createExpiredTestTlsMaterial();
      try {
        expect(
          () => expired.config.createSecurityContext(),
          throwsA(isA<FormatException>()),
        );
        await expectLater(
          health.startServer(
            address: InternetAddress.loopbackIPv4,
            port: 0,
            tlsConfig: expired.config,
          ),
          throwsA(isA<FormatException>()),
        );
      } finally {
        await expired.directory.delete(recursive: true);
      }
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test(
    'TLS verifies hostname and protects staff login and approval execution',
    () async {
      final tls = await _createTestTlsMaterial();
      final fixture = await _createCredentialApprovalFixture(
        tlsConfig: tls.config,
      );
      final trustedContext = SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificates(tls.certificateFile.path);
      final trustedClient = HttpClient(context: trustedContext);
      final untrustedClient = HttpClient();
      const proposedPassword = 't027-test-only-https-proposed-password';
      try {
        await expectLater(
          _send(
            untrustedClient,
            fixture.server.port,
            'GET',
            '/health',
            null,
            scheme: 'https',
            host: 'localhost',
          ),
          throwsA(anyOf(isA<HandshakeException>(), isA<SocketException>())),
        );
        final login = await _send(
          trustedClient,
          fixture.server.port,
          'POST',
          '/api/admin/auth/login',
          null,
          scheme: 'https',
          host: 'localhost',
          body: {
            'username': fixture.requesterUsername,
            'password': fixture.requesterPassword,
          },
        );
        expect(login.statusCode, HttpStatus.ok);
        expect(login.body, isNot(contains(fixture.requesterPassword)));
        final requesterToken = login.jsonBody['token'] as String;
        final requested = await _send(
          trustedClient,
          fixture.server.port,
          'POST',
          '/api/admin/accounts/${fixture.targetId}/credentials/approval',
          requesterToken,
          scheme: 'https',
          host: 'localhost',
          body: {'username': 'fixture.t027.https-new-user'},
        );
        expect(requested.statusCode, HttpStatus.created);
        final approvalId = requested.jsonBody['approvalId'] as int;
        final reviewed = await _send(
          trustedClient,
          fixture.server.port,
          'POST',
          '$_approvalPath/$approvalId/review',
          fixture.reviewerToken,
          scheme: 'https',
          host: 'localhost',
          body: {'decision': 'approve'},
        );
        expect(reviewed.statusCode, HttpStatus.ok);
        final executed = await _send(
          trustedClient,
          fixture.server.port,
          'PUT',
          '/api/admin/accounts/${fixture.targetId}/credentials',
          requesterToken,
          scheme: 'https',
          host: 'localhost',
          body: {
            'username': 'fixture.t027.https-new-user',
            'password': proposedPassword,
            'approvalId': approvalId,
          },
        );
        expect(executed.statusCode, HttpStatus.noContent);
        expect(executed.body, isNot(contains(proposedPassword)));
        final stored = await fixture.connection.execute(
          Sql.named('''
          SELECT r.operation_parameters::text, credential.password_hash,
                 event.operation_key, event.result_key
          FROM sensitive_approval_requests AS r
          INNER JOIN account_credentials AS credential
            ON credential.account_id = @targetId
          INNER JOIN audit_events AS event
            ON event.event_id = r.execution_audit_event_id
          WHERE r.approval_id = @approvalId
        '''),
          parameters: {'targetId': fixture.targetId, 'approvalId': approvalId},
        );
        expect(stored, hasLength(1));
        expect(stored.single[1], isNot(proposedPassword));
        expect(stored.single[2], 'admin.account.credentials.set');
        expect(stored.single[3], 'success');
        expect(
          stored.single.map((value) => '$value').join(' '),
          isNot(contains(proposedPassword)),
        );
        await expectLater(
          _send(
            trustedClient,
            fixture.server.port,
            'GET',
            '/health',
            null,
            scheme: 'https',
            host: '127.0.0.1',
          ),
          throwsA(anyOf(isA<HandshakeException>(), isA<SocketException>())),
        );
      } finally {
        trustedClient.close(force: true);
        untrustedClient.close(force: true);
        await fixture.close();
        await tls.directory.delete(recursive: true);
      }
    },
  );
}

Future<_TestTlsMaterial> _createTestTlsMaterial() async {
  final directory = await Directory.systemTemp.createTemp('t027_tls_');
  final certificate = File('${directory.path}/certificate.pem');
  final privateKey = File('${directory.path}/private-key.pem');
  final result = await Process.run('openssl', [
    'req',
    '-x509',
    '-newkey',
    'rsa:2048',
    '-nodes',
    '-keyout',
    privateKey.path,
    '-out',
    certificate.path,
    '-days',
    '2',
    '-subj',
    '/CN=localhost',
    '-addext',
    'subjectAltName=DNS:localhost',
    '-addext',
    'basicConstraints=critical,CA:TRUE',
  ]);
  if (result.exitCode != 0) {
    await directory.delete(recursive: true);
    throw StateError(
      'OpenSSL could not create the ephemeral test certificate.',
    );
  }
  return _TestTlsMaterial(
    directory: directory,
    certificateFile: certificate,
    config: ApiServerTlsConfig(
      certificateChainFile: certificate.path,
      privateKeyFile: privateKey.path,
    ),
  );
}

Future<_TestTlsMaterial> _createExpiredTestTlsMaterial() async {
  final directory = await Directory.systemTemp.createTemp('t027_tls_expired_');
  final newCertificates = Directory('${directory.path}/newcerts');
  await newCertificates.create();
  final caCertificate = File('${directory.path}/ca-cert.pem');
  final caPrivateKey = File('${directory.path}/ca-key.pem');
  final request = File('${directory.path}/server.csr');
  final privateKey = File('${directory.path}/server-key.pem');
  final certificate = File('${directory.path}/server-cert.pem');
  final index = File('${directory.path}/index.txt');
  final serial = File('${directory.path}/serial');
  final configFile = File('${directory.path}/openssl.cnf');
  await index.writeAsString('');
  await serial.writeAsString('01\n');
  final caResult = await Process.run('openssl', [
    'req',
    '-x509',
    '-newkey',
    'rsa:2048',
    '-nodes',
    '-keyout',
    caPrivateKey.path,
    '-out',
    caCertificate.path,
    '-days',
    '30',
    '-subj',
    '/CN=T027 ephemeral test CA',
  ]);
  final requestResult = await Process.run('openssl', [
    'req',
    '-new',
    '-newkey',
    'rsa:2048',
    '-nodes',
    '-keyout',
    privateKey.path,
    '-out',
    request.path,
    '-subj',
    '/CN=localhost',
  ]);
  if (caResult.exitCode != 0 || requestResult.exitCode != 0) {
    await directory.delete(recursive: true);
    throw StateError('OpenSSL could not prepare an expired TLS fixture.');
  }
  await configFile.writeAsString('''
[ ca ]
default_ca = CA_default
[ CA_default ]
dir = ${directory.path}
database = \$dir/index.txt
new_certs_dir = \$dir/newcerts
certificate = \$dir/ca-cert.pem
private_key = \$dir/ca-key.pem
serial = \$dir/serial
default_md = sha256
policy = policy_any
x509_extensions = server_extensions
unique_subject = no
[ policy_any ]
commonName = supplied
[ server_extensions ]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature,keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = DNS:localhost
''');
  final signResult = await Process.run('openssl', [
    'ca',
    '-batch',
    '-config',
    configFile.path,
    '-startdate',
    '20200101000000Z',
    '-enddate',
    '20210101000000Z',
    '-in',
    request.path,
    '-out',
    certificate.path,
    '-notext',
  ]);
  if (signResult.exitCode != 0) {
    await directory.delete(recursive: true);
    throw StateError('OpenSSL could not create an expired TLS certificate.');
  }
  final validity = await Process.run('openssl', [
    'x509',
    '-in',
    certificate.path,
    '-noout',
    '-checkend',
    '0',
  ]);
  if (validity.exitCode == 0) {
    await directory.delete(recursive: true);
    throw StateError('OpenSSL expired TLS certificate fixture is still valid.');
  }
  return _TestTlsMaterial(
    directory: directory,
    certificateFile: certificate,
    config: ApiServerTlsConfig(
      certificateChainFile: certificate.path,
      privateKeyFile: privateKey.path,
    ),
  );
}

final class _TestTlsMaterial {
  const _TestTlsMaterial({
    required this.directory,
    required this.certificateFile,
    required this.config,
  });

  final Directory directory;
  final File certificateFile;
  final ApiServerTlsConfig config;
}

Future<_CredentialApprovalFixture> _createCredentialApprovalFixture({
  ApiServerTlsConfig? tlsConfig,
}) async {
  final settings = _connectionSettings(Platform.environment);
  final connection = await _connectOrFail(settings);
  Connection? secondConnection;
  HttpServer? server;
  HttpServer? secondServer;
  final schema =
      't027_credential_${pid}_${DateTime.now().microsecondsSinceEpoch}';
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

    final requesterRoleId = await _insertRole(
      connection,
      't027.requester.$pid',
      'T027 Requester',
      staff: true,
    );
    final targetRoleId = await _insertRole(
      connection,
      't027.target.$pid',
      'T027 Target',
      staff: true,
    );
    final reviewerRoleId = await _insertRole(
      connection,
      't027.reviewer.$pid',
      'T027 Reviewer',
      staff: true,
    );
    final requester = await AccountRepository(connection).createAccount(
      roleKey: 't027.requester.$pid',
      status: 't027-test-staff-active',
    );
    final target = await AccountRepository(connection).createAccount(
      roleKey: 't027.target.$pid',
      status: 't027-test-staff-active',
    );
    final reviewer = await AccountRepository(connection).createAccount(
      roleKey: 't027.reviewer.$pid',
      status: 't027-test-staff-active',
    );

    final accountEditPermissionId = await _insertPermission(
      connection,
      _credentialApprovalAccountScreen,
      'edit',
    );
    final approvalPermissionId = await _insertPermission(
      connection,
      DatabaseApprovalPolicy.approvalScreenKey,
      DatabaseApprovalPolicy.approvalActionKey,
    );
    await _grant(connection, requesterRoleId, accountEditPermissionId);
    await _grant(connection, targetRoleId, accountEditPermissionId);
    await _grant(connection, reviewerRoleId, approvalPermissionId);
    await _insertScope(
      connection,
      requester.accountId,
      _credentialApprovalResource,
      target.accountId,
    );
    await _insertScope(
      connection,
      reviewer.accountId,
      _credentialApprovalResource,
      target.accountId,
    );

    final hasher = Argon2idPasswordHasher();
    const originalUsername = 'fixture.t027.original';
    const originalPassword = 't027-test-only-original-password';
    final originalPasswordHash = await hasher.hash(originalPassword);
    final credentials = EmployeeCredentialsRepository(connection);
    expect(
      await credentials.createForAccount(
        accountId: target.accountId,
        username: originalUsername,
        passwordHash: originalPasswordHash,
      ),
      isTrue,
    );
    final requesterUsername = 'fixture.t027.requester.$pid';
    const requesterPassword = 't027-test-only-requester-login';
    expect(
      await credentials.createForAccount(
        accountId: requester.accountId,
        username: requesterUsername,
        passwordHash: await hasher.hash(requesterPassword),
      ),
      isTrue,
    );

    final customerPolicy = AccountEligibilityPolicy.fromEnvironment(const {
      'CUSTOMER_ELIGIBLE_STATUS_KEYS': 't027-test-customer-active',
    });
    final staffPolicy = EmployeeAuthenticationPolicy.fromEnvironment(const {
      'EMPLOYEE_ELIGIBLE_STATUS_KEYS': 't027-test-staff-active',
      'STAFF_LOGIN_MAX_ATTEMPTS': '4',
      'STAFF_LOGIN_WINDOW_SECONDS': '900',
      'STAFF_LOGIN_RATE_LIMIT_KEY': _staffRateKey,
    });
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
    final targetSession = await _createEmployeeSession(
      connection,
      target.accountId,
      customerPolicy,
      staffPolicy,
    );

    ApprovalPolicy policyFor(Connection db) => DatabaseApprovalPolicy(
      connection: db,
      eligibleStatusKeys: const {'t027-test-staff-active'},
      accountResourceKey: _credentialApprovalResource,
      accountScreenKey: _credentialApprovalAccountScreen,
    );
    server = await _startServer(
      connection: connection,
      customerPolicy: customerPolicy,
      staffPolicy: staffPolicy,
      approvalPolicy: policyFor(connection),
      tlsConfig: tlsConfig,
    );
    secondServer = await _startServer(
      connection: secondConnection,
      customerPolicy: customerPolicy,
      staffPolicy: staffPolicy,
      approvalPolicy: policyFor(secondConnection),
      tlsConfig: tlsConfig,
    );

    return _CredentialApprovalFixture(
      connection: connection,
      secondConnection: secondConnection,
      schema: schema,
      server: server,
      secondServer: secondServer,
      requesterId: requester.accountId,
      targetId: target.accountId,
      reviewerId: reviewer.accountId,
      requesterRoleId: requesterRoleId,
      targetRoleId: targetRoleId,
      reviewerRoleId: reviewerRoleId,
      approvalPermissionId: approvalPermissionId,
      requesterToken: requesterSession.token,
      reviewerToken: reviewerSession.token,
      targetToken: targetSession.token,
      originalUsername: originalUsername,
      originalPasswordHash: originalPasswordHash,
      requesterUsername: requesterUsername,
      requesterPassword: requesterPassword,
    );
  } catch (_) {
    await server?.close(force: true);
    await secondServer?.close(force: true);
    if (schemaCreated)
      await connection.execute('DROP SCHEMA "$schema" CASCADE');
    await closePostgresConnection(connection);
    if (secondConnection != null)
      await closePostgresConnection(secondConnection);
    rethrow;
  }
}

final class _CredentialApprovalFixture {
  const _CredentialApprovalFixture({
    required this.connection,
    required this.secondConnection,
    required this.schema,
    required this.server,
    required this.secondServer,
    required this.requesterId,
    required this.targetId,
    required this.reviewerId,
    required this.requesterRoleId,
    required this.targetRoleId,
    required this.reviewerRoleId,
    required this.approvalPermissionId,
    required this.requesterToken,
    required this.reviewerToken,
    required this.targetToken,
    required this.originalUsername,
    required this.originalPasswordHash,
    required this.requesterUsername,
    required this.requesterPassword,
  });

  final Connection connection;
  final Connection secondConnection;
  final String schema;
  final HttpServer server;
  final HttpServer secondServer;
  final int requesterId;
  final int targetId;
  final int reviewerId;
  final int requesterRoleId;
  final int targetRoleId;
  final int reviewerRoleId;
  final int approvalPermissionId;
  final String requesterToken;
  final String reviewerToken;
  final String targetToken;
  final String originalUsername;
  final String originalPasswordHash;
  final String requesterUsername;
  final String requesterPassword;

  Future<int> requestApproval(
    HttpClient client, {
    required String username,
  }) async {
    final result = await _send(
      client,
      server.port,
      'POST',
      '/api/admin/accounts/$targetId/credentials/approval',
      requesterToken,
      body: {'username': username},
    );
    expect(result.statusCode, HttpStatus.created);
    return result.jsonBody['approvalId'] as int;
  }

  Future<_HttpResult> review(
    HttpClient client,
    int approvalId,
    String token, {
    required bool approve,
  }) => _send(
    client,
    server.port,
    'POST',
    '$_approvalPath/$approvalId/review',
    token,
    body: {'decision': approve ? 'approve' : 'reject'},
  );

  Future<void> expectOriginalCredential() async {
    final rows = await connection.execute(
      Sql.named('''
        SELECT username, password_hash, credential_version
        FROM account_credentials
        WHERE account_id = @targetId
      '''),
      parameters: {'targetId': targetId},
    );
    expect(rows, hasLength(1));
    expect(rows.single[0], originalUsername);
    expect(rows.single[1], originalPasswordHash);
    expect(rows.single[2], 1);
  }

  Future<void> close() async {
    await server.close(force: true);
    await secondServer.close(force: true);
    try {
      await connection.execute('DROP SCHEMA "$schema" CASCADE');
    } finally {
      await closePostgresConnection(connection);
      await closePostgresConnection(secondConnection);
    }
  }
}

Future<int> _insertRole(
  Connection connection,
  String roleKey,
  String displayName, {
  required bool staff,
}) async {
  final rows = await connection.execute(
    Sql.named('''
      INSERT INTO roles (role_key, display_name, is_system_role, is_staff_role)
      VALUES (@roleKey, @displayName, FALSE, @isStaff)
      RETURNING role_id
    '''),
    parameters: {
      'roleKey': roleKey,
      'displayName': displayName,
      'isStaff': staff,
    },
  );
  return rows.single[0] as int;
}

Future<int> _insertPermission(
  Connection connection,
  String screenKey,
  String actionKey,
) async {
  final rows = await connection.execute(
    Sql.named('''
      INSERT INTO permissions (screen_key, action_key)
      VALUES (@screenKey, @actionKey)
      ON CONFLICT (screen_key, action_key)
      DO UPDATE SET action_key = EXCLUDED.action_key
      RETURNING permission_id
    '''),
    parameters: {'screenKey': screenKey, 'actionKey': actionKey},
  );
  return rows.single[0] as int;
}

Future<void> _grant(Connection connection, int roleId, int permissionId) {
  return connection.execute(
    Sql.named('''
      INSERT INTO role_permission_grants (role_id, permission_id)
      VALUES (@roleId, @permissionId)
    '''),
    parameters: {'roleId': roleId, 'permissionId': permissionId},
  );
}

Future<void> _insertScope(
  Connection connection,
  int accountId,
  String resourceKey,
  Object recordKey,
) {
  return connection.execute(
    Sql.named('''
      INSERT INTO account_resource_scopes (account_id, resource_key, record_key)
      VALUES (@accountId, @resourceKey, @recordKey)
    '''),
    parameters: {
      'accountId': accountId,
      'resourceKey': resourceKey,
      'recordKey': recordKey.toString(),
    },
  );
}

Future<HttpServer> _startServer({
  required Connection connection,
  required AccountEligibilityPolicy customerPolicy,
  required EmployeeAuthenticationPolicy staffPolicy,
  required ApprovalPolicy? approvalPolicy,
  ApiServerTlsConfig? tlsConfig,
}) async {
  final auditEvents = AuditEventStore(connection);
  final approvals = approvalPolicy == null
      ? null
      : SensitiveApprovalService(
          connection: connection,
          policy: approvalPolicy,
          auditEvents: auditEvents,
        );
  final sessionService = SessionService(
    connection: connection,
    auditEvents: auditEvents,
    policy: SessionPolicy.fromEnvironment(const {'SESSION_TTL_SECONDS': '600'}),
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
    authorization: AuthorizationService(AuthorizationRepository(connection)),
    employeeCredentialsRepository: EmployeeCredentialsRepository(connection),
    employeeAuthenticationPolicy: staffPolicy,
    passwordHasher: passwordHasher,
    roleScreenKey: 't027.unused.roles',
    roleResourceKey: 't027.unused.role-resource',
    accountScreenKey: 't027.unused.accounts',
    accountResourceKey: 't027.unused.account-resource',
    sensitiveApprovalService: approvals,
  );
  return startApiServer(
    customerOtpService: otpService,
    sessionService: sessionService,
    employeeAuthenticationService: employeeAuth,
    adminAccountManagementService: adminService,
    sensitiveApprovalService: approvals,
    tlsConfig: tlsConfig,
    allowInsecureHttpForTests: tlsConfig == null,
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
    policy: SessionPolicy.fromEnvironment(const {'SESSION_TTL_SECONDS': '600'}),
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
    'operationParameters': const <String, Object?>{},
  },
);

Future<_HttpResult> _send(
  HttpClient client,
  int port,
  String method,
  String path,
  String? token, {
  Map<String, Object?>? body,
  String scheme = 'http',
  String host = '127.0.0.1',
}) async {
  final request = await client.openUrl(
    method,
    Uri.parse('$scheme://$host:$port$path'),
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
  final Object? decoded = responseText.isEmpty
      ? null
      : jsonDecode(responseText);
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
    throw FormatException(
      'Missing PostgreSQL settings: ${missing.join(', ')}.',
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
    Map<String, Object?> operationParameters = const {},
    TxSession? transaction,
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
    TxSession? transaction,
  }) async =>
      reviewerAccountIds.contains(reviewerAccountId) &&
      operationKeys.contains(request.operationKey) &&
      resourceKeys.contains(request.targetResourceKey);

  @override
  Future<bool> canReview({
    required int reviewerAccountId,
    required ApprovalRequest request,
    required bool approve,
    TxSession? transaction,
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
