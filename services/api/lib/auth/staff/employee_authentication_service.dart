import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/accounts/employee_credentials_repository.dart';
import 'package:delivery_marketplace_api/auth/password/password_hasher.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';

import 'employee_authentication_policy.dart';

final class EmployeeAuthenticationService {
  EmployeeAuthenticationService({
    required AuditEventStore auditEvents,
    required EmployeeCredentialsRepository credentials,
    required PasswordHasher passwordHasher,
    required EmployeeAuthenticationPolicy policy,
    required SessionService sessions,
    required DateTime Function() clock,
  }) : _auditEvents = auditEvents,
       _credentials = credentials,
       _passwordHasher = passwordHasher,
       _policy = policy,
       _sessions = sessions,
       _clock = clock;

  final AuditEventStore _auditEvents;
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
    if (username.isEmpty || password.isEmpty) return _denied();

    final now = _clock().toUtc();
    final windowStart = now.subtract(_policy.window);
    final usernameHmac = Uint8List.fromList(
      Hmac(sha256, _policy.rateLimitKey).convert(utf8.encode(username)).bytes,
    );

    final attemptId = await _credentials.reserveLoginAttempt(
      usernameHmac: usernameHmac,
      attemptedAt: now,
      windowStart: windowStart,
      maxAttempts: _policy.maxAttempts,
    );
    if (attemptId == null) return _denied();

    final credential = await _credentials.findByUsername(username);
    if (credential == null ||
        !credential.isStaffRole ||
        !_policy.allowsStatus(credential.status) ||
        !await _passwordHasher.verify(password, credential.passwordHash)) {
      return _denied();
    }

    final receipt = await _sessions.createEmployeeSession(
      accountId: credential.accountId,
      deviceId: deviceId,
    );
    if (receipt == null) return _denied();

    try {
      await _credentials.completeSuccessfulAttempt(attemptId);
    } catch (_) {
      // A stale successful reservation expires with the configured window.
    }
    return receipt;
  }

  Future<SessionTokenReceipt?> _denied() async {
    await _auditEvents.append(
      operationKey: 'auth.employee.login',
      resultKey: 'denied',
    );
    return null;
  }
}
