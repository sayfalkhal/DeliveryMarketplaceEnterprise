import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/accounts/employee_credentials_repository.dart';
import 'package:delivery_marketplace_api/approvals/sensitive_approval_service.dart';
import 'package:delivery_marketplace_api/auth/password/password_hasher.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:postgres/postgres.dart';

final class ManagedRole {
  const ManagedRole({
    required this.roleId,
    required this.roleKey,
    required this.displayName,
    required this.isSystemRole,
    required this.isStaffRole,
  });

  final int roleId;
  final String roleKey;
  final String displayName;
  final bool isSystemRole;
  final bool isStaffRole;
}

final class ManagedPermission {
  const ManagedPermission({
    required this.permissionId,
    required this.screenKey,
    required this.actionKey,
  });

  final int permissionId;
  final String screenKey;
  final String actionKey;
}

/// Privacy-safe account projection for permission-scoped admin screens.
final class ManagedAccount {
  const ManagedAccount({
    required this.accountId,
    required this.status,
    required this.roleId,
    required this.roleKey,
    required this.roleName,
  });

  final int accountId;
  final String status;
  final int roleId;
  final String roleKey;
  final String roleName;
}

final class AdminAuthorizationException implements Exception {
  const AdminAuthorizationException();
}

final class EmployeeUsernameConflictException implements Exception {
  const EmployeeUsernameConflictException();
}

final class RoleManagementConflictException implements Exception {
  const RoleManagementConflictException();
}

final class RoleManagementException implements Exception {
  const RoleManagementException(this.message);

  final String message;

  @override
  String toString() => message;
}

final class AdminAccountManagementService {
  AdminAccountManagementService({
    required Connection connection,
    required AuditEventStore auditEventStore,
    required AuthorizationService authorization,
    required EmployeeCredentialsRepository employeeCredentialsRepository,
    required EmployeeAuthenticationPolicy employeeAuthenticationPolicy,
    required PasswordHasher passwordHasher,
    required String roleScreenKey,
    required String roleResourceKey,
    required String accountScreenKey,
    required String accountResourceKey,
    SensitiveApprovalService? sensitiveApprovalService,
  }) : _auditEvents = auditEventStore,
       _authorization = authorization,
       _employeeCredentials = employeeCredentialsRepository,
       _employeeEligibilityPolicy = employeeAuthenticationPolicy,
       _passwordHasher = passwordHasher,
       _sensitiveApprovals = sensitiveApprovalService,
       _repository = _AdminAccountRepository(connection, auditEventStore),
       _roleScreenKey = _requireKey(roleScreenKey, 'roleScreenKey'),
       _roleResourceKey = _requireKey(roleResourceKey, 'roleResourceKey'),
       _accountScreenKey = _requireKey(accountScreenKey, 'accountScreenKey'),
       _accountResourceKey = _requireKey(
         accountResourceKey,
         'accountResourceKey',
       );

  final AuditEventStore _auditEvents;
  final AuthorizationService _authorization;
  final EmployeeCredentialsRepository _employeeCredentials;
  final EmployeeAuthenticationPolicy _employeeEligibilityPolicy;
  final PasswordHasher _passwordHasher;
  final SensitiveApprovalService? _sensitiveApprovals;
  final _AdminAccountRepository _repository;
  final String _roleScreenKey;
  final String _roleResourceKey;
  final String _accountScreenKey;
  final String _accountResourceKey;

  Future<List<ManagedRole>> listRoles({required int actorAccountId}) async {
    await _requireAction(
      actorAccountId: actorAccountId,
      screenKey: _roleScreenKey,
      action: AuthorizationAction.view,
    );
    final roles = await _repository.listRoles();
    final visible = <ManagedRole>[];
    for (final role in roles) {
      if (await _authorization.allowsRecordAction(
        accountId: actorAccountId,
        screenKey: _roleScreenKey,
        action: AuthorizationAction.view,
        resourceKey: _roleResourceKey,
        recordKey: role.roleId.toString(),
      )) {
        visible.add(role);
      }
    }
    await _auditEvents.append(
      actorAccountId: actorAccountId,
      operationKey: 'admin.role.list',
      resultKey: 'success',
    );
    return visible;
  }

  /// Returns only accounts for which the actor has both view and record scope.
  Future<List<ManagedAccount>> listAccounts({
    required int actorAccountId,
  }) async {
    await _requireAction(
      actorAccountId: actorAccountId,
      screenKey: _accountScreenKey,
      action: AuthorizationAction.view,
    );
    final accounts = await _repository.listAccounts();
    final visible = <ManagedAccount>[];
    for (final account in accounts) {
      if (await _authorization.allowsRecordAction(
        accountId: actorAccountId,
        screenKey: _accountScreenKey,
        action: AuthorizationAction.view,
        resourceKey: _accountResourceKey,
        recordKey: account.accountId.toString(),
      )) {
        visible.add(account);
      }
    }
    await _auditEvents.append(
      actorAccountId: actorAccountId,
      operationKey: 'admin.account.list',
      resultKey: 'success',
    );
    return visible;
  }

  /// Creates an employee account only for a staff role the actor can already
  /// manage. The role scope and grant containment are rechecked atomically;
  /// The transaction gives the creator an exact scope for the new account;
  /// the new employee receives no account scope or credentials.
  Future<ManagedAccount> createStaffAccount({
    required int actorAccountId,
    required int roleId,
    required String status,
  }) async {
    if (actorAccountId <= 0 ||
        roleId <= 0 ||
        status.trim().isEmpty ||
        !_employeeEligibilityPolicy.allowsStatus(status)) {
      throw const RoleManagementException('Account status or role is invalid.');
    }
    return _repository.createStaffAccount(
      actorAccountId: actorAccountId,
      roleId: roleId,
      status: status,
      eligibleStatusKeys: _employeeEligibilityPolicy.eligibleStatusKeys,
      accountScreenKey: _accountScreenKey,
      accountResourceKey: _accountResourceKey,
      roleScreenKey: _roleScreenKey,
      roleResourceKey: _roleResourceKey,
    );
  }

  Future<({List<String> statuses, List<ManagedRole> roles})>
  staffAccountCreationOptions({required int actorAccountId}) async {
    await _requireAction(
      actorAccountId: actorAccountId,
      screenKey: _accountScreenKey,
      action: AuthorizationAction.add,
    );
    final visibleRoles = await listRoles(actorAccountId: actorAccountId);
    final actorRoleId = await _repository.roleIdForAccount(actorAccountId);
    if (actorRoleId == null) throw const AdminAuthorizationException();
    final actorPermissionIds = (await _repository.permissionsForRole(
      actorRoleId,
    )).map((permission) => permission.permissionId).toSet();
    final grantableStaffRoles = <ManagedRole>[];
    for (final role in visibleRoles.where((role) => role.isStaffRole)) {
      final rolePermissionIds = (await _repository.permissionsForRole(
        role.roleId,
      )).map((permission) => permission.permissionId).toSet();
      if (actorPermissionIds.containsAll(rolePermissionIds)) {
        grantableStaffRoles.add(role);
      }
    }
    return (
      statuses: _employeeEligibilityPolicy.eligibleStatusKeys.toList()..sort(),
      roles: grantableStaffRoles,
    );
  }

  /// Returns the authenticated employee's own effective permissions.
  Future<List<ManagedPermission>> listCurrentPermissions({
    required int actorAccountId,
  }) async {
    final roleId = await _repository.roleIdForAccount(actorAccountId);
    if (roleId == null) throw const AdminAuthorizationException();
    return _repository.permissionsForRole(roleId);
  }

