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
import 'package:delivery_marketplace_api/http/pricing/agreements/merchant_agreement_routes.dart';
import 'package:delivery_marketplace_api/http/server.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_repository.dart';
import 'package:delivery_marketplace_api/pricing/merchant_agreements/merchant_agreement_models.dart';
import 'package:delivery_marketplace_api/pricing/merchant_agreements/merchant_agreement_repository.dart';
import 'package:delivery_marketplace_api/pricing/merchant_agreements/merchant_agreement_service.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _staffStatus = 't043-test-staff-active';
const _customerStatus = 't043-test-customer-active';
const _otpHmacKey = 't043-test-only-otp-hmac-key-at-least-32-bytes';
const _staffRateKey = 't043-test-only-staff-rate-key-at-least-32-bytes';

void main() {
  test('merchant agreement DB approval, branch, subscription, and reference lifecycle', () async {
    final settings = _connectionSettings(Platform.environment);
    final connection = await _connect(settings);
    final schema =
        't043_agreement_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;
    HttpServer? server;
    HttpClient? client;
    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );

      final storeA = await _insertStore(connection, 'T043 Store A');
      final storeB = await _insertStore(connection, 'T043 Store B');
      final branchA1 = await _insertBranch(connection, storeA, '+15554300001');
      final branchA2 = await _insertBranch(connection, storeA, '+15554300002');
      final branchB1 = await _insertBranch(connection, storeB, '+15554300003');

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
          'UPDATE accounts SET phone_number=@phone WHERE account_id=@id',
        ),
        parameters: {'phone': '+15554300004', 'id': customer.accountId},
      );
      for (final action in ['view', 'add', 'edit']) {
        await _grant(connection, requester.accountId, action);
      }
      await _grantApproval(connection, reviewer.accountId);

      final approvals = SensitiveApprovalService(
        connection: connection,
        policy: DatabaseApprovalPolicy(
          connection: connection,
          eligibleStatusKeys: const {_staffStatus},
          accountResourceKey: 't043.unused.account-resource',
          accountScreenKey: 't043.unused.accounts',
        ),
        auditEvents: AuditEventStore(connection),
      );
      final repository = MerchantAgreementRepository(connection);
      final auditEvents = AuditEventStore(connection);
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
      final sessions = SessionService(
        connection: connection,
        auditEvents: auditEvents,
        policy: SessionPolicy.fromEnvironment(const {
          'SESSION_TTL_SECONDS': '600',
        }),
        customerEligibilityPolicy: customerPolicy,
        employeeEligibilityPolicy: employeePolicy,
      );
      final employeeSession = (await sessions.createEmployeeSession(
        accountId: requester.accountId,
      ))!;
      final customerSession = (await sessions.createSession(
        customer: VerifiedCustomerPhone(
          accountId: customer.accountId,
          phoneNumber: '+15554300004',
        ),
      ))!;
      final service = MerchantAgreementService(
        repository: repository,
        authorization: AuthorizationService(
          AuthorizationRepository(connection),
        ),
        approvals: approvals,
        fxRates: FxRateRepository(connection),
      );
      final from = DateTime.utc(2026, 12, 22);
      server = await _startApi(
        connection: connection,
        sessions: sessions,
        auditEvents: auditEvents,
        customerPolicy: customerPolicy,
        employeePolicy: employeePolicy,
        approvals: approvals,
        agreementService: service,
      );
      client = HttpClient();
      expect(
        (await _send(
          client,
          server.port,
          'GET',
          '/api/admin/pricing/merchant-agreements/versions',
          null,
        )).statusCode,
        HttpStatus.unauthorized,
      );
      expect(
        (await _send(
          client,
          server.port,
          'GET',
          '/api/admin/pricing/merchant-agreements/versions',
          customerSession.token,
        )).statusCode,
        HttpStatus.unauthorized,
      );
      final strictBody = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/merchant-agreements/versions',
        employeeSession.token,
        body: {
          'storeId': storeA,
          'branchId': null,
          'scope': 'store',
          'kind': 'fixedPerOrder',
          'amountNumerator': '1',
          'amountDenominator': '1',
          'currency': 'USD',
          'roundingMode': 'halfEven',
          'fxRateVersionId': null,
          'priority': null,
          'selectionPolicy': 'lowestPriorityWins',
          'invoiceBasisKey': null,
          'effectiveFromUtc': from.toIso8601String(),
          'includeEffectiveFrom': true,
          'effectiveUntilUtc': null,
          'includeEffectiveUntil': null,
          'untrustedAmount': 99,
        },
      );
      expect(strictBody.statusCode, HttpStatus.badRequest);
      final exactBody = <String, Object?>{
        'storeId': storeA,
        'branchId': null,
        'scope': 'store',
        'kind': 'fixedPerOrder',
        'amountNumerator': '9223372036854775807',
        'amountDenominator': '1',
        'currency': 'USD',
        'roundingMode': 'halfEven',
        'fxRateVersionId': null,
        'priority': null,
        'selectionPolicy': 'lowestPriorityWins',
        'invoiceBasisKey': null,
        'effectiveFromUtc': from.toIso8601String(),
        'includeEffectiveFrom': true,
        'effectiveUntilUtc': null,
        'includeEffectiveUntil': null,
      };
      final numericBigInt = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/merchant-agreements/versions',
        employeeSession.token,
        body: {...exactBody, 'amountNumerator': 9223372036854775807},
      );
      expect(numericBigInt.statusCode, HttpStatus.badRequest);
      final timestampWithoutOffset = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/merchant-agreements/versions',
        employeeSession.token,
        body: {...exactBody, 'effectiveFromUtc': '2026-12-22T00:00:00'},
      );
      expect(timestampWithoutOffset.statusCode, HttpStatus.badRequest);
      final exactCreate = await _send(
        client,
        server.port,
        'POST',
        '/api/admin/pricing/merchant-agreements/versions',
        employeeSession.token,
        body: exactBody,
      );
      expect(exactCreate.statusCode, HttpStatus.created);
      expect(exactCreate.cacheControl, 'no-store');
      expect(
        ((exactCreate.jsonBody['version'] as Map)['amountNumerator']),
        '9223372036854775807',
      );
      final listResponse = await _send(
        client,
        server.port,
        'GET',
        '/api/admin/pricing/merchant-agreements/versions',
        employeeSession.token,
      );
      expect(listResponse.statusCode, HttpStatus.ok);
      expect(listResponse.cacheControl, 'no-store');
      final wrongBranch = await _capture(
        () => service.createDraft(
          actorAccountId: requester.accountId,
          storeId: storeA,
          scope: MerchantAgreementScope.branch,
          branchId: branchB1,
          kind: MerchantAgreementKind.fixedPerOrder,
          amountNumerator: BigInt.from(250),
          amountDenominator: BigInt.one,
          currency: FxCurrency.USD,
          roundingMode: FxRoundingMode.halfEven,
          fxRateVersionId: null,
          priority: null,
          selectionPolicy: MerchantAgreementSelectionPolicy.lowestPriorityWins,
          invoiceBasisKey: null,
          effectiveFromUtc: from,
          includeEffectiveFrom: true,
          effectiveUntilUtc: null,
          includeEffectiveUntil: null,
        ),
      );
      expect(wrongBranch, isA<MerchantAgreementValidationException>());

      final noPermission = await _capture(
        () => service.list(actorAccountId: customer.accountId),
      );
      expect(noPermission, isA<MerchantAgreementAuthorizationException>());
      final first = await service.createDraft(
        actorAccountId: requester.accountId,
        storeId: storeA,
        scope: MerchantAgreementScope.branch,
        branchId: branchA1,
        kind: MerchantAgreementKind.fixedPerOrder,
        amountNumerator: BigInt.from(250),
        amountDenominator: BigInt.one,
        currency: FxCurrency.USD,
        roundingMode: FxRoundingMode.halfEven,
        fxRateVersionId: null,
        priority: null,
        selectionPolicy: MerchantAgreementSelectionPolicy.lowestPriorityWins,
        invoiceBasisKey: null,
        effectiveFromUtc: from,
        includeEffectiveFrom: true,
        effectiveUntilUtc: null,
        includeEffectiveUntil: null,
      );
      expect(first.scope, MerchantAgreementScope.branch);
      expect(first.branchId, branchA1);
      expect(first.state, MerchantAgreementState.draft);
      expect(
        await _hasScope(
          connection,
          requester.accountId,
          MerchantAgreementRepository.resourceKey,
          first.agreementVersionId,
        ),
        isTrue,
      );

      final noRecordScope = await _capture(
        () => service.get(
          actorAccountId: customer.accountId,
          versionId: first.agreementVersionId,
        ),
      );
      expect(noRecordScope, isA<MerchantAgreementAuthorizationException>());
      final pending = await service.requestApproval(
        actorAccountId: requester.accountId,
        versionId: first.agreementVersionId,
      );
      expect(pending.state, MerchantAgreementState.pending);
      expect(
        await _capture(
          () => approvals.review(
            reviewerAccountId: requester.accountId,
            approvalId: pending.approvalId!,
            approve: true,
          ),
        ),
        isA<ApprovalAuthorizationException>(),
      );
      expect(
        await _capture(
          () => approvals.review(
            reviewerAccountId: reviewer.accountId,
            approvalId: pending.approvalId!,
            approve: true,
          ),
        ),
        isA<ApprovalAuthorizationException>(),
      );
      await _insertScope(
        connection,
        reviewer.accountId,
        MerchantAgreementRepository.resourceKey,
        first.agreementVersionId,
      );
      await approvals.review(
        reviewerAccountId: reviewer.accountId,
        approvalId: pending.approvalId!,
        approve: true,
      );
      final active = await service.activate(
        actorAccountId: requester.accountId,
        versionId: first.agreementVersionId,
        approvalId: pending.approvalId!,
      );
      expect(active.state, MerchantAgreementState.approved);

      final overlapping = await service.createDraft(
        actorAccountId: requester.accountId,
        storeId: storeA,
        scope: MerchantAgreementScope.branch,
        branchId: branchA1,
        kind: MerchantAgreementKind.fixedPerOrder,
        amountNumerator: BigInt.from(300),
        amountDenominator: BigInt.one,
        currency: FxCurrency.USD,
        roundingMode: FxRoundingMode.halfEven,
        fxRateVersionId: null,
        priority: null,
        selectionPolicy: MerchantAgreementSelectionPolicy.lowestPriorityWins,
        invoiceBasisKey: null,
        effectiveFromUtc: from.add(const Duration(days: 1)),
        includeEffectiveFrom: true,
        effectiveUntilUtc: null,
        includeEffectiveUntil: null,
      );
      final overlappingPending = await service.requestApproval(
        actorAccountId: requester.accountId,
        versionId: overlapping.agreementVersionId,
      );
      await _insertScope(
        connection,
        reviewer.accountId,
        MerchantAgreementRepository.resourceKey,
        overlapping.agreementVersionId,
      );
      await approvals.review(
        reviewerAccountId: reviewer.accountId,
        approvalId: overlappingPending.approvalId!,
        approve: true,
      );
      expect(
        await _capture(
          () => service.activate(
            actorAccountId: requester.accountId,
            versionId: overlapping.agreementVersionId,
            approvalId: overlappingPending.approvalId!,
          ),
        ),
        isA<MerchantAgreementConflictException>(),
      );
      expect(
        await _agreementState(connection, overlapping.agreementVersionId),
        'pending',
      );
      expect(
        await _approvalState(connection, overlappingPending.approvalId!),
        'approved',
      );

      final rejectedDraft = await service.createDraft(
        actorAccountId: requester.accountId,
        storeId: storeA,
        scope: MerchantAgreementScope.branch,
        branchId: branchA2,
        kind: MerchantAgreementKind.fixedPerOrder,
        amountNumerator: BigInt.from(42),
        amountDenominator: BigInt.one,
        currency: FxCurrency.USD,
        roundingMode: FxRoundingMode.halfEven,
        fxRateVersionId: null,
        priority: null,
        selectionPolicy: MerchantAgreementSelectionPolicy.lowestPriorityWins,
        invoiceBasisKey: null,
        effectiveFromUtc: from,
        includeEffectiveFrom: true,
        effectiveUntilUtc: null,
        includeEffectiveUntil: null,
      );
      final rejectedPending = await service.requestApproval(
        actorAccountId: requester.accountId,
        versionId: rejectedDraft.agreementVersionId,
      );
      await _insertScope(
        connection,
        reviewer.accountId,
        MerchantAgreementRepository.resourceKey,
        rejectedDraft.agreementVersionId,
      );
      await approvals.review(
        reviewerAccountId: reviewer.accountId,
        approvalId: rejectedPending.approvalId!,
        approve: false,
      );
      expect(
        await _agreementState(connection, rejectedDraft.agreementVersionId),
        'rejected',
      );
      expect(
        await _approvalState(connection, rejectedPending.approvalId!),
        'rejected',
      );

      final result = await service.calculateReference(
        storeId: storeA,
        branchId: branchA1,
        occurredAtUtc: from,
        invoiceMinor: BigInt.from(12345),
        invoiceCurrency: FxCurrency.USD,
        invoiceBasisKey: null,
      );
      expect(result.agreementVersionId, first.agreementVersionId);
      expect(result.scope, MerchantAgreementScope.branch);
      expect(result.resultMinor, BigInt.from(250));
      expect(result.agreementCurrency, FxCurrency.USD);
      expect(result.appliedFxRateVersionId, isNull);
      expect(await _hasTable(connection, 'ledger_entries'), isFalse);

      expect(
        await _capture(
          () => service.calculateReference(
            storeId: storeA,
            branchId: branchA2,
            occurredAtUtc: from,
            invoiceMinor: BigInt.from(12345),
            invoiceCurrency: FxCurrency.USD,
            invoiceBasisKey: null,
          ),
        ),
        isA<MerchantAgreementCalculationException>(),
      );
      expect(
        await _capture(
          () => service.calculateReference(
            storeId: storeA,
            branchId: branchB1,
            occurredAtUtc: from,
            invoiceMinor: BigInt.from(1),
            invoiceCurrency: FxCurrency.USD,
            invoiceBasisKey: null,
          ),
        ),
        isA<MerchantAgreementCalculationException>(),
      );

      final subscription = await service.createSubscriptionDraft(
        actorAccountId: requester.accountId,
        storeId: storeA,
        status: MerchantSubscriptionStatus.active,
        feeMinor: BigInt.parse('9223372036854775807'),
        feeCurrency: FxCurrency.LBP,
        effectiveFromUtc: from,
        includeEffectiveFrom: true,
        effectiveUntilUtc: null,
        includeEffectiveUntil: null,
      );
      expect(subscription.feeMinor, BigInt.parse('9223372036854775807'));
      expect(subscription.feeCurrency, FxCurrency.LBP);
      expect(
        await _hasScope(
          connection,
          requester.accountId,
          MerchantAgreementRepository.subscriptionResourceKey,
          subscription.subscriptionVersionId,
        ),
        isTrue,
      );
      final inactive = await service.createSubscriptionDraft(
        actorAccountId: requester.accountId,
        storeId: storeB,
        status: MerchantSubscriptionStatus.inactive,
        feeMinor: null,
        feeCurrency: null,
        effectiveFromUtc: from,
        includeEffectiveFrom: true,
        effectiveUntilUtc: null,
        includeEffectiveUntil: null,
      );
      expect(inactive.feeMinor, isNull);
      expect(inactive.feeCurrency, isNull);
      final subscriptionPending = await service.requestSubscriptionApproval(
        actorAccountId: requester.accountId,
        versionId: subscription.subscriptionVersionId,
      );
      await _insertScope(
        connection,
        reviewer.accountId,
        MerchantAgreementRepository.subscriptionResourceKey,
        subscription.subscriptionVersionId,
      );
      await approvals.review(
        reviewerAccountId: reviewer.accountId,
        approvalId: subscriptionPending.approvalId!,
        approve: true,
      );
      final activeSubscription = await service.activateSubscription(
        actorAccountId: requester.accountId,
        versionId: subscription.subscriptionVersionId,
        approvalId: subscriptionPending.approvalId!,
      );
      expect(activeSubscription.state, MerchantAgreementState.approved);
      expect(activeSubscription.status, MerchantSubscriptionStatus.active);
      final overlappingSubscription = await service.createSubscriptionDraft(
        actorAccountId: requester.accountId,
        storeId: storeA,
        status: MerchantSubscriptionStatus.active,
        feeMinor: BigInt.from(99),
        feeCurrency: FxCurrency.USD,
        effectiveFromUtc: from.add(const Duration(days: 1)),
        includeEffectiveFrom: true,
        effectiveUntilUtc: null,
        includeEffectiveUntil: null,
      );
      final overlappingSubscriptionPending = await service
          .requestSubscriptionApproval(
            actorAccountId: requester.accountId,
            versionId: overlappingSubscription.subscriptionVersionId,
          );
      await _insertScope(
        connection,
        reviewer.accountId,
        MerchantAgreementRepository.subscriptionResourceKey,
        overlappingSubscription.subscriptionVersionId,
      );
      await approvals.review(
        reviewerAccountId: reviewer.accountId,
        approvalId: overlappingSubscriptionPending.approvalId!,
        approve: true,
      );
      expect(
        await _capture(
          () => service.activateSubscription(
            actorAccountId: requester.accountId,
            versionId: overlappingSubscription.subscriptionVersionId,
            approvalId: overlappingSubscriptionPending.approvalId!,
          ),
        ),
        isA<MerchantAgreementConflictException>(),
      );
      expect(
        await _subscriptionState(
          connection,
          overlappingSubscription.subscriptionVersionId,
        ),
        'pending',
      );
      expect(
        await _approvalState(
          connection,
          overlappingSubscriptionPending.approvalId!,
        ),
        'approved',
      );
      final inactivePending = await service.requestSubscriptionApproval(
        actorAccountId: requester.accountId,
        versionId: inactive.subscriptionVersionId,
      );
      await _insertScope(
        connection,
        reviewer.accountId,
        MerchantAgreementRepository.subscriptionResourceKey,
        inactive.subscriptionVersionId,
      );
      await approvals.review(
        reviewerAccountId: reviewer.accountId,
        approvalId: inactivePending.approvalId!,
        approve: false,
      );
      expect(
        await _subscriptionState(connection, inactive.subscriptionVersionId),
        'rejected',
      );
      expect(
        await _approvalState(connection, inactivePending.approvalId!),
        'rejected',
      );
      expect(
        await _tryMutation(
          connection,
          "UPDATE merchant_agreement_versions SET amount_numerator = '999' WHERE agreement_version_id = ${first.agreementVersionId}",
        ),
        isFalse,
      );
      expect(
        await _tryMutation(
          connection,
          "UPDATE merchant_subscription_versions SET fee_minor = '1' WHERE subscription_version_id = ${subscription.subscriptionVersionId}",
        ),
        isFalse,
      );
      expect(
        await _tryMutation(connection, 'TRUNCATE merchant_agreement_versions'),
        isFalse,
      );
    } finally {
      client?.close(force: true);
      await server?.close(force: true);
      await connection.close();
      if (schemaCreated) {
        final cleanup = await _connect(settings);
        try {
          await cleanup.execute('DROP SCHEMA "$schema" CASCADE');
        } finally {
          await cleanup.close();
        }
      }
    }
  });
}

