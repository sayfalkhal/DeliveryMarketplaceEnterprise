import 'dart:typed_data';

import 'package:delivery_marketplace_api/accounts/employee_credential.dart';
import 'package:postgres/postgres.dart';

class EmployeeCredentialsRepository {
  EmployeeCredentialsRepository(this._connection);

  final Connection _connection;

  Future<EmployeeCredential?> findByUsername(String username) async {
    if (username.isEmpty) return null;

    final rows = await _connection.execute(
      Sql.named('''
        SELECT c.account_id, c.username, c.password_hash,
               a.status, r.is_staff_role
        FROM account_credentials AS c
        INNER JOIN accounts AS a ON a.account_id = c.account_id
        INNER JOIN roles AS r ON r.role_id = a.role_id
        WHERE c.username = @username
        LIMIT 1
      '''),
      parameters: {'username': username},
    );
    if (rows.isEmpty) return null;

    final row = rows.first;
    return EmployeeCredential(
      accountId: row[0] as int,
      username: row[1] as String,
      passwordHash: row[2] as String,
      status: row[3] as String,
      isStaffRole: row[4] as bool,
    );
  }

  /// Stores an encoded hash only, and only for an existing staff-role account.
  ///
  /// Credential provisioning must be called from an authorized admin path.
  /// This repository does not create accounts or grant roles.
  Future<bool> createForAccount({
    required int accountId,
    required String username,
    required String passwordHash,
  }) async {
    if (username.trim().isEmpty || passwordHash.trim().isEmpty) {
      throw ArgumentError('Username and encoded password hash are required.');
    }

    final rows = await _connection.execute(
      Sql.named('''
        INSERT INTO account_credentials (account_id, username, password_hash)
        SELECT a.account_id, @username, @passwordHash
        FROM accounts AS a
        INNER JOIN roles AS r ON r.role_id = a.role_id
        WHERE a.account_id = @accountId
          AND r.is_staff_role = TRUE
        RETURNING account_id
      '''),
      parameters: {
        'accountId': accountId,
        'username': username,
        'passwordHash': passwordHash,
      },
    );
    return rows.isNotEmpty;
  }

  /// Atomically reserves one attempt without persisting the raw username.
  ///
  /// [usernameHmac] is an HMAC-SHA256 digest made with the required external
  /// rate-limit key. Old attempts are removed before the active window count.
  Future<int?> reserveLoginAttempt({
    required List<int> usernameHmac,
    required DateTime attemptedAt,
    required DateTime windowStart,
    required int maxAttempts,
  }) async {
    _validateDigest(usernameHmac);
    if (maxAttempts <= 0) throw ArgumentError('maxAttempts must be positive.');

    return _connection.runTx<int?>((transaction) async {
      final digest = Uint8List.fromList(usernameHmac);
      await transaction.execute(
        Sql.named('''
          SELECT pg_advisory_xact_lock(
            0,
            hashtext(encode(@usernameHmac:bytea, 'hex'))
          )
        '''),
        parameters: {'usernameHmac': digest},
      );

      await transaction.execute(
        Sql.named('''
          DELETE FROM staff_login_attempts
          WHERE attempted_at <= @windowStart:timestamptz
        '''),
        parameters: {'windowStart': windowStart.toUtc()},
      );

      final countRows = await transaction.execute(
        Sql.named('''
          SELECT COUNT(*)
          FROM staff_login_attempts
          WHERE username_hmac = @usernameHmac:bytea
            AND attempted_at > @windowStart:timestamptz
            AND attempted_at <= @attemptedAt:timestamptz
        '''),
        parameters: {
          'usernameHmac': digest,
          'windowStart': windowStart.toUtc(),
          'attemptedAt': attemptedAt.toUtc(),
        },
      );
      if ((countRows.single[0] as int) >= maxAttempts) return null;

      final rows = await transaction.execute(
        Sql.named('''
          INSERT INTO staff_login_attempts (username_hmac, attempted_at)
          VALUES (@usernameHmac:bytea, @attemptedAt:timestamptz)
          RETURNING attempt_id
        '''),
        parameters: {
          'usernameHmac': digest,
          'attemptedAt': attemptedAt.toUtc(),
        },
      );
      return rows.single[0] as int;
    });
  }

  /// Removes only the successful in-flight reservation. Older failures remain
  /// in the active window and are removed by the next reservation cleanup.
  Future<void> completeSuccessfulAttempt(int attemptId) async {
    await _connection.execute(
      Sql.named('''
        DELETE FROM staff_login_attempts
        WHERE attempt_id = @attemptId
      '''),
      parameters: {'attemptId': attemptId},
    );
  }

  void _validateDigest(List<int> usernameHmac) {
    if (usernameHmac.length != 32) {
      throw ArgumentError('Username HMAC must be 32 bytes.');
    }
  }
}
