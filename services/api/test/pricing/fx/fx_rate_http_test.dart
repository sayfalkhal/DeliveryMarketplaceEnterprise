import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/accounts/admin/admin_account_management_service.dart';
import 'package:delivery_marketplace_api/accounts/eligibility/account_eligibility_policy.dart';
import 'package:delivery_marketplace_api/accounts/employee_credentials_repository.dart';
import 'package:delivery_marketplace_api/approvals/database_approval_policy.dart';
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
import 'package:delivery_marketplace_api/http/pricing/fx/fx_rate_routes.dart';
import 'package:delivery_marketplace_api/http/server.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_repository.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_service.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _staffStatus = 't041-test-staff-active';
const _customerStatus = 't041-test-customer-active';
const _otpHmacKey = 't041-test-only-otp-hmac-key-at-least-32-bytes';
const _staffRateKey = 't041-test-only-staff-rate-key-at-least-32-bytes';

void main() {
  test('FX version lifecycle, scope, approval, conversion, and immutable DB state', () async {
    final settings = _connectionSettings(Platform.environment);
    final connection = await _connectOrFail(settings);
    Connection? secondConnection;
    HttpServer? server;
    HttpServer? secondServer;
    HttpClient? client;
    final schema = 't041_fx_${pid}_${DateTime.now().microsecondsSinceEpoch}';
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
      final requester = await accounts.createAccount(
        roleKey: 'admin',
        status: _staffStatus,
      );
      final reviewer = await accounts.createAccount(
        roleKey: 'supervisor',
        status: _staffStatus,
      );
      final customer = await accounts.createAccount(
        roleKey: 'customer',
        status: _customerStatus,
      );
      await connection.execute(
        Sql.named(
          'UPDATE accounts SET phone_number = @phone WHERE account_id = @id',
        ),
        parameters: {'phone': '+15554100001', 'id': customer.accountId},
      );

      await _grant(
        connection,
        requester.accountId,
        screenKey: FxRateService.screenKey,
        actionKey: 'view',
      );
      await _grant(
        connection,
        requester.accountId,
        screenKey: FxRateService.screenKey,
        actionKey: 'add',
      );
      await _grant(
        connection,
        requester.accountId,
        screenKey: FxRateService.screenKey,
        actionKey: 'edit',
      );
      await _grant(
        connection,
        reviewer.accountId,
        screenKey: DatabaseApprovalPolicy.approvalScreenKey,
        actionKey: DatabaseApprovalPolicy.approvalActionKey,
      );

      final customerPolicy = AccountEligibilityPolicy.fromEnvironment(const {
        'CUSTOMER_ELIGIBLE_STATUS_KEYS': _customerStatus,
      });
      final employeePolicy = EmployeeAuthenticationPolicy.fromEnvironment(
        const {
          'EMPLOYEE_ELIGIBLE_STATUS_KEYS': _staffStatus,
          'STAFF_LOGIN_MAX_ATTEMPTS': '4',
          'STAFF_LOGIN_WINDOW_SECONDS': '900',
          'STAFF_LOGIN_RATE_LIMIT_KEY': _staffRateKey,
        },
      );
      final auditEvents = AuditEventStore(connection);
      final sessionPolicy = SessionPolicy.fromEnvironment(const {
        'SESSION_TTL_SECONDS': '600',
      });
      final sessions = SessionService(
        connection: connection,
        auditEvents: auditEvents,
        policy: sessionPolicy,
        customerEligibilityPolicy: customerPolicy,
        employeeEligibilityPolicy: employeePolicy,
      );
      final requesterSession = (await sessions.createEmployeeSession(
        accountId: requester.accountId,
      ))!;
      final reviewerSession = (await sessions.createEmployeeSession(
        accountId: reviewer.accountId,
      ))!;
      final customerSession = (await sessions.createSession(
        customer: VerifiedCustomerPhone(
          accountId: customer.accountId,
          phoneNumber: '+15554100001',
        ),
      ))!;

      final approvals = _approvalService(connection);
      final apiServer = await _startServer(
        connection: connection,
        sessions: sessions,
        auditEvents: auditEvents,
        customerPolicy: customerPolicy,
        employeePolicy: employeePolicy,
        approvals: approvals,
      );
      server = apiServer;
      final secondAuditEvents = AuditEventStore(secondConnection);
      final secondSessions = SessionService(
        connection: secondConnection,
        auditEvents: secondAuditEvents,
        policy: sessionPolicy,
        customerEligibilityPolicy: customerPolicy,
        employeeEligibilityPolicy: employeePolicy,
      );
      final secondApprovals = _approvalService(secondConnection);
      secondServer = await _startServer(
        connection: secondConnection,
        sessions: secondSessions,
        auditEvents: secondAuditEvents,
        customerPolicy: customerPolicy,
        employeePolicy: employeePolicy,
        approvals: secondApprovals,
      );
      client = HttpClient();

      final noBearer = await _send(
        client,
        server.port,
        'GET',
        '/api/admin/pricing/fx/versions',
        null,
      );
      expect(noBearer.statusCode, HttpStatus.unauthorized);
      final customerAccess = await _send(
        client,
        server.port,
        'GET',
        '/api/admin/pricing/fx/versions',
        customerSession.token,
      );
      expect(customerAccess.statusCode, HttpStatus.unauthorized);
      final reviewerWithoutFxView = await _send(
        client,
        server.port,
        'GET',
        '/api/admin/pricing/fx/versions',
        reviewerSession.token,
      );
      expect(reviewerWithoutFxView.statusCode, HttpStatus.forbidden);

      final initialCount = await _versionCount(connection);
      final nonStringEffectiveFrom = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fx/versions',
        requesterSession.token,
        body: {..._draftBody(), 'effectiveFrom': 42},
      );
      expect(nonStringEffectiveFrom.statusCode, HttpStatus.badRequest);
      final localEffectiveFrom = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fx/versions',
        requesterSession.token,
        body: {..._draftBody(), 'effectiveFrom': '2026-12-23T08:00:00'},
      );
      expect(localEffectiveFrom.statusCode, HttpStatus.badRequest);
      final missingMargin = _draftBody()..remove('marginNumerator');
      final missingRateOrMargin = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fx/versions',
        requesterSession.token,
        body: missingMargin,
      );
      expect(missingRateOrMargin.statusCode, HttpStatus.badRequest);
      expect(await _versionCount(connection), initialCount);

      final create = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fx/versions',
        requesterSession.token,
        body: _draftBody(
          effectiveFrom: DateTime.now().toUtc().subtract(
            const Duration(days: 1),
          ),
        ),
      );
      expect(create.statusCode, HttpStatus.created);
      final firstVersion = create.jsonBody['version'] as Map<String, dynamic>;
      final firstId = firstVersion['fxRateVersionId'] as int;
      expect(firstVersion['state'], 'draft');
      expect(firstVersion['approvalId'], isNull);
      expect(firstVersion['rateNumerator'], '15000');
      expect(firstVersion['marginNumerator'], '1');

      final listedDrafts = await _send(
        client,
        server.port,
        'GET',
        '/api/admin/pricing/fx/versions',
        requesterSession.token,
      );
      expect(listedDrafts.statusCode, HttpStatus.ok);
      expect(
        (listedDrafts.jsonBody['versions'] as List)
            .cast<Map<String, dynamic>>()
            .single['state'],
        'draft',
      );

      await expectLater(
        connection.execute(
          Sql.named('''
              UPDATE fx_rate_versions
              SET state = 'approved'
              WHERE fx_rate_version_id = @versionId
            '''),
          parameters: {'versionId': firstId},
        ),
        throwsA(anything),
      );
      expect(await _versionState(connection, firstId), 'draft');

      final approvalRequestPath =
          '/api/admin/pricing/fx/versions/$firstId/approval';
      final concurrentApprovalRequests = await Future.wait([
        _send(
          client,
          server.port,
          'POST',
          approvalRequestPath,
          requesterSession.token,
          body: const <String, Object?>{},
        ),
        _send(
          client,
          secondServer.port,
          'POST',
          approvalRequestPath,
          requesterSession.token,
          body: const <String, Object?>{},
        ),
      ]);
      expect(
        concurrentApprovalRequests.map((result) => result.statusCode).toSet(),
        {HttpStatus.ok, HttpStatus.conflict},
      );
      final pendingResult = concurrentApprovalRequests.singleWhere(
        (result) => result.statusCode == HttpStatus.ok,
      );
      final pending = pendingResult.jsonBody['version'] as Map<String, dynamic>;
      expect(pending['state'], 'pending');
      final approvalId = pending['approvalId'] as int;
      final pendingApprovalCount = await connection.execute(
        Sql.named('''
            SELECT COUNT(*) FROM sensitive_approval_requests
            WHERE operation_key = @operationKey
              AND target_record_key = @versionId
          '''),
        parameters: {
          'operationKey': FxRateService.activationOperationKey,
          'versionId': firstId.toString(),
        },
      );
      expect(pendingApprovalCount.single[0], 1);

      final activationBody = {'approvalId': approvalId};
      final activateBeforeReview = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fx/versions/$firstId/activate',
        requesterSession.token,
        body: activationBody,
      );
      expect(activateBeforeReview.statusCode, HttpStatus.conflict);
      final requesterSelfReview = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/approvals/$approvalId/review',
        requesterSession.token,
        body: const {'decision': 'approve'},
      );
      expect(requesterSelfReview.statusCode, HttpStatus.forbidden);
      final reviewerMissingScope = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/approvals/$approvalId/review',
        reviewerSession.token,
        body: const {'decision': 'approve'},
      );
      expect(reviewerMissingScope.statusCode, HttpStatus.forbidden);

      await _insertScope(
        connection,
        reviewer.accountId,
        FxRateRepository.resourceKey,
        firstId.toString(),
      );
      final pendingApprovalList = await _send(
        client,
        server.port,
        'GET',
        '/api/admin/approvals',
        reviewerSession.token,
      );
      expect(pendingApprovalList.statusCode, HttpStatus.ok);
      expect(
        (pendingApprovalList.jsonBody['requests'] as List)
            .cast<Map<String, dynamic>>()
            .single['operationKey'],
        FxRateService.activationOperationKey,
      );
      final reviewed = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/approvals/$approvalId/review',
        reviewerSession.token,
        body: const {'decision': 'approve'},
      );
      expect(reviewed.statusCode, HttpStatus.ok);

      final concurrentActivations = await Future.wait([
        _send(
          client,
          server.port,
          'POST',
          '/api/admin/pricing/fx/versions/$firstId/activate',
          requesterSession.token,
          body: activationBody,
        ),
        _send(
          client,
          secondServer.port,
          'POST',
          '/api/admin/pricing/fx/versions/$firstId/activate',
          requesterSession.token,
          body: activationBody,
        ),
      ]);
      expect(concurrentActivations.map((result) => result.statusCode).toSet(), {
        HttpStatus.ok,
        HttpStatus.conflict,
      });
      expect(await _versionState(connection, firstId), 'approved');
      final consumedApproval = await connection.execute(
        Sql.named('''
            SELECT status, execution_audit_event_id
            FROM sensitive_approval_requests WHERE approval_id = @approvalId
          '''),
        parameters: {'approvalId': approvalId},
      );
      expect(consumedApproval.single[0], 'consumed');
      expect(consumedApproval.single[1], isA<int>());
      final activationAudit = await connection.execute(
        Sql.named('''
            SELECT operation_key, result_key
            FROM audit_events
            WHERE event_id = @eventId
          '''),
        parameters: {'eventId': consumedApproval.single[1]},
      );
      expect(activationAudit.single, [
        FxRateService.activationOperationKey,
        'success',
      ]);

      final conversion = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fx/convert',
        requesterSession.token,
        body: {'versionId': firstId, 'sourceMinor': 1250},
      );
      expect(conversion.statusCode, HttpStatus.ok);
      expect(conversion.jsonBody, {
        'versionId': firstId,
        'sourceCurrency': 'USD',
        'targetCurrency': 'LBP',
        'sourceMinor': 1250,
        'targetMinor': 206250,
        'rateNumerator': '15000',
        'rateDenominator': '1',
        'marginNumerator': '1',
        'marginDenominator': '10',
        'roundingMode': 'halfUp',
        'effectiveFrom': firstVersion['effectiveFrom'],
      });
      final outOfRangeSource = await _sendRaw(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fx/convert',
        requesterSession.token,
        '{"versionId":$firstId,"sourceMinor":9223372036854775808}',
      );
      expect(outOfRangeSource.statusCode, HttpStatus.badRequest);

      final updateTermsSql = await _tryMutation(
        connection,
        Sql.named('''
            UPDATE fx_rate_versions SET rate_numerator = '15001'
            WHERE fx_rate_version_id = @versionId
          '''),
        {'versionId': firstId},
      );
      expect(updateTermsSql, isFalse);
      final deleteVersionSql = await _tryMutation(
        connection,
        Sql.named(
          'DELETE FROM fx_rate_versions WHERE fx_rate_version_id = @versionId',
        ),
        {'versionId': firstId},
      );
      expect(deleteVersionSql, isFalse);
      final truncateVersionsSql = await _tryMutation(
        connection,
        Sql.named('TRUNCATE fx_rate_versions'),
        const {},
      );
      expect(truncateVersionsSql, isFalse);
      expect(await _versionState(connection, firstId), 'approved');

      final rejectionCreate = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fx/versions',
        requesterSession.token,
        body: _draftBody(
          rateNumerator: 16000,
          effectiveFrom: DateTime.now().toUtc().subtract(
            const Duration(days: 2),
          ),
        ),
      );
      expect(rejectionCreate.statusCode, HttpStatus.created);
      final rejectedId =
          (rejectionCreate.jsonBody['version']
                  as Map<String, dynamic>)['fxRateVersionId']
              as int;
      final rejectionPending = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fx/versions/$rejectedId/approval',
        requesterSession.token,
        body: const <String, Object?>{},
      );
      expect(rejectionPending.statusCode, HttpStatus.ok);
      final rejectionApprovalId =
          (rejectionPending.jsonBody['version']
                  as Map<String, dynamic>)['approvalId']
              as int;
      await _insertScope(
        connection,
        reviewer.accountId,
        FxRateRepository.resourceKey,
        rejectedId.toString(),
      );
      final rejected = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/approvals/$rejectionApprovalId/review',
        reviewerSession.token,
        body: const {'decision': 'reject'},
      );
      expect(rejected.statusCode, HttpStatus.ok);
      expect(await _versionState(connection, rejectedId), 'rejected');
      final rejectedApprovalState = await connection.execute(
        Sql.named('''
            SELECT status FROM sensitive_approval_requests
            WHERE approval_id = @approvalId
          '''),
        parameters: {'approvalId': rejectionApprovalId},
      );
      expect(rejectedApprovalState.single[0], 'rejected');
      final rejectedActivation = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fx/versions/$rejectedId/activate',
        requesterSession.token,
        body: {'approvalId': rejectionApprovalId},
      );
      expect(rejectedActivation.statusCode, HttpStatus.conflict);
      expect(await _versionState(connection, rejectedId), 'rejected');

      final newerCreate = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fx/versions',
        requesterSession.token,
        body: _draftBody(
          rateNumerator: 18000,
          effectiveFrom: DateTime.now().toUtc().subtract(
            const Duration(hours: 1),
          ),
        ),
      );
      expect(newerCreate.statusCode, HttpStatus.created);
      final newerId =
          (newerCreate.jsonBody['version']
                  as Map<String, dynamic>)['fxRateVersionId']
              as int;
      final newerPending = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fx/versions/$newerId/approval',
        requesterSession.token,
        body: const <String, Object?>{},
      );
      expect(newerPending.statusCode, HttpStatus.ok);
      final newerApprovalId =
          (newerPending.jsonBody['version']
                  as Map<String, dynamic>)['approvalId']
              as int;
      await _insertScope(
        connection,
        reviewer.accountId,
        FxRateRepository.resourceKey,
        newerId.toString(),
      );
      final approveNewer = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/approvals/$newerApprovalId/review',
        reviewerSession.token,
        body: const {'decision': 'approve'},
      );
      expect(approveNewer.statusCode, HttpStatus.ok);
      final activateNewer = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fx/versions/$newerId/activate',
        requesterSession.token,
        body: {'approvalId': newerApprovalId},
      );
      expect(activateNewer.statusCode, HttpStatus.ok);

      final historicalRead = await _send(
        client,
        server.port,
        'GET',
        '/api/admin/pricing/fx/versions',
        requesterSession.token,
      );
      expect(historicalRead.statusCode, HttpStatus.ok);
      final historyVersions = (historicalRead.jsonBody['versions'] as List)
          .cast<Map<String, dynamic>>();
      expect(historyVersions.first['fxRateVersionId'], newerId);
      expect(
        historyVersions.any((version) => version['fxRateVersionId'] == firstId),
        isTrue,
      );
      final historicalConversion = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fx/convert',
        requesterSession.token,
        body: {'versionId': firstId, 'sourceMinor': 1250},
      );
      expect(historicalConversion.statusCode, HttpStatus.ok);
      expect(historicalConversion.jsonBody['versionId'], firstId);
      expect(historicalConversion.jsonBody['targetMinor'], 206250);
      expect(historicalConversion.jsonBody['rateNumerator'], '15000');

      final futureCreate = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fx/versions',
        requesterSession.token,
        body: _draftBody(
          rateNumerator: 17000,
          effectiveFrom: DateTime.now().toUtc().add(const Duration(days: 1)),
        ),
      );
      expect(futureCreate.statusCode, HttpStatus.created);
      final futureId =
          (futureCreate.jsonBody['version']
                  as Map<String, dynamic>)['fxRateVersionId']
              as int;
      final futurePending = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fx/versions/$futureId/approval',
        requesterSession.token,
        body: const <String, Object?>{},
      );
      expect(futurePending.statusCode, HttpStatus.ok);
      final futureApprovalId =
          (futurePending.jsonBody['version']
                  as Map<String, dynamic>)['approvalId']
              as int;
      await _insertScope(
        connection,
        reviewer.accountId,
        FxRateRepository.resourceKey,
        futureId.toString(),
      );
      final approveFuture = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/approvals/$futureApprovalId/review',
        reviewerSession.token,
        body: const {'decision': 'approve'},
      );
      expect(approveFuture.statusCode, HttpStatus.ok);
      final activateFuture = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fx/versions/$futureId/activate',
        requesterSession.token,
        body: {'approvalId': futureApprovalId},
      );
      expect(activateFuture.statusCode, HttpStatus.ok);
      final futureConversion = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fx/convert',
        requesterSession.token,
        body: {'versionId': futureId, 'sourceMinor': 1250},
      );
      expect(futureConversion.statusCode, HttpStatus.conflict);
    } finally {
      client?.close(force: true);
      if (server != null) await server.close(force: true);
      if (secondServer != null) await secondServer.close(force: true);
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
  });
}

