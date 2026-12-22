enum SessionPrincipalKind { customer, employee }

final class StoredSessionToken {
  const StoredSessionToken({
    required this.token,
    required this.sessionId,
    required this.expiresAt,
    required this.principalKind,
  });

  final String token;
  final int sessionId;
  final DateTime expiresAt;
  final SessionPrincipalKind principalKind;
}

abstract interface class SessionTokenStore {
  Future<StoredSessionToken?> read();

  Future<void> write(StoredSessionToken session);

  Future<void> clear();
}