class _Settings {
  const _Settings(
    this.host,
    this.port,
    this.database,
    this.username,
    this.password,
  );
  final String host;
  final int port;
  final String database;
  final String username;
  final String password;
}

_Settings _connectionSettings(Map<String, String> env) {
  const keys = ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD'];
  final missing = keys.where((key) => (env[key] ?? '').trim().isEmpty);
  if (missing.isNotEmpty)
    throw FormatException('Missing PostgreSQL settings: ${missing.join(', ')}');
  return _Settings(
    env['PGHOST']!,
    int.tryParse(env['PGPORT'] ?? '5432') ?? 5432,
    env['PGDATABASE']!,
    env['PGUSER']!,
    env['PGPASSWORD']!,
  );
}

Future<Connection> _connect(_Settings s) => openPostgresConnection(
  host: s.host,
  port: s.port,
  database: s.database,
  username: s.username,
  password: s.password,
  sslMode: SslMode.disable,
);

Future<int> _insertStore(Connection c, String name) async {
  final rows = await c.execute(
    Sql.named('''INSERT INTO stores
    (name_en, name_ar, status, is_visible) VALUES (@name, @name, 'open', TRUE)
    RETURNING store_id'''),
    parameters: {'name': name},
  );
  return rows.single[0] as int;
}