  /// Returns grants only when the actor can view the specific role record.
  Future<List<ManagedPermission>> listRolePermissions({
    required int actorAccountId,
    required int roleId,
  }) async {
    await _requireRecordAction(
      actorAccountId: actorAccountId,
      action: AuthorizationAction.view,
      resourceKey: _roleResourceKey,
      recordKey: roleId.toString(),
    );
    if (!await _repository.roleExists(roleId)) {
      throw const RoleManagementException('Role was not found.');
    }
    final permissions = await _repository.permissionsForRole(roleId);
    await _auditEvents.append(
      actorAccountId: actorAccountId,
      operationKey: 'admin.role.permissions.list',
      resultKey: 'success',
    );
    return permissions;
  }

  /// Records a safe outcome for a route-level attempt that made no mutation.
  /// Mutation successes are appended inside their repository transaction.
  Future<void> recordOutcome({
    required int actorAccountId,
    required String operationKey,
    required String resultKey,
  }) => _auditEvents.append(
    actorAccountId: actorAccountId,
    operationKey: operationKey,
    resultKey: resultKey,
  );

  Future<int> createRole({
    required int actorAccountId,
    required String roleKey,
    required String displayName,
  }) async {
    await _requireAction(
      actorAccountId: actorAccountId,
      screenKey: _roleScreenKey,
      action: AuthorizationAction.add,
    );
    if (roleKey.trim().isEmpty || displayName.trim().isEmpty) {
      throw const RoleManagementException(
        'Role key and display name are required.',
      );
    }
    return _repository.createRole(
      actorAccountId: actorAccountId,
      roleResourceKey: _roleResourceKey,
      roleKey: roleKey,
      displayName: displayName,
    );
  }

  Future<void> renameRole({
    required int actorAccountId,
    required int roleId,
    required String displayName,
  }) async {
    await _requireRecordAction(
      actorAccountId: actorAccountId,
      action: AuthorizationAction.edit,
      resourceKey: _roleResourceKey,
      recordKey: roleId.toString(),
    );
    if (displayName.trim().isEmpty) {
      throw const RoleManagementException('Display name is required.');
    }
    if (!await _repository.renameRole(
      actorAccountId: actorAccountId,
      roleId: roleId,
      displayName: displayName,
    )) {
      throw const RoleManagementException(
        'Role was not found or cannot be modified.',
      );
    }
  }

  Future<bool> deleteRole({
    required int actorAccountId,
    required int roleId,
  }) async {
    await _requireRecordAction(
      actorAccountId: actorAccountId,
      action: AuthorizationAction.delete,
      resourceKey: _roleResourceKey,
      recordKey: roleId.toString(),
    );
    return _repository.deleteRole(
      actorAccountId: actorAccountId,
      roleId: roleId,
    );
  }

  Future<List<ManagedPermission>> listPermissions({
    required int actorAccountId,
  }) async {
    await _requireAction(
      actorAccountId: actorAccountId,
      screenKey: _roleScreenKey,
      action: AuthorizationAction.view,
    );
    return _repository.listPermissions();
  }

  Future<void> replaceRolePermissions({
    required int actorAccountId,
    required int roleId,
    required List<int> permissionIds,
  }) async {
    await _requireRecordAction(
      actorAccountId: actorAccountId,
      action: AuthorizationAction.edit,
      resourceKey: _roleResourceKey,
      recordKey: roleId.toString(),
    );
    if (!await _repository.isDynamicRole(roleId)) {
      throw const RoleManagementException('Dynamic role not found.');
    }
    if (permissionIds.toSet().length != permissionIds.length) {
      throw const RoleManagementException('Duplicate permission IDs.');
    }

    final permissions = await _repository.findPermissionsByIds(permissionIds);
    if (permissions.length != permissionIds.length) {
      throw const RoleManagementException('Permission was not found.');
    }

    for (final permission in permissions) {
      final action = _actionFromKey(permission.actionKey);
      if (action == null) {
        throw const RoleManagementException('Permission action is invalid.');
      }
      await _requireAction(
        actorAccountId: actorAccountId,
        screenKey: permission.screenKey,
        action: action,
      );
    }

    await _repository.replaceRolePermissions(
      actorAccountId: actorAccountId,
      roleId: roleId,
      permissionIds: permissionIds,
      roleScreenKey: _roleScreenKey,
      roleResourceKey: _roleResourceKey,
    );
  }

  Future<bool> assignAccountRole({
    required int actorAccountId,
    required int targetAccountId,
    required int roleId,
  }) async {
    if (actorAccountId == targetAccountId) {
      throw const RoleManagementException(
        'Self role assignment is not allowed.',
      );
    }

    final allowed = await _authorization.allowsRecordAction(
      accountId: actorAccountId,
      screenKey: _accountScreenKey,
      action: AuthorizationAction.edit,
      resourceKey: _accountResourceKey,
      recordKey: targetAccountId.toString(),
    );
    if (!allowed) throw const AdminAuthorizationException();

    if (!await _repository.roleExists(roleId)) {
      throw const RoleManagementException('Role was not found.');
    }

    final actorRoleId = await _repository.roleIdForAccount(actorAccountId);
    if (actorRoleId == null) throw const AdminAuthorizationException();
    final actorPermissions = await _repository.permissionsForRole(actorRoleId);
    final rolePermissions = await _repository.permissionsForRole(roleId);
    for (final permission in rolePermissions) {
      final action = _actionFromKey(permission.actionKey);
      if (action == null ||
          !await _authorization.allowsAction(
            accountId: actorAccountId,
            screenKey: permission.screenKey,
            action: action,
          )) {
        throw const AdminAuthorizationException();
      }
    }

    return _repository.assignRole(
      actorAccountId: actorAccountId,
      targetAccountId: targetAccountId,
      roleId: roleId,
      expectedActorRoleId: actorRoleId,
      expectedActorPermissionIds: actorPermissions
          .map((permission) => permission.permissionId)
          .toList(growable: false),
      expectedPermissionIds: rolePermissions
          .map((permission) => permission.permissionId)
          .toList(growable: false),
      accountScreenKey: _accountScreenKey,
      accountResourceKey: _accountResourceKey,
    );
  }

  Future<int> requestEmployeeCredentialApproval({
    required int actorAccountId,
    required int targetAccountId,
    required String username,
  }) async {
    final approvals = _sensitiveApprovals;
    if (approvals == null ||
        actorAccountId <= 0 ||
        targetAccountId <= 0 ||
        actorAccountId == targetAccountId ||
        username.trim().isEmpty) {
      throw const AdminAuthorizationException();
    }
    if (!await _authorization.allowsRecordAction(
      accountId: actorAccountId,
      screenKey: _accountScreenKey,
      action: AuthorizationAction.edit,
      resourceKey: _accountResourceKey,
      recordKey: targetAccountId.toString(),
    )) {
      throw const AdminAuthorizationException();
    }
    final eligibleStatusKeys = _employeeEligibilityPolicy.eligibleStatusKeys;
    if (!await _repository.canManageEmployeeCredentials(
      actorAccountId: actorAccountId,
      targetAccountId: targetAccountId,
      eligibleStatusKeys: eligibleStatusKeys,
      accountScreenKey: _accountScreenKey,
      accountResourceKey: _accountResourceKey,
    )) {
      throw const AdminAuthorizationException();
    }
    final expected = await _repository.employeeCredentialApprovalSnapshot(
      targetAccountId: targetAccountId,
      eligibleStatusKeys: eligibleStatusKeys,
    );
    return approvals.request(
      requesterAccountId: actorAccountId,
      operationKey: 'admin.account.credentials.set',
      targetResourceKey: _accountResourceKey,
      targetRecordKey: targetAccountId.toString(),
      operationParameters: {'username': username.trim(), ...expected},
    );
  }

