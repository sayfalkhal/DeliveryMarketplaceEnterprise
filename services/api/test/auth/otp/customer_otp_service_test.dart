import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/accounts/eligibility/account_eligibility_policy.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/auth/otp/customer_otp_challenges.dart';
import 'package:delivery_marketplace_api/auth/otp/otp_service.dart';
import 'package:delivery_marketplace_api/auth/otp_transport/otp_transport.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _hmacKey = 't023-test-only-hmac-key-at-least-32-bytes';
const _phoneNumber = '+15550000001';

void main() {
  group('OTP policy', () {
    test('requires positive validity, attempt count, and code length', () {
      expect(
        () => OtpPolicy.fromEnvironment(const {
          'OTP_VALIDITY_SECONDS': '120',
          'OTP_MAX_ATTEMPTS': '3',
          'OTP_CODE_LENGTH': '6',
          'OTP_RESEND_WINDOW_SECONDS': '10',
          'OTP_RESEND_MAX_REQUESTS': '2',
        }),
        returnsNormally,
      );

      for (final missingName in [
        'OTP_VALIDITY_SECONDS',
        'OTP_MAX_ATTEMPTS',
        'OTP_CODE_LENGTH',
        'OTP_RESEND_WINDOW_SECONDS',
        'OTP_RESEND_MAX_REQUESTS',
      ]) {
        final values = <String, String>{
          'OTP_VALIDITY_SECONDS': '120',
          'OTP_MAX_ATTEMPTS': '3',
          'OTP_CODE_LENGTH': '6',
          'OTP_RESEND_WINDOW_SECONDS': '10',
          'OTP_RESEND_MAX_REQUESTS': '2',
        }..remove(missingName);
        expect(
          () => OtpPolicy.fromEnvironment(values),
          throwsA(isA<FormatException>()),
          reason: '$missingName is required.',
        );
      }

      expect(
        () => OtpPolicy.fromEnvironment(const {
          'OTP_VALIDITY_SECONDS': '0',
          'OTP_MAX_ATTEMPTS': '3',
          'OTP_CODE_LENGTH': '6',
          'OTP_RESEND_WINDOW_SECONDS': '10',
          'OTP_RESEND_MAX_REQUESTS': '2',
        }),
        throwsA(isA<FormatException>()),
      );
    });

    test('eligibility configuration is required and rejects blank entries', () {
      expect(
        () => AccountEligibilityPolicy.fromEnvironment(const {}),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => AccountEligibilityPolicy.fromEnvironment(const {
          'CUSTOMER_ELIGIBLE_STATUS_KEYS': '',
        }),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => AccountEligibilityPolicy.fromEnvironment(const {
          'CUSTOMER_ELIGIBLE_STATUS_KEYS': 'test-eligible,',
        }),
        throwsA(isA<FormatException>()),
      );
      final policy = AccountEligibilityPolicy.fromEnvironment(const {
        'CUSTOMER_ELIGIBLE_STATUS_KEYS': 'test-eligible',
      });
      expect(policy.isEligibleStatus('test-eligible'), isTrue);
      expect(policy.isEligibleStatus('test-ineligible'), isFalse);
    });

    test('requires an HMAC key of at least 32 UTF-8 bytes', () {
      expect(
        () => otpHmacKeyFromEnvironment(const {'OTP_HMAC_KEY': 'short'}),
        throwsA(isA<FormatException>()),
      );

      expect(
        otpHmacKeyFromEnvironment(const {
          'OTP_HMAC_KEY': _hmacKey,
        }).length,
        greaterThanOrEqualTo(32),
      );
    });
  });

  test(
    'OTP challenge enforces one-time use, expiry, attempt limit, and concurrency',
    () async {
      final settings = _connectionSettings(Platform.environment);
      final firstConnection = await _connectOrFail(settings);
      Connection? secondConnection;
      final schema =
          't023_otp_${pid}_${DateTime.now().microsecondsSinceEpoch}';
      var schemaCreated = false;

      try {
        await firstConnection.execute('CREATE SCHEMA "$schema"');
        schemaCreated = true;
        await firstConnection.execute('SET search_path TO "$schema"');

        secondConnection = await _connectOrFail(settings);
        await secondConnection.execute('SET search_path TO "$schema"');

        await applyMigrations(
          connection: firstConnection,
          migrationsDirectory: Directory('lib/database/migrations'),
        );

        final accounts = AccountRepository(firstConnection);
        final account = await accounts.createAccount(
          roleKey: 'customer',
          status: 'test-eligible',
        );
        await firstConnection.execute(
          Sql.named('''
            UPDATE accounts
            SET phone_number = @phone_number:text
            WHERE account_id = @account_id:int8
          '''),
          parameters: {
            'phone_number': _phoneNumber,
            'account_id': account.accountId,
          },
        );

        var now = DateTime.utc(2030, 1, 2, 3, 4, 5);
        final firstChallenges = CustomerOtpChallenges(
          connection: firstConnection,
          auditEvents: AuditEventStore(firstConnection),
          hmacKey: utf8.encode(_hmacKey),
          eligibilityPolicy: _testEligibilityPolicy(),
          now: () => now,
        );
        final secondChallenges = CustomerOtpChallenges(
          connection: secondConnection,
          auditEvents: AuditEventStore(secondConnection),
          hmacKey: utf8.encode(_hmacKey),
          eligibilityPolicy: _testEligibilityPolicy(),
          now: () => now,
        );
        final transport = _RecordingOtpTransport();
        final policy = OtpPolicy.fromEnvironment(const {
          'OTP_VALIDITY_SECONDS': '120',
          'OTP_MAX_ATTEMPTS': '2',
          'OTP_CODE_LENGTH': '6',
          'OTP_RESEND_WINDOW_SECONDS': '10',
          'OTP_RESEND_MAX_REQUESTS': '2',
        });
        final firstService = CustomerOtpService(
          auditEvents: AuditEventStore(firstConnection),
          challenges: firstChallenges,
          transport: transport,
          policy: policy,
          codeGenerator: _SequenceCodeGenerator([
            '111111',
            '222222',
            '333333',
            '444444',
            '555555',
            '666666',
          ]),
        );
        final secondService = CustomerOtpService(
          auditEvents: AuditEventStore(secondConnection),
          challenges: secondChallenges,
          transport: transport,
          policy: policy,
          codeGenerator: _SequenceCodeGenerator(['777777']),
        );

        final first = await firstService.request(phoneNumber: _phoneNumber);
        expect(first, isNotNull);
        expect(first!.expiresAt, now.add(const Duration(seconds: 120)));
        expect(first.toString(), isNot(contains('111111')));
        expect(transport.sentCodes, contains('111111'));

        final storedDigest = await _readDigest(
          firstConnection,
          first.challengeId,
        );
        expect(storedDigest, hasLength(32));
        expect(storedDigest, isNot(utf8.encode('111111')));
        expect(
          storedDigest,
          Hmac(sha256, utf8.encode(_hmacKey))
              .convert(
                utf8.encode(
                  jsonEncode([
                    'customer-otp-v1',
                    account.accountId,
                    _phoneNumber,
                    '111111',
                  ]),
                ),
              )
              .bytes,
        );

        final second = await firstService.request(phoneNumber: _phoneNumber);
        expect(second, isNotNull);
        expect(
          await firstService.verify(
            challengeId: first.challengeId,
            code: '111111',
          ),
          isNull,
        );

        now = second!.expiresAt;
        expect(
          await firstService.verify(
            challengeId: second.challengeId,
            code: '222222',
          ),
          isNull,
        );

        now = DateTime.utc(2030, 1, 2, 3, 10);
        final limited = await firstService.request(phoneNumber: _phoneNumber);
        expect(limited, isNotNull);
        expect(
          await firstService.verify(
            challengeId: limited!.challengeId,
            code: '000000',
          ),
          isNull,
        );
        expect(
          await firstService.verify(
            challengeId: limited.challengeId,
            code: '000000',
          ),
          isNull,
        );
        expect(
          await firstService.verify(
            challengeId: limited.challengeId,
            code: '333333',
          ),
          isNull,
        );
        expect(await _readAttemptCount(firstConnection, limited.challengeId), 2);

        now = DateTime.utc(2030, 1, 2, 3, 20);
        final concurrentConsume = await firstService.request(
          phoneNumber: _phoneNumber,
        );
        expect(concurrentConsume, isNotNull);
        final consumeResults = await Future.wait([
          firstService.verify(
            challengeId: concurrentConsume!.challengeId,
            code: '444444',
          ),
          secondService.verify(
            challengeId: concurrentConsume.challengeId,
            code: '444444',
          ),
        ]);
        expect(consumeResults.where((result) => result != null), hasLength(1));
        expect(
          await firstService.verify(
            challengeId: concurrentConsume.challengeId,
            code: '444444',
          ),
          isNull,
        );

        now = DateTime.utc(2030, 1, 2, 3, 30);
        await Future.wait([
          firstService.request(phoneNumber: _phoneNumber),
          secondService.request(phoneNumber: _phoneNumber),
        ]);
        expect(await _countOpenChallenges(firstConnection, account.accountId), 1);

        final otpAuditRows = await firstConnection.execute('''
          SELECT actor_account_id, subject_account_id, operation_key, result_key
          FROM audit_events
          WHERE operation_key IN (
            'auth.customer.otp.request',
            'auth.customer.otp.verify'
          )
          ORDER BY event_id
        ''');
        expect(
          otpAuditRows.any(
            (row) =>
                row[2] == 'auth.customer.otp.request' &&
                row[3] == 'success',
          ),
          isTrue,
        );
        expect(
          otpAuditRows.any(
            (row) =>
                row[2] == 'auth.customer.otp.verify' &&
                row[3] == 'success',
          ),
          isTrue,
        );
        expect(
          otpAuditRows.any(
            (row) =>
                row[2] == 'auth.customer.otp.verify' &&
                row[3] == 'denied',
          ),
          isTrue,
        );
        expect(otpAuditRows.toString(), isNot(contains(_phoneNumber)));
        for (final code in [
          '111111',
          '222222',
          '333333',
          '444444',
          '555555',
          '666666',
          '777777',
        ]) {
          expect(otpAuditRows.toString(), isNot(contains(code)));
        }

      } finally {
        try {
          if (schemaCreated) {
            await firstConnection.execute('DROP SCHEMA "$schema" CASCADE');
          }
        } finally {
          await closePostgresConnection(firstConnection);
          if (secondConnection != null) {
            await closePostgresConnection(secondConnection);
          }
        }
      }
    },
  );

  test(
    'eligibility and resend policy fail closed and serialize concurrent requests',
    () async {
      final settings = _connectionSettings(Platform.environment);
      final firstConnection = await _connectOrFail(settings);
      Connection? secondConnection;
      final schema =
          't023_policy_${pid}_${DateTime.now().microsecondsSinceEpoch}';
      var schemaCreated = false;

      try {
        await firstConnection.execute('CREATE SCHEMA "$schema"');
        schemaCreated = true;
        await firstConnection.execute('SET search_path TO "$schema"');
        secondConnection = await _connectOrFail(settings);
        await secondConnection.execute('SET search_path TO "$schema"');
        await applyMigrations(
          connection: firstConnection,
          migrationsDirectory: Directory('lib/database/migrations'),
        );

        final accounts = AccountRepository(firstConnection);
        final eligible = await accounts.createAccount(
          roleKey: 'customer',
          status: 'test-eligible',
        );
        final ineligible = await accounts.createAccount(
          roleKey: 'customer',
          status: 'test-ineligible',
        );
        await _setOtpAccount(
          firstConnection,
          eligible.accountId,
          '+15550000011',
          'test-eligible',
        );
        await _setOtpAccount(
          firstConnection,
          ineligible.accountId,
          '+15550000012',
          'test-ineligible',
        );

        final eligibility = _testEligibilityPolicy();
        final throttlePolicy = OtpPolicy.fromEnvironment(const {
          'OTP_VALIDITY_SECONDS': '120',
          'OTP_MAX_ATTEMPTS': '3',
          'OTP_CODE_LENGTH': '6',
          'OTP_RESEND_WINDOW_SECONDS': '10',
          'OTP_RESEND_MAX_REQUESTS': '2',
        });
        var now = DateTime.utc(2030, 1, 2, 3, 4, 5);
        final start = now;
        final transport = _RecordingOtpTransport();
        final firstService = CustomerOtpService(
          auditEvents: AuditEventStore(firstConnection),
          challenges: CustomerOtpChallenges(
            connection: firstConnection,
            auditEvents: AuditEventStore(firstConnection),
            hmacKey: utf8.encode(_hmacKey),
            eligibilityPolicy: eligibility,
            now: () => now,
          ),
          transport: transport,
          policy: throttlePolicy,
          codeGenerator: _SequenceCodeGenerator([
            '111111',
            '222222',
            '333333',
            '444444',
            '555555',
            '666666',
            '888888',
          ]),
        );
        final firstReceipt = await firstService.request(
          phoneNumber: '+15550000011',
        );
        expect(firstReceipt, isNotNull);
        final serializedReceipt = jsonEncode({
          'challengeId': firstReceipt!.challengeId,
          'expiresAt': firstReceipt.expiresAt.toIso8601String(),
        });
        expect(serializedReceipt, isNot(contains('111111')));
        expect(serializedReceipt, isNot(contains('code_hmac')));
        final firstDigest = await _readDigest(
          firstConnection,
          firstReceipt.challengeId,
        );
        expect(firstDigest, hasLength(32));
        expect(firstDigest, isNot(utf8.encode('111111')));

        now = start.add(const Duration(seconds: 3));
        final secondReceipt = await firstService.request(
          phoneNumber: '+15550000011',
        );
        expect(secondReceipt, isNotNull);
        final sentBeforeLimit = transport.sentCodes.length;

        now = start.add(const Duration(seconds: 4));
        expect(
          await firstService.request(phoneNumber: '+15550000011'),
          isNull,
          reason: 'A request at the configured maximum must be rejected.',
        );
        expect(transport.sentCodes, hasLength(sentBeforeLimit));
        expect(
          await firstService.verify(
            challengeId: secondReceipt!.challengeId,
            code: '222222',
          ),
          isNotNull,
          reason: 'Rate-limit rejection must leave the prior challenge valid.',
        );

        now = start.add(const Duration(seconds: 10));
        final boundaryReceipt = await firstService.request(
          phoneNumber: '+15550000011',
        );
        expect(
          boundaryReceipt,
          isNotNull,
          reason:
              'The request exactly at the window boundary is excluded from the count.',
        );

        now = start.add(const Duration(seconds: 21));
        final afterWindowReceipt = await firstService.request(
          phoneNumber: '+15550000011',
        );
        expect(
          afterWindowReceipt,
          isNotNull,
          reason: 'A new request is allowed after prior requests leave the window.',
        );

        await _setOtpAccount(
          firstConnection,
          eligible.accountId,
          '+15550000011',
          'test-ineligible',
        );
        expect(
          await firstService.verify(
            challengeId: afterWindowReceipt!.challengeId,
            code: '555555',
          ),
          isNull,
          reason: 'Eligibility is checked again during verification.',
        );
        final sentBeforeEligibilityDenial = transport.sentCodes.length;
        expect(
          await firstService.request(phoneNumber: '+15550000011'),
          isNull,
        );
        expect(
          await firstService.request(phoneNumber: '+15550000012'),
          isNull,
        );
        expect(transport.sentCodes, hasLength(sentBeforeEligibilityDenial));

        await _setOtpAccount(
          firstConnection,
          eligible.accountId,
          '+15550000011',
          'test-eligible',
        );
        now = start.add(const Duration(seconds: 40));
        final oneRequestPolicy = OtpPolicy.fromEnvironment(const {
          'OTP_VALIDITY_SECONDS': '120',
          'OTP_MAX_ATTEMPTS': '3',
          'OTP_CODE_LENGTH': '6',
          'OTP_RESEND_WINDOW_SECONDS': '10',
          'OTP_RESEND_MAX_REQUESTS': '1',
        });
        final concurrentFirstService = CustomerOtpService(
          auditEvents: AuditEventStore(firstConnection),
          challenges: CustomerOtpChallenges(
            connection: firstConnection,
            auditEvents: AuditEventStore(firstConnection),
            hmacKey: utf8.encode(_hmacKey),
            eligibilityPolicy: eligibility,
            now: () => now,
          ),
          transport: transport,
          policy: oneRequestPolicy,
          codeGenerator: _SequenceCodeGenerator(['888888']),
        );
        final concurrentSecondService = CustomerOtpService(
          auditEvents: AuditEventStore(secondConnection),
          challenges: CustomerOtpChallenges(
            connection: secondConnection,
            auditEvents: AuditEventStore(secondConnection),
            hmacKey: utf8.encode(_hmacKey),
            eligibilityPolicy: eligibility,
            now: () => now,
          ),
          transport: transport,
          policy: oneRequestPolicy,
          codeGenerator: _SequenceCodeGenerator(['999999']),
        );
        final sentBeforeConcurrentRequests = transport.sentCodes.length;
        final concurrentResults = await Future.wait([
          concurrentFirstService.request(phoneNumber: '+15550000011'),
          concurrentSecondService.request(phoneNumber: '+15550000011'),
        ]);
        expect(
          concurrentResults.where((receipt) => receipt != null),
          hasLength(1),
        );
        expect(transport.sentCodes.length, sentBeforeConcurrentRequests + 1);
        expect(
          await _countOpenChallenges(firstConnection, eligible.accountId),
          1,
        );

        const failingCode = '135790';
        final failedTransportService = CustomerOtpService(
          auditEvents: AuditEventStore(firstConnection),
          challenges: CustomerOtpChallenges(
            connection: firstConnection,
            auditEvents: AuditEventStore(firstConnection),
            hmacKey: utf8.encode(_hmacKey),
            eligibilityPolicy: eligibility,
            now: () => now,
          ),
          transport: _ThrowingOtpTransport(failingCode),
          policy: OtpPolicy.fromEnvironment(const {
            'OTP_VALIDITY_SECONDS': '120',
            'OTP_MAX_ATTEMPTS': '3',
            'OTP_CODE_LENGTH': '6',
            'OTP_RESEND_WINDOW_SECONDS': '10',
            'OTP_RESEND_MAX_REQUESTS': '20',
          }),
          codeGenerator: _SequenceCodeGenerator([failingCode]),
        );
        Object? deliveryFailure;
        try {
          await failedTransportService.request(phoneNumber: '+15550000011');
        } catch (error) {
          deliveryFailure = error;
        }
        expect(deliveryFailure, isA<OtpDeliveryException>());
        expect(deliveryFailure.toString(), isNot(contains(failingCode)));
        final failedChallengeRows = await firstConnection.execute(
          Sql.named('''
            SELECT code_hmac, invalidated_at
            FROM customer_otp_challenges
            WHERE account_id = @account_id:int8
            ORDER BY challenge_id DESC
            LIMIT 1
          '''),
          parameters: {'account_id': eligible.accountId},
        );
        expect(failedChallengeRows, hasLength(1));
        expect(failedChallengeRows.single[0], isNot(utf8.encode(failingCode)));
        expect(failedChallengeRows.single[1], isNotNull);
      } finally {
        try {
          if (schemaCreated) {
            await firstConnection.execute('DROP SCHEMA "$schema" CASCADE');
          }
        } finally {
          await closePostgresConnection(firstConnection);
          if (secondConnection != null) {
            await closePostgresConnection(secondConnection);
          }
        }
      }
    },
  );
}