Future<int> _insertBranch(Connection c, int storeId, String phone) async {
  final rows = await c.execute(
    Sql.named('''INSERT INTO store_branches
    (store_id, address, latitude, longitude, phone, opening_hours, delivery_zone, is_visible)
    VALUES (@storeId, 'Fixture address', 0, 0, @phone, 'Fixture hours', 'north', TRUE)
    RETURNING branch_id'''),
    parameters: {'storeId': storeId, 'phone': phone},
  );
  return rows.single[0] as int;
}

Future<void> _grant(Connection c, int accountId, String action) async {
  final rows = await c.execute(
    Sql.named(
      '''SELECT a.role_id, p.permission_id
    FROM accounts a CROSS JOIN permissions p
    WHERE a.account_id=@accountId AND p.screen_key=@screen AND p.action_key=@action''',
    ),
    parameters: {
      'accountId': accountId,
      'screen': MerchantAgreementService.screenKey,
      'action': action,
    },
  );
  expect(rows, hasLength(1));
  await c.execute(
    Sql.named('''INSERT INTO role_permission_grants (role_id, permission_id)
    VALUES (@roleId,@permissionId) ON CONFLICT DO NOTHING'''),
    parameters: {'roleId': rows.single[0], 'permissionId': rows.single[1]},
  );
}