Map<String, Object?> _draftBody({
  int rateNumerator = 15000,
  DateTime? effectiveFrom,
}) => {
  'sourceCurrency': 'USD',
  'targetCurrency': 'LBP',
  'rateNumerator': rateNumerator.toString(),
  'rateDenominator': '1',
  'marginNumerator': '1',
  'marginDenominator': '10',
  'roundingMode': 'halfUp',
  'effectiveFrom': (effectiveFrom ?? DateTime.now().toUtc()).toIso8601String(),
};

Future<int> _versionCount(Connection connection) async {
  final rows = await connection.execute(
    'SELECT COUNT(*) FROM fx_rate_versions',
  );
  return rows.single[0] as int;
}

Future<String?> _versionState(Connection connection, int versionId) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT state FROM fx_rate_versions WHERE fx_rate_version_id = @versionId
    '''),
    parameters: {'versionId': versionId},
  );
  return rows.isEmpty ? null : rows.single[0] as String;
}

Future<bool> _tryMutation(
  Connection connection,
  Sql sql,
  Map<String, Object?> parameters,
) async {
  try {
    await connection.execute(sql, parameters: parameters);
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> _grant(
  Connection connection,
  int accountId, {
  required String screenKey,
  required String actionKey,
}) async {
  final roleRows = await connection.execute(
    Sql.named('SELECT role_id FROM accounts WHERE account_id = @accountId'),
    parameters: {'accountId': accountId},
  );
  final permissionRows = await connection.execute(
    Sql.named('''
      SELECT permission_id FROM permissions
      WHERE screen_key = @screenKey AND action_key = @actionKey
    '''),
    parameters: {'screenKey': screenKey, 'actionKey': actionKey},
  );
  expect(roleRows, hasLength(1));
  expect(permissionRows, hasLength(1));
  await connection.execute(
    Sql.named('''
      INSERT INTO role_permission_grants (role_id, permission_id)
      VALUES (@roleId, @permissionId)
      ON CONFLICT (role_id, permission_id) DO NOTHING
    '''),
    parameters: {
      'roleId': roleRows.single[0],
      'permissionId': permissionRows.single[0],
    },
  );
}

Future<void> _insertScope(
  Connection connection,
  int accountId,
  String resourceKey,
  String recordKey,
) => connection.execute(
  Sql.named('''
    INSERT INTO account_resource_scopes (account_id, resource_key, record_key)
    VALUES (@accountId, @resourceKey, @recordKey)
    ON CONFLICT (account_id, resource_key, record_key) DO NOTHING
  '''),
  parameters: {
    'accountId': accountId,
    'resourceKey': resourceKey,
    'recordKey': recordKey,
  },
);

SensitiveApprovalService _approvalService(Connection connection) {
  final policy = DatabaseApprovalPolicy(
    connection: connection,
    eligibleStatusKeys: const {_staffStatus},
    accountResourceKey: 't041.unused.account-resource',
    accountScreenKey: 't041.unused.accounts',
  );
  return SensitiveApprovalService(
    connection: connection,
    policy: policy,
    auditEvents: AuditEventStore(connection),
  );
}

Future<HttpServer> _startServer({
  required Connection connection,
  required SessionService sessions,
  required AuditEventStore auditEvents,
  required AccountEligibilityPolicy customerPolicy,
  required EmployeeAuthenticationPolicy employeePolicy,
  required SensitiveApprovalService approvals,
}) async {
  final authorization = AuthorizationService(
    AuthorizationRepository(connection),
  );
  final passwordHasher = Argon2idPasswordHasher();
  final employeeCredentials = EmployeeCredentialsRepository(connection);
  final employeeAuth = EmployeeAuthenticationService(
    auditEvents: auditEvents,
    credentials: employeeCredentials,
    passwordHasher: passwordHasher,
    policy: employeePolicy,
    sessions: sessions,
    clock: DateTime.now,
  );
  final adminAccounts = AdminAccountManagementService(
    connection: connection,
    auditEventStore: auditEvents,
    authorization: authorization,
    employeeCredentialsRepository: employeeCredentials,
    employeeAuthenticationPolicy: employeePolicy,
    passwordHasher: passwordHasher,
    roleScreenKey: 't041.unused.roles',
    roleResourceKey: 't041.unused.role-resource',
    accountScreenKey: 't041.unused.accounts',
    accountResourceKey: 't041.unused.account-resource',
    sensitiveApprovalService: approvals,
  );
  final fxRates = FxRateService(
    repository: FxRateRepository(connection),
    authorization: authorization,
    approvals: approvals,
  );
  final customerOtp = CustomerOtpService(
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
  return startApiServer(
    customerOtpService: customerOtp,
    sessionService: sessions,
    employeeAuthenticationService: employeeAuth,
    adminAccountManagementService: adminAccounts,
    sensitiveApprovalService: approvals,
    fxRateRoutes: FxRateRoutes(fxRates),
    allowInsecureHttpForTests: true,
    address: InternetAddress.loopbackIPv4,
    port: 0,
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
      'Missing required PostgreSQL settings: ${missing.join(', ')}.',
    );
  }
  final port = int.tryParse(environment['PGPORT'] ?? '5432');
  if (port == null || port < 1 || port > 65535) {
    throw const FormatException('PGPORT is invalid.');
  }
  final sslMode = switch (environment['PGSSLMODE']) {
    null || 'require' => SslMode.require,
    'disable' => SslMode.disable,
    _ => throw const FormatException('PGSSLMODE is invalid.'),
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
  final decoded = responseText.isEmpty ? null : jsonDecode(responseText);
  return _HttpResult(
    response.statusCode,
    responseText,
    decoded is Map<String, dynamic> ? decoded : const <String, dynamic>{},
  );
}

Future<_HttpResult> _sendRaw(
  HttpClient client,
  int port,
  String method,
  String path,
  String? token,
  String body,
) async {
  final request = await client.openUrl(
    method,
    Uri.parse('http://127.0.0.1:$port$path'),
  );
  if (token != null) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  }
  request.headers.contentType = ContentType.json;
  request.write(body);
  final response = await request.close();
  final responseText = await utf8.decoder.bind(response).join();
  final decoded = responseText.isEmpty ? null : jsonDecode(responseText);
  return _HttpResult(
    response.statusCode,
    responseText,
    decoded is Map<String, dynamic> ? decoded : const <String, dynamic>{},
  );
}

final class _ConnectionSettings {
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
  const _HttpResult(this.statusCode, this.body, this.jsonBody);

  final int statusCode;
  final String body;
  final Map<String, dynamic> jsonBody;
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
