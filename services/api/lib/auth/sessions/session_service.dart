import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/accounts/eligibility/account_eligibility_policy.dart';
import 'package:delivery_marketplace_api/auth/otp/customer_otp_challenges.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_policy.dart';
import 'package:postgres/postgres.dart';

import 'session_policy.dart';

enum SessionPrincipalKind { customer, employee }

final class SessionTokenReceipt {
  const SessionTokenReceipt({
    required this.token,
    required this.sessionId,
    required this.expiresAt,
  });

  /// Opaque bearer token. Return it only once, at session creation.
  final String token;
  final int sessionId;
  final DateTime expiresAt;
}

final class SessionClaims {
  const SessionClaims({
    required this.sessionId,
    required this.accountId,
    required this.deviceId,
    required this.expiresAt,
    required this.principalKind,
  });

  final int sessionId;
  final int accountId;

  /// Metadata only; this is not an authentication factor.
  final String? deviceId;

  final DateTime expiresAt;
  final SessionPrincipalKind principalKind;
}

final class OwnedSession {
  const OwnedSession({
    required this.sessionId,
    required this.deviceId,
    required this.createdAt,
    required this.expiresAt,
    required this.revokedAt,
    required this.principalKind,
  });

  final int sessionId;
  final String? deviceId;
  final DateTime createdAt;
  final DateTime expiresAt;
  final DateTime? revokedAt;
  final SessionPrincipalKind principalKind;
}

final class SessionService {
  SessionService({
    required Connection connection,
    required AuditEventStore auditEvents,
    required SessionPolicy policy,
    required AccountEligibilityPolicy customerEligibilityPolicy,
    required EmployeeAuthenticationPolicy employeeEligibilityPolicy,
    DateTime Function()? clock,
    Random? random,
  }) : _connection = connection,
       _auditEvents = auditEvents,
       _policy = policy,
       _customerEligibilityPolicy = customerEligibilityPolicy,
       _employeeEligibilityPolicy = employeeEligibilityPolicy,
       _clock = clock ?? DateTime.now,
       _random = random ?? Random.secure() {
    if (_policy.ttl <= Duration.zero) {
      throw ArgumentError('Session TTL must be positive.');
    }
  }

  final Connection _connection;
  final AuditEventStore _auditEvents;
  final SessionPolicy _policy;
  final AccountEligibilityPolicy _customerEligibilityPolicy;
  final EmployeeAuthenticationPolicy _employeeEligibilityPolicy;
  final DateTime Function() _clock;
  final Random _random;

  Future<SessionTokenReceipt?> createSession({
    required VerifiedCustomerPhone customer,
    String? deviceId,
  }) async {
    if (deviceId != null && deviceId.trim().isEmpty) {
      throw ArgumentError('deviceId must be nonblank when provided.');
    }

    return _connection.runTx<SessionTokenReceipt?>((transaction) async {
      final accountRows = await transaction.execute(
        Sql.named('''
          SELECT a.phone_number, a.status, r.role_key, r.is_staff_role
          FROM accounts AS a
          JOIN roles AS r ON r.role_id = a.role_id
          WHERE a.account_id = @accountId
          FOR UPDATE OF a
        '''),
        parameters: {'accountId': customer.accountId},
      );
      if (accountRows.isEmpty) return null;

      final account = accountRows.single;
      if (!_accountSupportsPrincipal(
        kind: SessionPrincipalKind.customer,
        status: account[1] as String,
        roleKey: account[2] as String,
        isStaffRole: account[3] as bool,
      ) ||
          account[0] != customer.phoneNumber) {
        return null;
      }

      final token = _newToken();
      final tokenHash = Uint8List.fromList(
        sha256.convert(utf8.encode(token)).bytes,
      );
      final createdAt = _clock().toUtc();
      final expiresAt = createdAt.add(_policy.ttl);
      final sessionRows = await transaction.execute(
        Sql.named('''
          INSERT INTO account_sessions
            (account_id, device_id, token_hash, created_at, expires_at,
             principal_kind)
          VALUES
            (@accountId, @deviceId, @tokenHash, @createdAt, @expiresAt,
             @principalKind)
          RETURNING session_id
        '''),
        parameters: {
          'accountId': customer.accountId,
          'deviceId': deviceId,
          'tokenHash': tokenHash,
          'createdAt': createdAt,
          'expiresAt': expiresAt,
          'principalKind': SessionPrincipalKind.customer.name,
        },
      );
      return SessionTokenReceipt(
        token: token,
        sessionId: sessionRows.first[0] as int,
        expiresAt: expiresAt,
      );
    });
  }

