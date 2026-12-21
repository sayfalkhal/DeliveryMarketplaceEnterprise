import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/accounts/employee_credentials_repository.dart';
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
    required AuthorizationService authorization,
    required EmployeeCredentialsRepository employeeCredentialsRepository,
    required EmployeeAuthenticationPolicy employeeAuthenticationPolicy,
    required PasswordHasher passwordHasher,
    required String roleScreenKey,
    required String roleResourceKey,
    required String accountScreenKey,
    required String accountResourceKey,
  }) : _authorization = authorization,
       _employeeCredentials = employeeCredentialsRepository,
       _employeeEligibilityPolicy = employeeAuthenticationPolicy,
       _passwordHasher = passwordHasher,
       _repository = _AdminAccountRepository(connection),
       _roleScreenKey = _requireKey(roleScreenKey, 'roleScreenKey'),
       _roleResourceKey = _requireKey(roleResourceKey, 'roleResourceKey'),
       _accountScreenKey = _requireKey(accountScreenKey, 'accountScreenKey'),
       _accountResourceKey = _requireKey(
         accountResourceKey,
         'accountResourceKey',
       );

  final AuthorizationService _authorization;
  final EmployeeCredentialsRepository _employeeCredentials;
  final EmployeeAuthenticationPolicy _employeeEligibilityPolicy;
  final PasswordHasher _passwordHasher;
  final _AdminAccountRepository _repository;
  final String _roleScreenKey;
  final String _roleResourceKey;
  final String _accountScreenKey;
  final String _accountResourceKey;

  Future<List<ManagedRole>> listRoles({
    required int actorAccountId,
  }) async {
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
    return visible;
  }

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
    return _repository.deleteRole(roleId);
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
      roleId: roleId,
      permissionIds: permissionIds,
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
      accountId: targetAccountId,
      roleId: roleId,
      expectedPermissionIds: rolePermissions
          .map((permission) => permission.permissionId)
          .toList(growable: false),
    );
  }

  Future<void> setEmployeeCredentials({
    required int actorAccountId,
    required int targetAccountId,
    required String username,
    required String password,
  }) async {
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

    final passwordHash = await _passwordHasher.hash(password);
    final result = await _employeeCredentials.upsertForAccount(
      accountId: targetAccountId,
      username: username,
      passwordHash: passwordHash,
      eligibleStatusKeys: eligibleStatusKeys,
    );
    switch (result) {
      case CredentialUpsertResult.created:
      case CredentialUpsertResult.updated:
        return;
      case CredentialUpsertResult.notEligible:
        throw const RoleManagementException(
          'Account is not eligible for employee credentials.',
        );
      case CredentialUpsertResult.usernameConflict:
        throw const EmployeeUsernameConflictException();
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
  _AdminAccountRepository(this._connection);

  final Connection _connection;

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
        parameters: {
          'roleKey': roleKey,
          'displayName': displayName,
        },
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
      return roleId;
    });
  }

  Future<bool> renameRole({
    required int roleId,
    required String displayName,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        UPDATE roles
        SET display_name = @displayName
        WHERE role_id = @roleId
          AND is_system_role = FALSE
        RETURNING role_id
      '''),
      parameters: {
        'roleId': roleId,
        'displayName': displayName,
      },
    );
    return rows.isNotEmpty;
  }

  Future<bool> deleteRole(int roleId) {
    return _connection.runTx<bool>((transaction) async {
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
    required int roleId,
    required List<int> permissionIds,
  }) {
    return _connection.runTx<void>((transaction) async {
      final roleRows = await transaction.execute(
        Sql.named('''
          SELECT is_system_role
          FROM roles
          WHERE role_id = @roleId
          FOR UPDATE
        '''),
        parameters: {'roleId': roleId},
      );
      if (roleRows.isEmpty || roleRows.single[0] as bool) {
        throw const RoleManagementException('Dynamic role not found.');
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
          parameters: {
            'roleId': roleId,
            'permissionId': permissionId,
          },
        );
      }
    });
  }

  Future<bool> assignRole({
    required int accountId,
    required int roleId,
    required List<int> expectedPermissionIds,
  }) {
    return _connection.runTx<bool>((transaction) async {
      final roleRows = await transaction.execute(
        Sql.named('''
          SELECT role_id FROM roles
          WHERE role_id = @roleId
          FOR SHARE
        '''),
        parameters: {'roleId': roleId},
      );
      if (roleRows.isEmpty) return false;

      final currentGrantRows = await transaction.execute(
        Sql.named('''
          SELECT permission_id
          FROM role_permission_grants
          WHERE role_id = @roleId
          ORDER BY permission_id
        '''),
        parameters: {'roleId': roleId},
      );
      final currentIds = currentGrantRows.map((row) => row[0] as int).toSet();
      if (currentIds.length != expectedPermissionIds.length ||
          !currentIds.containsAll(expectedPermissionIds)) {
        throw const RoleManagementConflictException();
      }

      final accountRows = await transaction.execute(
        Sql.named('''
          SELECT account_id FROM accounts
          WHERE account_id = @accountId
          FOR UPDATE
        '''),
        parameters: {'accountId': accountId},
      );
      if (accountRows.isEmpty) return false;

      final rows = await transaction.execute(
        Sql.named('''
          UPDATE accounts
          SET role_id = @roleId
          WHERE account_id = @accountId
          RETURNING account_id
        '''),
        parameters: {
          'accountId': accountId,
          'roleId': roleId,
        },
      );
      return rows.isNotEmpty;
    });
  }
}
