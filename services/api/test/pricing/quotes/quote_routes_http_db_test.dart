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
import 'package:delivery_marketplace_api/http/pricing/quotes/quote_routes.dart';
import 'package:delivery_marketplace_api/http/server.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_models.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_repository.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_service.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/evaluation/promotion_evaluator_models.dart';
import 'package:delivery_marketplace_api/promotions/funding/promotion_funding_attributor.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _customerStatus = 't048-route-customer-active';
const _staffStatus = 't048-route-staff-active';
const _otpKey = 'fixture-t048-route-otp-key-at-least-32-bytes';
const _rateKey = 'fixture-t048-route-staff-rate-key-at-least-32-bytes';

void main() {
  test('quote HTTP routes enforce customer ownership and strict server pricing input', () async {
    final connection = await _connect(Platform.environment);
    final schema =
        't048_quote_http_${pid}_${DateTime.now().microsecondsSinceEpoch}';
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

      final accounts = AccountRepository(connection);
      final customer = await accounts.createAccount(
        roleKey: 'customer',
        status: _customerStatus,
      );
      final otherCustomer = await accounts.createAccount(
        roleKey: 'customer',
        status: _customerStatus,
      );
      final employee = await accounts.createAccount(
        roleKey: 'admin',
        status: _staffStatus,
      );
      for (final entry in [
        (customer.accountId, '+15550104801'),
        (otherCustomer.accountId, '+15550104802'),
      ]) {
        await connection.execute(
          Sql.named(
            'UPDATE accounts SET phone_number=@phone WHERE account_id=@id',
          ),
          parameters: {'id': entry.$1, 'phone': entry.$2},
        );
      }

      final auditEvents = AuditEventStore(connection);
      final customerPolicy = AccountEligibilityPolicy(
        eligibleStatusKeys: const {_customerStatus},
      );
      final employeePolicy = EmployeeAuthenticationPolicy(
        eligibleStatusKeys: const {_staffStatus},
        maxAttempts: 4,
        window: const Duration(minutes: 15),
        rateLimitKey: utf8.encode(_rateKey),
      );
      final sessions = SessionService(
        connection: connection,
        auditEvents: auditEvents,
        policy: const SessionPolicy(ttl: Duration(minutes: 10)),
        customerEligibilityPolicy: customerPolicy,
        employeeEligibilityPolicy: employeePolicy,
      );
      final customerSession = (await sessions.createSession(
        customer: VerifiedCustomerPhone(
          accountId: customer.accountId,
          phoneNumber: '+15550104801',
        ),
      ))!;
      final otherCustomerSession = (await sessions.createSession(
        customer: VerifiedCustomerPhone(
          accountId: otherCustomer.accountId,
          phoneNumber: '+15550104802',
        ),
      ))!;
      final employeeSession = (await sessions.createEmployeeSession(
        accountId: employee.accountId,
      ))!;

      final authorization = AuthorizationService(
        AuthorizationRepository(connection),
      );
      final approvals = SensitiveApprovalService(
        connection: connection,
        policy: DatabaseApprovalPolicy(
          connection: connection,
          eligibleStatusKeys: const {_staffStatus},
          accountScreenKey: 'fixture-unused.accounts',
          accountResourceKey: 'fixture-unused.account-resource',
        ),
        auditEvents: auditEvents,
      );
      final credentials = EmployeeCredentialsRepository(connection);
      final adminAccounts = AdminAccountManagementService(
        connection: connection,
        auditEventStore: auditEvents,
        authorization: authorization,
        employeeCredentialsRepository: credentials,
        employeeAuthenticationPolicy: employeePolicy,
        passwordHasher: Argon2idPasswordHasher(),
        roleScreenKey: 'fixture-unused.roles',
        roleResourceKey: 'fixture-unused.role-resource',
        accountScreenKey: 'fixture-unused.accounts',
        accountResourceKey: 'fixture-unused.account-resource',
        sensitiveApprovalService: approvals,
      );
      final employeeAuthentication = EmployeeAuthenticationService(
        auditEvents: auditEvents,
        credentials: credentials,
        passwordHasher: Argon2idPasswordHasher(),
        policy: employeePolicy,
        sessions: sessions,
        clock: DateTime.now,
      );
      final otp = CustomerOtpService(
        auditEvents: auditEvents,
        challenges: CustomerOtpChallenges(
          connection: connection,
          auditEvents: auditEvents,
          hmacKey: utf8.encode(_otpKey),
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
      final sourceProvider = _HttpSourceProvider();
      final quoteService = QuoteService(
        repository: QuoteRepository(connection),
        contextProvider: _HttpContextProvider(),
        sourceProvider: sourceProvider,
        pointsBalanceProvider: _HttpPointsBalanceProvider(),
      );
      server = await startApiServer(
        customerOtpService: otp,
        sessionService: sessions,
        employeeAuthenticationService: employeeAuthentication,
        adminAccountManagementService: adminAccounts,
        sensitiveApprovalService: approvals,
        quoteRoutes: QuoteRoutes(quoteService),
        allowInsecureHttpForTests: true,
        address: InternetAddress.loopbackIPv4,
        port: 0,
      );
      client = HttpClient();
      const body = {
        'lines': [
          {'storeId': 101, 'branchId': 201, 'productId': 301, 'quantity': 2},
        ],
        'customerAddressId': 501,
        'reportCurrency': 'LBP',
        'optionalCustomerFeeAccepted': false,
      };
      final noAuth = await _send(
        client,
        server.port,
        'POST',
        '/api/customer/quotes',
        body: body,
      );
      final employeeRequest = await _send(
        client,
        server.port,
        'POST',
        '/api/customer/quotes',
        token: employeeSession.token,
        body: body,
      );
      expect(noAuth.statusCode, HttpStatus.unauthorized);
      expect(employeeRequest.statusCode, HttpStatus.unauthorized);

      final regionList = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/quotes/regions',
        token: customerSession.token,
      );
      expect(regionList.statusCode, HttpStatus.ok);
      expect(regionList.jsonBody['regions'], ['fixture-region']);
      final employeeRegions = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/quotes/regions',
        token: employeeSession.token,
      );
      expect(employeeRegions.statusCode, HttpStatus.unauthorized);

      final missingAddress = await _send(
        client,
        server.port,
        'POST',
        '/api/customer/quotes',
        token: customerSession.token,
        body: {...body}..remove('customerAddressId'),
      );
      expect(missingAddress.statusCode, HttpStatus.badRequest);
      expect(await _snapshotCount(connection), 0);
      expect(sourceProvider.loadCount, 0);

      final tampered = await _send(
        client,
        server.port,
        'POST',
        '/api/customer/quotes',
        token: customerSession.token,
        body: {...body, 'totalMinor': 1, 'distanceKm': 12},
      );
      expect(tampered.statusCode, HttpStatus.badRequest);
      expect(await _snapshotCount(connection), 0);
      expect(sourceProvider.loadCount, 0);

      final unknownRegion = await _send(
        client,
        server.port,
        'POST',
        '/api/customer/quotes',
        token: customerSession.token,
        body: {...body, 'deliveryRegionKey': 'fixture-region'},
      );
      expect(unknownRegion.statusCode, HttpStatus.badRequest);
      expect(await _snapshotCount(connection), 0);
      expect(sourceProvider.loadCount, 0);

      final unknownAddress = await _send(
        client,
        server.port,
        'POST',
        '/api/customer/quotes',
        token: customerSession.token,
        body: {...body, 'customerAddressId': 502},
      );
      expect(unknownAddress.statusCode, HttpStatus.unprocessableEntity);
      expect(await _snapshotCount(connection), 0);
      expect(sourceProvider.loadCount, 0);

      final created = await _send(
        client,
        server.port,
        'POST',
        '/api/customer/quotes',
        token: customerSession.token,
        body: body,
      );
      expect(created.statusCode, HttpStatus.created);
      final quote = created.jsonBody['quote'] as Map<String, dynamic>;
      final quoteId = quote['quoteId'] as int;
      final quoteView = quote['quote'] as Map<String, dynamic>;
      expect(quoteView['loyaltyPointsBalance'], '73');
      expect(quoteView, isNot(contains('loyaltyRedemption')));
      expect(quoteView, isNot(contains('redemptionValue')));
      final publicResponse = jsonEncode(created.jsonBody);
      expect(publicResponse, isNot(contains('privateFundingFixture')));
      expect(publicResponse, isNot(contains('merchantAgreement')));

      // A quote created while the catalog item is visible remains readable as
      // historical data, but visibility changes must invalidate confirmation
      // and must not create a newly repriced snapshot.
      sourceProvider.lineVisible = false;
      final hiddenDirectQuote = await _send(
        client,
        server.port,
        'POST',
        '/api/customer/quotes',
        token: customerSession.token,
        body: body,
      );
      expect(hiddenDirectQuote.statusCode, HttpStatus.unprocessableEntity);
      expect(hiddenDirectQuote.jsonBody['error'], 'unavailableLine');
      expect(await _snapshotCount(connection), 1);

      final ownerRead = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/quotes/$quoteId',
        token: customerSession.token,
      );
      expect(ownerRead.statusCode, HttpStatus.ok);
      expect((ownerRead.jsonBody['quote'] as Map)['quoteId'], quoteId);
      expect(ownerRead.jsonBody, isNot(contains('validation')));
      expect(
        sourceProvider.loadCount,
        2,
        reason: 'owner GET only returns the stored snapshot',
      );

      final hiddenValidation = await _send(
        client,
        server.port,
        'POST',
        '/api/customer/quotes/$quoteId/validate',
        token: customerSession.token,
        body: const {},
      );
      expect(hiddenValidation.statusCode, HttpStatus.unprocessableEntity);
      expect(hiddenValidation.jsonBody['error'], 'unavailableLine');
      expect(await _snapshotCount(connection), 1);

      final hiddenReprice = await _send(
        client,
        server.port,
        'POST',
        '/api/customer/quotes/$quoteId/reprice',
        token: customerSession.token,
        body: const {},
      );
      expect(hiddenReprice.statusCode, HttpStatus.unprocessableEntity);
      expect(hiddenReprice.jsonBody['error'], 'unavailableLine');
      expect(
        await _snapshotCount(connection),
        1,
        reason: 'failed reprice must not persist a quote snapshot',
      );

      // Existing history is retained for owner reads; it is never treated as
      // currently valid after the source has changed.
      final historicalRead = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/quotes/$quoteId',
        token: customerSession.token,
      );
      expect(historicalRead.statusCode, HttpStatus.ok);
      expect((historicalRead.jsonBody['quote'] as Map)['quoteId'], quoteId);

      sourceProvider.lineVisible = true;

      final validation = await _send(
        client,
        server.port,
        'POST',
        '/api/customer/quotes/$quoteId/validate',
        token: customerSession.token,
        body: const {},
      );
      expect(validation.statusCode, HttpStatus.ok);
      expect((validation.jsonBody['validation'] as Map)['status'], 'current');
      expect(sourceProvider.loadCount, 5);

      final reprice = await _send(
        client,
        server.port,
        'POST',
        '/api/customer/quotes/$quoteId/reprice',
        token: customerSession.token,
        body: const {},
      );
      expect(reprice.statusCode, HttpStatus.ok);
      final repriceResult = reprice.jsonBody['reprice'] as Map;
      expect((repriceResult['quote'] as Map)['repriceOfQuoteId'], quoteId);
      expect(repriceResult['deltaByCurrency'], {'LBP': '0'});
      expect(sourceProvider.loadCount, 6);
      expect(await _snapshotCount(connection), 2);

      final notOwner = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/quotes/$quoteId',
        token: otherCustomerSession.token,
      );
      expect(notOwner.statusCode, HttpStatus.notFound);
      expect(await _snapshotCount(connection), 2);
      expect(
        sourceProvider.loadCount,
        6,
        reason: 'a non-owner GET must fail before loading pricing sources',
      );
    } finally {
      client?.close(force: true);
      if (server != null) await server.close(force: true);
      if (schemaCreated)
        await connection.execute('DROP SCHEMA "$schema" CASCADE');
      await closePostgresConnection(connection);
    }
  });
}

