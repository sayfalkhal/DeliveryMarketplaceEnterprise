class AccountRole {
  AccountRole({
    required this.roleId,
    required this.roleKey,
    required this.displayName,
    required this.isSystemRole,
  }) {
    if (roleKey.trim().isEmpty) {
      throw ArgumentError('roleKey must not be blank.');
    }
    if (displayName.trim().isEmpty) {
      throw ArgumentError('displayName must not be blank.');
    }
  }

  final int roleId;
  final String roleKey;
  final String displayName;
  final bool isSystemRole;
}

class Account {
  Account({
    required this.accountId,
    required this.roleKey,
    required this.status,
    this.role,
  }) {
    if (roleKey.trim().isEmpty) {
      throw ArgumentError('roleKey must not be blank.');
    }
    if (status.trim().isEmpty) {
      throw ArgumentError('status must not be blank.');
    }
    if (role != null && role!.roleKey != roleKey) {
      throw ArgumentError('role must match roleKey.');
    }
  }

  final int accountId;
  final String roleKey;
  final String status;
  final AccountRole? role;
}
