import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/accounts/admin/admin_account_management_service.dart';
import 'package:delivery_marketplace_api/accounts/eligibility/account_eligibility_policy.dart';
import 'package:delivery_marketplace_api/accounts/employee_credentials_repository.dart';
import 'package:delivery_marketplace_api/approvals/database_approval_policy.dart';
import 'package:delivery_marketplace_api/approvals/sensitive_approval_service.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/auth/otp/customer_otp_challenges.dart';
import 'package:delivery_marketplace_api/auth/otp/otp_service.dart';
import 'package:delivery_marketplace_api/auth/otp_transport/otp_transport.dart';
import 'package:delivery_marketplace_api/auth/password/password_hasher.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_policy.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_policy.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_service.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/pricing/fees/delivery_fee_routes.dart';
import 'package:delivery_marketplace_api/http/pricing/fx/fx_rate_routes.dart';
import 'package:delivery_marketplace_api/http/server.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_repository.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_service.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_repository.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_service.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _staffStatus = 't042-test-staff-active';
const _customerStatus = 't042-test-customer-active';
const _otpHmacKey = 't042-test-only-otp-hmac-key-at-least-32-bytes';
const _staffRateKey = 't042-test-only-staff-rate-key-at-least-32-bytes';

void main() {
  test('delivery fee API validates region, protects lifecycle and calculates trusted quote', () async {
    final settings = _connectionSettings(Platform.environment);
    final connection = await _connectOrFail(settings);
    HttpServer? server;
    HttpClient? client;
    final schema = 't042_fee_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;

    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );
      await _insertBranch(connection, deliveryZone: 'north');

      final accounts = AccountRepository(connection);
      final requester = await accounts.createAccount(
        roleKey: 'admin',
        status: _staffStatus,
      );
      final reviewer = await accounts.createAccount(
        roleKey: 'supervisor',
        status: _staffStatus,
      );
      final customer = await accounts.createAccount(
        roleKey: 'customer',
        status: _customerStatus,
      );
      await connection.execute(
        Sql.named(
          'UPDATE accounts SET phone_number = @phone WHERE account_id = @id',
        ),
        parameters: {'phone': '+15554200001', 'id': customer.accountId},
      );

      for (final action in ['view', 'add', 'edit']) {
        await _grant(
          connection,
          requester.accountId,
          screenKey: FxRateService.screenKey,
          actionKey: action,
        );
        await _grant(
          connection,
          requester.accountId,
          screenKey: DeliveryFeeService.screenKey,
          actionKey: action,
        );
      }
      await _grant(
        connection,
        reviewer.accountId,
        screenKey: DatabaseApprovalPolicy.approvalScreenKey,
        actionKey: DatabaseApprovalPolicy.approvalActionKey,
      );

      final customerPolicy = AccountEligibilityPolicy.fromEnvironment(const {
        'CUSTOMER_ELIGIBLE_STATUS_KEYS': _customerStatus,
      });
      final employeePolicy = EmployeeAuthenticationPolicy.fromEnvironment(
        const {
          'EMPLOYEE_ELIGIBLE_STATUS_KEYS': _staffStatus,
          'STAFF_LOGIN_MAX_ATTEMPTS': '4',
          'STAFF_LOGIN_WINDOW_SECONDS': '900',
          'STAFF_LOGIN_RATE_LIMIT_KEY': _staffRateKey,
        },
      );
      final auditEvents = AuditEventStore(connection);
      final sessions = SessionService(
        connection: connection,
        auditEvents: auditEvents,
        policy: SessionPolicy.fromEnvironment(const {
          'SESSION_TTL_SECONDS': '600',
        }),
        customerEligibilityPolicy: customerPolicy,
        employeeEligibilityPolicy: employeePolicy,
      );
      final requesterSession = (await sessions.createEmployeeSession(
        accountId: requester.accountId,
      ))!;
      final reviewerSession = (await sessions.createEmployeeSession(
        accountId: reviewer.accountId,
      ))!;
      final customerSession = (await sessions.createSession(
        customer: VerifiedCustomerPhone(
          accountId: customer.accountId,
          phoneNumber: '+15554200001',
        ),
      ))!;

      final approvals = _approvalService(connection);
      final authorization = AuthorizationService(
        AuthorizationRepository(connection),
      );
      final fxService = FxRateService(
        repository: FxRateRepository(connection),
        authorization: authorization,
        approvals: approvals,
      );
      final feeService = DeliveryFeeService(
        repository: DeliveryFeeRepository(connection),
        authorization: authorization,
        approvals: approvals,
        fxRates: FxRateRepository(connection),
      );
      server = await _startServer(
        connection: connection,
        sessions: sessions,
        auditEvents: auditEvents,
        customerPolicy: customerPolicy,
        employeePolicy: employeePolicy,
        approvals: approvals,
        fxService: fxService,
        feeService: feeService,
      );
      client = HttpClient();

      final noBearer = await _send(
        client,
        server.port,
        'GET',
        '/api/admin/pricing/fees/versions',
        null,
      );
      final customerRequest = await _send(
        client,
        server.port,
        'GET',
        '/api/admin/pricing/fees/versions',
        customerSession.token,
      );
      expect(noBearer.statusCode, HttpStatus.unauthorized);
      expect(customerRequest.statusCode, HttpStatus.unauthorized);

      final fxDraft = await fxService.createDraft(
        actorAccountId: requester.accountId,
        policy: FxMoneyPolicy(
          sourceCurrency: FxCurrency.USD,
          targetCurrency: FxCurrency.LBP,
          rateNumerator: BigInt.one,
          rateDenominator: BigInt.one,
          marginNumerator: BigInt.zero,
          marginDenominator: BigInt.one,
          roundingMode: FxRoundingMode.halfUp,
        ),
        effectiveFrom: DateTime.now().toUtc().subtract(const Duration(days: 1)),
      );
      final fxPending = await fxService.requestApproval(
        actorAccountId: requester.accountId,
        versionId: fxDraft.fxRateVersionId,
      );
      final fxApprovalId = fxPending.approvalId!;
      await _insertScope(
        connection,
        reviewer.accountId,
        FxRateRepository.resourceKey,
        fxDraft.fxRateVersionId.toString(),
      );
      await approvals.review(
        reviewerAccountId: reviewer.accountId,
        approvalId: fxApprovalId,
        approve: true,
      );
      await fxService.activate(
        actorAccountId: requester.accountId,
        versionId: fxDraft.fxRateVersionId,
        approvalId: fxApprovalId,
      );

      final beforeCount = await _feeVersionCount(connection);
      final unknownRegion = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fees/versions',
        requesterSession.token,
        body: _feeDraftBody(
          fxRateVersionId: fxDraft.fxRateVersionId,
          regionKey: 'unknown-zone',
        ),
      );
      expect(unknownRegion.statusCode, HttpStatus.badRequest);
      expect(await _feeVersionCount(connection), beforeCount);

      final extraKey = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fees/versions',
        requesterSession.token,
        body: {
          ..._feeDraftBody(fxRateVersionId: fxDraft.fxRateVersionId),
          'clientPriceMinor': 1,
        },
      );
      expect(extraKey.statusCode, HttpStatus.badRequest);

      final numericEffectiveFrom = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fees/versions',
        requesterSession.token,
        body: {
          ..._feeDraftBody(fxRateVersionId: fxDraft.fxRateVersionId),
          'effectiveFrom': 42,
        },
      );
      expect(numericEffectiveFrom.statusCode, HttpStatus.badRequest);

      final numericRationalBody = _feeDraftBody(
        fxRateVersionId: fxDraft.fxRateVersionId,
      );
      final numericRationalRules = (numericRationalBody['rules'] as List)
          .cast<Map<String, Object?>>();
      numericRationalRules.first['amountMinorNumerator'] = 100;
      final numericRational = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fees/versions',
        requesterSession.token,
        body: numericRationalBody,
      );
      expect(numericRational.statusCode, HttpStatus.badRequest);

      final created = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fees/versions',
        requesterSession.token,
        body: _feeDraftBody(fxRateVersionId: fxDraft.fxRateVersionId),
      );
      expect(created.statusCode, HttpStatus.created);
      expect(created.cacheControl, 'no-store');
      final draft = created.jsonBody['version'] as Map<String, dynamic>;
      final feeId = draft['deliveryFeeVersionId'] as int;
      expect(draft['regionKey'], 'north');
      expect(draft['fxRateVersionId'], fxDraft.fxRateVersionId);
      expect(draft['state'], 'draft');
      final requesterHasFeeScope = await _hasScope(
        connection,
        requester.accountId,
        DeliveryFeeRepository.resourceKey,
        feeId.toString(),
      );
      expect(requesterHasFeeScope, isTrue);

      final pending = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fees/versions/$feeId/approval',
        requesterSession.token,
        body: const <String, Object?>{},
      );
      expect(pending.statusCode, HttpStatus.ok);
      final pendingVersion =
          pending.jsonBody['version'] as Map<String, dynamic>;
      final feeApprovalId = pendingVersion['approvalId'] as int;
      expect(pendingVersion['state'], 'pending');
      expect(await _versionState(connection, feeId), 'pending');
      final activationExtraKey = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fees/versions/$feeId/activate',
        requesterSession.token,
        body: {'approvalId': feeApprovalId, 'clientPriceMinor': 1},
      );
      expect(activationExtraKey.statusCode, HttpStatus.badRequest);
      expect(await _approvalState(connection, feeApprovalId), 'pending');
      expect(
        await _tryMutation(
          connection,
          Sql.named('''
              UPDATE delivery_fee_versions SET state = 'approved'
              WHERE delivery_fee_version_id = @versionId
            '''),
          {'versionId': feeId},
        ),
        isFalse,
      );
      expect(await _versionState(connection, feeId), 'pending');

      final selfReview = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/approvals/$feeApprovalId/review',
        requesterSession.token,
        body: const {'decision': 'approve'},
      );
      expect(selfReview.statusCode, HttpStatus.forbidden);
      final noScope = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/approvals/$feeApprovalId/review',
        reviewerSession.token,
        body: const {'decision': 'approve'},
      );
      expect(noScope.statusCode, HttpStatus.forbidden);
      expect(await _versionState(connection, feeId), 'pending');

      await _insertScope(
        connection,
        reviewer.accountId,
        DeliveryFeeRepository.resourceKey,
        feeId.toString(),
      );
      final approved = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/approvals/$feeApprovalId/review',
        reviewerSession.token,
        body: const {'decision': 'approve'},
      );
      expect(approved.statusCode, HttpStatus.ok);
      final activated = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fees/versions/$feeId/activate',
        requesterSession.token,
        body: {'approvalId': feeApprovalId},
      );
      expect(activated.statusCode, HttpStatus.ok);
      expect(activated.cacheControl, 'no-store');
      expect(
        (activated.jsonBody['version'] as Map<String, dynamic>)['state'],
        'approved',
      );
      expect(await _approvalState(connection, feeApprovalId), 'consumed');

      final quote = await feeService.calculateQuote(
        actorAccountId: requester.accountId,
        versionId: feeId,
        input: DeliveryFeeQuoteInput(
          quantitiesByUnit: {
            'km': DeliveryFeeQuantity(
              unitKey: 'km',
              numerator: BigInt.two,
              denominator: BigInt.one,
            ),
          },
          regionKey: 'north',
          occurredAtUtc: DateTime.now().toUtc(),
          optionalCustomerFeeAccepted: true,
        ),
      );
      expect(quote.currency, FxCurrency.LBP);
      expect(quote.fxRateVersionId, fxDraft.fxRateVersionId);
      expect(quote.totalMinor, 117);
      expect(quote.items.map((item) => item.component), [
        DeliveryFeeComponent.base,
        DeliveryFeeComponent.distance,
        DeliveryFeeComponent.optionalCustomer,
      ]);

      final unsupportedPublicQuote = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fees/quote',
        requesterSession.token,
        body: const {'versionId': 1, 'clientTotalMinor': 1},
      );
      expect(unsupportedPublicQuote.statusCode, HttpStatus.notFound);

      final list = await _send(
        client,
        server.port,
        'GET',
        '/api/admin/pricing/fees/versions',
        requesterSession.token,
      );
      expect(list.statusCode, HttpStatus.ok);
      expect(list.cacheControl, 'no-store');
      expect(
        (list.jsonBody['versions'] as List).cast<Map<String, dynamic>>().any(
          (version) => version['deliveryFeeVersionId'] == feeId,
        ),
        isTrue,
      );

      final rejectedDraft = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fees/versions',
        requesterSession.token,
        body: _feeDraftBody(
          fxRateVersionId: fxDraft.fxRateVersionId,
          effectiveFrom: DateTime.now().toUtc(),
        ),
      );
      expect(rejectedDraft.statusCode, HttpStatus.created);
      final rejectedId =
          ((rejectedDraft.jsonBody['version']
                  as Map<String, dynamic>)['deliveryFeeVersionId'])
              as int;
      final rejectedPending = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fees/versions/$rejectedId/approval',
        requesterSession.token,
        body: const <String, Object?>{},
      );
      expect(rejectedPending.statusCode, HttpStatus.ok);
      final rejectedApprovalId =
          ((rejectedPending.jsonBody['version']
                  as Map<String, dynamic>)['approvalId'])
              as int;
      await _insertScope(
        connection,
        reviewer.accountId,
        DeliveryFeeRepository.resourceKey,
        rejectedId.toString(),
      );
      final rejected = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/approvals/$rejectedApprovalId/review',
        reviewerSession.token,
        body: const {'decision': 'reject'},
      );
      expect(rejected.statusCode, HttpStatus.ok);
      expect(await _versionState(connection, rejectedId), 'rejected');
      expect(await _approvalState(connection, rejectedApprovalId), 'rejected');
      final rejectedActivation = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/fees/versions/$rejectedId/activate',
        requesterSession.token,
        body: {'approvalId': rejectedApprovalId},
      );
      expect(rejectedActivation.statusCode, HttpStatus.conflict);

      expect(
        await _tryMutation(
          connection,
          Sql.named('''
              UPDATE delivery_fee_versions SET currency = 'USD'
              WHERE delivery_fee_version_id = @versionId
            '''),
          {'versionId': feeId},
        ),
        isFalse,
      );
      expect(
        await _tryMutation(
          connection,
          Sql.named('''
              UPDATE delivery_fee_rules SET amount_minor_numerator = '999'
              WHERE delivery_fee_version_id = @versionId
            '''),
          {'versionId': feeId},
        ),
        isFalse,
      );
      expect(
        await _tryMutation(
          connection,
          Sql.named('''
              DELETE FROM delivery_fee_rules
              WHERE delivery_fee_version_id = @versionId
            '''),
          {'versionId': feeId},
        ),
        isFalse,
      );
      expect(
        await _tryMutation(
          connection,
          Sql.named('''
              DELETE FROM delivery_fee_versions
              WHERE delivery_fee_version_id = @versionId
            '''),
          {'versionId': feeId},
        ),
        isFalse,
      );
      expect(
        await _tryMutation(
          connection,
          Sql('TRUNCATE delivery_fee_versions'),
          const {},
        ),
        isFalse,
      );
      expect(
        await _tryMutation(
          connection,
          Sql('TRUNCATE delivery_fee_rules'),
          const {},
        ),
        isFalse,
      );
      expect(await _versionState(connection, feeId), 'approved');
    } finally {
      client?.close(force: true);
      if (server != null) await server.close(force: true);
      try {
        if (schemaCreated) {
          await connection.execute('DROP SCHEMA "$schema" CASCADE');
        }
      } finally {
        await closePostgresConnection(connection);
      }
    }
  });
}