Future<void> _grantApproval(Connection c, int accountId) async {
  final rows = await c.execute(
    Sql.named(
      '''SELECT a.role_id, p.permission_id
    FROM accounts a CROSS JOIN permissions p
    WHERE a.account_id=@accountId AND p.screen_key=@screen AND p.action_key=@action''',
    ),
    parameters: {
      'accountId': accountId,
      'screen': DatabaseApprovalPolicy.approvalScreenKey,
      'action': DatabaseApprovalPolicy.approvalActionKey,
    },
  );
  expect(rows, hasLength(1));
  await c.execute(
    Sql.named('''INSERT INTO role_permission_grants (role_id, permission_id)
    VALUES (@roleId,@permissionId) ON CONFLICT DO NOTHING'''),
    parameters: {'roleId': rows.single[0], 'permissionId': rows.single[1]},
  );
}

Future<void> _insertScope(
  Connection c,
  int accountId,
  String resource,
  int versionId,
) => c.execute(
  Sql.named('''INSERT INTO account_resource_scopes (account_id, resource_key, record_key)
      VALUES (@account, @resource, @record) ON CONFLICT DO NOTHING'''),
  parameters: {
    'account': accountId,
    'resource': resource,
    'record': versionId.toString(),
  },
);

Future<bool> _hasScope(
  Connection c,
  int accountId,
  String resource,
  int id,
) async {
  final rows = await c.execute(
    Sql.named(
      '''SELECT 1 FROM account_resource_scopes
    WHERE account_id=@account AND resource_key=@resource AND record_key=@record''',
    ),
    parameters: {
      'account': accountId,
      'resource': resource,
      'record': id.toString(),
    },
  );
  return rows.isNotEmpty;
}

