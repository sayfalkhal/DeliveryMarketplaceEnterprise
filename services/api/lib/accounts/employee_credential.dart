final class EmployeeCredential {
  const EmployeeCredential({
    required this.accountId,
    required this.username,
    required this.passwordHash,
    required this.status,
    required this.isStaffRole,
  });

  final int accountId;

  /// Username is stored and compared exactly, without normalization.
  final String username;

  /// Encoded Argon2id PHC string; never plaintext.
  final String passwordHash;

  final String status;
  final bool isStaffRole;
}