  Future<void> setEmployeeCredentials({
    required int actorAccountId,
    required int targetAccountId,
    required String username,
    required String password,
    int? approvalId,
  }) async {
    final approvals = _sensitiveApprovals;
    if (approvals == null || approvalId == null || approvalId <= 0) {
      throw const AdminAuthorizationException();
    }
    if (actorAccountId == targetAccountId) {
      throw const AdminAuthorizationException();
    }
    final allowed = await _authorization.allowsRecordAction(
      accountId: actorAccountId,
      screenKey: _accountScreenKey,
      action: AuthorizationAction.edit,
      resourceKey: _accountResourceKey,
      recordKey: targetAccountId.toString(),
    );
    if (!allowed) throw const AdminAuthorizationException();
    if (username.trim().isEmpty || password.isEmpty) {
      throw const RoleManagementException(
        'Username and password are required.',
      );
    }

    final eligibleStatusKeys = _employeeEligibilityPolicy.eligibleStatusKeys;
    if (!await _employeeCredentials.isEligibleStaffAccount(
      accountId: targetAccountId,
      eligibleStatusKeys: eligibleStatusKeys,
    )) {
      throw const RoleManagementException(
        'Account is not eligible for employee credentials.',
      );
    }
    if (!await _repository.canManageEmployeeCredentials(
      actorAccountId: actorAccountId,
      targetAccountId: targetAccountId,
      eligibleStatusKeys: eligibleStatusKeys,
      accountScreenKey: _accountScreenKey,
      accountResourceKey: _accountResourceKey,
    )) {
      throw const AdminAuthorizationException();
    }

    final expected = await _repository.employeeCredentialApprovalSnapshot(
      targetAccountId: targetAccountId,
      eligibleStatusKeys: eligibleStatusKeys,
    );
    final passwordHash = await _passwordHasher.hash(password);
    final result = await approvals.executeApproved<CredentialUpsertResult>(
      executorAccountId: actorAccountId,
      approvalId: approvalId,
      operationKey: 'admin.account.credentials.set',
      targetResourceKey: _accountResourceKey,
      targetRecordKey: targetAccountId.toString(),
      expectedOperationParameters: {'username': username.trim(), ...expected},
      execute: (transaction, request) async {
        if (request.requesterAccountId == targetAccountId) {
          throw const AdminAuthorizationException();
        }
        final result = await _repository.upsertEmployeeCredentialsInTransaction(
          transaction: transaction,
          actorAccountId: actorAccountId,
          targetAccountId: targetAccountId,
          username: username.trim(),
          passwordHash: passwordHash,
          eligibleStatusKeys: eligibleStatusKeys,
          accountScreenKey: _accountScreenKey,
          accountResourceKey: _accountResourceKey,
          expectedRoleId: expected['expectedRoleId'] as int,
          expectedAccountStatus: expected['expectedAccountStatus'] as String,
          expectedCredentialVersion:
              expected['expectedCredentialVersion'] as int,
        );
        switch (result) {
          case CredentialUpsertResult.created:
          case CredentialUpsertResult.updated:
            return result;
          case CredentialUpsertResult.notEligible:
            throw const RoleManagementException(
              'Account is not eligible for employee credentials.',
            );
          case CredentialUpsertResult.usernameConflict:
            throw const EmployeeUsernameConflictException();
        }
      },
    );
    if (result != CredentialUpsertResult.created &&
        result != CredentialUpsertResult.updated) {
      throw StateError(
        'The credential transaction returned an invalid result.',
      );
    }
  }

  Future<void> _requireAction({
    required int actorAccountId,
    required String screenKey,
    required AuthorizationAction action,
  }) async {
    if (!await _authorization.allowsAction(
      accountId: actorAccountId,
      screenKey: screenKey,
      action: action,
    )) {
      throw const AdminAuthorizationException();
    }
  }

  Future<void> _requireRecordAction({
    required int actorAccountId,
    required AuthorizationAction action,
    required String resourceKey,
    required String recordKey,
  }) async {
    if (!await _authorization.allowsRecordAction(
      accountId: actorAccountId,
      screenKey: _roleScreenKey,
      action: action,
      resourceKey: resourceKey,
      recordKey: recordKey,
    )) {
      throw const AdminAuthorizationException();
    }
  }

  AuthorizationAction? _actionFromKey(String actionKey) {
    for (final action in AuthorizationAction.values) {
      if (action.name == actionKey) return action;
    }
    return null;
  }
}

String _requireKey(String value, String name) {
  if (value.trim().isEmpty) {
    throw ArgumentError.value(value, name, 'must not be blank');
  }
  return value;
}

class _AdminAccountRepository {
  _AdminAccountRepository(this._connection, this._auditEvents);

  final Connection _connection;
  final AuditEventStore _auditEvents;

  Future<List<ManagedRole>> listRoles() async {
    final rows = await _connection.execute('''
      SELECT role_id, role_key, display_name, is_system_role, is_staff_role
      FROM roles
      ORDER BY role_id
    ''');
    return rows
        .map(
          (row) => ManagedRole(
            roleId: row[0] as int,
            roleKey: row[1] as String,
            displayName: row[2] as String,
            isSystemRole: row[3] as bool,
            isStaffRole: row[4] as bool,
          ),
        )
        .toList(growable: false);
  }

  Future<List<ManagedAccount>> listAccounts() async {
    final rows = await _connection.execute('''
      SELECT a.account_id, a.status, r.role_id, r.role_key, r.display_name
      FROM accounts AS a
      INNER JOIN roles AS r ON r.role_id = a.role_id
      ORDER BY a.account_id
    ''');
    return rows
        .map(
          (row) => ManagedAccount(
            accountId: row[0] as int,
            status: row[1] as String,
            roleId: row[2] as int,
            roleKey: row[3] as String,
            roleName: row[4] as String,
          ),
        )
        .toList(growable: false);
  }

