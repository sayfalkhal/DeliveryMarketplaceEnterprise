import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/accounts/eligibility/account_eligibility_policy.dart';
import 'package:postgres/postgres.dart';

final class CustomerOtpChallenges {
  CustomerOtpChallenges({
    required Connection connection,
    required AuditEventStore auditEvents,
    required List<int> hmacKey,
    required AccountEligibilityPolicy eligibilityPolicy,
    required DateTime Function() now,
  }) : _connection = connection,
       _auditEvents = auditEvents,
       _hmac = Hmac(sha256, hmacKey),
       _eligibilityPolicy = eligibilityPolicy,
       _now = now {
    if (hmacKey.length < 32) {
      throw ArgumentError('OTP_HMAC_KEY must contain at least 32 bytes.');
    }
  }

  final Connection _connection;
  final AuditEventStore _auditEvents;
  final Hmac _hmac;
  final AccountEligibilityPolicy _eligibilityPolicy;
  final DateTime Function() _now;

  Future<CustomerOtpChallenge?> create({
    required String phoneNumber,
    required String code,
    required Duration validFor,
    required int maxAttempts,
    required Duration requestWindow,
    required int maxRequests,
  }) async {
    if (phoneNumber.trim().isEmpty) {
      throw ArgumentError('Phone number is required.');
    }
    if (validFor <= Duration.zero ||
        maxAttempts <= 0 ||
        requestWindow <= Duration.zero ||
        maxRequests <= 0) {
      throw ArgumentError('OTP policy values must be positive.');
    }

    final issuedAt = _now().toUtc();
    final expiresAt = issuedAt.add(validFor);
    return _connection.runTx((transaction) async {
      final accountRows = await transaction.execute(
        Sql.named('''
          SELECT a.account_id, a.status, r.role_key
          FROM accounts AS a
          JOIN roles AS r ON r.role_id = a.role_id
          WHERE a.phone_number = @phone_number:text
          FOR UPDATE OF a
        '''),
        parameters: {'phone_number': phoneNumber},
      );
      if (accountRows.isEmpty) return null;
      final accountRow = accountRows.single;
      if (accountRow[2] != 'customer' ||
          !_eligibilityPolicy.isEligibleStatus(accountRow[1] as String)) {
        return null;
      }
      final accountId = accountRow[0] as int;

      final requestCountRows = await transaction.execute(
        Sql.named('''
          SELECT COUNT(*)
          FROM customer_otp_challenges
          WHERE account_id = @account_id:int8
            AND requested_at > @window_start:timestamptz
            AND requested_at <= @requested_at:timestamptz
        '''),
        parameters: {
          'account_id': accountId,
          'window_start': issuedAt.subtract(requestWindow),
          'requested_at': issuedAt,
        },
      );
      final requestCount = requestCountRows.single[0] as int;
      if (requestCount >= maxRequests) return null;

      await transaction.execute(
        Sql.named('''
          UPDATE customer_otp_challenges
          SET invalidated_at = @now:timestamptz
          WHERE account_id = @account_id:int8
            AND consumed_at IS NULL
            AND invalidated_at IS NULL
        '''),
        parameters: {'now': issuedAt, 'account_id': accountId},
      );

      final rows = await transaction.execute(
        Sql.named('''
          INSERT INTO customer_otp_challenges
            (account_id, phone_number, code_hmac, expires_at, requested_at,
             attempt_count, max_attempts)
          VALUES
            (@account_id:int8, @phone_number:text, @code_hmac:bytea,
             @expires_at:timestamptz, @requested_at:timestamptz,
             0, @max_attempts:int4)
          RETURNING challenge_id
        '''),
        parameters: {
          'account_id': accountId,
          'phone_number': phoneNumber,
          'code_hmac': Uint8List.fromList(_digest(accountId, phoneNumber, code)),
          'expires_at': expiresAt,
          'requested_at': issuedAt,
          'max_attempts': maxAttempts,
        },
      );
      return CustomerOtpChallenge(
        challengeId: rows.single[0] as int,
        accountId: accountId,
        phoneNumber: phoneNumber,
        expiresAt: expiresAt,
      );
    });
  }

  Future<bool> markSent(int challengeId) async {
    final now = _now().toUtc();
    final rows = await _connection.execute(
      Sql.named('''
        UPDATE customer_otp_challenges
        SET sent_at = @now:timestamptz
        WHERE challenge_id = @challenge_id:int8
          AND sent_at IS NULL
          AND consumed_at IS NULL
          AND invalidated_at IS NULL
          AND expires_at > @now:timestamptz
        RETURNING challenge_id
      '''),
      parameters: {'now': now, 'challenge_id': challengeId},
    );
    return rows.isNotEmpty;
  }

  Future<void> invalidate(int challengeId) async {
    await _connection.execute(
      Sql.named('''
        UPDATE customer_otp_challenges
        SET invalidated_at = @now:timestamptz
        WHERE challenge_id = @challenge_id:int8
          AND consumed_at IS NULL
          AND invalidated_at IS NULL
      '''),
      parameters: {'now': _now().toUtc(), 'challenge_id': challengeId},
    );
  }

