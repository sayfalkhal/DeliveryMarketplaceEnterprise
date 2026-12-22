import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/accounts/admin/admin_account_management_service.dart';
import 'package:delivery_marketplace_api/accounts/employee_credentials_repository.dart';
import 'package:delivery_marketplace_api/accounts/eligibility/account_eligibility_policy.dart';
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
import 'package:delivery_marketplace_api/http/server.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _schemaPrefix = 't030_identity_security';
const _accountResource = 't030.account-record';
const _roleResource = 't030.role-record';
const _otpKey = 't030-integration-otp-hmac-key-at-least-32-bytes';
const _staffRateKey = 't030-integration-staff-rate-key-at-least-32-bytes';
const _loginPassword = 't030-test-only-login-password';
const _reviewerPassword = 't030-test-only-reviewer-password';
const _newCredentialPassword = 't030-test-only-new-credential-password';
const _newCredentialUsername = 't030.credential.target';
const _customerOtpCode = '123456';
const _customerPhone = '+15553000001';

void main() {
  test('identity and security HTTP flow applies dynamic grants and approved credentials without leaking secrets', () async {
    final settings = _connectionSettings(Platform.environment);
    final connection = await _connectOrFail(settings);
    HttpServer? server;
    HttpClient? client;
    final schema =
        '${_schemaPrefix}_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;

    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );

      final noScopeRoleId = await _insertRole(
        connection,
        't030.no-scope-creator.$pid',
        'T030 No Scope Creator',
      );
      final accounts = AccountRepository(connection);
      final requester = await accounts.createAccount(
        roleKey: 'admin',
        status: 't030-staff-active',
      );
      final reviewer = await accounts.createAccount(
        roleKey: 'supervisor',
        status: 't030-staff-active',
      );
      final deniedActor = await accounts.createAccount(
        roleKey: 'data_entry',
        status: 't030-staff-active',
      );
      final target = await accounts.createAccount(
        roleKey: 'supervisor',
        status: 't030-staff-active',
      );
      final customer = await accounts.createAccount(
        roleKey: 'customer',
        status: 't030-customer-active',
      );
      final noScopeCreator = await accounts.createAccount(
        roleKey: 't030.no-scope-creator.$pid',
        status: 't030-staff-active',
      );
      await connection.execute(
        Sql.named('''
            UPDATE accounts SET phone_number = @phone
            WHERE account_id = @accountId
          '''),
        parameters: {'phone': _customerPhone, 'accountId': customer.accountId},
      );

      final adminRoleId = await _roleId(connection, 'admin');
      final reviewerRoleId = await _roleId(connection, 'supervisor');
      final deniedRoleId = await _roleId(connection, 'data_entry');
      final permissions = <String, int>{};
      for (final entry in const [
        ('admin.accounts', 'view'),
        ('admin.accounts', 'add'),
        ('admin.accounts', 'edit'),
        ('admin.roles', 'view'),
        ('admin.roles', 'add'),
        ('admin.roles', 'edit'),
        ('admin.approvals', 'approve'),
      ]) {
        permissions['${entry.$1}/${entry.$2}'] = await _insertPermission(
          connection,
          entry.$1,
          entry.$2,
        );
      }
      for (final key in [
        'admin.accounts/view',
        'admin.accounts/add',
        'admin.accounts/edit',
        'admin.roles/view',
        'admin.roles/add',
        'admin.roles/edit',
      ]) {
        await _grant(connection, adminRoleId, permissions[key]!);
      }
      await _grant(
        connection,
        reviewerRoleId,
        permissions['admin.approvals/approve']!,
      );
      await _grant(
        connection,
        deniedRoleId,
        permissions['admin.accounts/view']!,
      );
      await _grant(
        connection,
        noScopeRoleId,
        permissions['admin.accounts/view']!,
      );
      await _grant(
        connection,
        noScopeRoleId,
        permissions['admin.accounts/add']!,
      );
      await _grant(connection, noScopeRoleId, permissions['admin.roles/view']!);
      final overgrantRoleId = await _insertRole(
        connection,
        't030.overgrant.$pid',
        'T030 Overgrant',
      );
      await _grant(
        connection,
        overgrantRoleId,
        permissions['admin.approvals/approve']!,
      );
      await _insertScope(
        connection,
        requester.accountId,
        _roleResource,
        adminRoleId,
      );
      await _insertScope(
        connection,
        requester.accountId,
        _accountResource,
        target.accountId,
      );
      await _insertScope(
        connection,
        reviewer.accountId,
        _accountResource,
        target.accountId,
      );
      await _insertScope(
        connection,
        requester.accountId,
        _roleResource,
        await _roleId(connection, 'customer'),
      );
      await _insertScope(
        connection,
        requester.accountId,
        _roleResource,
        overgrantRoleId,
      );

      final hasher = Argon2idPasswordHasher();
      final credentialRepository = EmployeeCredentialsRepository(connection);
      const requesterUsername = 't030.requester';
      const reviewerUsername = 't030.reviewer';
      const deniedUsername = 't030.denied';
      for (final entry in [
        (requester.accountId, requesterUsername, _loginPassword),
        (reviewer.accountId, reviewerUsername, _reviewerPassword),
        (deniedActor.accountId, deniedUsername, _loginPassword),
        (
          noScopeCreator.accountId,
          't030.no-scope-creator.login',
          _loginPassword,
        ),
      ]) {
        final inserted = await credentialRepository.createForAccount(
          accountId: entry.$1,
          username: entry.$2,
          passwordHash: await hasher.hash(entry.$3),
        );
        expect(inserted, isTrue);
      }

      final customerPolicy = AccountEligibilityPolicy.fromEnvironment(const {
        'CUSTOMER_ELIGIBLE_STATUS_KEYS': 't030-customer-active',
      });
      final staffPolicy = EmployeeAuthenticationPolicy.fromEnvironment(const {
        'EMPLOYEE_ELIGIBLE_STATUS_KEYS': 't030-staff-active',
        'STAFF_LOGIN_MAX_ATTEMPTS': '4',
        'STAFF_LOGIN_WINDOW_SECONDS': '900',
        'STAFF_LOGIN_RATE_LIMIT_KEY': _staffRateKey,
      });
      final auditEvents = AuditEventStore(connection);
      final sessions = SessionService(
        connection: connection,
        auditEvents: auditEvents,
        policy: SessionPolicy.fromEnvironment(const {
          'SESSION_TTL_SECONDS': '600',
        }),
        customerEligibilityPolicy: customerPolicy,
        employeeEligibilityPolicy: staffPolicy,
      );
      final approvals = SensitiveApprovalService(
        connection: connection,
        policy: DatabaseApprovalPolicy(
          connection: connection,
          eligibleStatusKeys: staffPolicy.eligibleStatusKeys,
          accountResourceKey: _accountResource,
          accountScreenKey: 'admin.accounts',
        ),
        auditEvents: auditEvents,
      );
      final employeeAuth = EmployeeAuthenticationService(
        credentials: credentialRepository,
        auditEvents: auditEvents,
        passwordHasher: hasher,
        policy: staffPolicy,
        sessions: sessions,
        clock: DateTime.now,
      );
      final management = AdminAccountManagementService(
        connection: connection,
        auditEventStore: auditEvents,
        authorization: AuthorizationService(
          AuthorizationRepository(connection),
        ),
        employeeCredentialsRepository: credentialRepository,
        employeeAuthenticationPolicy: staffPolicy,
        passwordHasher: hasher,
        roleScreenKey: 'admin.roles',
        roleResourceKey: _roleResource,
        accountScreenKey: 'admin.accounts',
        accountResourceKey: _accountResource,
        sensitiveApprovalService: approvals,
      );
      final otpTransport = _RecordingOtpTransport();
      final otpService = CustomerOtpService(
        auditEvents: auditEvents,
        challenges: CustomerOtpChallenges(
          connection: connection,
          auditEvents: auditEvents,
          hmacKey: utf8.encode(_otpKey),
          eligibilityPolicy: customerPolicy,
          now: DateTime.now,
        ),
        transport: otpTransport,
        policy: OtpPolicy.fromEnvironment(const {
          'OTP_VALIDITY_SECONDS': '120',
          'OTP_MAX_ATTEMPTS': '3',
          'OTP_CODE_LENGTH': '6',
          'OTP_RESEND_WINDOW_SECONDS': '600',
          'OTP_RESEND_MAX_REQUESTS': '3',
        }),
        codeGenerator: const _FixedCodeGenerator(_customerOtpCode),
      );
      server = await startApiServer(
        customerOtpService: otpService,
        sessionService: sessions,
        employeeAuthenticationService: employeeAuth,
        adminAccountManagementService: management,
        sensitiveApprovalService: approvals,
        allowInsecureHttpForTests: true,
        address: InternetAddress.loopbackIPv4,
        port: 0,
      );
      final base = Uri(
        scheme: 'http',
        host: server.address.address,
        port: server.port,
      );
      client = HttpClient();

      final requesterLogin = await _send(
        client,
        base,
        'POST',
        '/api/admin/auth/login',
        body: {'username': requesterUsername, 'password': _loginPassword},
      );
      expect(requesterLogin.statusCode, HttpStatus.ok);
      expect(requesterLogin.jsonBody.keys.toSet(), {
        'token',
        'sessionId',
        'expiresAt',
      });
      final requesterToken = requesterLogin.jsonBody['token'] as String;
      expect(requesterToken, isNotEmpty);
      final requesterSessionId = requesterLogin.jsonBody['sessionId'] as int;
      final whoAmI = await _send(
        client,
        base,
        'GET',
        '/api/admin/auth/me',
        token: requesterToken,
      );
      expect(whoAmI.statusCode, HttpStatus.ok);
      expect(whoAmI.jsonBody['accountId'], requester.accountId);

      final reviewerLogin = await _send(
        client,
        base,
        'POST',
        '/api/admin/auth/login',
        body: {'username': reviewerUsername, 'password': _reviewerPassword},
      );
      expect(reviewerLogin.statusCode, HttpStatus.ok);
      final reviewerToken = reviewerLogin.jsonBody['token'] as String;
      final deniedLogin = await _send(
        client,
        base,
        'POST',
        '/api/admin/auth/login',
        body: {'username': deniedUsername, 'password': _loginPassword},
      );
      expect(deniedLogin.statusCode, HttpStatus.ok);
      final deniedToken = deniedLogin.jsonBody['token'] as String;
      final noScopeLogin = await _send(
        client,
        base,
        'POST',
        '/api/admin/auth/login',
        body: {
          'username': 't030.no-scope-creator.login',
          'password': _loginPassword,
        },
      );
      expect(noScopeLogin.statusCode, HttpStatus.ok);
      final noScopeToken = noScopeLogin.jsonBody['token'] as String;

      final otpRequest = await _send(
        client,
        base,
        'POST',
        '/api/auth/request-otp',
        body: {'phoneNumber': _customerPhone},
      );
      expect(otpRequest.statusCode, HttpStatus.ok);
      expect(otpRequest.responseText, isNot(contains(_customerOtpCode)));
      expect(otpTransport.sentCodes, [_customerOtpCode]);
      final customerLogin = await _send(
        client,
        base,
        'POST',
        '/api/auth/verify',
        body: {
          'challengeId': otpRequest.jsonBody['challengeId'],
          'code': otpTransport.sentCodes.single,
        },
      );
      expect(customerLogin.statusCode, HttpStatus.ok);
      expect(customerLogin.responseText, isNot(contains(_customerOtpCode)));
      final customerIdentity = await _send(
        client,
        base,
        'GET',
        '/api/me',
        token: customerLogin.jsonBody['token'] as String,
      );
      expect(customerIdentity.statusCode, HttpStatus.ok);
      expect(customerIdentity.jsonBody['accountId'], customer.accountId);

      final deniedResponse = await _send(
        client,
        base,
        'GET',
        '/api/admin/roles',
        token: deniedToken,
      );
      expect(deniedResponse.statusCode, HttpStatus.forbidden);
      expect(deniedResponse.responseText, isNot(contains(_loginPassword)));
      final deniedRoleKey = 't030.denied.$pid';
      final deniedRoleCreate = await _send(
        client,
        base,
        'POST',
        '/api/admin/roles',
        token: deniedToken,
        body: {'roleKey': deniedRoleKey, 'displayName': 'T030 denied create'},
      );
      expect(deniedRoleCreate.statusCode, HttpStatus.forbidden);
      final deniedRoleRows = await connection.execute(
        Sql.named('SELECT role_id FROM roles WHERE role_key = @roleKey'),
        parameters: {'roleKey': deniedRoleKey},
      );
      expect(deniedRoleRows, isEmpty);

      final roleCreate = await _send(
        client,
        base,
        'POST',
        '/api/admin/roles',
        token: requesterToken,
        body: {
          'roleKey': 't030.dynamic.$pid',
          'displayName': 'T030 Dynamic Limited',
        },
      );
      expect(roleCreate.statusCode, HttpStatus.created);
      final dynamicRoleId = roleCreate.jsonBody['roleId'] as int;
      final creationOptions = await _send(
        client,
        base,
        'GET',
        '/api/admin/accounts/creation-options',
        token: requesterToken,
      );
      expect(creationOptions.statusCode, HttpStatus.ok);
      expect(creationOptions.jsonBody['statuses'], ['t030-staff-active']);
      final scopedCreationRoles =
          (creationOptions.jsonBody['roles'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
      expect(
        scopedCreationRoles.any((role) => role['roleId'] == dynamicRoleId),
        isTrue,
      );
      expect(
        scopedCreationRoles.any((role) => role['roleId'] == overgrantRoleId),
        isFalse,
      );
      final customerRoleId = await _roleId(connection, 'customer');
      expect(
        scopedCreationRoles.any((role) => role['roleId'] == customerRoleId),
        isFalse,
      );
      final noScopeOptions = await _send(
        client,
        base,
        'GET',
        '/api/admin/accounts/creation-options',
        token: noScopeToken,
      );
      expect(noScopeOptions.statusCode, HttpStatus.ok);
      expect(noScopeOptions.jsonBody['statuses'], ['t030-staff-active']);
      expect(noScopeOptions.jsonBody['roles'], isEmpty);
      final viewGrant = await _send(
        client,
        base,
        'PUT',
        '/api/admin/roles/$dynamicRoleId/permissions',
        token: requesterToken,
        body: {
          'permissionIds': [permissions['admin.accounts/view']],
        },
      );
      expect(viewGrant.statusCode, HttpStatus.ok);
      final grantRows = await connection.execute(
        Sql.named('''
            SELECT p.screen_key, p.action_key
            FROM role_permission_grants AS g
            INNER JOIN permissions AS p ON p.permission_id = g.permission_id
            WHERE g.role_id = @roleId
          '''),
        parameters: {'roleId': dynamicRoleId},
      );
      expect(grantRows, hasLength(1));
      expect(grantRows.single[0], 'admin.accounts');
      expect(grantRows.single[1], 'view');

      final deniedCreateWithoutAdd = await _send(
        client,
        base,
        'POST',
        '/api/admin/accounts',
        token: deniedToken,
        body: {'roleId': dynamicRoleId, 'status': 't030-staff-active'},
      );
      expect(deniedCreateWithoutAdd.statusCode, HttpStatus.forbidden);
      expect(await _accountCount(connection, dynamicRoleId), 0);
      final deniedCreateWithoutRoleScope = await _send(
        client,
        base,
        'POST',
        '/api/admin/accounts',
        token: noScopeToken,
        body: {'roleId': dynamicRoleId, 'status': 't030-staff-active'},
      );
      expect(deniedCreateWithoutRoleScope.statusCode, HttpStatus.forbidden);
      expect(await _accountCount(connection, dynamicRoleId), 0);
      final deniedCreateNonStaff = await _send(
        client,
        base,
        'POST',
        '/api/admin/accounts',
        token: requesterToken,
        body: {
          'roleId': await _roleId(connection, 'customer'),
          'status': 't030-staff-active',
        },
      );
      expect(deniedCreateNonStaff.statusCode, HttpStatus.badRequest);
      expect(await _accountCount(connection, customerRoleId), 1);
      final deniedCreateOvergrant = await _send(
        client,
        base,
        'POST',
        '/api/admin/accounts',
        token: requesterToken,
        body: {'roleId': overgrantRoleId, 'status': 't030-staff-active'},
      );
      expect(deniedCreateOvergrant.statusCode, HttpStatus.forbidden);
      expect(await _accountCount(connection, overgrantRoleId), 0);

      final createdStaff = await _send(
        client,
        base,
        'POST',
        '/api/admin/accounts',
        token: requesterToken,
        body: {'roleId': dynamicRoleId, 'status': 't030-staff-active'},
      );
      expect(createdStaff.statusCode, HttpStatus.created);
      final createdAccountId = createdStaff.jsonBody['accountId'] as int;
      expect(createdStaff.jsonBody['status'], 't030-staff-active');
      expect(createdStaff.jsonBody['roleId'], dynamicRoleId);
      final createdScopes = await connection.execute(
        Sql.named('''
          SELECT account_id FROM account_resource_scopes
          WHERE account_id = @accountId
        '''),
        parameters: {'accountId': createdAccountId},
      );
      expect(createdScopes, isEmpty);
      final creatorScope = await connection.execute(
        Sql.named('''
          SELECT account_id, resource_key, record_key
          FROM account_resource_scopes
          WHERE account_id = @creatorId
            AND resource_key = @resourceKey
            AND record_key = @recordKey
        '''),
        parameters: {
          'creatorId': requester.accountId,
          'resourceKey': _accountResource,
          'recordKey': createdAccountId.toString(),
        },
      );
      expect(creatorScope, hasLength(1));
      expect(creatorScope.single[0], requester.accountId);
      expect(creatorScope.single[1], _accountResource);
      expect(creatorScope.single[2], createdAccountId.toString());
      // This models an explicit Super Admin scope grant through the existing
      // authorization tables; account creation does not grant reviewer scope.
      await _insertScope(
        connection,
        reviewer.accountId,
        _accountResource,
        createdAccountId,
      );
      final createdCredentials = await connection.execute(
        Sql.named('''
          SELECT account_id FROM account_credentials
          WHERE account_id = @accountId
        '''),
        parameters: {'accountId': createdAccountId},
      );
      expect(createdCredentials, isEmpty);
      final assign = await _send(
        client,
        base,
        'PUT',
        '/api/admin/accounts/${target.accountId}/role',
        token: requesterToken,
        body: {'roleId': dynamicRoleId},
      );
      expect(assign.statusCode, HttpStatus.ok);

      final approvalRequest = await _send(
        client,
        base,
        'POST',
        '/api/admin/accounts/$createdAccountId/credentials/approval',
        token: requesterToken,
        body: {'username': _newCredentialUsername},
      );
      expect(approvalRequest.statusCode, HttpStatus.created);
      final approvalId = approvalRequest.jsonBody['approvalId'] as int;
      final requesterHistory = await _send(
        client,
        base,
        'GET',
        '/api/admin/approvals/mine',
        token: requesterToken,
      );
      expect(requesterHistory.statusCode, HttpStatus.ok);
      final requesterHistoryRows =
          (requesterHistory.jsonBody['requests'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
      final ownRequest = requesterHistoryRows.singleWhere(
        (item) => item['approvalId'] == approvalId,
      );
      expect(ownRequest['targetAccountId'], createdAccountId);
      expect(ownRequest['username'], _newCredentialUsername);
      expect(ownRequest['status'], 'pending');
      expect(
        requesterHistory.responseText,
        isNot(contains(_newCredentialPassword)),
      );
      final reviewerHistory = await _send(
        client,
        base,
        'GET',
        '/api/admin/approvals/mine',
        token: reviewerToken,
      );
      expect(reviewerHistory.statusCode, HttpStatus.ok);
      expect(reviewerHistory.jsonBody['requests'], isEmpty);
      final review = await _send(
        client,
        base,
        'POST',
        '/api/admin/approvals/$approvalId/review',
        token: reviewerToken,
        body: {'decision': 'approve'},
      );
      expect(review.statusCode, HttpStatus.ok);
      final approvedBeforeExecution = await connection.execute(
        Sql.named('''
          SELECT status, execution_audit_event_id
          FROM sensitive_approval_requests
          WHERE approval_id = @approvalId
        '''),
        parameters: {'approvalId': approvalId},
      );
      expect(approvedBeforeExecution, hasLength(1));
      expect(approvedBeforeExecution.single[0], 'approved');
      expect(approvedBeforeExecution.single[1], isNull);

      final credentialSet = await _send(
        client,
        base,
        'PUT',
        '/api/admin/accounts/$createdAccountId/credentials',
        token: requesterToken,
        body: {
          'username': _newCredentialUsername,
          'password': _newCredentialPassword,
          'approvalId': approvalId,
        },
      );
      expect(credentialSet.statusCode, HttpStatus.noContent);
      expect(
        credentialSet.responseText,
        isNot(contains(_newCredentialPassword)),
      );
      final newEmployeeLogin = await _send(
        client,
        base,
        'POST',
        '/api/admin/auth/login',
        body: {
          'username': _newCredentialUsername,
          'password': _newCredentialPassword,
        },
      );
      expect(newEmployeeLogin.statusCode, HttpStatus.ok);
      final newEmployeeToken = newEmployeeLogin.jsonBody['token'] as String;
      final newEmployeeIdentity = await _send(
        client,
        base,
        'GET',
        '/api/admin/auth/me',
        token: newEmployeeToken,
      );
      expect(newEmployeeIdentity.statusCode, HttpStatus.ok);
      expect(newEmployeeIdentity.jsonBody['accountId'], createdAccountId);
      final newEmployeePermissions = await _send(
        client,
        base,
        'GET',
        '/api/admin/auth/permissions',
        token: newEmployeeToken,
      );
      expect(newEmployeePermissions.statusCode, HttpStatus.ok);
      final effectiveGrants =
          (newEmployeePermissions.jsonBody['permissions'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
      expect(effectiveGrants, hasLength(1));
      expect(effectiveGrants.single['screenKey'], 'admin.accounts');
      expect(effectiveGrants.single['actionKey'], 'view');
      final deniedNewEmployeeRoleList = await _send(
        client,
        base,
        'GET',
        '/api/admin/roles',
        token: newEmployeeToken,
      );
      expect(deniedNewEmployeeRoleList.statusCode, HttpStatus.forbidden);
      final newEmployeeScopedAccounts = await _send(
        client,
        base,
        'GET',
        '/api/admin/accounts',
        token: newEmployeeToken,
      );
      expect(newEmployeeScopedAccounts.statusCode, HttpStatus.ok);
      expect(newEmployeeScopedAccounts.jsonBody['accounts'], isEmpty);
      final requesterHistoryAfterExecution = await _send(
        client,
        base,
        'GET',
        '/api/admin/approvals/mine',
        token: requesterToken,
      );
      expect(requesterHistoryAfterExecution.statusCode, HttpStatus.ok);
      final completedOwnRequests =
          (requesterHistoryAfterExecution.jsonBody['requests'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
      final completedOwnRequest = completedOwnRequests.singleWhere(
        (item) => item['approvalId'] == approvalId,
      );
      expect(completedOwnRequest['status'], 'consumed');
      final revokeSession = await _send(
        client,
        base,
        'POST',
        '/api/sessions/$requesterSessionId/revoke',
        token: requesterToken,
      );
      expect(revokeSession.statusCode, HttpStatus.ok);
      final revokedSessionUse = await _send(
        client,
        base,
        'GET',
        '/api/admin/auth/me',
        token: requesterToken,
      );
      expect(revokedSessionUse.statusCode, HttpStatus.unauthorized);

      final credentialRows = await connection.execute(
        Sql.named('''
            SELECT username, password_hash
            FROM account_credentials WHERE account_id = @targetId
          '''),
        parameters: {'targetId': createdAccountId},
      );
      expect(credentialRows, hasLength(1));
      expect(credentialRows.single[0], _newCredentialUsername);
      final passwordHash = credentialRows.single[1] as String;
      expect(passwordHash, isNot(_newCredentialPassword));
      expect(passwordHash, startsWith(r'$argon2id$'));

      final auditRows = await connection.execute(
        '''SELECT to_jsonb(event)::text FROM audit_events AS event''',
      );
      expect(auditRows, isNotEmpty);
      final auditJson = auditRows.map((row) => row[0] as String).join('\n');
      expect(auditJson, isNot(contains(_loginPassword)));
      expect(auditJson, isNot(contains(_reviewerPassword)));
      expect(auditJson, isNot(contains(_customerOtpCode)));
      expect(auditJson, isNot(contains(_newCredentialPassword)));
      expect(auditJson, isNot(contains(passwordHash)));
      expect(auditJson, isNot(contains('password')));
      expect(auditJson, contains('admin.account.create'));

      final approvalRows = await connection.execute(
        Sql.named('''
            SELECT status, operation_parameters::text, request_audit_event_id,
                   review_audit_event_id, execution_audit_event_id
            FROM sensitive_approval_requests
            WHERE approval_id = @approvalId
          '''),
        parameters: {'approvalId': approvalId},
      );
      expect(approvalRows, hasLength(1));
      expect(approvalRows.single[0], 'consumed');
      final operationParameters = approvalRows.single[1] as String;
      expect(operationParameters, contains(_newCredentialUsername));
      expect(operationParameters, isNot(contains(_newCredentialPassword)));
      expect(approvalRows.single[2], isNotNull);
      expect(approvalRows.single[3], isNotNull);
      expect(approvalRows.single[4], isNotNull);

      final publicResponses = [
        requesterLogin.responseText,
        reviewerLogin.responseText,
        deniedLogin.responseText,
        otpRequest.responseText,
        customerLogin.responseText,
        customerIdentity.responseText,
        whoAmI.responseText,
        deniedResponse.responseText,
        deniedRoleCreate.responseText,
        roleCreate.responseText,
        creationOptions.responseText,
        noScopeOptions.responseText,
        viewGrant.responseText,
        deniedCreateWithoutAdd.responseText,
        deniedCreateWithoutRoleScope.responseText,
        deniedCreateNonStaff.responseText,
        deniedCreateOvergrant.responseText,
        createdStaff.responseText,
        assign.responseText,
        approvalRequest.responseText,
        requesterHistory.responseText,
        reviewerHistory.responseText,
        review.responseText,
        credentialSet.responseText,
        newEmployeeLogin.responseText,
        newEmployeeIdentity.responseText,
        newEmployeePermissions.responseText,
        deniedNewEmployeeRoleList.responseText,
        newEmployeeScopedAccounts.responseText,
        revokeSession.responseText,
        revokedSessionUse.responseText,
        requesterHistoryAfterExecution.responseText,
      ].join('\n');
      expect(publicResponses, isNot(contains(_loginPassword)));
      expect(publicResponses, isNot(contains(_reviewerPassword)));
      expect(publicResponses, isNot(contains(_customerOtpCode)));
      expect(publicResponses, isNot(contains(_newCredentialPassword)));
      expect(publicResponses, isNot(contains(passwordHash)));

      final sessionRows = await connection.execute(
        Sql.named('''
            SELECT session_id, revoked_at FROM account_sessions
            WHERE session_id = @sessionId
          '''),
        parameters: {'sessionId': requesterSessionId},
      );
      expect(sessionRows, hasLength(1));
      expect(sessionRows.single[1], isNotNull);
      expect(requesterSessionId, isPositive);
    } finally {
      client?.close(force: true);
      if (server != null) await server.close(force: true);
      if (schemaCreated) {
        await connection.execute('DROP SCHEMA "$schema" CASCADE');
      }
      await closePostgresConnection(connection);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}

Future<int> _roleId(Connection connection, String roleKey) async {
  final rows = await connection.execute(
    Sql.named('SELECT role_id FROM roles WHERE role_key = @roleKey'),
    parameters: {'roleKey': roleKey},
  );
  if (rows.length != 1) throw StateError('Fixture role was not seeded.');
  return rows.single[0] as int;
}

Future<int> _insertRole(
  Connection connection,
  String roleKey,
  String displayName,
) async {
  final rows = await connection.execute(
    Sql.named('''
      INSERT INTO roles (role_key, display_name, is_system_role, is_staff_role)
      VALUES (@roleKey, @displayName, FALSE, TRUE)
      RETURNING role_id
    '''),
    parameters: {'roleKey': roleKey, 'displayName': displayName},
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

Future<void> _grant(Connection connection, int roleId, int permissionId) async {
  await connection.execute(
    Sql.named('''
      INSERT INTO role_permission_grants (role_id, permission_id)
      VALUES (@roleId, @permissionId)
    '''),
    parameters: {'roleId': roleId, 'permissionId': permissionId},
  );
}

Future<int> _accountCount(Connection connection, int roleId) async {
  final rows = await connection.execute(
    Sql.named('SELECT COUNT(*) FROM accounts WHERE role_id = @roleId'),
    parameters: {'roleId': roleId},
  );
  return rows.single[0] as int;
}

Future<void> _insertScope(
  Connection connection,
  int accountId,
  String resourceKey,
  int recordId,
) async {
  await connection.execute(
    Sql.named('''
      INSERT INTO account_resource_scopes (account_id, resource_key, record_key)
      VALUES (@accountId, @resourceKey, @recordKey)
    '''),
    parameters: {
      'accountId': accountId,
      'resourceKey': resourceKey,
      'recordKey': recordId.toString(),
    },
  );
}

Future<_HttpResult> _send(
  HttpClient client,
  Uri base,
  String method,
  String path, {
  String? token,
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(method, base.resolve(path));
  if (token != null) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  }
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close();
  final text = await utf8.decoder.bind(response).join();
  final decoded = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Expected a JSON object response.');
  }
  return _HttpResult(response.statusCode, text, decoded);
}

_ConnectionSettings _connectionSettings(Map<String, String> environment) {
  const required = ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD'];
  final missing = required
      .where((name) {
        final value = environment[name];
        return value == null || value.trim().isEmpty;
      })
      .toList(growable: false);
  if (missing.isNotEmpty) {
    throw FormatException(
      'Missing PostgreSQL settings: ${missing.join(', ')}.',
    );
  }
  final port = int.tryParse(environment['PGPORT'] ?? '5432');
  if (port == null || port < 1 || port > 65535) {
    throw const FormatException('PGPORT must be from 1 to 65535.');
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
  const _HttpResult(this.statusCode, this.responseText, this.jsonBody);

  final int statusCode;
  final String responseText;
  final Map<String, dynamic> jsonBody;
}

final class _RecordingOtpTransport implements OtpTransport {
  final sentCodes = <String>[];

  @override
  Future<void> sendCode({
    required String phoneNumber,
    required String code,
  }) async {
    sentCodes.add(code);
  }
}

final class _FixedCodeGenerator implements OtpCodeGenerator {
  const _FixedCodeGenerator(this.value);

  final String value;

  @override
  String generate({required int length}) => value.substring(0, length);
}