  Future<ManagedAccount> createStaffAccount({
    required int actorAccountId,
    required int roleId,
    required String status,
    required Set<String> eligibleStatusKeys,
    required String accountScreenKey,
    required String accountResourceKey,
    required String roleScreenKey,
    required String roleResourceKey,
  }) {
    return _connection.runTx<ManagedAccount>((transaction) async {
      await transaction.execute(
        'LOCK TABLE account_resource_scopes IN SHARE MODE',
      );
      await transaction.execute(
        'LOCK TABLE role_permission_grants IN SHARE MODE',
      );

      final initialActorRows = await transaction.execute(
        Sql.named('''
          SELECT a.account_id, a.status, a.role_id
          FROM accounts AS a
          WHERE a.account_id = @actorAccountId
        '''),
        parameters: {'actorAccountId': actorAccountId},
      );
      if (initialActorRows.length != 1) {
        throw const AdminAuthorizationException();
      }
      final initialActor = initialActorRows.single;
      final actorRoleId = initialActor[2] as int;
      final roleIds = <int>{actorRoleId, roleId}.toList()..sort();
      final roleRows = await transaction.execute(
        Sql.named('''
          SELECT role_id, role_key, display_name, is_staff_role
          FROM roles
          WHERE role_id = ANY(@roleIds)
          ORDER BY role_id
          FOR SHARE
        '''),
        parameters: {'roleIds': roleIds},
      );
      if (roleRows.length != roleIds.length) {
        throw const RoleManagementException('Staff role was not found.');
      }
      final selectedRole = roleRows.singleWhere((row) => row[0] == roleId);
      if (selectedRole[3] != true) {
        throw const RoleManagementException('A staff role is required.');
      }

      final lockedActorRows = await transaction.execute(
        Sql.named('''
          SELECT account_id, status, role_id
          FROM accounts
          WHERE account_id = @actorAccountId
          FOR SHARE
        '''),
        parameters: {'actorAccountId': actorAccountId},
      );
      if (lockedActorRows.length != 1 ||
          lockedActorRows.single[2] != actorRoleId ||
          lockedActorRows.single[1] != initialActor[1] ||
          !eligibleStatusKeys.contains(lockedActorRows.single[1] as String)) {
        throw const AdminAuthorizationException();
      }

      final actorGrantRows = await transaction.execute(
        Sql.named('''
          SELECT p.permission_id, p.screen_key, p.action_key
          FROM role_permission_grants AS g
          INNER JOIN permissions AS p ON p.permission_id = g.permission_id
          WHERE g.role_id = @roleId
          FOR SHARE OF g, p
        '''),
        parameters: {'roleId': actorRoleId},
      );
      final actorPermissionIds = actorGrantRows
          .map((row) => row[0] as int)
          .toSet();
      final hasAccountAdd = actorGrantRows.any(
        (row) => row[1] == accountScreenKey && row[2] == 'add',
      );
      final hasRoleView = actorGrantRows.any(
        (row) => row[1] == roleScreenKey && row[2] == 'view',
      );
      final roleScopeRows = await transaction.execute(
        Sql.named('''
          SELECT 1
          FROM account_resource_scopes
          WHERE account_id = @actorAccountId
            AND resource_key = @roleResourceKey
            AND record_key = @roleRecordKey
          FOR SHARE
        '''),
        parameters: {
          'actorAccountId': actorAccountId,
          'roleResourceKey': roleResourceKey,
          'roleRecordKey': roleId.toString(),
        },
      );
      final roleGrantRows = await transaction.execute(
        Sql.named('''
          SELECT permission_id
          FROM role_permission_grants
          WHERE role_id = @roleId
          FOR SHARE
        '''),
        parameters: {'roleId': roleId},
      );
      final rolePermissionIds = roleGrantRows
          .map((row) => row[0] as int)
          .toSet();
      if (!hasAccountAdd ||
          !hasRoleView ||
          roleScopeRows.isEmpty ||
          !actorPermissionIds.containsAll(rolePermissionIds)) {
        throw const AdminAuthorizationException();
      }

      final createdRows = await transaction.execute(
        Sql.named('''
          INSERT INTO accounts (role_id, status)
          VALUES (@roleId, @status)
          RETURNING account_id
        '''),
        parameters: {'roleId': roleId, 'status': status},
      );
      final accountId = createdRows.single[0] as int;
      // Resource-scoped settings access follows an explicitly granted role
      // permission. A staff account never inherits the singleton scope when
      // the selected role does not hold checkout settings access.
      await transaction.execute(
        Sql.named('''
          INSERT INTO account_resource_scopes
            (account_id, resource_key, record_key)
          SELECT @accountId, 'checkout.policy.settings', 'global'
          WHERE EXISTS (
            SELECT 1
            FROM role_permission_grants AS g
            INNER JOIN permissions AS p ON p.permission_id = g.permission_id
            WHERE g.role_id = @roleId
              AND p.screen_key = 'admin.checkout.settings'
              AND p.action_key IN ('view', 'edit')
          )
          ON CONFLICT (account_id, resource_key, record_key) DO NOTHING
        '''),
        parameters: {'accountId': accountId, 'roleId': roleId},
      );
      await transaction.execute(
        Sql.named('''
          INSERT INTO account_resource_scopes
            (account_id, resource_key, record_key)
          SELECT @accountId, 'checkout.pending_pricing_request', 'queue'
          WHERE EXISTS (
            SELECT 1
            FROM role_permission_grants AS g
            INNER JOIN permissions AS p ON p.permission_id = g.permission_id
            WHERE g.role_id = @roleId
              AND p.screen_key = 'admin.checkout.custom_item_prices'
              AND p.action_key IN ('view', 'edit')
          )
          ON CONFLICT (account_id, resource_key, record_key) DO NOTHING
        '''),
        parameters: {'accountId': accountId, 'roleId': roleId},
      );
      await transaction.execute(
        Sql.named('''
          INSERT INTO account_resource_scopes
            (account_id, resource_key, record_key)
          VALUES (@actorAccountId, @resourceKey, @recordKey)
        '''),
        parameters: {
          'actorAccountId': actorAccountId,
          'resourceKey': accountResourceKey,
          'recordKey': accountId.toString(),
        },
      );
      await _auditEvents.appendInTransaction(
        transaction,
        actorAccountId: actorAccountId,
        subjectAccountId: accountId,
        operationKey: 'admin.account.create',
        resultKey: 'success',
      );
      return ManagedAccount(
        accountId: accountId,
        status: status,
        roleId: roleId,
        roleKey: selectedRole[1] as String,
        roleName: selectedRole[2] as String,
      );
    });
  }

  Future<int> createRole({
    required int actorAccountId,
    required String roleResourceKey,
    required String roleKey,
    required String displayName,
  }) {
    return _connection.runTx<int>((transaction) async {
      await transaction.execute(
        Sql.named('''
          SELECT pg_advisory_xact_lock(0, hashtext(@roleKey:text))
        '''),
        parameters: {'roleKey': roleKey},
      );
      final duplicateRows = await transaction.execute(
        Sql.named('''
          SELECT role_id FROM roles WHERE role_key = @roleKey
        '''),
        parameters: {'roleKey': roleKey},
      );
      if (duplicateRows.isNotEmpty) {
        throw const RoleManagementConflictException();
      }

      final rows = await transaction.execute(
        Sql.named('''
          INSERT INTO roles (role_key, display_name, is_system_role, is_staff_role)
          VALUES (@roleKey, @displayName, FALSE, TRUE)
          RETURNING role_id
        '''),
        parameters: {'roleKey': roleKey, 'displayName': displayName},
      );
      final roleId = rows.single[0] as int;
      await transaction.execute(
        Sql.named('''
          INSERT INTO account_resource_scopes
            (account_id, resource_key, record_key)
          VALUES (@actorAccountId, @resourceKey, @recordKey)
        '''),
        parameters: {
          'actorAccountId': actorAccountId,
          'resourceKey': roleResourceKey,
          'recordKey': roleId.toString(),
        },
      );
      await _auditEvents.appendInTransaction(
        transaction,
        actorAccountId: actorAccountId,
        operationKey: 'admin.role.create',
        resultKey: 'success',
      );
      return roleId;
    });
  }

  Future<bool> renameRole({
    required int actorAccountId,
    required int roleId,
    required String displayName,
  }) async {
    return _connection.runTx<bool>((transaction) async {
      final rows = await transaction.execute(
        Sql.named('''
        UPDATE roles
        SET display_name = @displayName
        WHERE role_id = @roleId
          AND is_system_role = FALSE
        RETURNING role_id
      '''),
        parameters: {'roleId': roleId, 'displayName': displayName},
      );
      if (rows.isNotEmpty) {
        await _auditEvents.appendInTransaction(
          transaction,
          actorAccountId: actorAccountId,
          operationKey: 'admin.role.rename',
          resultKey: 'success',
        );
      }
      return rows.isNotEmpty;
    });
  }