Future<bool> _hasTable(Connection c, String table) async {
  final rows = await c.execute(
    Sql.named('''SELECT 1 FROM information_schema.tables
    WHERE table_schema=current_schema() AND table_name=@table'''),
    parameters: {'table': table},
  );
  return rows.isNotEmpty;
}

Future<String?> _agreementState(Connection c, int id) async {
  final rows = await c.execute(
    Sql.named('''SELECT state FROM merchant_agreement_versions
    WHERE agreement_version_id=@id'''),
    parameters: {'id': id},
  );
  return rows.isEmpty ? null : rows.single[0] as String;
}

Future<String?> _subscriptionState(Connection c, int id) async {
  final rows = await c.execute(
    Sql.named('''SELECT state FROM merchant_subscription_versions
    WHERE subscription_version_id=@id'''),
    parameters: {'id': id},
  );
  return rows.isEmpty ? null : rows.single[0] as String;
}

Future<String?> _approvalState(Connection c, int id) async {
  final rows = await c.execute(
    Sql.named('''SELECT status FROM sensitive_approval_requests
    WHERE approval_id=@id'''),
    parameters: {'id': id},
  );
  return rows.isEmpty ? null : rows.single[0] as String;
}

Future<bool> _tryMutation(Connection c, String sql) async {
  try {
    await c.execute(sql);
    return true;
  } catch (_) {
    return false;
  }
}