AccountEligibilityPolicy _testEligibilityPolicy() {
  return AccountEligibilityPolicy.fromEnvironment(const {
    'CUSTOMER_ELIGIBLE_STATUS_KEYS': 'test-eligible',
  });
}

Future<void> _setOtpAccount(
  Connection connection,
  int accountId,
  String phoneNumber,
  String status,
) {
  return connection.execute(
    Sql.named('''
      UPDATE accounts
      SET phone_number = @phone_number:text,
          status = @status:text
      WHERE account_id = @account_id:int8
    '''),
    parameters: {
      'phone_number': phoneNumber,
      'status': status,
      'account_id': accountId,
    },
  );
}

Future<List<int>> _readDigest(Connection connection, int challengeId) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT code_hmac
      FROM customer_otp_challenges
      WHERE challenge_id = @challenge_id:int8
    '''),
    parameters: {'challenge_id': challengeId},
  );
  expect(rows, hasLength(1));
  return List<int>.from(rows.single[0] as List);
}

Future<int> _readAttemptCount(Connection connection, int challengeId) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT attempt_count
      FROM customer_otp_challenges
      WHERE challenge_id = @challenge_id:int8
    '''),
    parameters: {'challenge_id': challengeId},
  );
  expect(rows, hasLength(1));
  return rows.single[0] as int;
}