final class _HttpContextProvider implements QuoteContextProvider {
  @override
  Future<List<String>> listAvailableRegions() async => const ['fixture-region'];

  @override
  Future<QuoteTrustedContext> resolve({
    required int customerAccountId,
    required QuoteRequest request,
  }) async {
    if (request.customerAddressId != 501) {
      throw const QuoteContextUnavailableException();
    }
    return QuoteTrustedContext(
      atUtc: DateTime.utc(2026, 6, 1),
      regionKey: 'fixture-region',
      feeQuantities: const {},
      customerSegmentKeys: const {},
      firstOrderEvidenceByKey: const {},
    );
  }
}

final class _HttpPointsBalanceProvider implements QuotePointsBalanceProvider {
  @override
  Future<BigInt> balanceForCustomer(int customerAccountId) async =>
      BigInt.from(73);
}

final class _HttpSourceProvider implements QuoteSourceProvider {
  int loadCount = 0;
  bool lineVisible = true;

  @override
  Future<QuoteSourceBundle> load({
    required QuoteRequest request,
    required QuoteTrustedContext context,
  }) async {
    loadCount++;
    if (!lineVisible) {
      throw const QuotePricingException(QuoteError.unavailableLine);
    }
    final fx = FxRateVersion(
      fxRateVersionId: 701,
      policy: FxMoneyPolicy(
        sourceCurrency: FxCurrency.USD,
        targetCurrency: FxCurrency.LBP,
        rateNumerator: BigInt.two,
        rateDenominator: BigInt.one,
        marginNumerator: BigInt.zero,
        marginDenominator: BigInt.one,
        roundingMode: FxRoundingMode.halfUp,
      ),
      effectiveFrom: DateTime.utc(2026, 1, 1),
      state: 'approved',
      approvalId: 1,
      createdByAccountId: 2,
      createdAt: DateTime.utc(2026, 1, 1),
    );
    return QuoteSourceBundle(
      pricedLines: [
        QuotePricedLine(
          storeId: 101,
          branchId: 201,
          productId: 301,
          nameAr: 'عنصر تجريبي',
          nameEn: 'Fixture item',
          quantity: request.lines.single.quantity,
          originalUnitPriceMinor: BigInt.from(123),
          effectiveUnitPriceMinor: BigInt.from(123),
          currency: FxCurrency.USD,
          priceFingerprint: 'fixture-price-version',
        ),
      ],
      deliveryFeePolicy: DeliveryFeePolicyVersion(
        deliveryFeeVersionId: 601,
        fxRateVersionId: 701,
        currency: FxCurrency.LBP,
        regionKey: 'fixture-region',
        effectiveFrom: DateTime.utc(2026, 1, 1),
        state: 'approved',
        approvalId: 2,
        aggregationPolicy: DeliveryFeeAggregationPolicy.additive,
        rules: [
          DeliveryFeeRule(
            ruleOrder: 1,
            component: DeliveryFeeComponent.base,
            enabled: true,
            kind: DeliveryFeeRuleKind.flat,
            amountMinorNumerator: BigInt.from(25),
            amountMinorDenominator: BigInt.one,
            currency: FxCurrency.LBP,
            roundingMode: FxRoundingMode.halfUp,
            unitKey: 'order',
            priorityOrder: null,
            lowerBoundNumerator: null,
            lowerBoundDenominator: null,
            upperBoundNumerator: null,
            upperBoundDenominator: null,
            includeLowerBound: null,
            includeUpperBound: null,
            regionKey: null,
            windowStartUtc: null,
            windowEndUtc: null,
            includeWindowStart: null,
            includeWindowEnd: null,
          ),
        ],
      ),
      deliveryFeeFxVersion: fx,
      fxVersions: [fx],
      promotions: const <PromotionDefinitionVersion>[],
      bonusItemPrices: const <PromotionEvaluationBonusPriceInput>[],
      commissionScopes: const <PromotionMerchantStoreBranchScope>[],
      commissionResolutions: const <PromotionMerchantCommissionResolution>[],
      sourceVersions: const {'privateSourceVersion': 1},
      publicVersionRefs: const {'fixturePriceVersion': 1},
      privateSnapshot: const {'privateFundingFixture': 'fixture-do-not-expose'},
    );
  }
}