Future<HttpServer> _startApi({
  required Connection connection,
  required SessionService sessions,
  required AuditEventStore auditEvents,
  required AccountEligibilityPolicy customerPolicy,
  required EmployeeAuthenticationPolicy employeePolicy,
  required SensitiveApprovalService approvals,
  required MerchantAgreementService agreementService,
}) async {
  final authorization = AuthorizationService(
    AuthorizationRepository(connection),
  );
  final credentials = EmployeeCredentialsRepository(connection);
  final employeeAuth = EmployeeAuthenticationService(
    auditEvents: auditEvents,
    credentials: credentials,
    passwordHasher: Argon2idPasswordHasher(),
    policy: employeePolicy,
    sessions: sessions,
    clock: DateTime.now,
  );
  final adminAccounts = AdminAccountManagementService(
    connection: connection,
    auditEventStore: auditEvents,
    authorization: authorization,
    employeeCredentialsRepository: credentials,
    employeeAuthenticationPolicy: employeePolicy,
    passwordHasher: Argon2idPasswordHasher(),
    roleScreenKey: 't043.unused.roles',
    roleResourceKey: 't043.unused.role-resource',
    accountScreenKey: 't043.unused.accounts',
    accountResourceKey: 't043.unused.account-resource',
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
    merchantAgreementRoutes: MerchantAgreementRoutes(agreementService),
    allowInsecureHttpForTests: true,
    address: InternetAddress.loopbackIPv4,
    port: 0,
  );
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
  final bodyText = await utf8.decoder.bind(response).join();
  final decoded = bodyText.isEmpty ? null : jsonDecode(bodyText);
  return _HttpResult(
    response.statusCode,
    decoded is Map<String, dynamic> ? decoded : const <String, dynamic>{},
    response.headers.value(HttpHeaders.cacheControlHeader),
  );
}

final class _HttpResult {
  const _HttpResult(this.statusCode, this.jsonBody, this.cacheControl);
  final int statusCode;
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

Future<Object?> _capture(Future<void> Function() action) async {
  try {
    await action();
    return null;
  } catch (error) {
    return error;
  }
}