  Future<bool> deleteRole({required int actorAccountId, required int roleId}) {
    return _connection.runTx<bool>((transaction) async {
      // Match credential provisioning: grant-table lock precedes role-row lock.
      await transaction.execute(
        'LOCK TABLE role_permission_grants IN ROW EXCLUSIVE MODE',
      );
      final roleRows = await transaction.execute(
        Sql.named('''
          SELECT is_system_role
          FROM roles
          WHERE role_id = @roleId
          FOR UPDATE
        '''),
        parameters: {'roleId': roleId},
      );
      if (roleRows.isEmpty || roleRows.single[0] as bool) return false;

      final accountRows = await transaction.execute(
        Sql.named('''
          SELECT EXISTS (
            SELECT 1 FROM accounts WHERE role_id = @roleId
          )
        '''),
        parameters: {'roleId': roleId},
      );
      if (accountRows.single[0] == true) return false;

      await transaction.execute(
        Sql.named('''
          DELETE FROM role_permission_grants WHERE role_id = @roleId
        '''),
        parameters: {'roleId': roleId},
      );
      final deletedRows = await transaction.execute(
        Sql.named('''
          DELETE FROM roles
          WHERE role_id = @roleId AND is_system_role = FALSE
          RETURNING role_id
        '''),
        parameters: {'roleId': roleId},
      );
      if (deletedRows.isNotEmpty) {
        await _auditEvents.appendInTransaction(
          transaction,
          actorAccountId: actorAccountId,
          operationKey: 'admin.role.delete',
          resultKey: 'success',
        );
      }
      return deletedRows.isNotEmpty;
    });
  }

  Future<List<ManagedPermission>> listPermissions() async {
    final rows = await _connection.execute('''
      SELECT permission_id, screen_key, action_key
      FROM permissions
      ORDER BY screen_key, action_key
    ''');
    return rows
        .map(
          (row) => ManagedPermission(
            permissionId: row[0] as int,
            screenKey: row[1] as String,
            actionKey: row[2] as String,
          ),
        )
        .toList(growable: false);
  }

  Future<List<ManagedPermission>> findPermissionsByIds(
    List<int> permissionIds,
  ) async {
    if (permissionIds.isEmpty) return const [];
    final rows = await _connection.execute(
      Sql.named('''
        SELECT permission_id, screen_key, action_key
        FROM permissions
        WHERE permission_id = ANY(@permissionIds)
        ORDER BY permission_id
      '''),
      parameters: {'permissionIds': permissionIds},
    );
    return rows
        .map(
          (row) => ManagedPermission(
            permissionId: row[0] as int,
            screenKey: row[1] as String,
            actionKey: row[2] as String,
          ),
        )
        .toList(growable: false);
  }

