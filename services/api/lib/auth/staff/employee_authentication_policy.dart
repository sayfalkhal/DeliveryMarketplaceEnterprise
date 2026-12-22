import 'dart:convert';

final class EmployeeAuthenticationPolicy {
  EmployeeAuthenticationPolicy({
    required Iterable<String> eligibleStatusKeys,
    required this.maxAttempts,
    required this.window,
    required List<int> rateLimitKey,
  }) : eligibleStatusKeys = Set.unmodifiable(
         eligibleStatusKeys.map((key) => key.trim()),
       ),
       rateLimitKey = List.unmodifiable(rateLimitKey) {
    if (this.eligibleStatusKeys.isEmpty ||
        this.eligibleStatusKeys.contains('') ||
        maxAttempts <= 0 ||
        window <= Duration.zero ||
        this.rateLimitKey.length < 32) {
      throw const FormatException('Employee authentication policy is invalid.');
    }
  }

  final Set<String> eligibleStatusKeys;
  final int maxAttempts;
  final Duration window;
  final List<int> rateLimitKey;

  bool allowsStatus(String status) => eligibleStatusKeys.contains(status);

  factory EmployeeAuthenticationPolicy.fromEnvironment(
    Map<String, String> environment,
  ) {
    final rawStatuses = environment['EMPLOYEE_ELIGIBLE_STATUS_KEYS'];
    if (rawStatuses == null) {
      throw const FormatException('EMPLOYEE_ELIGIBLE_STATUS_KEYS is required.');
    }
    final statusKeys = rawStatuses.split(',').map((key) => key.trim()).toList();
    if (statusKeys.isEmpty || statusKeys.any((key) => key.isEmpty)) {
      throw const FormatException(
        'EMPLOYEE_ELIGIBLE_STATUS_KEYS must be a nonempty comma-separated list.',
      );
    }

    final maxAttempts = _requiredPositiveInteger(
      environment,
      'STAFF_LOGIN_MAX_ATTEMPTS',
    );
    final windowSeconds = _requiredPositiveInteger(
      environment,
      'STAFF_LOGIN_WINDOW_SECONDS',
    );

    final rawKey = environment['STAFF_LOGIN_RATE_LIMIT_KEY'];
    if (rawKey == null || rawKey.isEmpty) {
      throw const FormatException('STAFF_LOGIN_RATE_LIMIT_KEY is required.');
    }
    final key = utf8.encode(rawKey);
    if (key.length < 32) {
      throw const FormatException(
        'STAFF_LOGIN_RATE_LIMIT_KEY must contain at least 32 bytes.',
      );
    }

    return EmployeeAuthenticationPolicy(
      eligibleStatusKeys: statusKeys,
      maxAttempts: maxAttempts,
      window: Duration(seconds: windowSeconds),
      rateLimitKey: key,
    );
  }
}

int _requiredPositiveInteger(Map<String, String> environment, String name) {
  final value = int.tryParse(environment[name] ?? '');
  if (value == null || value <= 0) {
    throw FormatException('$name must be provided as a positive integer.');
  }
  return value;
}
