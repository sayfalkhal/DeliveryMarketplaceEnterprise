class SessionPolicy {
  const SessionPolicy({required this.ttl});

  final Duration ttl;

  factory SessionPolicy.fromEnvironment(Map<String, String> environment) {
    final rawTtl = environment['SESSION_TTL_SECONDS'];
    if (rawTtl == null) {
      throw const FormatException('SESSION_TTL_SECONDS is required.');
    }

    final seconds = int.tryParse(rawTtl);
    if (seconds == null || seconds <= 0) {
      throw const FormatException(
        'SESSION_TTL_SECONDS must be a positive integer.',
      );
    }

    return SessionPolicy(ttl: Duration(seconds: seconds));
  }
}
