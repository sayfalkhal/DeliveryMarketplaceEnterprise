import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:delivery_marketplace_api/accounts/employee_credentials_repository.dart';
import 'package:delivery_marketplace_api/auth/password/password_hasher.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';

import 'employee_authentication_policy.dart';

final class EmployeeAuthenticationService {
  EmployeeAuthenticationService({
    required EmployeeCredentialsRepository credentials,
    required PasswordHasher passwordHasher,
    required EmployeeAuthenticationPolicy policy,
    required SessionService sessions,
    required DateTime Function() clock,
  }) : _credentials = credentials,
       _passwordHasher = passwordHasher,
       _policy = policy,
       _sessions = sessions,
       _clock = clock;

  final EmployeeCredentialsRepository _credentials;
  final PasswordHasher _passwordHasher;
  final EmployeeAuthenticationPolicy _policy;
  final SessionService _sessions;
  final DateTime Function() _clock;

  /// Returns the same null result for unknown, ineligible, rate-limited, or
  /// invalid credentials. The username is compared exactly and never logged.
  Future<SessionTokenReceipt?> login({
    required String username,
    required String password,
    String? deviceId,
  }) async {
    if (username.isEmpty || password.isEmpty) return null;

    final now = _clock().toUtc();
    final windowStart = now.subtract(_policy.window);
    final usernameHmac = Uint8List.fromList(
      Hmac(sha256, _policy.rateLimitKey).convert(utf8.encode(username)).bytes,
    );

    final failures = await _credentials.countRecentFailures(
      usernameHmac: usernameHmac,
      windowStart: windowStart,
      now: now,
    );
    if (failures >= _policy.maxAttempts) return null;

    final credential = await _credentials.findByUsername(username);
    var verified = false;
    if (credential != null &&
        credential.isStaffRole &&
        _policy.allowsStatus(credential.status)) {
      verified = await _passwordHasher.verify(password, credential.passwordHash);
    }

    if (!verified || credential == null) {
      await _credentials.recordFailedAttemptIfBelowLimit(
        usernameHmac: usernameHmac,
        attemptedAt: now,
        windowStart: windowStart,
        maxAttempts: _policy.maxAttempts,
      );
      return null;
    }

    return _sessions.createEmployeeSession(
      accountId: credential.accountId,
      deviceId: deviceId,
    );
  }
}