Future<_HttpResult> _send(
  HttpClient client,
  int port,
  String method,
  String path, {
  String? token,
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(
    method,
    Uri.parse('http://127.0.0.1:$port$path'),
  );
  if (token != null)
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close();
  final text = await utf8.decoder.bind(response).join();
  final decoded = text.isEmpty
      ? const <String, dynamic>{}
      : jsonDecode(text) as Map<String, dynamic>;
  return _HttpResult(response.statusCode, decoded);
}

final class _HttpResult {
  const _HttpResult(this.statusCode, this.jsonBody);
  final int statusCode;
  final Map<String, dynamic> jsonBody;
}

Future<int> _snapshotCount(Connection connection) async {
  final rows = await connection.execute(
    'SELECT count(*)::int FROM quote_snapshots',
  );
  return rows.single[0] as int;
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
  String generate({required int length}) => '1' * length;
}

Future<Connection> _connect(Map<String, String> environment) async {
  final requiredSettings = <String, String>{};
  for (final key in ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD']) {
    final value = environment[key]?.trim();
    if (value == null || value.isEmpty)
      throw FormatException('Missing PostgreSQL setting $key.');
    requiredSettings[key] = value;
  }
  final sslMode = switch (environment['PGSSLMODE']) {
    null || 'require' => SslMode.require,
    'disable' => SslMode.disable,
    'verify-full' => SslMode.verifyFull,
    _ => throw const FormatException('Unsupported PGSSLMODE.'),
  };
  return openPostgresConnection(
    host: requiredSettings['PGHOST']!,
    port: int.tryParse(environment['PGPORT'] ?? '5432') ?? 5432,
    database: requiredSettings['PGDATABASE']!,
    username: requiredSettings['PGUSER']!,
    password: requiredSettings['PGPASSWORD']!,
    sslMode: sslMode,
    sslRootCertFile: sslMode == SslMode.verifyFull
        ? environment['PGSSLROOTCERT_FILE']
        : null,
  );
}
