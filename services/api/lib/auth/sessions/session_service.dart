import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:delivery_marketplace_api/auth/otp/customer_otp_challenges.dart';
import 'package:postgres/postgres.dart';

import 'session_policy.dart';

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
  });

  final int sessionId;
  final int accountId;

  /// Metadata only; this is not an authentication factor.
  final String? deviceId;

  final DateTime expiresAt;
}

final class OwnedSession {
  const OwnedSession({
    required this.sessionId,
    required this.deviceId,
    required this.createdAt,
    required this.expiresAt,
    required this.revokedAt,
  });

  final int sessionId;
  final String? deviceId;
  final DateTime createdAt;
  final DateTime expiresAt;
  final DateTime? revokedAt;
}

final class SessionService {
  SessionService({
    required Connection connection,
    required SessionPolicy policy,
    DateTime Function()? clock,
    Random? random,
  }) : _connection = connection,
       _policy = policy,
       _clock = clock ?? DateTime.now,
       _random = random ?? Random.secure() {
    if (_policy.ttl <= Duration.zero) {
      throw ArgumentError('Session TTL must be positive.');
    }
  }

  final Connection _connection;
  final SessionPolicy _policy;
  final DateTime Function() _clock;
  final Random _random;

  Future<SessionTokenReceipt> createSession({
    required VerifiedCustomerPhone customer,
    String? deviceId,
  }) async {
    if (deviceId != null && deviceId.trim().isEmpty) {
      throw ArgumentError('deviceId must be nonblank when provided.');
    }

    final token = _newToken();
    final tokenHash = Uint8List.fromList(
      sha256.convert(utf8.encode(token)).bytes,
    );
    final createdAt = _clock().toUtc();
    final expiresAt = createdAt.add(_policy.ttl);

    final rows = await _connection.execute(
      Sql.named('''
        INSERT INTO account_sessions
          (account_id, device_id, token_hash, created_at, expires_at)
        VALUES
          (@accountId, @deviceId, @tokenHash, @createdAt, @expiresAt)
        RETURNING session_id
      '''),
      parameters: {
        'accountId': customer.accountId,
        'deviceId': deviceId,
        'tokenHash': tokenHash,
        'createdAt': createdAt,
        'expiresAt': expiresAt,
      },
    );

    return SessionTokenReceipt(
      token: token,
      sessionId: rows.first[0] as int,
      expiresAt: expiresAt,
    );
  }

  /// Returns null for a missing, unknown, expired, or revoked token.
  ///
  /// [deviceId] is request metadata, not an authentication factor.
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
        SELECT session_id, account_id, device_id, expires_at
        FROM account_sessions
        WHERE token_hash = @tokenHash
          AND revoked_at IS NULL
          AND expires_at > @now
        LIMIT 1
      '''),
      parameters: {
        'tokenHash': tokenHash,
        'now': _clock().toUtc(),
      },
    );

    if (rows.isEmpty) return null;

    final row = rows.first;
    return SessionClaims(
      sessionId: row[0] as int,
      accountId: row[1] as int,
      deviceId: row[2] as String?,
      expiresAt: (row[3] as DateTime).toUtc(),
    );
  }

  Future<List<OwnedSession>> listOwnedSessions({
    required int accountId,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT session_id, device_id, created_at, expires_at, revoked_at
        FROM account_sessions
        WHERE account_id = @accountId
        ORDER BY created_at DESC, session_id DESC
      '''),
      parameters: {'accountId': accountId},
    );

    return rows
        .map(
          (row) => OwnedSession(
            sessionId: row[0] as int,
            deviceId: row[1] as String?,
            createdAt: (row[2] as DateTime).toUtc(),
            expiresAt: (row[3] as DateTime).toUtc(),
            revokedAt: (row[4] as DateTime?)?.toUtc(),
          ),
        )
        .toList(growable: false);
  }

  Future<bool> revokeOwnedSession({
    required int accountId,
    required int sessionId,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        UPDATE account_sessions
        SET revoked_at = @revokedAt
        WHERE account_id = @accountId
          AND session_id = @sessionId
          AND revoked_at IS NULL
        RETURNING session_id
      '''),
      parameters: {
        'accountId': accountId,
        'sessionId': sessionId,
        'revokedAt': _clock().toUtc(),
      },
    );

    return rows.isNotEmpty;
  }

  Future<SessionTokenReceipt?> rotateSession({
    required int sessionId,
    required int accountId,
  }) {
    final now = _clock().toUtc();
    final token = _newToken();
    final tokenHash = Uint8List.fromList(
      sha256.convert(utf8.encode(token)).bytes,
    );
    final expiresAt = now.add(_policy.ttl);

    return _connection.runTx<SessionTokenReceipt?>((transaction) async {
      final currentRows = await transaction.execute(
        Sql.named('''
          SELECT device_id
          FROM account_sessions
          WHERE session_id = @sessionId
            AND account_id = @accountId
            AND revoked_at IS NULL
            AND expires_at > @now
          FOR UPDATE
        '''),
        parameters: {
          'sessionId': sessionId,
          'accountId': accountId,
          'now': now,
        },
      );

      if (currentRows.isEmpty) return null;

      final deviceId = currentRows.first[0] as String?;

      await transaction.execute(
        Sql.named('''
          UPDATE account_sessions
          SET revoked_at = @revokedAt
          WHERE session_id = @sessionId
            AND account_id = @accountId
            AND revoked_at IS NULL
        '''),
        parameters: {
          'sessionId': sessionId,
          'accountId': accountId,
          'revokedAt': now,
        },
      );

      final replacementRows = await transaction.execute(
        Sql.named('''
          INSERT INTO account_sessions
            (account_id, device_id, token_hash, created_at, expires_at)
          VALUES
            (@accountId, @deviceId, @tokenHash, @createdAt, @expiresAt)
          RETURNING session_id
        '''),
        parameters: {
          'accountId': accountId,
          'deviceId': deviceId,
          'tokenHash': tokenHash,
          'createdAt': now,
          'expiresAt': expiresAt,
        },
      );

      return SessionTokenReceipt(
        token: token,
        sessionId: replacementRows.first[0] as int,
        expiresAt: expiresAt,
      );
    });
  }

  String _newToken() {
    final bytes = List<int>.generate(32, (_) => _random.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }
}