  Future<bool> isDynamicRole(int roleId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT role_id FROM roles
        WHERE role_id = @roleId AND is_system_role = FALSE
      '''),
      parameters: {'roleId': roleId},
    );
    return rows.isNotEmpty;
  }

  Future<bool> roleExists(int roleId) async {
    final rows = await _connection.execute(
      Sql.named('SELECT role_id FROM roles WHERE role_id = @roleId'),
      parameters: {'roleId': roleId},
    );
    return rows.isNotEmpty;
  }

  Future<int?> roleIdForAccount(int accountId) async {
    final rows = await _connection.execute(
      Sql.named('SELECT role_id FROM accounts WHERE account_id = @accountId'),
      parameters: {'accountId': accountId},
    );
    return rows.isEmpty ? null : rows.single[0] as int;
  }

  Future<List<ManagedPermission>> permissionsForRole(int roleId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT p.permission_id, p.screen_key, p.action_key
        FROM role_permission_grants AS g
        INNER JOIN permissions AS p ON p.permission_id = g.permission_id
        WHERE g.role_id = @roleId
        ORDER BY p.screen_key, p.action_key
      '''),
      parameters: {'roleId': roleId},
    );
    return rows
        .map(
          (row) => ManagedPermission(
            permissionId: row[0] as int,
            screenKey: row[1] as String,
            actionKey: row[2] as String,
          ),
        )
        .toList(growable: false);
  }

  Future<void> replaceRolePermissions({
    required int actorAccountId,
    required int roleId,
    required List<int> permissionIds,
    required String roleScreenKey,
    required String roleResourceKey,
  }) {
    return _connection.runTx<void>((transaction) async {
      // Lock scopes, grants, roles, then accounts in the same order as
      // credential provisioning and role assignment.
      await transaction.execute(
        'LOCK TABLE account_resource_scopes IN SHARE MODE',
      );
      await transaction.execute(
        'LOCK TABLE role_permission_grants IN ROW EXCLUSIVE MODE',
      );

      final accountRows = await transaction.execute(
        Sql.named('''
          SELECT account_id, role_id
          FROM accounts
          WHERE account_id = @actorAccountId
        '''),
        parameters: {'actorAccountId': actorAccountId},
      );
      if (accountRows.isEmpty) {
        throw const AdminAuthorizationException();
      }
      final actorRoleId = accountRows.single[1] as int;
      final roleIds = <int>{actorRoleId, roleId}.toList()..sort();

      final roleRows = await transaction.execute(
        Sql.named('''
          SELECT role_id, is_system_role
          FROM roles
          WHERE role_id = ANY(@roleIds)
          ORDER BY role_id
          FOR UPDATE
        '''),
        parameters: {'roleIds': roleIds},
      );
      if (roleRows.length != roleIds.length) {
        throw const RoleManagementException('Role was not found.');
      }
      final roleById = <int, bool>{
        for (final row in roleRows) row[0] as int: row[1] as bool,
      };
      if (roleById[roleId] != false) {
        throw const RoleManagementException('Dynamic role not found.');
      }

      final lockedAccountRows = await transaction.execute(
        Sql.named('''
          SELECT account_id, role_id
          FROM accounts
          WHERE account_id = @actorAccountId
          FOR UPDATE
        '''),
        parameters: {'actorAccountId': actorAccountId},
      );
      if (lockedAccountRows.isEmpty ||
          lockedAccountRows.single[1] != actorRoleId) {
        throw const RoleManagementConflictException();
      }

      final requestedRows = await transaction.execute(
        Sql.named('''
          SELECT permission_id, screen_key, action_key
          FROM permissions
          WHERE permission_id = ANY(@permissionIds)
        '''),
        parameters: {'permissionIds': permissionIds},
      );
      if (requestedRows.length != permissionIds.length) {
        throw const RoleManagementException('Permission was not found.');
      }

      final grantedRows = await transaction.execute(
        Sql.named('''
          SELECT g.role_id, p.permission_id, p.screen_key, p.action_key
          FROM role_permission_grants AS g
          INNER JOIN permissions AS p ON p.permission_id = g.permission_id
          WHERE g.role_id = @actorRoleId
        '''),
        parameters: {'actorRoleId': actorRoleId},
      );
      final actorPermissionIds = <int>{};
      var canEditRoles = false;
      for (final row in grantedRows) {
        final permissionId = row[1] as int;
        actorPermissionIds.add(permissionId);
        if (row[2] == roleScreenKey && row[3] == 'edit') {
          canEditRoles = true;
        }
      }

      final scopeRows = await transaction.execute(
        Sql.named('''
          SELECT 1
          FROM account_resource_scopes
          WHERE account_id = @actorAccountId
            AND resource_key = @roleResourceKey
            AND record_key = @roleRecordKey
        '''),
        parameters: {
          'actorAccountId': actorAccountId,
          'roleResourceKey': roleResourceKey,
          'roleRecordKey': roleId.toString(),
        },
      );
      if (!canEditRoles ||
          scopeRows.isEmpty ||
          !actorPermissionIds.containsAll(permissionIds.toSet())) {
        throw const AdminAuthorizationException();
      }

      await transaction.execute(
        Sql.named('''
          DELETE FROM role_permission_grants WHERE role_id = @roleId
        '''),
        parameters: {'roleId': roleId},
      );
      for (final permissionId in permissionIds) {
        await transaction.execute(
          Sql.named('''
            INSERT INTO role_permission_grants (role_id, permission_id)
            VALUES (@roleId, @permissionId)
          '''),
          parameters: {'roleId': roleId, 'permissionId': permissionId},
        );
      }
      await transaction.execute(
        Sql.named('''
          DELETE FROM account_resource_scopes AS scope
          USING accounts AS account
          WHERE scope.account_id = account.account_id
            AND account.role_id = @roleId
            AND scope.resource_key = 'checkout.policy.settings'
            AND scope.record_key = 'global'
            AND NOT EXISTS (
              SELECT 1
              FROM role_permission_grants AS g
              INNER JOIN permissions AS p ON p.permission_id = g.permission_id
              WHERE g.role_id = account.role_id
                AND p.screen_key = 'admin.checkout.settings'
                AND p.action_key IN ('view', 'edit')
            )
        '''),
        parameters: {'roleId': roleId},
      );
      await transaction.execute(
        Sql.named('''
          INSERT INTO account_resource_scopes
            (account_id, resource_key, record_key)
          SELECT account.account_id, 'checkout.policy.settings', 'global'
          FROM accounts AS account
          WHERE account.role_id = @roleId
            AND EXISTS (
              SELECT 1
              FROM role_permission_grants AS g
              INNER JOIN permissions AS p ON p.permission_id = g.permission_id
              WHERE g.role_id = account.role_id
                AND p.screen_key = 'admin.checkout.settings'
                AND p.action_key IN ('view', 'edit')
            )
          ON CONFLICT (account_id, resource_key, record_key) DO NOTHING
        '''),
        parameters: {'roleId': roleId},
      );
      await transaction.execute(
        Sql.named('''
          DELETE FROM account_resource_scopes AS scope
          USING accounts AS account
          WHERE scope.account_id = account.account_id
            AND account.role_id = @roleId
            AND scope.resource_key = 'checkout.pending_pricing_request'
            AND scope.record_key = 'queue'
            AND NOT EXISTS (
              SELECT 1
              FROM role_permission_grants AS g
              INNER JOIN permissions AS p ON p.permission_id = g.permission_id
              WHERE g.role_id = account.role_id
                AND p.screen_key = 'admin.checkout.custom_item_prices'
                AND p.action_key IN ('view', 'edit')
            )
        '''),
        parameters: {'roleId': roleId},
      );
      await transaction.execute(
        Sql.named('''
          INSERT INTO account_resource_scopes
            (account_id, resource_key, record_key)
          SELECT account.account_id,
                 'checkout.pending_pricing_request', 'queue'
          FROM accounts AS account
          WHERE account.role_id = @roleId
            AND EXISTS (
              SELECT 1
              FROM role_permission_grants AS g
              INNER JOIN permissions AS p ON p.permission_id = g.permission_id
              WHERE g.role_id = account.role_id
                AND p.screen_key = 'admin.checkout.custom_item_prices'
                AND p.action_key IN ('view', 'edit')
            )
          ON CONFLICT (account_id, resource_key, record_key) DO NOTHING
        '''),
        parameters: {'roleId': roleId},
      );
      await _auditEvents.appendInTransaction(
        transaction,
        actorAccountId: actorAccountId,
        operationKey: 'admin.role.permissions.replace',
        resultKey: 'success',
      );
    });
  }

  Future<bool> assignRole({
    required int actorAccountId,
    required int targetAccountId,
    required int roleId,
    required int expectedActorRoleId,
    required List<int> expectedActorPermissionIds,
    required List<int> expectedPermissionIds,
    required String accountScreenKey,
    required String accountResourceKey,
  }) {
    return _connection.runTx<bool>((transaction) async {
      await transaction.execute(
        'LOCK TABLE account_resource_scopes IN SHARE MODE',
      );
      await transaction.execute(
        'LOCK TABLE role_permission_grants IN SHARE MODE',
      );

      final accountIds = <int>{actorAccountId, targetAccountId}.toList()
        ..sort();
      final initialAccountRows = await transaction.execute(
        Sql.named('''
          SELECT account_id, role_id
          FROM accounts
          WHERE account_id = ANY(@accountIds)
          ORDER BY account_id
        '''),
        parameters: {'accountIds': accountIds},
      );
      final initialRoleByAccount = <int, int>{
        for (final row in initialAccountRows) row[0] as int: row[1] as int,
      };
      if (!initialRoleByAccount.containsKey(actorAccountId) ||
          !initialRoleByAccount.containsKey(targetAccountId)) {
        return false;
      }

      final roleIds = <int>{
        initialRoleByAccount[actorAccountId]!,
        initialRoleByAccount[targetAccountId]!,
        roleId,
      }.toList()..sort();
      final lockedRoleRows = await transaction.execute(
        Sql.named('''
          SELECT role_id
          FROM roles
          WHERE role_id = ANY(@roleIds)
          ORDER BY role_id
          FOR SHARE
        '''),
        parameters: {'roleIds': roleIds},
      );
      if (lockedRoleRows.length != roleIds.length) return false;

      final accountRows = await transaction.execute(
        Sql.named('''
          SELECT a.account_id, a.role_id
          FROM accounts AS a
          WHERE a.account_id = ANY(@accountIds)
          ORDER BY a.account_id
          FOR UPDATE
        '''),
        parameters: {'accountIds': accountIds},
      );
      final currentRoleByAccount = <int, int>{
        for (final row in accountRows) row[0] as int: row[1] as int,
      };
      if (currentRoleByAccount[actorAccountId] != expectedActorRoleId ||
          currentRoleByAccount[actorAccountId] !=
              initialRoleByAccount[actorAccountId] ||
          currentRoleByAccount[targetAccountId] !=
              initialRoleByAccount[targetAccountId]) {
        throw const RoleManagementConflictException();
      }

      final permissionRows = await transaction.execute(
        Sql.named('''
          SELECT g.role_id, p.permission_id, p.screen_key, p.action_key
          FROM role_permission_grants AS g
          INNER JOIN permissions AS p ON p.permission_id = g.permission_id
          WHERE g.role_id = ANY(@roleIds)
        '''),
        parameters: {'roleIds': roleIds},
      );
      final currentActorPermissionIds = permissionRows
          .where((row) => row[0] == expectedActorRoleId)
          .map((row) => row[1] as int)
          .toSet();
      final currentTargetPermissionIds = permissionRows
          .where((row) => row[0] == roleId)
          .map((row) => row[1] as int)
          .toSet();
      if (currentActorPermissionIds.length !=
              expectedActorPermissionIds.length ||
          !currentActorPermissionIds.containsAll(expectedActorPermissionIds) ||
          currentTargetPermissionIds.length != expectedPermissionIds.length ||
          !currentTargetPermissionIds.containsAll(expectedPermissionIds)) {
        throw const RoleManagementConflictException();
      }

      final scopeRows = await transaction.execute(
        Sql.named('''
          SELECT account_id, resource_key, record_key
          FROM account_resource_scopes
          WHERE account_id = ANY(@accountIds)
        '''),
        parameters: {'accountIds': accountIds},
      );
      if (!_credentialAuthorityFromRows(
        actorAccountId: actorAccountId,
        targetAccountId: targetAccountId,
        actorRoleId: currentRoleByAccount[actorAccountId]!,
        targetRoleId: roleId,
        accountScreenKey: accountScreenKey,
        accountResourceKey: accountResourceKey,
        permissionRows: permissionRows,
        scopeRows: scopeRows,
      )) {
        throw const AdminAuthorizationException();
      }

      final rows = await transaction.execute(
        Sql.named('''
          UPDATE accounts
          SET role_id = @roleId
          WHERE account_id = @targetAccountId
          RETURNING account_id
        '''),
        parameters: {'targetAccountId': targetAccountId, 'roleId': roleId},
      );
      if (rows.isNotEmpty) {
        final roleCanUseCheckoutSettings = permissionRows.any(
          (row) =>
              row[0] == roleId &&
              row[2] == 'admin.checkout.settings' &&
              (row[3] == 'view' || row[3] == 'edit'),
        );
        if (roleCanUseCheckoutSettings) {
          await transaction.execute(
            Sql.named('''
              INSERT INTO account_resource_scopes
                (account_id, resource_key, record_key)
              VALUES (@targetAccountId, 'checkout.policy.settings', 'global')
              ON CONFLICT (account_id, resource_key, record_key) DO NOTHING
            '''),
            parameters: {'targetAccountId': targetAccountId},
          );
        } else {
          await transaction.execute(
            Sql.named('''
              DELETE FROM account_resource_scopes
              WHERE account_id = @targetAccountId
                AND resource_key = 'checkout.policy.settings'
                AND record_key = 'global'
            '''),
            parameters: {'targetAccountId': targetAccountId},
          );
        }
        final roleCanPriceCustomItems = permissionRows.any(
          (row) =>
              row[0] == roleId &&
              row[2] == 'admin.checkout.custom_item_prices' &&
              (row[3] == 'view' || row[3] == 'edit'),
        );
        if (roleCanPriceCustomItems) {
          await transaction.execute(
            Sql.named('''
              INSERT INTO account_resource_scopes
                (account_id, resource_key, record_key)
              VALUES (
                @targetAccountId, 'checkout.pending_pricing_request', 'queue'
              )
              ON CONFLICT (account_id, resource_key, record_key) DO NOTHING
            '''),
            parameters: {'targetAccountId': targetAccountId},
          );
        } else {
          await transaction.execute(
            Sql.named('''
              DELETE FROM account_resource_scopes
              WHERE account_id = @targetAccountId
                AND resource_key = 'checkout.pending_pricing_request'
                AND record_key = 'queue'
            '''),
            parameters: {'targetAccountId': targetAccountId},
          );
        }
        await _auditEvents.appendInTransaction(
          transaction,
          actorAccountId: actorAccountId,
          subjectAccountId: targetAccountId,
          operationKey: 'admin.account.role.assign',
          resultKey: 'success',
        );
      }
      return rows.isNotEmpty;
    });
  }

  Future<bool> canManageEmployeeCredentials({
    required int actorAccountId,
    required int targetAccountId,
    required Set<String> eligibleStatusKeys,
    required String accountScreenKey,
    required String accountResourceKey,
  }) async {
    if (eligibleStatusKeys.isEmpty) return false;
    final accountIds = <int>{actorAccountId, targetAccountId}.toList()..sort();
    final rows = await _connection.execute(
      Sql.named('''
        SELECT a.account_id, a.status, a.role_id, r.is_staff_role
        FROM accounts AS a
        INNER JOIN roles AS r ON r.role_id = a.role_id
        WHERE a.account_id = ANY(@accountIds)
        ORDER BY a.account_id
      '''),
      parameters: {'accountIds': accountIds},
    );
    final accounts = <int, List<Object?>>{
      for (final row in rows) row[0] as int: row.toList(),
    };
    final actor = accounts[actorAccountId];
    final target = accounts[targetAccountId];
    if (actor == null || target == null) return false;
    if (actor[3] != true ||
        target[3] != true ||
        !eligibleStatusKeys.contains(actor[1] as String) ||
        !eligibleStatusKeys.contains(target[1] as String)) {
      return false;
    }

    return _credentialAuthorityFromRows(
      actorAccountId: actorAccountId,
      targetAccountId: targetAccountId,
      actorRoleId: actor[2] as int,
      targetRoleId: target[2] as int,
      accountScreenKey: accountScreenKey,
      accountResourceKey: accountResourceKey,
      permissionRows: await _connection.execute(
        Sql.named('''
          SELECT g.role_id, p.permission_id, p.screen_key, p.action_key
          FROM role_permission_grants AS g
          INNER JOIN permissions AS p ON p.permission_id = g.permission_id
          WHERE g.role_id = ANY(@roleIds)
        '''),
        parameters: {
          'roleIds': <int>{actor[2] as int, target[2] as int}.toList(),
        },
      ),
      scopeRows: await _connection.execute(
        Sql.named('''
          SELECT account_id, resource_key, record_key
          FROM account_resource_scopes
          WHERE account_id = ANY(@accountIds)
        '''),
        parameters: {'accountIds': accountIds},
      ),
    );
  }

  Future<Map<String, Object>> employeeCredentialApprovalSnapshot({
    required int targetAccountId,
    required Set<String> eligibleStatusKeys,
  }) async {
    if (eligibleStatusKeys.isEmpty) {
      throw const AdminAuthorizationException();
    }
    final rows = await _connection.execute(
      Sql.named('''
        SELECT a.status, a.role_id, r.is_staff_role,
               COALESCE(c.credential_version, 0)
        FROM accounts AS a
        INNER JOIN roles AS r ON r.role_id = a.role_id
        LEFT JOIN account_credentials AS c ON c.account_id = a.account_id
        WHERE a.account_id = @targetAccountId
      '''),
      parameters: {'targetAccountId': targetAccountId},
    );
    if (rows.isEmpty ||
        rows.single[2] != true ||
        !eligibleStatusKeys.contains(rows.single[0] as String)) {
      throw const AdminAuthorizationException();
    }
    return {
      'expectedRoleId': rows.single[1] as int,
      'expectedAccountStatus': rows.single[0] as String,
      'expectedCredentialVersion': rows.single[3] as int,
    };
  }

  /// Applies the credential mutation within a caller-owned transaction so an
  /// approval can be consumed atomically with the credential update.
  Future<CredentialUpsertResult> upsertEmployeeCredentialsInTransaction({
    required TxSession transaction,
    required int actorAccountId,
    required int targetAccountId,
    required String username,
    required String passwordHash,
    required Set<String> eligibleStatusKeys,
    required String accountScreenKey,
    required String accountResourceKey,
    required int expectedRoleId,
    required String expectedAccountStatus,
    required int expectedCredentialVersion,
  }) async {
    if (eligibleStatusKeys.isEmpty) {
      throw ArgumentError('Eligible employee statuses are required.');
    }
    // Lock order is scopes -> grants -> roles -> accounts. Scope and
    // grant membership stay stable through the credential write.
    await transaction.execute(
      'LOCK TABLE account_resource_scopes IN SHARE MODE',
    );
    await transaction.execute(
      'LOCK TABLE role_permission_grants IN SHARE MODE',
    );

    final accountIds = <int>{actorAccountId, targetAccountId}.toList()..sort();
    final initialRows = await transaction.execute(
      Sql.named('''
          SELECT account_id, role_id
          FROM accounts
          WHERE account_id = ANY(@accountIds)
          ORDER BY account_id
        '''),
      parameters: {'accountIds': accountIds},
    );
    final initialRoleByAccount = <int, int>{
      for (final row in initialRows) row[0] as int: row[1] as int,
    };
    if (!initialRoleByAccount.containsKey(actorAccountId) ||
        !initialRoleByAccount.containsKey(targetAccountId)) {
      return CredentialUpsertResult.notEligible;
    }

    final roleIds = initialRoleByAccount.values.toSet().toList()..sort();
    final lockedRoleRows = await transaction.execute(
      Sql.named('''
          SELECT role_id
          FROM roles
          WHERE role_id = ANY(@roleIds)
          ORDER BY role_id
          FOR SHARE
        '''),
      parameters: {'roleIds': roleIds},
    );
    if (lockedRoleRows.length != roleIds.length) {
      return CredentialUpsertResult.notEligible;
    }

    final accountRows = await transaction.execute(
      Sql.named('''
          SELECT a.account_id, a.status, a.role_id, r.is_staff_role
          FROM accounts AS a
          INNER JOIN roles AS r ON r.role_id = a.role_id
          WHERE a.account_id = ANY(@accountIds)
          ORDER BY a.account_id
          FOR UPDATE OF a
        '''),
      parameters: {'accountIds': accountIds},
    );
    final accounts = <int, List<Object?>>{
      for (final row in accountRows) row[0] as int: row.toList(),
    };
    final actor = accounts[actorAccountId];
    final target = accounts[targetAccountId];
    if (actor == null ||
        target == null ||
        actor[2] != initialRoleByAccount[actorAccountId] ||
        target[2] != initialRoleByAccount[targetAccountId]) {
      throw const RoleManagementConflictException();
    }
    if (actor[3] != true ||
        target[3] != true ||
        !eligibleStatusKeys.contains(actor[1] as String) ||
        !eligibleStatusKeys.contains(target[1] as String)) {
      return CredentialUpsertResult.notEligible;
    }
    if (target[2] != expectedRoleId || target[1] != expectedAccountStatus) {
      throw const RoleManagementConflictException();
    }

    final permissionRows = await transaction.execute(
      Sql.named('''
          SELECT g.role_id, p.permission_id, p.screen_key, p.action_key
          FROM role_permission_grants AS g
          INNER JOIN permissions AS p ON p.permission_id = g.permission_id
          WHERE g.role_id = ANY(@roleIds)
        '''),
      parameters: {'roleIds': roleIds},
    );
    final scopeRows = await transaction.execute(
      Sql.named('''
          SELECT account_id, resource_key, record_key
          FROM account_resource_scopes
          WHERE account_id = ANY(@accountIds)
        '''),
      parameters: {'accountIds': accountIds},
    );
    if (!_credentialAuthorityFromRows(
      actorAccountId: actorAccountId,
      targetAccountId: targetAccountId,
      actorRoleId: actor[2] as int,
      targetRoleId: target[2] as int,
      accountScreenKey: accountScreenKey,
      accountResourceKey: accountResourceKey,
      permissionRows: permissionRows,
      scopeRows: scopeRows,
    )) {
      throw const AdminAuthorizationException();
    }

    await transaction.execute(
      Sql.named('''
          SELECT pg_advisory_xact_lock(0, hashtext(@username:text))
        '''),
      parameters: {'username': username},
    );
    final existingRows = await transaction.execute(
      Sql.named('''
          SELECT account_id
          FROM account_credentials
          WHERE username = @username
          FOR UPDATE
        '''),
      parameters: {'username': username},
    );
    if (existingRows.isNotEmpty && existingRows.single[0] != targetAccountId) {
      return CredentialUpsertResult.usernameConflict;
    }

    final currentRows = await transaction.execute(
      Sql.named('''
          SELECT credential_version
          FROM account_credentials
          WHERE account_id = @targetAccountId
        '''),
      parameters: {'targetAccountId': targetAccountId},
    );
    final currentVersion = currentRows.isEmpty
        ? 0
        : currentRows.single[0] as int;
    if (currentVersion != expectedCredentialVersion) {
      throw const RoleManagementConflictException();
    }
    final result = currentRows.isEmpty
        ? CredentialUpsertResult.created
        : CredentialUpsertResult.updated;

    await transaction.execute(
      Sql.named('''
          INSERT INTO account_credentials
            (account_id, username, password_hash, credential_version)
          VALUES (@targetAccountId, @username, @passwordHash,
                  @nextCredentialVersion)
          ON CONFLICT (account_id) DO UPDATE
          SET username = EXCLUDED.username,
              password_hash = EXCLUDED.password_hash,
              credential_version = EXCLUDED.credential_version
        '''),
      parameters: {
        'targetAccountId': targetAccountId,
        'username': username,
        'passwordHash': passwordHash,
        'nextCredentialVersion': expectedCredentialVersion + 1,
      },
    );
    // A credential change invalidates existing employee bearer sessions in
    // the same transaction. Session authentication checks revoked_at on each
    // request, so subsequent requests cannot reuse the old credential's
    // sessions.
    await transaction.execute(
      Sql.named('''
          UPDATE account_sessions
          SET revoked_at = CURRENT_TIMESTAMP
          WHERE account_id = @targetAccountId
            AND principal_kind = 'employee'
            AND revoked_at IS NULL
        '''),
      parameters: {'targetAccountId': targetAccountId},
    );
    return result;
  }

  bool _credentialAuthorityFromRows({
    required int actorAccountId,
    required int targetAccountId,
    required int actorRoleId,
    required int targetRoleId,
    required String accountScreenKey,
    required String accountResourceKey,
    required Iterable<List<Object?>> permissionRows,
    required Iterable<List<Object?>> scopeRows,
  }) {
    final actorPermissionIds = <int>{};
    final targetPermissionIds = <int>{};
    var actorCanEditAccounts = false;
    for (final row in permissionRows) {
      final roleId = row[0] as int;
      final permissionId = row[1] as int;
      final screenKey = row[2] as String;
      final actionKey = row[3] as String;
      if (roleId == actorRoleId) {
        actorPermissionIds.add(permissionId);
        if (screenKey == accountScreenKey && actionKey == 'edit') {
          actorCanEditAccounts = true;
        }
      }
      if (roleId == targetRoleId) targetPermissionIds.add(permissionId);
    }
    if (!actorCanEditAccounts ||
        !actorPermissionIds.containsAll(targetPermissionIds)) {
      return false;
    }

    final actorScopes = <String>{};
    final targetScopes = <String>{};
    var actorScopesTargetAccount = false;
    for (final row in scopeRows) {
      final accountId = row[0] as int;
      final resourceKey = row[1] as String;
      final recordKey = row[2] as String;
      final scopeKey = '$resourceKey\u001f$recordKey';
      if (accountId == actorAccountId) actorScopes.add(scopeKey);
      if (accountId == targetAccountId) targetScopes.add(scopeKey);
      if (accountId == actorAccountId &&
          resourceKey == accountResourceKey &&
          recordKey == targetAccountId.toString()) {
        actorScopesTargetAccount = true;
      }
    }
    return actorScopesTargetAccount && actorScopes.containsAll(targetScopes);
  }
}