  Future<SessionTokenReceipt?> createEmployeeSession({
    required int accountId,
    String? deviceId,
  }) async {
    if (deviceId != null && deviceId.trim().isEmpty) {
      throw ArgumentError('deviceId must be nonblank when provided.');
    }

    return _connection.runTx<SessionTokenReceipt?>((transaction) async {
      final rows = await transaction.execute(
        Sql.named('''
          SELECT a.status, r.role_key, r.is_staff_role
          FROM accounts AS a
          INNER JOIN roles AS r ON r.role_id = a.role_id
          WHERE a.account_id = @accountId
          FOR UPDATE OF a
        '''),
        parameters: {'accountId': accountId},
      );
      if (rows.isEmpty) return null;

      final row = rows.single;
      if (!_accountSupportsPrincipal(
        kind: SessionPrincipalKind.employee,
        status: row[0] as String,
        roleKey: row[1] as String,
        isStaffRole: row[2] as bool,
      )) {
        return null;
      }

      final token = _newToken();
      final tokenHash = Uint8List.fromList(
        sha256.convert(utf8.encode(token)).bytes,
      );
      final createdAt = _clock().toUtc();
      final expiresAt = createdAt.add(_policy.ttl);
      final sessionRows = await transaction.execute(
        Sql.named('''
          INSERT INTO account_sessions
            (account_id, device_id, token_hash, created_at, expires_at,
             principal_kind)
          VALUES
            (@accountId, @deviceId, @tokenHash, @createdAt, @expiresAt,
             @principalKind)
          RETURNING session_id
        '''),
        parameters: {
          'accountId': accountId,
          'deviceId': deviceId,
          'tokenHash': tokenHash,
          'createdAt': createdAt,
          'expiresAt': expiresAt,
          'principalKind': SessionPrincipalKind.employee.name,
        },
      );
      await _auditEvents.appendInTransaction(
        transaction,
        actorAccountId: accountId,
        subjectAccountId: accountId,
        operationKey: 'auth.employee.login',
        resultKey: 'success',
      );
      return SessionTokenReceipt(
        token: token,
        sessionId: sessionRows.first[0] as int,
        expiresAt: expiresAt,
      );
    });
  }


  /// Returns null for a missing, unknown, expired, revoked, or ineligible
  /// principal. A stored session kind never changes with the account role.
  Future<SessionClaims?> authenticate({
    required String token,
    String? deviceId,
  }) async {
    if (token.isEmpty) return null;

    final tokenHash = Uint8List.fromList(
      sha256.convert(utf8.encode(token)).bytes,
    );
    final rows = await _connection.execute(
      Sql.named('''
        SELECT s.session_id, s.account_id, s.device_id, s.expires_at,
               s.principal_kind, a.status, r.role_key, r.is_staff_role
        FROM account_sessions AS s
        INNER JOIN accounts AS a ON a.account_id = s.account_id
        INNER JOIN roles AS r ON r.role_id = a.role_id
        WHERE s.token_hash = @tokenHash
          AND s.revoked_at IS NULL
          AND s.expires_at > @now
        LIMIT 1
      '''),
      parameters: {
        'tokenHash': tokenHash,
        'now': _clock().toUtc(),
      },
    );
    if (rows.isEmpty) return null;

    final row = rows.first;
    final principalKind = _parsePrincipalKind(row[4] as String);
    if (principalKind == null ||
        !_accountSupportsPrincipal(
          kind: principalKind,
          status: row[5] as String,
          roleKey: row[6] as String,
          isStaffRole: row[7] as bool,
        )) {
      return null;
    }

    return SessionClaims(
      sessionId: row[0] as int,
      accountId: row[1] as int,
      deviceId: row[2] as String?,
      expiresAt: (row[3] as DateTime).toUtc(),
      principalKind: principalKind,
    );
  }

