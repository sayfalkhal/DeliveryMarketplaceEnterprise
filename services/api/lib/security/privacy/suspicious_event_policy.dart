/// Owner-configured operation keys that are surfaced for security review.
///
/// This class only classifies audit events for review. It does not block,
/// throttle, or otherwise change the operation that produced an event.
final class SuspiciousEventPolicy {
  SuspiciousEventPolicy._(Set<String> operationKeys)
    : operationKeys = Set.unmodifiable(operationKeys);

  static const environmentKey = 'SUSPICIOUS_AUDIT_OPERATION_KEYS';

  final Set<String> operationKeys;

  factory SuspiciousEventPolicy.fromEnvironment(Map<String, String> environment) {
    final raw = environment[environmentKey];
    if (raw == null) {
      throw const FormatException(
        'Missing SUSPICIOUS_AUDIT_OPERATION_KEYS.',
      );
    }

    final entries = raw.split(',').map((entry) => entry.trim()).toList();
    if (entries.isEmpty ||
        entries.any(
          (entry) =>
              entry.isEmpty ||
              entry.length > 128 ||
              !RegExp(r'^[a-z][a-z0-9._-]*$').hasMatch(entry),
        )) {
      throw const FormatException(
        'SUSPICIOUS_AUDIT_OPERATION_KEYS must be a comma-separated list of audit operation keys.',
      );
    }

    final keys = entries.toSet();
    if (keys.length != entries.length) {
      throw const FormatException(
        'SUSPICIOUS_AUDIT_OPERATION_KEYS must not contain duplicates.',
      );
    }
    return SuspiciousEventPolicy._(keys);
  }

  bool classifies(String operationKey) => operationKeys.contains(operationKey);
}