Map<String, Object?> _feeDraftBody({
  required int fxRateVersionId,
  String regionKey = 'north',
  DateTime? effectiveFrom,
}) => {
  'fxRateVersionId': fxRateVersionId,
  'currency': 'LBP',
  'regionKey': regionKey,
  'effectiveFrom': (effectiveFrom ?? DateTime.now().toUtc()).toIso8601String(),
  'aggregationPolicy': 'additive',
  'rules': [
    _ruleJson(
      order: 1,
      component: 'base',
      kind: 'flat',
      amount: '100',
      currency: 'LBP',
      unitKey: 'delivery',
    ),
    _ruleJson(
      order: 2,
      component: 'distance',
      kind: 'perUnit',
      amount: '5',
      currency: 'LBP',
      unitKey: 'km',
    ),
    _ruleJson(
      order: 3,
      component: 'optionalCustomer',
      kind: 'flat',
      amount: '7',
      currency: 'LBP',
      unitKey: 'delivery',
    ),
  ],
};

Map<String, Object?> _ruleJson({
  required int order,
  required String component,
  required String kind,
  required String amount,
  required String currency,
  required String unitKey,
  bool enabled = true,
  String roundingMode = 'halfUp',
}) => {
  'ruleOrder': order,
  'component': component,
  'enabled': enabled,
  'kind': kind,
  'amountMinorNumerator': amount,
  'amountMinorDenominator': '1',
  'currency': currency,
  'roundingMode': roundingMode,
  'unitKey': unitKey,
  'priorityOrder': null,
  'lowerBoundNumerator': null,
  'lowerBoundDenominator': null,
  'upperBoundNumerator': null,
  'upperBoundDenominator': null,
  'includeLowerBound': null,
  'includeUpperBound': null,
  'regionKey': null,
  'windowStartUtc': null,
  'windowEndUtc': null,
  'includeWindowStart': null,
  'includeWindowEnd': null,
};

