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
import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/server.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _otpKey = 't025-test-only-otp-hmac-key-at-least-32-bytes';
const _rateKey = 't025-test-only-staff-rate-key-at-least-32-bytes';
const _roleScreen = 't025.fixture.roles';
const _roleResource = 't025.fixture.role-record';
const _accountScreen = 't025.fixture.accounts';
const _accountResource = 't025.fixture.account-record';

void main() {
  test('direct credential changes require a T027 approval', () async {
    final fixture = await _createCredentialSecurityFixture(
      targetHasExtraPermission: false,
      targetHasWiderScope: false,
    );
    try {
      final path = '/api/admin/accounts/' +
          fixture.targetAccountId.toString() + '/credentials';
      final response = await _send(
        fixture.client,
        fixture.base,
        'PUT',
        path,
        bearerToken: fixture.actorToken,
        body: {
          'username': 'fixture.t025.unapproved',
          'password': 'test-only-unapproved-password',
          'approvalId': 1,
        },
      );
      expect(response.statusCode, HttpStatus.forbidden);
      final row = await _credentialForAccount(fixture.connection, fixture.targetAccountId);
      if (row == null) fail('Expected credential row.');
      expect(row.username, fixture.originalUsername);
      expect(row.passwordHash, fixture.originalPasswordHash);
    } finally {
      await fixture.close();
    }
  });

  test('admin role and credential APIs enforce permissions and record scopes', () async {
    final settings = _connectionSettings(Platform.environment);
    final connection = await _connectOrFail(settings);
    Connection? sessionConnection;
    HttpServer? server;
    HttpClient? client;
    final schema = 't025_admin_' + pid.toString() + '_' +
        DateTime.now().microsecondsSinceEpoch.toString();
    var schemaCreated = false;

    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      sessionConnection = await _connectOrFail(settings);
      await sessionConnection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );

      final accounts = AccountRepository(connection);
      final admin = await accounts.createAccount(
        roleKey: 'admin',
        status: 'test-staff-active',
      );
      final limited = await accounts.createAccount(
        roleKey: 'data_entry',
        status: 'test-staff-active',
      );
      final eligibleCredentialTarget = await accounts.createAccount(
        roleKey: 'admin',
        status: 'test-staff-active',
      );
      final secondCredentialTarget = await accounts.createAccount(
        roleKey: 'supervisor',
        status: 'test-staff-active',
      );
      final ineligibleTarget = await accounts.createAccount(
        roleKey: 'admin',
        status: 'test-staff-ineligible',
      );
      final customerTarget = await accounts.createAccount(
        roleKey: 'customer',
        status: 'test-customer-active',
      );
      final targetInScope = await accounts.createAccount(
        roleKey: 'customer',
        status: 'test-customer-active',
      );
      final targetOutOfScope = await accounts.createAccount(
        roleKey: 'customer',
        status: 'test-customer-active',
      );
      final raceTarget = await accounts.createAccount(
        roleKey: 'customer',
        status: 'test-customer-active',
      );
      final customer = await accounts.createAccount(
        roleKey: 'customer',
        status: 'test-customer-active',
      );
      final credentialReviewer = await accounts.createAccount(
        roleKey: 'admin',
        status: 'test-staff-active',
      );
      await _setPhone(connection, customer.accountId, '+15559990025');

      final adminRoleId = (await _roleId(connection, 'admin'));
      final rolePermissions = <AuthorizationAction, int>{};
      for (final action in AuthorizationAction.values) {
        final id = await _insertPermission(connection, _roleScreen, action.name);
        rolePermissions[action] = id;
        await _grant(connection, adminRoleId, id);
      }
      final accountEditId = await _insertPermission(
        connection,
        _accountScreen,
        AuthorizationAction.edit.name,
      );
      await _grant(connection, adminRoleId, accountEditId);
      final accountAddId = await _insertPermission(
        connection,
        _accountScreen,
        AuthorizationAction.add.name,
      );
      await _grant(connection, adminRoleId, accountAddId);
      final accountViewId = await _insertPermission(
        connection,
        _accountScreen,
        AuthorizationAction.view.name,
      );
      await _grant(connection, adminRoleId, accountViewId);
      final checkoutSettingsViewId = await _insertPermission(
        connection,
        'admin.checkout.settings',
        AuthorizationAction.view.name,
      );
      final checkoutSettingsEditId = await _insertPermission(
        connection,
        'admin.checkout.settings',
        AuthorizationAction.edit.name,
      );
      await _grant(connection, adminRoleId, checkoutSettingsViewId);
      await _grant(connection, adminRoleId, checkoutSettingsEditId);
      final approvalPermissionId = await _insertPermission(
        connection,
        DatabaseApprovalPolicy.approvalScreenKey,
        DatabaseApprovalPolicy.approvalActionKey,
      );
      await _grant(connection, adminRoleId, approvalPermissionId);
      final unheldPermissionId = await _insertPermission(
        connection,
        't025.fixture.unheld',
        AuthorizationAction.view.name,
      );

      // Admin actor gets account scopes for all intended credential and role
      // assignment cases, plus its own system role for immutability testing.
      await _insertScope(connection, admin.accountId, _roleResource, adminRoleId);
      for (final id in [
        eligibleCredentialTarget.accountId,
        secondCredentialTarget.accountId,
        ineligibleTarget.accountId,
        customerTarget.accountId,
        targetInScope.accountId,
        raceTarget.accountId,
        admin.accountId,
      ]) {
        await _insertScope(connection, admin.accountId, _accountResource, id);
        await _insertScope(connection, credentialReviewer.accountId, _accountResource, id);
      }

      // This actor holds role view/edit but has no role-record scope.
      final limitedRoleId = await _insertRole(
        connection,
        't025.fixture.limited',
        'T025 Limited Staff',
        staff: true,
      );
      await _grant(connection, limitedRoleId, rolePermissions[AuthorizationAction.view]!);
      await _grant(connection, limitedRoleId, rolePermissions[AuthorizationAction.edit]!);
      await connection.execute(
        Sql.named('''
          UPDATE accounts SET role_id = @role_id:int8
          WHERE account_id = @account_id:int8
        '''),
        parameters: {'role_id': limitedRoleId, 'account_id': limited.accountId},
      );

      var now = DateTime.utc(2032, 3, 4, 5, 6, 7);
      final customerPolicy = AccountEligibilityPolicy.fromEnvironment(
        const {'CUSTOMER_ELIGIBLE_STATUS_KEYS': 'test-customer-active'},
      );
      final staffPolicy = EmployeeAuthenticationPolicy.fromEnvironment(
        const {
          'EMPLOYEE_ELIGIBLE_STATUS_KEYS': 'test-staff-active',
          'STAFF_LOGIN_MAX_ATTEMPTS': '5',
          'STAFF_LOGIN_WINDOW_SECONDS': '900',
          'STAFF_LOGIN_RATE_LIMIT_KEY': _rateKey,
        },
      );
      final sessions = SessionService(
        connection: sessionConnection,
        auditEvents: AuditEventStore(sessionConnection),
        policy: SessionPolicy.fromEnvironment(const {'SESSION_TTL_SECONDS': '900'}),
        customerEligibilityPolicy: customerPolicy,
        employeeEligibilityPolicy: staffPolicy,
        clock: () => now,
      );
      final sensitiveApprovals = SensitiveApprovalService(
        connection: connection,
        policy: DatabaseApprovalPolicy(
          connection: connection,
          eligibleStatusKeys: staffPolicy.eligibleStatusKeys,
          accountResourceKey: _accountResource,
          accountScreenKey: _accountScreen,
        ),
        auditEvents: AuditEventStore(connection),
      );
      final credentialReviewerSession =
          (await sessions.createEmployeeSession(
            accountId: credentialReviewer.accountId,
          ))!;
      final hasher = Argon2idPasswordHasher();
      final credentials = EmployeeCredentialsRepository(connection);
      const adminUsername = 'fixture.t025.admin';
      const adminPassword = 'test-only-t025-admin-password';
      const limitedUsername = 'fixture.t025.limited';
      const limitedPassword = 'test-only-t025-limited-password';
      expect(
        await credentials.createForAccount(
          accountId: admin.accountId,
          username: adminUsername,
          passwordHash: await hasher.hash(adminPassword),
        ),
        isTrue,
      );
      expect(
        await credentials.createForAccount(
          accountId: limited.accountId,
          username: limitedUsername,
          passwordHash: await hasher.hash(limitedPassword),
        ),
        isTrue,
      );

      const targetOldUsername = 'fixture.t025.target-before-change';
      const targetOldPassword = 'test-only-target-before-change';
      expect(
        await credentials.createForAccount(
          accountId: eligibleCredentialTarget.accountId,
          username: targetOldUsername,
          passwordHash: await hasher.hash(targetOldPassword),
        ),
        isTrue,
      );

      final transport = _TestOtpTransport();
      final customerOtp = CustomerOtpService(
        auditEvents: AuditEventStore(connection),
        challenges: CustomerOtpChallenges(
          connection: connection,
          auditEvents: AuditEventStore(connection),
          hmacKey: utf8.encode(_otpKey),
          eligibilityPolicy: customerPolicy,
          now: () => now,
        ),
        transport: transport,
        policy: OtpPolicy.fromEnvironment(const {
          'OTP_VALIDITY_SECONDS': '120',
          'OTP_MAX_ATTEMPTS': '3',
          'OTP_CODE_LENGTH': '6',
          'OTP_RESEND_WINDOW_SECONDS': '600',
          'OTP_RESEND_MAX_REQUESTS': '3',
        }),
        codeGenerator: _OneOtp('123456'),
      );
      final employeeAuth = EmployeeAuthenticationService(
        credentials: EmployeeCredentialsRepository(sessionConnection),
        auditEvents: AuditEventStore(sessionConnection),
        passwordHasher: hasher,
        policy: staffPolicy,
        sessions: sessions,
        clock: () => now,
      );
      final authorization = AuthorizationService(AuthorizationRepository(connection));
      final adminManagement = AdminAccountManagementService(
        connection: connection,
        auditEventStore: AuditEventStore(connection),
        authorization: authorization,
        employeeCredentialsRepository: EmployeeCredentialsRepository(connection),
        employeeAuthenticationPolicy: staffPolicy,
        passwordHasher: hasher,
        roleScreenKey: _roleScreen,
        roleResourceKey: _roleResource,
        accountScreenKey: _accountScreen,
        accountResourceKey: _accountResource,
        sensitiveApprovalService: sensitiveApprovals,
      );
      // Checkout settings record scope follows explicit settings permissions
      // through staff-account creation, role grant replacement/revocation,
      // and account role reassignment.
      final settingsRoleId = await adminManagement.createRole(
        actorAccountId: admin.accountId,
        roleKey: 't025.checkout-settings-enabled',
        displayName: 'T025 Checkout Settings Enabled',
      );
      await adminManagement.replaceRolePermissions(
        actorAccountId: admin.accountId,
        roleId: settingsRoleId,
        permissionIds: [checkoutSettingsViewId],
      );
      final createdWithCheckoutPermission = await adminManagement
          .createStaffAccount(
            actorAccountId: admin.accountId,
            roleId: settingsRoleId,
            status: 'test-staff-active',
          );
      expect(
        await _hasCheckoutSettingsScope(
          connection,
          createdWithCheckoutPermission.accountId,
        ),
        isTrue,
      );

      final noSettingsRoleId = await adminManagement.createRole(
        actorAccountId: admin.accountId,
        roleKey: 't025.checkout-settings-disabled',
        displayName: 'T025 Checkout Settings Disabled',
      );
      final createdWithoutCheckoutPermission = await adminManagement
          .createStaffAccount(
            actorAccountId: admin.accountId,
            roleId: noSettingsRoleId,
            status: 'test-staff-active',
          );
      expect(
        await _hasCheckoutSettingsScope(
          connection,
          createdWithoutCheckoutPermission.accountId,
        ),
        isFalse,
      );
      expect(
        await adminManagement.assignAccountRole(
          actorAccountId: admin.accountId,
          targetAccountId: createdWithoutCheckoutPermission.accountId,
          roleId: settingsRoleId,
        ),
        isTrue,
      );
      expect(
        await _hasCheckoutSettingsScope(
          connection,
          createdWithoutCheckoutPermission.accountId,
        ),
        isTrue,
      );
      await adminManagement.replaceRolePermissions(
        actorAccountId: admin.accountId,
        roleId: settingsRoleId,
        permissionIds: const [],
      );
      expect(
        await _hasCheckoutSettingsScope(
          connection,
          createdWithCheckoutPermission.accountId,
        ),
        isFalse,
      );
      await adminManagement.replaceRolePermissions(
        actorAccountId: admin.accountId,
        roleId: settingsRoleId,
        permissionIds: [],
      );
      expect(
        await _hasCheckoutSettingsScope(
          connection,
          createdWithCheckoutPermission.accountId,
        ),
        isFalse,
      );
      server = await startApiServer(
        customerOtpService: customerOtp,
        sessionService: sessions,
        employeeAuthenticationService: employeeAuth,
        adminAccountManagementService: adminManagement,
        sensitiveApprovalService: sensitiveApprovals,
        allowInsecureHttpForTests: true,
        port: 0,
        address: InternetAddress.loopbackIPv4,
      );
      final httpClient = HttpClient();
      client = httpClient;
      final base = Uri(
        scheme: 'http',
        host: server.address.address,
        port: server.port,
      );

      final login = await _send(
        httpClient,
        base,
        'POST',
        '/api/admin/auth/login',
        body: {'username': adminUsername, 'password': adminPassword},
      );
      expect(login.statusCode, HttpStatus.ok);
      final adminToken = login.jsonBody['token'] as String;
      final limitedLogin = await _send(
        httpClient,
        base,
        'POST',
        '/api/admin/auth/login',
        body: {'username': limitedUsername, 'password': limitedPassword},
      );
      expect(limitedLogin.statusCode, HttpStatus.ok);
      final limitedToken = limitedLogin.jsonBody['token'] as String;

      final adminPermissions = await _send(
        httpClient,
        base,
        'GET',
        '/api/admin/auth/permissions',
        bearerToken: adminToken,
      );
      expect(adminPermissions.statusCode, HttpStatus.ok);
      final adminGrants =
          (adminPermissions.jsonBody['permissions'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
      final adminGrantKeys = adminGrants
          .map(
            (grant) => {
              'screenKey': grant['screenKey'],
              'actionKey': grant['actionKey'],
            },
          )
          .toList(growable: false);
      expect(
        adminGrantKeys,
        containsAll([
          {'screenKey': _accountScreen, 'actionKey': 'view'},
          {'screenKey': _accountScreen, 'actionKey': 'edit'},
          {'screenKey': _roleScreen, 'actionKey': 'view'},
        ]),
      );
      final limitedPermissions = await _send(
        httpClient,
        base,
        'GET',
        '/api/admin/auth/permissions',
        bearerToken: limitedToken,
      );
      expect(limitedPermissions.statusCode, HttpStatus.ok);
      final limitedGrants =
          (limitedPermissions.jsonBody['permissions'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
      final limitedGrantKeys = limitedGrants
          .map(
            (grant) => {
              'screenKey': grant['screenKey'],
              'actionKey': grant['actionKey'],
            },
          )
          .toList(growable: false);
      expect(
        limitedGrantKeys,
        containsAll([
          {'screenKey': _roleScreen, 'actionKey': 'view'},
          {'screenKey': _roleScreen, 'actionKey': 'edit'},
        ]),
      );
      expect(limitedGrants, hasLength(2));

      final scopedAccounts = await _send(
        httpClient,
        base,
        'GET',
        '/api/admin/accounts',
        bearerToken: adminToken,
      );
      expect(scopedAccounts.statusCode, HttpStatus.ok);
      final visibleAccounts =
          (scopedAccounts.jsonBody['accounts'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
      expect(
        visibleAccounts.any(
          (account) => account['accountId'] == targetInScope.accountId,
        ),
        isTrue,
      );
      expect(
        visibleAccounts.any(
          (account) => account['accountId'] == targetOutOfScope.accountId,
        ),
        isFalse,
      );
      final limitedAccounts = await _send(
        httpClient,
        base,
        'GET',
        '/api/admin/accounts',
        bearerToken: limitedToken,
      );
      expect(limitedAccounts.statusCode, HttpStatus.forbidden);

      final scopedRolePermissions = await _send(
        httpClient,
        base,
        'GET',
        '/api/admin/roles/' + adminRoleId.toString() + '/permissions',
        bearerToken: adminToken,
      );
      expect(scopedRolePermissions.statusCode, HttpStatus.ok);
      final roleGrantRows =
          (scopedRolePermissions.jsonBody['permissions'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
      expect(
        roleGrantRows.any(
          (grant) =>
              grant['screenKey'] == _accountScreen &&
              grant['actionKey'] == 'view',
        ),
        isTrue,
      );
      final unscopedRolePermissions = await _send(
        httpClient,
        base,
        'GET',
        '/api/admin/roles/' + adminRoleId.toString() + '/permissions',
        bearerToken: limitedToken,
      );
      expect(unscopedRolePermissions.statusCode, HttpStatus.forbidden);

      final credentialReviewerToken = credentialReviewerSession.token;
      Future<int> requestAndApproveCredential(
        int targetAccountId,
        String username,
      ) async {
        final request = await _send(
          httpClient,
          base,
          'POST',
          '/api/admin/accounts/' +
              targetAccountId.toString() +
              '/credentials/approval',
          bearerToken: adminToken,
          body: {'username': username},
        );
        expect(request.statusCode, HttpStatus.created);
        final approvalId = request.jsonBody['approvalId'] as int;
        final review = await _send(
          httpClient,
          base,
          'POST',
          '/api/admin/approvals/' + approvalId.toString() + '/review',
          bearerToken: credentialReviewerToken,
          body: {'decision': 'approve'},
        );
        expect(review.statusCode, HttpStatus.ok);
        return approvalId;
      }

      final priorTargetLogin = await _send(
        httpClient,
        base,
        'POST',
        '/api/admin/auth/login',
        body: {
          'username': targetOldUsername,
          'password': targetOldPassword,
        },
      );
      expect(priorTargetLogin.statusCode, HttpStatus.ok);
      final priorTargetToken = priorTargetLogin.jsonBody['token'] as String;
      final priorTargetMe = await _send(
        httpClient,
        base,
        'GET',
        '/api/admin/auth/me',
        bearerToken: priorTargetToken,
      );
      expect(priorTargetMe.statusCode, HttpStatus.ok);

      final dynamicResponse = await _send(
        httpClient,
        base,
        'POST',
        '/api/admin/roles',
        bearerToken: adminToken,
        body: {
          'roleKey': 't025.dynamic.base',
          'displayName': 'T025 Dynamic Base',
          'actorAccountId': limited.accountId,
        },
      );
      expect(dynamicResponse.statusCode, HttpStatus.created);
      final dynamicRoleId = dynamicResponse.jsonBody['roleId'] as int;
      final dynamicRole = await connection.execute(
        Sql.named('''
          SELECT is_system_role, is_staff_role
          FROM roles WHERE role_id = @role_id:int8
        '''),
        parameters: {'role_id': dynamicRoleId},
      );
      expect(dynamicRole.single[0], isFalse);
      expect(dynamicRole.single[1], isTrue);
      expect(await _grantCount(connection, dynamicRoleId), 0);

      final duplicateRoleKey = await _send(
        httpClient,
        base,
        'POST',
        '/api/admin/roles',
        bearerToken: adminToken,
        body: {
          'roleKey': 't025.dynamic.base',
          'displayName': 'T025 Duplicate Key',
        },
      );
      expect(duplicateRoleKey.statusCode, HttpStatus.conflict);

      final view = await _send(
        httpClient,
        base,
        'PUT',
        '/api/admin/roles/' + dynamicRoleId.toString() + '/permissions',
        bearerToken: adminToken,
        body: {'permissionIds': [rolePermissions[AuthorizationAction.view]]},
      );
      expect(view.statusCode, HttpStatus.ok);
      expect(await _grantActions(connection, dynamicRoleId), ['view']);

      final escalation = await _send(
        httpClient,
        base,
        'PUT',
        '/api/admin/roles/' + dynamicRoleId.toString() + '/permissions',
        bearerToken: adminToken,
        body: {
          'permissionIds': [
            rolePermissions[AuthorizationAction.view],
            unheldPermissionId,
          ],
        },
      );
      expect(escalation.statusCode, HttpStatus.forbidden);
      expect(await _grantActions(connection, dynamicRoleId), ['view']);

      final otherActionRoles = <int>[];
      for (final action in AuthorizationAction.values.where(
        (action) => action != AuthorizationAction.view,
      )) {
        final created = await _send(
          httpClient,
          base,
          'POST',
          '/api/admin/roles',
          bearerToken: adminToken,
          body: {
            'roleKey': 't025.dynamic.' + action.name,
            'displayName': 'T025 ' + action.name,
          },
        );
        expect(created.statusCode, HttpStatus.created);
        final id = created.jsonBody['roleId'] as int;
        final assigned = await _send(
          httpClient,
          base,
          'PUT',
          '/api/admin/roles/' + id.toString() + '/permissions',
          bearerToken: adminToken,
          body: {'permissionIds': [rolePermissions[action]]},
        );
        expect(assigned.statusCode, HttpStatus.ok);
        expect(await _grantActions(connection, id), [action.name]);
        otherActionRoles.add(id);
      }

      final invisibleRole = await _send(
        httpClient,
        base,
        'POST',
        '/api/admin/roles',
        bearerToken: adminToken,
        body: {'roleKey': 't025.creator-scoped', 'displayName': 'Creator Scoped'},
      );
      expect(invisibleRole.statusCode, HttpStatus.created);
      final invisibleRoleId = invisibleRole.jsonBody['roleId'] as int;
      final limitedRoleList = await _send(
        httpClient,
        base,
        'GET',
        '/api/admin/roles',
        bearerToken: limitedToken,
      );
      expect(limitedRoleList.statusCode, HttpStatus.ok);
      final limitedRoles =
          (limitedRoleList.jsonBody['roles'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
      expect(
        limitedRoles.any((role) => role['roleId'] == invisibleRoleId),
        isFalse,
      );
      final limitedRename = await _send(
        httpClient,
        base,
        'PATCH',
        '/api/admin/roles/' + invisibleRoleId.toString(),
        bearerToken: limitedToken,
        body: {'displayName': 'Unscoped rename'},
      );
      expect(limitedRename.statusCode, HttpStatus.forbidden);

      final systemRename = await _send(
        httpClient,
        base,
        'PATCH',
        '/api/admin/roles/' + adminRoleId.toString(),
        bearerToken: adminToken,
        body: {'displayName': 'T025 cannot rename system role'},
      );
      expect(systemRename.statusCode, HttpStatus.badRequest);
      final systemName = await connection.execute(
        Sql.named('SELECT display_name FROM roles WHERE role_id = @role_id:int8'),
        parameters: {'role_id': adminRoleId},
      );
      expect(systemName.single[0], 'Admin');
      final systemDelete = await _send(
        httpClient,
        base,
        'DELETE',
        '/api/admin/roles/' + adminRoleId.toString(),
        bearerToken: adminToken,
      );
      expect(systemDelete.statusCode, HttpStatus.notFound);

      final assign = await _send(
        httpClient,
        base,
        'PUT',
        '/api/admin/accounts/' + targetInScope.accountId.toString() + '/role',
        bearerToken: adminToken,
        body: {
          'roleId': dynamicRoleId,
          'actorAccountId': limited.accountId,
        },
      );
      expect(assign.statusCode, HttpStatus.ok);
      final assignedRole = await _roleIdForAccount(connection, targetInScope.accountId);
      expect(assignedRole, dynamicRoleId);
      final outOfScope = await _send(
        httpClient,
        base,
        'PUT',
        '/api/admin/accounts/' + targetOutOfScope.accountId.toString() + '/role',
        bearerToken: adminToken,
        body: {'roleId': dynamicRoleId},
      );
      expect(outOfScope.statusCode, HttpStatus.forbidden);
      final selfAssign = await _send(
        httpClient,
        base,
        'PUT',
        '/api/admin/accounts/' + admin.accountId.toString() + '/role',
        bearerToken: adminToken,
        body: {'roleId': dynamicRoleId},
      );
      expect(selfAssign.statusCode, HttpStatus.badRequest);

      final escalationRole = await _send(
        httpClient,
        base,
        'POST',
        '/api/admin/roles',
        bearerToken: adminToken,
        body: {'roleKey': 't025.escalation.role', 'displayName': 'Escalation'},
      );
      expect(escalationRole.statusCode, HttpStatus.created);
      final escalationRoleId = escalationRole.jsonBody['roleId'] as int;
      await _grant(connection, escalationRoleId, unheldPermissionId);
      final deniedEscalationAssignment = await _send(
        httpClient,
        base,
        'PUT',
        '/api/admin/accounts/' + targetInScope.accountId.toString() + '/role',
        bearerToken: adminToken,
        body: {'roleId': escalationRoleId},
      );
      expect(deniedEscalationAssignment.statusCode, HttpStatus.forbidden);
      expect(
        await _roleIdForAccount(connection, targetInScope.accountId),
        dynamicRoleId,
      );

      // Hold the target role row while the HTTP assignment reaches its FOR
      // SHARE lock. Change the grant set before releasing the row lock to
      // exercise the repository's snapshot recheck and 409 conflict path.
      final raceRoleId = await _insertRole(
        connection,
        't025.fixture.grant-race',
        'T025 Grant Race',
        staff: true,
      );
      await _grant(
        connection,
        raceRoleId,
        rolePermissions[AuthorizationAction.view]!,
      );
      final lockConnection = await _connectOrFail(settings);
      await lockConnection.execute('SET search_path TO "$schema"');
      final raceObserverConnection = await _connectOrFail(settings);
      await raceObserverConnection.execute('SET search_path TO "$schema"');
      try {
        Future<_HttpResult>? racedResponseFuture;
        await lockConnection.runTx<void>((transaction) async {
          await transaction.execute(
            'LOCK TABLE account_resource_scopes IN SHARE MODE',
          );
          await transaction.execute(
            'LOCK TABLE role_permission_grants IN ROW EXCLUSIVE MODE',
          );
          await transaction.execute(
            Sql.named('''
              SELECT role_id FROM roles
              WHERE role_id = @role_id:int8
              FOR UPDATE
            '''),
            parameters: {'role_id': raceRoleId},
          );
          racedResponseFuture = _send(
            httpClient,
            base,
            'PUT',
            '/api/admin/accounts/' + raceTarget.accountId.toString() + '/role',
            bearerToken: adminToken,
            body: {'roleId': raceRoleId},
          );
          await _waitForBlockedQuery(
            raceObserverConnection,
            '%LOCK TABLE role_permission_grants IN SHARE MODE%',
            'Timed out waiting for assignRole to reach the grants lock.',
          );
          await transaction.execute(
            Sql.named('''
              DELETE FROM role_permission_grants
              WHERE role_id = @role_id:int8
            '''),
            parameters: {'role_id': raceRoleId},
          );
        });
        final racedResponse = await racedResponseFuture!;
        expect(racedResponse.statusCode, HttpStatus.conflict);
        expect(
          await _roleIdForAccount(connection, raceTarget.accountId),
          await _roleId(connection, 'customer'),
        );
      } finally {
        await closePostgresConnection(lockConnection);
        await closePostgresConnection(raceObserverConnection);
      }

      final credentialBody = {
        'username': 'fixture.t025.provisioned',
        'password': 'test-only-provisioned-password',
        'approvalId': await requestAndApproveCredential(
          eligibleCredentialTarget.accountId,
          'fixture.t025.provisioned',
        ),
      };
      final provision = await _send(
        httpClient,
        base,
        'PUT',
        '/api/admin/accounts/' +
            eligibleCredentialTarget.accountId.toString() +
            '/credentials',
        bearerToken: adminToken,
        body: credentialBody,
      );
      expect(provision.statusCode, HttpStatus.noContent);
      expect(provision.responseText, isNot(contains(credentialBody['password']!)));
      final revokedByPasswordChange = await _send(
        httpClient,
        base,
        'GET',
        '/api/admin/auth/me',
        bearerToken: priorTargetToken,
      );
      expect(revokedByPasswordChange.statusCode, HttpStatus.unauthorized);
      expect(revokedByPasswordChange.jsonBody, {'error': 'unauthorized'});
      final provisionedRows = await connection.execute(
        Sql.named('''
          SELECT username, password_hash
          FROM account_credentials
          WHERE account_id = @account_id:int8
        '''),
        parameters: {'account_id': eligibleCredentialTarget.accountId},
      );
      expect(provisionedRows.single[0], 'fixture.t025.provisioned');
      final firstHash = provisionedRows.single[1] as String;
      expect(firstHash, isNot(credentialBody['password']));
      expect(firstHash.startsWith(String.fromCharCode(36) + 'argon2id' + String.fromCharCode(36)), isTrue);
      expect(provision.responseText, isNot(contains(firstHash)));

      final updatedPassword = 'test-only-updated-password';
      final updateApprovalId = await requestAndApproveCredential(
        eligibleCredentialTarget.accountId,
        'fixture.t025.provisioned.updated',
      );
      final updateCredentials = await _send(
        httpClient,
        base,
        'PUT',
        '/api/admin/accounts/' +
            eligibleCredentialTarget.accountId.toString() +
            '/credentials',
        bearerToken: adminToken,
        body: {
          'username': 'fixture.t025.provisioned.updated',
          'password': updatedPassword,
          'approvalId': updateApprovalId,
        },
      );
      expect(updateCredentials.statusCode, HttpStatus.noContent);
      final updatedRows = await connection.execute(
        Sql.named('''
          SELECT username, password_hash
          FROM account_credentials
          WHERE account_id = @account_id:int8
        '''),
        parameters: {'account_id': eligibleCredentialTarget.accountId},
      );
      expect(updatedRows.single[0], 'fixture.t025.provisioned.updated');
      final updatedHash = updatedRows.single[1] as String;
      expect(updatedHash, isNot(firstHash));
      expect(updatedHash, isNot(updatedPassword));
      expect(updateCredentials.responseText, isNot(contains(updatedPassword)));
      expect(updateCredentials.responseText, isNot(contains(updatedHash)));

      final duplicateUsername = await _send(
        httpClient,
        base,
        'PUT',
        '/api/admin/accounts/' +
            secondCredentialTarget.accountId.toString() +
            '/credentials',
        bearerToken: adminToken,
        body: {
          'username': 'fixture.t025.provisioned.updated',
          'password': 'test-only-duplicate-password',
          'approvalId': await requestAndApproveCredential(
            secondCredentialTarget.accountId,
            'fixture.t025.provisioned.updated',
          ),
        },
      );
      expect(duplicateUsername.statusCode, HttpStatus.conflict);
      final duplicateCount = await connection.execute(
        Sql.named('''
          SELECT COUNT(*) FROM account_credentials
          WHERE username = @username
        '''),
        parameters: {'username': 'fixture.t025.provisioned.updated'},
      );
      expect(duplicateCount.single[0], 1);

      for (final entry in [
        (ineligibleTarget.accountId, 'fixture.ineligible', 'test-only-ineligible'),
        (customerTarget.accountId, 'fixture.customer', 'test-only-customer'),
      ]) {
        final denied = await _send(
          httpClient,
          base,
          'PUT',
          '/api/admin/accounts/' + entry.$1.toString() + '/credentials',
          bearerToken: adminToken,
          body: {'username': entry.$2, 'password': entry.$3},
        );
        expect(denied.statusCode, HttpStatus.badRequest);
        expect(denied.responseText, isNot(contains(entry.$2)));
        expect(denied.responseText, isNot(contains(entry.$3)));
      }

      final outsideCredentialScope = await _send(
        httpClient,
        base,
        'POST',
        '/api/admin/accounts/' + targetOutOfScope.accountId.toString() + '/credentials/approval',
        bearerToken: adminToken,
        body: {'username': 'fixture.outside'},
      );
      expect(outsideCredentialScope.statusCode, HttpStatus.forbidden);

      final limitedCredential = await _send(
        httpClient,
        base,
        'POST',
        '/api/admin/accounts/' +
            eligibleCredentialTarget.accountId.toString() +
            '/credentials/approval',
        bearerToken: limitedToken,
        body: {'username': 'fixture.ungranted'},
      );
      expect(limitedCredential.statusCode, HttpStatus.forbidden);

      final provisionedLogin = await _send(
        httpClient,
        base,
        'POST',
        '/api/admin/auth/login',
        body: {
          'username': 'fixture.t025.provisioned.updated',
          'password': updatedPassword,
        },
      );
      expect(provisionedLogin.statusCode, HttpStatus.ok);
      final changedPasswordToken = provisionedLogin.jsonBody['token'] as String;
      final noAccessRole = await _send(
        httpClient,
        base,
        'POST',
        '/api/admin/roles',
        bearerToken: adminToken,
        body: {
          'roleKey': 't025.no-access-session-role',
          'displayName': 'T025 No Access Session Role',
        },
      );
      expect(noAccessRole.statusCode, HttpStatus.created);
      final roleChanged = await _send(
        httpClient,
        base,
        'PUT',
        '/api/admin/accounts/' + eligibleCredentialTarget.accountId.toString() + '/role',
        bearerToken: adminToken,
        body: {'roleId': noAccessRole.jsonBody['roleId']},
      );
      expect(roleChanged.statusCode, HttpStatus.ok);
      final sessionAfterRoleChange = await _send(
        httpClient,
        base,
        'GET',
        '/api/admin/auth/me',
        bearerToken: changedPasswordToken,
      );
      expect(sessionAfterRoleChange.statusCode, HttpStatus.ok);
      final authorizationAfterRoleChange = await _send(
        httpClient,
        base,
        'GET',
        '/api/admin/roles',
        bearerToken: changedPasswordToken,
      );
      expect(authorizationAfterRoleChange.statusCode, HttpStatus.forbidden);

      final oldPasswordLogin = await _send(
        httpClient,
        base,
        'POST',
        '/api/admin/auth/login',
        body: {
          'username': 'fixture.t025.provisioned.updated',
          'password': credentialBody['password']!,
        },
      );
      expect(oldPasswordLogin.statusCode, HttpStatus.unauthorized);
      expect(oldPasswordLogin.jsonBody, {'error': 'unauthorized'});

      final customerOtpRequest = await _send(
        httpClient,
        base,
        'POST',
        '/api/auth/request-otp',
        body: {'phoneNumber': '+15559990025'},
      );
      expect(customerOtpRequest.statusCode, HttpStatus.ok);
      expect(customerOtpRequest.responseText, isNot(contains('123456')));
      final customerLogin = await _send(
        httpClient,
        base,
        'POST',
        '/api/auth/verify',
        body: {
          'challengeId': customerOtpRequest.jsonBody['challengeId'],
          'code': transport.sentCodes.single,
        },
      );
      expect(customerLogin.statusCode, HttpStatus.ok);
      final customerDenied = await _send(
        httpClient,
        base,
        'GET',
        '/api/admin/roles',
        bearerToken: customerLogin.jsonBody['token'] as String,
      );
      expect(customerDenied.statusCode, HttpStatus.unauthorized);

      final directSensitiveMutation = await _send(
        httpClient,
        base,
        'POST',
        '/api/admin/accounts/' + targetInScope.accountId.toString() + '/status',
        bearerToken: adminToken,
        body: {'status': 'test-staff-active'},
      );
      expect(directSensitiveMutation.statusCode, HttpStatus.notFound);
    } finally {
      client?.close(force: true);
      await server?.close(force: true);
      try {
        if (schemaCreated) await connection.execute('DROP SCHEMA "$schema" CASCADE');
      } finally {
        await closePostgresConnection(connection);
        if (sessionConnection != null) {
          await closePostgresConnection(sessionConnection);
        }
      }
    }
  });
}

Future<int> _roleId(Connection connection, String roleKey) async {
  final rows = await connection.execute(
    Sql.named('SELECT role_id FROM roles WHERE role_key = @role_key'),
    parameters: {'role_key': roleKey},
  );
  return rows.single[0] as int;
}

Future<int> _roleIdForAccount(Connection connection, int accountId) async {
  final rows = await connection.execute(
    Sql.named('SELECT role_id FROM accounts WHERE account_id = @account_id:int8'),
    parameters: {'account_id': accountId},
  );
  return rows.single[0] as int;
}

Future<bool> _hasCheckoutSettingsScope(
  Connection connection,
  int accountId,
) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT 1 FROM account_resource_scopes
      WHERE account_id = @accountId
        AND resource_key = 'checkout.policy.settings'
        AND record_key = 'global'
    '''),
    parameters: {'accountId': accountId},
  );
  return rows.isNotEmpty;
}

Future<int> _insertPermission(
  Connection connection,
  String screenKey,
  String actionKey,
) async {
  final rows = await connection.execute(
    Sql.named('''
      INSERT INTO permissions (screen_key, action_key)
      VALUES (@screen_key, @action_key)
      ON CONFLICT (screen_key, action_key)
      DO UPDATE SET action_key = EXCLUDED.action_key
      RETURNING permission_id
    '''),
    parameters: {'screen_key': screenKey, 'action_key': actionKey},
  );
  return rows.single[0] as int;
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
      VALUES (@role_key, @display_name, FALSE, @is_staff)
      RETURNING role_id
    '''),
    parameters: {
      'role_key': roleKey,
      'display_name': displayName,
      'is_staff': staff,
    },
  );
  return rows.single[0] as int;
}

Future<void> _grant(Connection connection, int roleId, int permissionId) {
  return connection.execute(
    Sql.named('''
      INSERT INTO role_permission_grants (role_id, permission_id)
      VALUES (@role_id:int8, @permission_id:int8)
    '''),
    parameters: {'role_id': roleId, 'permission_id': permissionId},
  );
}

Future<void> _insertScope(
  Connection connection,
  int actorAccountId,
  String resourceKey,
  Object recordId,
) {
  return connection.execute(
    Sql.named('''
      INSERT INTO account_resource_scopes (account_id, resource_key, record_key)
      VALUES (@actor_id:int8, @resource_key:text, @record_key:text)
    '''),
    parameters: {
      'actor_id': actorAccountId,
      'resource_key': resourceKey,
      'record_key': recordId.toString(),
    },
  );
}

Future<void> _setPhone(Connection connection, int accountId, String phoneNumber) {
  return connection.execute(
    Sql.named('''
      UPDATE accounts
      SET phone_number = @phone_number
      WHERE account_id = @account_id:int8
    '''),
    parameters: {'phone_number': phoneNumber, 'account_id': accountId},
  );
}

Future<int> _grantCount(Connection connection, int roleId) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT COUNT(*)
      FROM role_permission_grants
      WHERE role_id = @role_id:int8
    '''),
    parameters: {'role_id': roleId},
  );
  return rows.single[0] as int;
}

Future<List<String>> _grantActions(Connection connection, int roleId) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT p.action_key
      FROM role_permission_grants AS g
      INNER JOIN permissions AS p ON p.permission_id = g.permission_id
      WHERE g.role_id = @role_id:int8
      ORDER BY p.action_key
    '''),
    parameters: {'role_id': roleId},
  );
  return rows.map((row) => row[0] as String).toList(growable: false);
}

_ConnectionSettings _connectionSettings(Map<String, String> environment) {
  const requiredNames = ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD'];
  final missing = requiredNames.where((name) {
    final value = environment[name];
    return value == null || value.trim().isEmpty;
  });
  if (missing.isNotEmpty) {
    throw FormatException('Missing PostgreSQL settings: ' + missing.join(', ') + '.');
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
  Uri base,
  String method,
  String path, {
  String? bearerToken,
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(method, base.resolve(path));
  if (bearerToken != null) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearerToken');
  }
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close();
  final responseText = await utf8.decoder.bind(response).join();
  final Object? decoded = responseText.isEmpty ? <String, Object?>{} : jsonDecode(responseText);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Expected a JSON object response.');
  }
  return _HttpResult(response.statusCode, responseText, decoded);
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
  const _HttpResult(this.statusCode, this.responseText, this.jsonBody);

  final int statusCode;
  final String responseText;
  final Map<String, dynamic> jsonBody;
}

final class _OneOtp implements OtpCodeGenerator {
  _OneOtp(this.value);
  final String value;

  @override
  String generate({required int length}) => value;
}

final class _TestOtpTransport implements OtpTransport {
  final List<String> sentCodes = [];

  @override
  Future<void> sendCode({
    required String phoneNumber,
    required String code,
  }) async {
    sentCodes.add(code);
  }
}


Future<_CredentialSecurityFixture> _createCredentialSecurityFixture({
  required bool targetHasExtraPermission,
  required bool targetHasWiderScope,
}) async {
  final settings = _connectionSettings(Platform.environment);
  final connection = await _connectOrFail(settings);
  Connection? sessionConnection;
  HttpServer? server;
  HttpClient? client;
  final schema = 't025_credential_' + pid.toString() + '_' +
      DateTime.now().microsecondsSinceEpoch.toString();
  var schemaCreated = false;

  try {
    await connection.execute('CREATE SCHEMA "' + schema + '"');
    schemaCreated = true;
    await connection.execute('SET search_path TO "' + schema + '"');
    sessionConnection = await _connectOrFail(settings);
    await sessionConnection.execute('SET search_path TO "' + schema + '"');
    await applyMigrations(
      connection: connection,
      migrationsDirectory: Directory('lib/database/migrations'),
    );

    final actorRoleId = await _insertRole(
      connection,
      't025.credential.actor',
      'T025 Credential Actor',
      staff: true,
    );
    final targetRoleId = await _insertRole(
      connection,
      't025.credential.target',
      'T025 Credential Target',
      staff: true,
    );
    final actor = await AccountRepository(connection).createAccount(
      roleKey: 't025.credential.actor',
      status: 'test-staff-active',
    );
    final target = await AccountRepository(connection).createAccount(
      roleKey: 't025.credential.target',
      status: 'test-staff-active',
    );
    final manager = await AccountRepository(connection).createAccount(
      roleKey: 'admin',
      status: 'test-staff-active',
    );

    final accountEditPermissionId = await _insertPermission(
      connection,
      _accountScreen,
      AuthorizationAction.edit.name,
    );
    await _grant(connection, actorRoleId, accountEditPermissionId);
    final managerRoleId = await _roleId(connection, 'admin');
    await _grant(connection, managerRoleId, accountEditPermissionId);

    final extraPermissionId = await _insertPermission(
      connection,
      't025.credential.target-extra',
      AuthorizationAction.view.name,
    );
    if (targetHasExtraPermission) {
      await _grant(connection, targetRoleId, extraPermissionId);
    }

    for (final action in AuthorizationAction.values) {
      final permissionId = await _insertPermission(
        connection,
        _roleScreen,
        action.name,
      );
      await _grant(connection, managerRoleId, permissionId);
    }

    await _insertScope(connection, actor.accountId, _accountResource, target.accountId);
    await _insertScope(connection, actor.accountId, _accountResource, '*');
    if (targetHasWiderScope) {
      await _insertScope(connection, target.accountId, _accountResource, target.accountId);
      await _insertScope(connection, target.accountId, _accountResource, 'region:all');
    }
    await _insertScope(connection, manager.accountId, _roleResource, actorRoleId);

    final now = DateTime.utc(2032, 6, 7, 8, 9, 10);
    final customerPolicy = AccountEligibilityPolicy.fromEnvironment(
      const {'CUSTOMER_ELIGIBLE_STATUS_KEYS': 'test-customer-active'},
    );
    final staffPolicy = EmployeeAuthenticationPolicy.fromEnvironment(
      const {
        'EMPLOYEE_ELIGIBLE_STATUS_KEYS': 'test-staff-active',
        'STAFF_LOGIN_MAX_ATTEMPTS': '5',
        'STAFF_LOGIN_WINDOW_SECONDS': '900',
        'STAFF_LOGIN_RATE_LIMIT_KEY': _rateKey,
      },
    );
    final sessions = SessionService(
      connection: sessionConnection,
      auditEvents: AuditEventStore(sessionConnection),
      policy: SessionPolicy.fromEnvironment(const {'SESSION_TTL_SECONDS': '900'}),
      customerEligibilityPolicy: customerPolicy,
      employeeEligibilityPolicy: staffPolicy,
      clock: () => now,
    );
    final hasher = Argon2idPasswordHasher();
    final credentials = EmployeeCredentialsRepository(connection);
    const originalUsername = 'fixture.t025.original';
    const originalPassword = 'test-only-original-password';
    final originalPasswordHash = await hasher.hash(originalPassword);
    expect(
      await credentials.createForAccount(
        accountId: target.accountId,
        username: originalUsername,
        passwordHash: originalPasswordHash,
      ),
      isTrue,
    );

    final transport = _TestOtpTransport();
    final customerOtp = CustomerOtpService(
      auditEvents: AuditEventStore(connection),
      challenges: CustomerOtpChallenges(
        connection: connection,
        auditEvents: AuditEventStore(connection),
        hmacKey: utf8.encode(_otpKey),
        eligibilityPolicy: customerPolicy,
        now: () => now,
      ),
      transport: transport,
      policy: OtpPolicy.fromEnvironment(const {
        'OTP_VALIDITY_SECONDS': '120',
        'OTP_MAX_ATTEMPTS': '3',
        'OTP_CODE_LENGTH': '6',
        'OTP_RESEND_WINDOW_SECONDS': '600',
        'OTP_RESEND_MAX_REQUESTS': '3',
      }),
      codeGenerator: _OneOtp('123456'),
    );
    final employeeAuth = EmployeeAuthenticationService(
      credentials: EmployeeCredentialsRepository(sessionConnection),
      auditEvents: AuditEventStore(sessionConnection),
      passwordHasher: hasher,
      policy: staffPolicy,
      sessions: sessions,
      clock: () => now,
    );
    final adminManagement = AdminAccountManagementService(
      connection: connection,
      auditEventStore: AuditEventStore(connection),
      authorization: AuthorizationService(AuthorizationRepository(connection)),
      employeeCredentialsRepository: credentials,
      employeeAuthenticationPolicy: staffPolicy,
      passwordHasher: hasher,
      roleScreenKey: _roleScreen,
      roleResourceKey: _roleResource,
      accountScreenKey: _accountScreen,
      accountResourceKey: _accountResource,
    );

    server = await startApiServer(
      customerOtpService: customerOtp,
      sessionService: sessions,
      employeeAuthenticationService: employeeAuth,
      adminAccountManagementService: adminManagement,
      allowInsecureHttpForTests: true,
      port: 0,
      address: InternetAddress.loopbackIPv4,
    );
    client = HttpClient();
    final base = Uri(
      scheme: 'http',
      host: server.address.address,
      port: server.port,
    );
    final actorReceipt = await sessions.createEmployeeSession(
      accountId: actor.accountId,
    );
    final managerReceipt = await sessions.createEmployeeSession(
      accountId: manager.accountId,
    );
    if (actorReceipt == null || managerReceipt == null) {
      throw StateError('Fixture employee session could not be created.');
    }

    return _CredentialSecurityFixture(
      connection: connection,
      sessionConnection: sessionConnection,
      server: server,
      client: client,
      settings: settings,
      schema: schema,
      actorAccountId: actor.accountId,
      targetAccountId: target.accountId,
      managerAccountId: manager.accountId,
      actorRoleId: actorRoleId,
      actorToken: actorReceipt.token,
      managerToken: managerReceipt.token,
      base: base,
      originalUsername: originalUsername,
      originalPasswordHash: originalPasswordHash,
    );
  } catch (_) {
    client?.close(force: true);
    await server?.close(force: true);
    try {
      if (schemaCreated) {
        await connection.execute('DROP SCHEMA "' + schema + '" CASCADE');
      }
    } finally {
      await closePostgresConnection(connection);
      if (sessionConnection != null) {
        await closePostgresConnection(sessionConnection);
      }
    }
    rethrow;
  }
}

Future<_CredentialRow?> _credentialForAccount(
  Connection connection,
  int accountId,
) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT username, password_hash
      FROM account_credentials
      WHERE account_id = @account_id:int8
    '''),
    parameters: {'account_id': accountId},
  );
  if (rows.isEmpty) return null;
  return _CredentialRow(
    username: rows.single[0] as String,
    passwordHash: rows.single[1] as String,
  );
}

Future<void> _waitForBlockedQuery(
  Connection observer,
  String queryPattern,
  String timeoutMessage,
) async {
  for (var attempt = 0; attempt < 500; attempt++) {
    final rows = await observer.execute(
      Sql.named('''
        SELECT EXISTS (
          SELECT 1
          FROM pg_stat_activity
          WHERE wait_event_type = 'Lock'
            AND query ILIKE @pattern
        )
      '''),
      parameters: {'pattern': queryPattern},
    );
    if (rows.single[0] == true) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  throw StateError(timeoutMessage);
}

final class _CredentialRow {
  const _CredentialRow({required this.username, required this.passwordHash});

  final String username;
  final String passwordHash;
}

final class _CredentialSecurityFixture {
  const _CredentialSecurityFixture({
    required this.connection,
    required this.sessionConnection,
    required this.server,
    required this.client,
    required this.settings,
    required this.schema,
    required this.actorAccountId,
    required this.targetAccountId,
    required this.managerAccountId,
    required this.actorRoleId,
    required this.actorToken,
    required this.managerToken,
    required this.base,
    required this.originalUsername,
    required this.originalPasswordHash,
  });

  final Connection connection;
  final Connection sessionConnection;
  final HttpServer server;
  final HttpClient client;
  final _ConnectionSettings settings;
  final String schema;
  final int actorAccountId;
  final int targetAccountId;
  final int managerAccountId;
  final int actorRoleId;
  final String actorToken;
  final String managerToken;
  final Uri base;
  final String originalUsername;
  final String originalPasswordHash;

  Future<void> close() async {
    client.close(force: true);
    await server.close(force: true);
    try {
      await connection.execute('DROP SCHEMA "' + schema + '" CASCADE');
    } finally {
      await closePostgresConnection(connection);
      await closePostgresConnection(sessionConnection);
    }
  }
}
