/// Defines which externally configured account statuses are eligible for
/// customer OTP requests and verification.
final class AccountEligibilityPolicy {
  AccountEligibilityPolicy({
    required Iterable<String> eligibleStatusKeys,
  }) : eligibleStatusKeys = Set.unmodifiable(
         eligibleStatusKeys.map((key) => key.trim()),
       ) {
    if (this.eligibleStatusKeys.isEmpty ||
        this.eligibleStatusKeys.contains('')) {
      throw const FormatException(
        'At least one nonblank customer eligible status is required.',
      );
    }
  }

  /// The exact, externally supplied account status keys accepted by policy.
  final Set<String> eligibleStatusKeys;

  bool isEligibleStatus(String status) => eligibleStatusKeys.contains(status);

  factory AccountEligibilityPolicy.fromEnvironment(
    Map<String, String> environment,
  ) {
    final raw = environment['CUSTOMER_ELIGIBLE_STATUS_KEYS'];
    if (raw == null) {
      throw const FormatException(
        'CUSTOMER_ELIGIBLE_STATUS_KEYS is required.',
      );
    }

    final keys = raw.split(',').map((key) => key.trim()).toList();
    if (keys.isEmpty || keys.any((key) => key.isEmpty)) {
      throw const FormatException(
        'CUSTOMER_ELIGIBLE_STATUS_KEYS must be a nonempty comma-separated list.',
      );
    }
    return AccountEligibilityPolicy(eligibleStatusKeys: keys);
  }
}
