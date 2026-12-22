import 'package:delivery_marketplace_client/core/network/api_client.dart';

final class AdminAccountSummary {
  const AdminAccountSummary({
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

final class AdminRoleSummary {
  const AdminRoleSummary({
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

final class AdminPermissionSummary {
  const AdminPermissionSummary({
    required this.permissionId,
    required this.screenKey,
    required this.actionKey,
  });

  final int permissionId;
  final String screenKey;
  final String actionKey;
}

final class AdminAccountCreationOptions {
  const AdminAccountCreationOptions({
    required this.statuses,
    required this.roles,
  });
  final List<String> statuses;
  final List<AdminRoleSummary> roles;
}

/// Authenticated client-side calls for the server-scoped account and role APIs.
final class AdminAccountsService {
  const AdminAccountsService(this._apiClient);

  final ApiClient _apiClient;

  Future<AdminAccountCreationOptions> accountCreationOptions() async {
    final response = await _apiClient.getJson(
      '/api/admin/accounts/creation-options',
      authenticated: true,
    );
    final rawStatuses = response['statuses'];
    final rawRoles = response['roles'];
    if (rawStatuses is! List || rawRoles is! List) {
      throw const ApiProtocolException();
    }
    if (rawStatuses.any((status) => status is! String)) {
      throw const ApiProtocolException();
    }
    final statuses = rawStatuses.cast<String>().toList(growable: false);
    final roles = rawRoles
        .map((value) {
          if (value is! Map<String, dynamic> ||
              value['roleId'] is! int ||
              value['roleKey'] is! String ||
              value['displayName'] is! String) {
            throw const ApiProtocolException();
          }
          return AdminRoleSummary(
            roleId: value['roleId'] as int,
            roleKey: value['roleKey'] as String,
            displayName: value['displayName'] as String,
            isSystemRole: false,
            isStaffRole: true,
          );
        })
        .toList(growable: false);
    if (statuses.isEmpty || statuses.any((status) => status.trim().isEmpty)) {
      throw const ApiProtocolException();
    }
    return AdminAccountCreationOptions(statuses: statuses, roles: roles);
  }

  Future<AdminAccountSummary> createStaffAccount({
    required int roleId,
    required String status,
  }) async {
    if (roleId <= 0 || status.trim().isEmpty) {
      throw const ApiProtocolException();
    }
    final response = await _apiClient.postJson('/api/admin/accounts', {
      'roleId': roleId,
      'status': status,
    }, authenticated: true);
    final accountId = response['accountId'];
    final returnedStatus = response['status'];
    final returnedRoleId = response['roleId'];
    final roleKey = response['roleKey'];
    final roleName = response['roleName'];
    if (accountId is! int ||
        accountId <= 0 ||
        returnedStatus is! String ||
        returnedRoleId is! int ||
        returnedRoleId <= 0 ||
        roleKey is! String ||
        roleName is! String) {
      throw const ApiProtocolException();
    }
    return AdminAccountSummary(
      accountId: accountId,
      status: returnedStatus,
      roleId: returnedRoleId,
      roleKey: roleKey,
      roleName: roleName,
    );
  }

  Future<int> requestCredentialApproval({
    required int targetAccountId,
    required String username,
  }) async {
    if (targetAccountId <= 0 || username.trim().isEmpty) {
      throw const ApiProtocolException();
    }
    final response = await _apiClient.postJson(
      '/api/admin/accounts/$targetAccountId/credentials/approval',
      {'username': username.trim()},
      authenticated: true,
    );
    final approvalId = response['approvalId'];
    if (approvalId is! int || approvalId <= 0) {
      throw const ApiProtocolException();
    }
    return approvalId;
  }

  Future<void> setEmployeeCredentials({
    required int targetAccountId,
    required int approvalId,
    required String username,
    required String password,
  }) async {
    if (targetAccountId <= 0 ||
        approvalId <= 0 ||
        username.trim().isEmpty ||
        password.isEmpty) {
      throw const ApiProtocolException();
    }
    await _apiClient.putJson(
      '/api/admin/accounts/$targetAccountId/credentials',
      {
        'username': username.trim(),
        'password': password,
        'approvalId': approvalId,
      },
      authenticated: true,
    );
  }

  Future<List<AdminAccountSummary>> listAccounts() async {
    final response = await _apiClient.getJson(
      '/api/admin/accounts',
      authenticated: true,
    );
    final rawAccounts = response['accounts'];
    if (rawAccounts is! List) throw const ApiProtocolException();
    return rawAccounts
        .map((value) {
          if (value is! Map<String, dynamic>)
            throw const ApiProtocolException();
          final accountId = value['accountId'];
          final status = value['status'];
          final roleId = value['roleId'];
          final roleKey = value['roleKey'];
          final roleName = value['roleName'];
          if (accountId is! int ||
              accountId <= 0 ||
              status is! String ||
              status.trim().isEmpty ||
              roleId is! int ||
              roleId <= 0 ||
              roleKey is! String ||
              roleKey.trim().isEmpty ||
              roleName is! String ||
              roleName.trim().isEmpty) {
            throw const ApiProtocolException();
          }
          return AdminAccountSummary(
            accountId: accountId,
            status: status,
            roleId: roleId,
            roleKey: roleKey,
            roleName: roleName,
          );
        })
        .toList(growable: false);
  }

  Future<List<AdminRoleSummary>> listRoles() async {
    final response = await _apiClient.getJson(
      '/api/admin/roles',
      authenticated: true,
    );
    final rawRoles = response['roles'];
    if (rawRoles is! List) throw const ApiProtocolException();
    return rawRoles
        .map((value) {
          if (value is! Map<String, dynamic>)
            throw const ApiProtocolException();
          final roleId = value['roleId'];
          final roleKey = value['roleKey'];
          final displayName = value['displayName'];
          final isSystemRole = value['isSystemRole'];
          final isStaffRole = value['isStaffRole'];
          if (roleId is! int ||
              roleId <= 0 ||
              roleKey is! String ||
              roleKey.trim().isEmpty ||
              displayName is! String ||
              displayName.trim().isEmpty ||
              isSystemRole is! bool ||
              isStaffRole is! bool) {
            throw const ApiProtocolException();
          }
          return AdminRoleSummary(
            roleId: roleId,
            roleKey: roleKey,
            displayName: displayName,
            isSystemRole: isSystemRole,
            isStaffRole: isStaffRole,
          );
        })
        .toList(growable: false);
  }

  Future<int> createRole({
    required String roleKey,
    required String displayName,
  }) async {
    final response = await _apiClient.postJson('/api/admin/roles', {
      'roleKey': roleKey,
      'displayName': displayName,
    }, authenticated: true);
    final roleId = response['roleId'];
    if (roleId is! int || roleId <= 0) throw const ApiProtocolException();
    return roleId;
  }

  Future<void> renameRole({
    required int roleId,
    required String displayName,
  }) async {
    if (roleId <= 0) throw ArgumentError.value(roleId, 'roleId');
    await _apiClient.patchJson('/api/admin/roles/$roleId', {
      'displayName': displayName,
    }, authenticated: true);
  }

  Future<List<AdminPermissionSummary>> rolePermissions(int roleId) async {
    if (roleId <= 0) throw ArgumentError.value(roleId, 'roleId');
    final response = await _apiClient.getJson(
      '/api/admin/roles/$roleId/permissions',
      authenticated: true,
    );
    final rawPermissions = response['permissions'];
    if (rawPermissions is! List) throw const ApiProtocolException();
    return rawPermissions
        .map((value) {
          if (value is! Map<String, dynamic>)
            throw const ApiProtocolException();
          final permissionId = value['permissionId'];
          final screenKey = value['screenKey'];
          final actionKey = value['actionKey'];
          if (permissionId is! int ||
              permissionId <= 0 ||
              screenKey is! String ||
              screenKey.trim().isEmpty ||
              actionKey is! String ||
              actionKey.trim().isEmpty) {
            throw const ApiProtocolException();
          }
          return AdminPermissionSummary(
            permissionId: permissionId,
            screenKey: screenKey,
            actionKey: actionKey,
          );
        })
        .toList(growable: false);
  }

  Future<List<AdminPermissionSummary>> listPermissions() async {
    final response = await _apiClient.getJson(
      '/api/admin/permissions',
      authenticated: true,
    );
    final rawPermissions = response['permissions'];
    if (rawPermissions is! List) throw const ApiProtocolException();
    return rawPermissions
        .map((value) {
          if (value is! Map<String, dynamic>)
            throw const ApiProtocolException();
          final permissionId = value['permissionId'];
          final screenKey = value['screenKey'];
          final actionKey = value['actionKey'];
          if (permissionId is! int ||
              permissionId <= 0 ||
              screenKey is! String ||
              screenKey.trim().isEmpty ||
              actionKey is! String ||
              actionKey.trim().isEmpty) {
            throw const ApiProtocolException();
          }
          return AdminPermissionSummary(
            permissionId: permissionId,
            screenKey: screenKey,
            actionKey: actionKey,
          );
        })
        .toList(growable: false);
  }

  Future<void> replaceRolePermissions({
    required int roleId,
    required List<int> permissionIds,
  }) async {
    if (roleId <= 0 ||
        permissionIds.any((permissionId) => permissionId <= 0) ||
        permissionIds.toSet().length != permissionIds.length) {
      throw const ApiProtocolException();
    }
    await _apiClient.putJson('/api/admin/roles/$roleId/permissions', {
      'permissionIds': permissionIds,
    }, authenticated: true);
  }

  Future<void> assignRole({required int accountId, required int roleId}) async {
    if (accountId <= 0 || roleId <= 0) {
      throw const ApiProtocolException();
    }
    await _apiClient.putJson('/api/admin/accounts/$accountId/role', {
      'roleId': roleId,
    }, authenticated: true);
  }
}