Future<void> _insertBranch(
  Connection connection, {
  required String deliveryZone,
}) async {
  final storeRows = await connection.execute(
    Sql.named('''
      INSERT INTO stores (name_en, name_ar, status, is_visible)
      VALUES (@nameEn, @nameAr, 'open', TRUE)
      RETURNING store_id
    '''),
    parameters: {'nameEn': 'Fixture Store', 'nameAr': 'متجر اختبار'},
  );
  await connection.execute(
    Sql.named('''
      INSERT INTO store_branches
        (store_id, address, latitude, longitude, phone, opening_hours,
         delivery_zone, is_visible)
      VALUES
        (@storeId, @address, 0, 0, @phone, @hours, @deliveryZone, TRUE)
    '''),
    parameters: {
      'storeId': storeRows.single[0] as int,
      'address': 'Fixture address',
      'phone': '+15554200002',
      'hours': 'fixture hours',
      'deliveryZone': deliveryZone,
    },
  );
}

Future<int> _feeVersionCount(Connection connection) async {
  final rows = await connection.execute(
    'SELECT COUNT(*) FROM delivery_fee_versions',
  );
  return rows.single[0] as int;
}

Future<String?> _versionState(Connection connection, int versionId) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT state FROM delivery_fee_versions
      WHERE delivery_fee_version_id = @versionId
    '''),
    parameters: {'versionId': versionId},
  );
  return rows.isEmpty ? null : rows.single[0] as String;
}

Future<String?> _approvalState(Connection connection, int approvalId) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT status FROM sensitive_approval_requests WHERE approval_id = @approvalId
    '''),
    parameters: {'approvalId': approvalId},
  );
  return rows.isEmpty ? null : rows.single[0] as String;
}