  Future<List<OwnedSession>> listOwnedSessions({
    required int accountId,
    required SessionPrincipalKind principalKind,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT session_id, device_id, created_at, expires_at,
               revoked_at, principal_kind
        FROM account_sessions
        WHERE account_id = @accountId
          AND principal_kind = @principalKind
        ORDER BY created_at DESC, session_id DESC
      '''),
      parameters: {
        'accountId': accountId,
        'principalKind': principalKind.name,
      },
    );

    return rows
        .map(
          (row) => OwnedSession(
            sessionId: row[0] as int,
            deviceId: row[1] as String?,
            createdAt: (row[2] as DateTime).toUtc(),
            expiresAt: (row[3] as DateTime).toUtc(),
            revokedAt: (row[4] as DateTime?)?.toUtc(),
            principalKind: _parsePrincipalKind(row[5] as String)!,
          ),
        )
        .toList(growable: false);
  }

  Future<bool> revokeOwnedSession({
    required int accountId,
    required int sessionId,
    required SessionPrincipalKind principalKind,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        UPDATE account_sessions
        SET revoked_at = @revokedAt
        WHERE account_id = @accountId
          AND session_id = @sessionId
          AND principal_kind = @principalKind
          AND revoked_at IS NULL
        RETURNING session_id
      '''),
      parameters: {
        'accountId': accountId,
        'sessionId': sessionId,
        'principalKind': principalKind.name,
        'revokedAt': _clock().toUtc(),
      },
    );
    return rows.isNotEmpty;
  }

  Future<SessionTokenReceipt?> rotateSession({
    required int sessionId,
    required int accountId,
    required SessionPrincipalKind principalKind,
  }) async {
    final receipt = await _connection.runTx<SessionTokenReceipt?>((transaction) async {
      final sessionAccountRows = await transaction.execute(
        Sql.named('''
          SELECT account_id, principal_kind
          FROM account_sessions
          WHERE session_id = @sessionId
        '''),
        parameters: {'sessionId': sessionId},
      );
      if (sessionAccountRows.isEmpty ||
          sessionAccountRows.first[0] != accountId ||
          sessionAccountRows.first[1] != principalKind.name) {
        return null;
      }

      final accountRows = await transaction.execute(
        Sql.named('''
          SELECT a.status, r.role_key, r.is_staff_role
          FROM accounts AS a
          INNER JOIN roles AS r ON r.role_id = a.role_id
          WHERE a.account_id = @accountId
          FOR UPDATE OF a
        '''),
        parameters: {'accountId': accountId},
      );
      if (accountRows.isEmpty ||
          !_accountSupportsPrincipal(
            kind: principalKind,
            status: accountRows.first[0] as String,
            roleKey: accountRows.first[1] as String,
            isStaffRole: accountRows.first[2] as bool,
          )) {
        return null;
      }

      final now = _clock().toUtc();
      final currentRows = await transaction.execute(
        Sql.named('''
          SELECT device_id
          FROM account_sessions
          WHERE session_id = @sessionId
            AND account_id = @accountId
            AND principal_kind = @principalKind
            AND revoked_at IS NULL
            AND expires_at > @now
          FOR UPDATE
        '''),
        parameters: {
          'sessionId': sessionId,
          'accountId': accountId,
          'principalKind': principalKind.name,
          'now': now,
        },
      );
      if (currentRows.isEmpty) return null;

      final token = _newToken();
      final tokenHash = Uint8List.fromList(
        sha256.convert(utf8.encode(token)).bytes,
      );
      final expiresAt = now.add(_policy.ttl);
      final replacementRows = await transaction.execute(
        Sql.named('''
          INSERT INTO account_sessions
            (account_id, device_id, token_hash, created_at, expires_at,
             principal_kind)
          VALUES
            (@accountId, @deviceId, @tokenHash, @createdAt, @expiresAt,
             @principalKind)
          RETURNING session_id
        '''),
        parameters: {
          'accountId': accountId,
          'deviceId': currentRows.first[0] as String?,
          'tokenHash': tokenHash,
          'createdAt': now,
          'expiresAt': expiresAt,
          'principalKind': principalKind.name,
        },
      );

      await transaction.execute(
        Sql.named('''
          UPDATE account_sessions
          SET revoked_at = @revokedAt
          WHERE session_id = @sessionId
            AND account_id = @accountId
            AND principal_kind = @principalKind
            AND revoked_at IS NULL
        '''),
        parameters: {
          'sessionId': sessionId,
          'accountId': accountId,
          'principalKind': principalKind.name,
          'revokedAt': now,
        },
      );
      await _auditEvents.appendInTransaction(
        transaction,
        actorAccountId: accountId,
        subjectAccountId: accountId,
        operationKey: 'auth.session.rotate',
        resultKey: 'success',
      );
      return SessionTokenReceipt(
        token: token,
        sessionId: replacementRows.first[0] as int,
        expiresAt: expiresAt,
      );
    });
    if (receipt == null) {
      await _auditEvents.append(
        actorAccountId: accountId,
        subjectAccountId: accountId,
        operationKey: 'auth.session.rotate',
        resultKey: 'denied',
      );
    }
    return receipt;
  }

  bool _accountSupportsPrincipal({
    required SessionPrincipalKind kind,
    required String status,
    required String roleKey,
    required bool isStaffRole,
  }) {
    return switch (kind) {
      SessionPrincipalKind.customer =>
        roleKey == 'customer' &&
            !isStaffRole &&
            _customerEligibilityPolicy.isEligibleStatus(status),
      SessionPrincipalKind.employee =>
        isStaffRole && _employeeEligibilityPolicy.allowsStatus(status),
    };
  }

  SessionPrincipalKind? _parsePrincipalKind(String value) {
    for (final kind in SessionPrincipalKind.values) {
      if (kind.name == value) return kind;
    }
    return null;
  }

  String _newToken() {
    final bytes = List<int>.generate(32, (_) => _random.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }
}