Future<int> _countOpenChallenges(Connection connection, int accountId) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT COUNT(*)
      FROM customer_otp_challenges
      WHERE account_id = @account_id:int8
        AND consumed_at IS NULL
        AND invalidated_at IS NULL
    '''),
    parameters: {'account_id': accountId},
  );
  return rows.single[0] as int;
}

_ConnectionSettings _connectionSettings(Map<String, String> environment) {
  const requiredNames = ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD'];
  final missingNames = requiredNames.where((name) {
    final value = environment[name];
    return value == null || value.trim().isEmpty;
  });
  if (missingNames.isNotEmpty) {
    throw FormatException(
      'Missing required PostgreSQL settings: ${missingNames.join(', ')}.',
    );
  }

  final rawPort = environment['PGPORT'];
  final port = rawPort == null ? 5432 : int.tryParse(rawPort);
  if (port == null || port < 1 || port > 65535) {
    throw const FormatException('PGPORT must be an integer from 1 to 65535.');
  }

  final sslMode = switch (environment['PGSSLMODE']) {
    null || 'require' => SslMode.require,
    'disable' => SslMode.disable,
    _ => throw const FormatException('PGSSLMODE must be require or disable.'),
  };

  return _ConnectionSettings(
    host: environment['PGHOST']!.trim(),
    port: port,
    database: environment['PGDATABASE']!.trim(),
    username: environment['PGUSER']!.trim(),
    password: environment['PGPASSWORD']!,
    sslMode: sslMode,
  );
}

Future<Connection> _connectOrFail(_ConnectionSettings settings) async {
  try {
    return await openPostgresConnection(
      host: settings.host,
      port: settings.port,
      database: settings.database,
      username: settings.username,
      password: settings.password,
      sslMode: settings.sslMode,
    );
  } catch (_) {
    throw StateError('PostgreSQL connection failed; verify PG* settings.');
  }
}

class _ConnectionSettings {
  const _ConnectionSettings({
    required this.host,
    required this.port,
    required this.database,
    required this.username,
    required this.password,
    required this.sslMode,
  });

  final String host;
  final int port;
  final String database;
  final String username;
  final String password;
  final SslMode sslMode;
}

final class _SequenceCodeGenerator implements OtpCodeGenerator {
  _SequenceCodeGenerator(this._codes);

  final List<String> _codes;
  var _nextIndex = 0;

  @override
  String generate({required int length}) {
    if (_nextIndex >= _codes.length) {
      throw StateError('Test OTP code sequence was exhausted.');
    }
    final code = _codes[_nextIndex++];
    if (code.length != length) {
      throw StateError('Test OTP code has an unexpected length.');
    }
    return code;
  }
}

final class _ThrowingOtpTransport implements OtpTransport {
  const _ThrowingOtpTransport(this.fixtureCode);

  final String fixtureCode;

  @override
  Future<void> sendCode({
    required String phoneNumber,
    required String code,
  }) async {
    throw StateError('test-only failure carrying $fixtureCode');
  }
}

final class _RecordingOtpTransport implements OtpTransport {
  final List<String> sentCodes = [];
  final List<String> sentPhoneNumbers = [];

  @override
  Future<void> sendCode({
    required String phoneNumber,
    required String code,
  }) async {
    sentPhoneNumbers.add(phoneNumber);
    sentCodes.add(code);
  }
}