Future<bool> _hasScope(
  Connection connection,
  int accountId,
  String resourceKey,
  String recordKey,
) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT 1 FROM account_resource_scopes
      WHERE account_id = @accountId AND resource_key = @resourceKey
        AND record_key = @recordKey
    '''),
    parameters: {
      'accountId': accountId,
      'resourceKey': resourceKey,
      'recordKey': recordKey,
    },
  );
  return rows.isNotEmpty;
}

Future<bool> _tryMutation(
  Connection connection,
  Sql sql,
  Map<String, Object?> parameters,
) async {
  try {
    await connection.execute(sql, parameters: parameters);
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> _grant(
  Connection connection,
  int accountId, {
  required String screenKey,
  required String actionKey,
}) async {
  final roleRows = await connection.execute(
    Sql.named('SELECT role_id FROM accounts WHERE account_id = @accountId'),
    parameters: {'accountId': accountId},
  );
  final permissionRows = await connection.execute(
    Sql.named('''
      SELECT permission_id FROM permissions
      WHERE screen_key = @screenKey AND action_key = @actionKey
    '''),
    parameters: {'screenKey': screenKey, 'actionKey': actionKey},
  );
  expect(roleRows, hasLength(1));
  expect(permissionRows, hasLength(1));
  await connection.execute(
    Sql.named('''
      INSERT INTO role_permission_grants (role_id, permission_id)
      VALUES (@roleId, @permissionId)
      ON CONFLICT (role_id, permission_id) DO NOTHING
    '''),
    parameters: {
      'roleId': roleRows.single[0],
      'permissionId': permissionRows.single[0],
    },
  );
}

Future<void> _insertScope(
  Connection connection,
  int accountId,
  String resourceKey,
  String recordKey,
) => connection.execute(
  Sql.named('''
    INSERT INTO account_resource_scopes (account_id, resource_key, record_key)
    VALUES (@accountId, @resourceKey, @recordKey)
    ON CONFLICT (account_id, resource_key, record_key) DO NOTHING
  '''),
  parameters: {
    'accountId': accountId,
    'resourceKey': resourceKey,
    'recordKey': recordKey,
  },
);

SensitiveApprovalService _approvalService(Connection connection) {
  final policy = DatabaseApprovalPolicy(
    connection: connection,
    eligibleStatusKeys: const {_staffStatus},
    accountResourceKey: 't042.unused.account-resource',
    accountScreenKey: 't042.unused.accounts',
  );
  return SensitiveApprovalService(
    connection: connection,
    policy: policy,
    auditEvents: AuditEventStore(connection),
  );
}

Future<HttpServer> _startServer({
  required Connection connection,
  required SessionService sessions,
  required AuditEventStore auditEvents,
  required AccountEligibilityPolicy customerPolicy,
  required EmployeeAuthenticationPolicy employeePolicy,
  required SensitiveApprovalService approvals,
  required FxRateService fxService,
  required DeliveryFeeService feeService,
}) async {
  final authorization = AuthorizationService(
    AuthorizationRepository(connection),
  );
  final employeeCredentials = EmployeeCredentialsRepository(connection);
  final employeeAuth = EmployeeAuthenticationService(
    auditEvents: auditEvents,
    credentials: employeeCredentials,
    passwordHasher: Argon2idPasswordHasher(),
    policy: employeePolicy,
    sessions: sessions,
    clock: DateTime.now,
  );
  final adminAccounts = AdminAccountManagementService(
    connection: connection,
    auditEventStore: auditEvents,
    authorization: authorization,
    employeeCredentialsRepository: employeeCredentials,
    employeeAuthenticationPolicy: employeePolicy,
    passwordHasher: Argon2idPasswordHasher(),
    roleScreenKey: 't042.unused.roles',
    roleResourceKey: 't042.unused.role-resource',
    accountScreenKey: 't042.unused.accounts',
    accountResourceKey: 't042.unused.account-resource',
    sensitiveApprovalService: approvals,
  );
  final customerOtp = CustomerOtpService(
    auditEvents: auditEvents,
    challenges: CustomerOtpChallenges(
      connection: connection,
      auditEvents: auditEvents,
      hmacKey: utf8.encode(_otpHmacKey),
      eligibilityPolicy: customerPolicy,
      now: DateTime.now,
    ),
    transport: _NoopOtpTransport(),
    policy: OtpPolicy.fromEnvironment(const {
      'OTP_VALIDITY_SECONDS': '120',
      'OTP_MAX_ATTEMPTS': '3',
      'OTP_CODE_LENGTH': '6',
      'OTP_RESEND_WINDOW_SECONDS': '600',
      'OTP_RESEND_MAX_REQUESTS': '5',
    }),
    codeGenerator: _FixedOtpCodeGenerator(),
  );
  return startApiServer(
    customerOtpService: customerOtp,
    sessionService: sessions,
    employeeAuthenticationService: employeeAuth,
    adminAccountManagementService: adminAccounts,
    sensitiveApprovalService: approvals,
    fxRateRoutes: FxRateRoutes(fxService),
    deliveryFeeRoutes: DeliveryFeeRoutes(feeService),
    allowInsecureHttpForTests: true,
    address: InternetAddress.loopbackIPv4,
    port: 0,
  );
}

_ConnectionSettings _connectionSettings(Map<String, String> environment) {
  const requiredNames = ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD'];
  final missing = requiredNames.where((name) {
    final value = environment[name];
    return value == null || value.trim().isEmpty;
  });
  if (missing.isNotEmpty) {
    throw FormatException(
      'Missing required PostgreSQL settings: ${missing.join(', ')}.',
    );
  }
  final port = int.tryParse(environment['PGPORT'] ?? '5432');
  if (port == null || port < 1 || port > 65535) {
    throw const FormatException('PGPORT is invalid.');
  }
  final sslMode = switch (environment['PGSSLMODE']) {
    null || 'require' => SslMode.require,
    'disable' => SslMode.disable,
    _ => throw const FormatException('PGSSLMODE is invalid.'),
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

Future<_HttpResult> _send(
  HttpClient client,
  int port,
  String method,
  String path,
  String? token, {
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(
    method,
    Uri.parse('http://127.0.0.1:$port$path'),
  );
  if (token != null) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  }
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close();
  final responseText = await utf8.decoder.bind(response).join();
  final decoded = responseText.isEmpty ? null : jsonDecode(responseText);
  return _HttpResult(
    response.statusCode,
    responseText,
    decoded is Map<String, dynamic> ? decoded : const <String, dynamic>{},
    response.headers.value(HttpHeaders.cacheControlHeader),
  );
}

final class _ConnectionSettings {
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

final class _HttpResult {
  const _HttpResult(
    this.statusCode,
    this.body,
    this.jsonBody,
    this.cacheControl,
  );

  final int statusCode;
  final String body;
  final Map<String, dynamic> jsonBody;
  final String? cacheControl;
}

final class _NoopOtpTransport implements OtpTransport {
  @override
  Future<void> sendCode({
    required String phoneNumber,
    required String code,
  }) async {}
}

final class _FixedOtpCodeGenerator implements OtpCodeGenerator {
  @override
  String generate({required int length}) => List.filled(length, '1').join();
}
