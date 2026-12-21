import 'package:delivery_marketplace_api/auth/staff/employee_authentication_policy.dart';
import 'package:test/test.dart';

void main() {
  group('EmployeeAuthenticationPolicy.fromEnvironment', () {
    const rateKey = 'test-only-staff-login-rate-key-at-least-32-bytes';
    const validEnvironment = {
      'EMPLOYEE_ELIGIBLE_STATUS_KEYS': 'test-staff-active,test-staff-review',
      'STAFF_LOGIN_MAX_ATTEMPTS': '4',
      'STAFF_LOGIN_WINDOW_SECONDS': '900',
      'STAFF_LOGIN_RATE_LIMIT_KEY': rateKey,
    };

    test('requires each owner-provided setting and has no defaults', () {
      for (final name in validEnvironment.keys) {
        final incomplete = Map<String, String>.from(validEnvironment)
          ..remove(name);
        expect(
          () => EmployeeAuthenticationPolicy.fromEnvironment(incomplete),
          throwsA(isA<FormatException>()),
          reason: '$name must be required',
        );
      }
    });

    test('rejects empty eligibility entries and invalid numeric settings', () {
      for (final statuses in ['', ',test-staff-active', 'test-staff-active,']) {
        expect(
          () => EmployeeAuthenticationPolicy.fromEnvironment({
            ...validEnvironment,
            'EMPLOYEE_ELIGIBLE_STATUS_KEYS': statuses,
          }),
          throwsA(isA<FormatException>()),
        );
      }

      for (final value in ['0', '-1', 'invalid', '']) {
        expect(
          () => EmployeeAuthenticationPolicy.fromEnvironment({
            ...validEnvironment,
            'STAFF_LOGIN_MAX_ATTEMPTS': value,
          }),
          throwsA(isA<FormatException>()),
        );
        expect(
          () => EmployeeAuthenticationPolicy.fromEnvironment({
            ...validEnvironment,
            'STAFF_LOGIN_WINDOW_SECONDS': value,
          }),
          throwsA(isA<FormatException>()),
        );
      }

      expect(
        () => EmployeeAuthenticationPolicy.fromEnvironment({
          ...validEnvironment,
          'STAFF_LOGIN_RATE_LIMIT_KEY': 'short-test-key',
        }),
        throwsA(isA<FormatException>()),
      );
    });

    test('accepts explicit synthetic fixture settings', () {
      final policy = EmployeeAuthenticationPolicy.fromEnvironment(
        validEnvironment,
      );

      expect(policy.allowsStatus('test-staff-active'), isTrue);
      expect(policy.allowsStatus('test-staff-review'), isTrue);
      expect(policy.allowsStatus('unconfigured-status'), isFalse);
      expect(policy.maxAttempts, 4);
      expect(policy.window.inSeconds, 900);
    });
  });
}
