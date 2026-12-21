import 'dart:typed_data';

import 'package:delivery_marketplace_api/accounts/employee_credential.dart';
import 'package:postgres/postgres.dart';

enum CredentialUpsertResult {
  created,
  updated,
  notEligible,
  usernameConflict,
}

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

  Future<bool> isEligibleStaffAccount({
    required int accountId,
    required Set<String> eligibleStatusKeys,
  }) async {
    if (eligibleStatusKeys.isEmpty) return false;
    final rows = await _connection.execute(
      Sql.named('''
        SELECT EXISTS (
          SELECT 1
          FROM accounts AS a
          INNER JOIN roles AS r ON r.role_id = a.role_id
          WHERE a.account_id = @accountId
            AND r.is_staff_role = TRUE
            AND a.status = ANY(@eligibleStatusKeys)
        )
      '''),
      parameters: {
        'accountId': accountId,
        'eligibleStatusKeys': eligibleStatusKeys.toList(growable: false),
      },
    );
    return rows.isNotEmpty && rows.single[0] == true;
  }

  /// Creates or replaces an encoded employee credential after rechecking
  /// staff role and eligible status while the account row is locked.
  Future<CredentialUpsertResult> upsertForAccount({
    required int accountId,
    required String username,
    required String passwordHash,
    required Set<String> eligibleStatusKeys,
  }) async {
    if (username.trim().isEmpty ||
        passwordHash.trim().isEmpty ||
        eligibleStatusKeys.isEmpty) {
      throw ArgumentError('Credential fields and eligibility are required.');
    }

    return _connection.runTx<CredentialUpsertResult>((transaction) async {
      final accountRows = await transaction.execute(
        Sql.named('''
          SELECT a.status, r.is_staff_role
          FROM accounts AS a
          INNER JOIN roles AS r ON r.role_id = a.role_id
          WHERE a.account_id = @accountId
          FOR UPDATE OF a
        '''),
        parameters: {'accountId': accountId},
      );
      if (accountRows.isEmpty ||
          accountRows.single[1] != true ||
          !eligibleStatusKeys.contains(accountRows.single[0] as String)) {
        return CredentialUpsertResult.notEligible;
      }

      // Serialize requests for the same exact username before checking its
      // owner, avoiding a concurrent unique-key race.
      await transaction.execute(
        Sql.named('''
          SELECT pg_advisory_xact_lock(0, hashtext(@username:text))
        '''),
        parameters: {'username': username},
      );

      final existingRows = await transaction.execute(
        Sql.named('''
          SELECT account_id
          FROM account_credentials
          WHERE username = @username
          FOR UPDATE
        '''),
        parameters: {'username': username},
      );
      if (existingRows.isNotEmpty &&
          existingRows.single[0] != accountId) {
        return CredentialUpsertResult.usernameConflict;
      }

      final currentRows = await transaction.execute(
        Sql.named('''
          SELECT account_id FROM account_credentials
          WHERE account_id = @accountId
        '''),
        parameters: {'accountId': accountId},
      );
      final result = currentRows.isEmpty
          ? CredentialUpsertResult.created
          : CredentialUpsertResult.updated;

      await transaction.execute(
        Sql.named('''
          INSERT INTO account_credentials (account_id, username, password_hash)
          VALUES (@accountId, @username, @passwordHash)
          ON CONFLICT (account_id) DO UPDATE
          SET username = EXCLUDED.username,
              password_hash = EXCLUDED.password_hash
        '''),
        parameters: {
          'accountId': accountId,
          'username': username,
          'passwordHash': passwordHash,
        },
      );
      return result;
    });
  }

  void _validateDigest(List<int> usernameHmac) {
    if (usernameHmac.length != 32) {
      throw ArgumentError('Username HMAC must be 32 bytes.');
    }
  }
}