  Future<VerifiedCustomerPhone?> consume({
    required int challengeId,
    required String code,
  }) {
    return _connection.runTx((transaction) async {
      final idRows = await transaction.execute(
        Sql.named('''
          SELECT account_id
          FROM customer_otp_challenges
          WHERE challenge_id = @challenge_id:int8
        '''),
        parameters: {'challenge_id': challengeId},
      );
      if (idRows.isEmpty) return null;
      final accountId = idRows.single[0] as int;

      final accountRows = await transaction.execute(
        Sql.named('''
          SELECT a.phone_number, a.status, r.role_key
          FROM accounts AS a
          JOIN roles AS r ON r.role_id = a.role_id
          WHERE a.account_id = @account_id:int8
          FOR UPDATE OF a
        '''),
        parameters: {'account_id': accountId},
      );
      if (accountRows.isEmpty ||
          accountRows.single[2] != 'customer' ||
          !_eligibilityPolicy.isEligibleStatus(
            accountRows.single[1] as String,
          )) {
        return null;
      }
      final currentPhoneNumber = accountRows.single[0] as String?;
      if (currentPhoneNumber == null) return null;

      final rows = await transaction.execute(
        Sql.named('''
          SELECT phone_number, code_hmac, expires_at,
                 attempt_count, max_attempts, sent_at,
                 consumed_at, invalidated_at
          FROM customer_otp_challenges
          WHERE challenge_id = @challenge_id:int8
            AND account_id = @account_id:int8
          FOR UPDATE
        '''),
        parameters: {'challenge_id': challengeId, 'account_id': accountId},
      );
      if (rows.isEmpty) return null;

      final row = rows.single;
      final phoneNumber = row[0] as String;
      final expiresAt = row[2] as DateTime;
      final attemptCount = row[3] as int;
      final maxAttempts = row[4] as int;
      final now = _now().toUtc();
      if (phoneNumber != currentPhoneNumber ||
          row[5] == null ||
          row[6] != null ||
          row[7] != null ||
          !now.isBefore(expiresAt) ||
          attemptCount >= maxAttempts) {
        return null;
      }

      final storedDigest = List<int>.from(row[1] as List);
      final nextAttemptCount = attemptCount + 1;
      final valid = _constantTimeEquals(
        _digest(accountId, phoneNumber, code),
        storedDigest,
      );
      if (valid) {
        await transaction.execute(
          Sql.named('''
            UPDATE customer_otp_challenges
            SET attempt_count = @attempt_count:int4,
                consumed_at = @now:timestamptz
            WHERE challenge_id = @challenge_id:int8
              AND sent_at IS NOT NULL
              AND consumed_at IS NULL
              AND invalidated_at IS NULL
              AND expires_at > @now:timestamptz
              AND attempt_count < max_attempts
          '''),
          parameters: {
            'attempt_count': nextAttemptCount,
            'now': now,
            'challenge_id': challengeId,
          },
        );
        await _auditEvents.appendInTransaction(
          transaction,
          actorAccountId: accountId,
          subjectAccountId: accountId,
          operationKey: 'auth.customer.otp.verify',
          resultKey: 'success',
        );
        return VerifiedCustomerPhone(
          accountId: accountId,
          phoneNumber: phoneNumber,
        );
      }

      await transaction.execute(
        Sql.named('''
          UPDATE customer_otp_challenges
          SET attempt_count = @attempt_count:int4
          WHERE challenge_id = @challenge_id:int8
            AND sent_at IS NOT NULL
            AND consumed_at IS NULL
            AND invalidated_at IS NULL
            AND expires_at > @now:timestamptz
            AND attempt_count < max_attempts
        '''),
        parameters: {
          'attempt_count': nextAttemptCount,
          'now': now,
          'challenge_id': challengeId,
        },
      );
      return null;
    });
  }

  List<int> _digest(int accountId, String phoneNumber, String code) => _hmac
      .convert(
        utf8.encode(
          jsonEncode(['customer-otp-v1', accountId, phoneNumber, code]),
        ),
      )
      .bytes;

  bool _constantTimeEquals(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    var difference = 0;
    for (var index = 0; index < left.length; index++) {
      difference |= left[index] ^ right[index];
    }
    return difference == 0;
  }
}

final class CustomerOtpChallenge {
  const CustomerOtpChallenge({
    required this.challengeId,
    required this.accountId,
    required this.phoneNumber,
    required this.expiresAt,
  });

  final int challengeId;
  final int accountId;
  final String phoneNumber;
  final DateTime expiresAt;
}

final class VerifiedCustomerPhone {
  const VerifiedCustomerPhone({
    required this.accountId,
    required this.phoneNumber,
  });
  final int accountId;
  final String phoneNumber;
}
