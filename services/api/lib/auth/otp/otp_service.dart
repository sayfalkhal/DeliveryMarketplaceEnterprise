import 'dart:convert';
import 'dart:math';

import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/auth/otp_transport/otp_transport.dart';

import 'customer_otp_challenges.dart';

final class OtpPolicy {
  OtpPolicy({
    required this.validFor,
    required this.maxAttempts,
    required this.codeLength,
    required this.requestWindow,
    required this.maxRequests,
  }) {
    if (validFor <= Duration.zero ||
        maxAttempts <= 0 ||
        codeLength <= 0 ||
        requestWindow <= Duration.zero ||
        maxRequests <= 0) {
      throw const FormatException('OTP policy values must be positive.');
    }
  }

  final Duration validFor;
  final int maxAttempts;
  final int codeLength;
  final Duration requestWindow;
  final int maxRequests;

  factory OtpPolicy.fromEnvironment(Map<String, String> environment) {
    final validitySeconds = _requiredPositiveInteger(
      environment,
      'OTP_VALIDITY_SECONDS',
    );
    return OtpPolicy(
      validFor: Duration(seconds: validitySeconds),
      maxAttempts: _requiredPositiveInteger(environment, 'OTP_MAX_ATTEMPTS'),
      codeLength: _requiredPositiveInteger(environment, 'OTP_CODE_LENGTH'),
      requestWindow: Duration(
        seconds: _requiredPositiveInteger(
          environment,
          'OTP_RESEND_WINDOW_SECONDS',
        ),
      ),
      maxRequests: _requiredPositiveInteger(
        environment,
        'OTP_RESEND_MAX_REQUESTS',
      ),
    );
  }
}

int _requiredPositiveInteger(Map<String, String> environment, String name) {
  final value = int.tryParse(environment[name] ?? '');
  if (value == null || value <= 0) {
    throw FormatException('$name must be provided as a positive integer.');
  }
  return value;
}

List<int> otpHmacKeyFromEnvironment(Map<String, String> environment) {
  final value = environment['OTP_HMAC_KEY'];
  if (value == null || value.isEmpty) {
    throw const FormatException('OTP_HMAC_KEY is required.');
  }
  final key = utf8.encode(value);
  if (key.length < 32) {
    throw const FormatException('OTP_HMAC_KEY must contain at least 32 bytes.');
  }
  return key;
}

abstract interface class OtpCodeGenerator {
  String generate({required int length});
}

final class SecureOtpCodeGenerator implements OtpCodeGenerator {
  final Random _random = Random.secure();

  @override
  String generate({required int length}) {
    if (length <= 0) throw ArgumentError('OTP code length must be positive.');
    return List.generate(length, (_) => _random.nextInt(10)).join();
  }
}

final class CustomerOtpService {
  CustomerOtpService({
    required AuditEventStore auditEvents,
    required CustomerOtpChallenges challenges,
    required OtpTransport transport,
    required OtpPolicy policy,
    required OtpCodeGenerator codeGenerator,
  }) : _auditEvents = auditEvents,
       _challenges = challenges,
       _transport = transport,
       _policy = policy,
       _codeGenerator = codeGenerator;

  final AuditEventStore _auditEvents;
  final CustomerOtpChallenges _challenges;
  final OtpTransport _transport;
  final OtpPolicy _policy;
  final OtpCodeGenerator _codeGenerator;

  Future<OtpChallengeReceipt?> request({required String phoneNumber}) async {
    final code = _codeGenerator.generate(length: _policy.codeLength);
    if (code.length != _policy.codeLength) {
      throw StateError('OTP code generator returned an invalid code.');
    }

    final challenge = await _challenges.create(
      phoneNumber: phoneNumber,
      code: code,
      validFor: _policy.validFor,
      maxAttempts: _policy.maxAttempts,
      requestWindow: _policy.requestWindow,
      maxRequests: _policy.maxRequests,
    );
    if (challenge == null) {
      await _auditEvents.append(
        operationKey: 'auth.customer.otp.request',
        resultKey: 'denied',
      );
      return null;
    }

    try {
      await _transport.sendCode(phoneNumber: phoneNumber, code: code);
      if (!await _challenges.markSent(challenge.challengeId)) {
        await _challenges.invalidate(challenge.challengeId);
        await _auditEvents.append(
          actorAccountId: challenge.accountId,
          subjectAccountId: challenge.accountId,
          operationKey: 'auth.customer.otp.request',
          resultKey: 'failure',
        );
        return null;
      }
      await _auditEvents.append(
        actorAccountId: challenge.accountId,
        subjectAccountId: challenge.accountId,
        operationKey: 'auth.customer.otp.request',
        resultKey: 'success',
      );
      return OtpChallengeReceipt(
        challengeId: challenge.challengeId,
        expiresAt: challenge.expiresAt,
      );
    } catch (_) {
      try {
        await _challenges.invalidate(challenge.challengeId);
      } catch (_) {
        // sent_at remains unset, so consumption still fails closed.
      }
      await _auditEvents.append(
        actorAccountId: challenge.accountId,
        subjectAccountId: challenge.accountId,
        operationKey: 'auth.customer.otp.request',
        resultKey: 'failure',
      );
      throw const OtpDeliveryException();
    }
  }

  Future<VerifiedCustomerPhone?> verify({
    required int challengeId,
    required String code,
  }) async {
    final verified = await _challenges.consume(
      challengeId: challengeId,
      code: code,
    );
    if (verified == null) {
      await _auditEvents.append(
        operationKey: 'auth.customer.otp.verify',
        resultKey: 'denied',
      );
    }
    return verified;
  }
}

final class OtpChallengeReceipt {
  const OtpChallengeReceipt({
    required this.challengeId,
    required this.expiresAt,
  });

  final int challengeId;
  final DateTime expiresAt;
}

final class OtpDeliveryException implements Exception {
  const OtpDeliveryException();

  @override
  String toString() => 'OTP delivery failed.';
}
