import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/admin/admin_account_management_service.dart';
import 'package:delivery_marketplace_api/accounts/employee_credentials_repository.dart';
import 'package:delivery_marketplace_api/accounts/eligibility/account_eligibility_policy.dart';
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
import 'package:delivery_marketplace_api/http/loyalty/loyalty_routes.dart';
import 'package:delivery_marketplace_api/http/promotions/coupons/promotion_coupon_routes.dart';
import 'package:delivery_marketplace_api/http/pricing/quotes/quote_routes.dart';
import 'package:delivery_marketplace_api/http/server.dart';
import 'package:delivery_marketplace_api/loyalty/loyalty_repository.dart';
import 'package:delivery_marketplace_api/loyalty/loyalty_service.dart';
import 'package:delivery_marketplace_api/pricing/quotes/postgres_quote_context_provider.dart';
import 'package:delivery_marketplace_api/pricing/quotes/postgres_quote_source_provider.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_repository.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_service.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_repository.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_service.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_repository.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 't050_seed.dart' as fixture;

const _otpHmacKey = 't050-test-only-otp-hmac-key-at-least-32-bytes';

void main() {
  test(
    'T050 pricing and promotion APIs use synthetic PostgreSQL state',
    () async {
      final connection = await _connect(Platform.environment);
      final schema =
          't050_flow_${pid}_${DateTime.now().microsecondsSinceEpoch}';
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
        final data = await fixture.seedT050Fixture(connection);
        final manager = data['managerSession']! as Map<String, Object?>;
        final customer = data['customerSession']! as Map<String, Object?>;
        final managerToken = manager['token'] as String;
        final customerToken = customer['token'] as String;

        final audit = AuditEventStore(connection);
        final customerPolicy = AccountEligibilityPolicy(
          eligibleStatusKeys: const {fixture.t050CustomerStatus},
        );
        final employeePolicy = EmployeeAuthenticationPolicy(
          eligibleStatusKeys: const {fixture.t050StaffStatus},
          maxAttempts: 5,
          window: const Duration(minutes: 15),
          rateLimitKey: utf8.encode(fixture.t050StaffRateKey),
        );
        final sessions = SessionService(
          connection: connection,
          auditEvents: audit,
          policy: const SessionPolicy(ttl: Duration(hours: 1)),
          customerEligibilityPolicy: customerPolicy,
          employeeEligibilityPolicy: employeePolicy,
        );
        final approvals = SensitiveApprovalService(
          connection: connection,
          policy: DatabaseApprovalPolicy(
            connection: connection,
            eligibleStatusKeys: const {fixture.t050StaffStatus},
            accountScreenKey: 'admin.accounts',
            accountResourceKey: 'account',
          ),
          auditEvents: audit,
        );
        final authorization = AuthorizationService(
          AuthorizationRepository(connection),
        );
        final credentials = EmployeeCredentialsRepository(connection);
        final adminAccounts = AdminAccountManagementService(
          connection: connection,
          auditEventStore: audit,
          authorization: authorization,
          employeeCredentialsRepository: credentials,
          employeeAuthenticationPolicy: employeePolicy,
          passwordHasher: Argon2idPasswordHasher(),
          roleScreenKey: 'admin.roles',
          roleResourceKey: 'role',
          accountScreenKey: 'admin.accounts',
          accountResourceKey: 'account',
          sensitiveApprovalService: approvals,
        );
        final employeeAuthentication = EmployeeAuthenticationService(
          auditEvents: audit,
          credentials: credentials,
          passwordHasher: Argon2idPasswordHasher(),
          policy: employeePolicy,
          sessions: sessions,
          clock: DateTime.now,
        );
        final otp = CustomerOtpService(
          auditEvents: audit,
          challenges: CustomerOtpChallenges(
            connection: connection,
            auditEvents: audit,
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
        final couponService = PromotionCouponService(
          repository: PromotionCouponRepository(connection),
          definitions: PromotionDefinitionRepository(connection),
          authorization: authorization,
          auditEvents: audit,
        );
        final loyaltyService = LoyaltyService(
          repository: LoyaltyRepository(connection),
          authorization: authorization,
          auditEvents: audit,
        );
        final quoteService = QuoteService(
          repository: QuoteRepository(connection),
          contextProvider: PostgresQuoteContextProvider(connection),
          sourceProvider: PostgresQuoteSourceProvider(connection),
          pointsBalanceProvider: PostgresQuotePointsBalanceProvider(connection),
        );
        server = await startApiServer(
          customerOtpService: otp,
          sessionService: sessions,
          employeeAuthenticationService: employeeAuthentication,
          adminAccountManagementService: adminAccounts,
          sensitiveApprovalService: approvals,
          promotionCouponRoutes: PromotionCouponRoutes(couponService),
          loyaltyRoutes: LoyaltyRoutes(loyaltyService),
          quoteRoutes: QuoteRoutes(quoteService),
          allowInsecureHttpForTests: true,
          address: InternetAddress.loopbackIPv4,
          port: 0,
        );
        client = HttpClient();

        final regions = await _send(
          client,
          server.port,
          'GET',
          '/api/customer/quotes/regions',
          token: customerToken,
        );
        expect(regions.statusCode, HttpStatus.ok);
        expect(regions.body['regions'], ['t050-region']);

        final points = await _send(
          client,
          server.port,
          'GET',
          '/api/loyalty/me',
          token: customerToken,
        );
        expect(points.statusCode, HttpStatus.ok);
        expect((points.body['balance'] as Map)['points'], '237');
        expect(points.cacheControl, 'no-store');
        final entries = await _send(
          client,
          server.port,
          'GET',
          '/api/loyalty/me/entries',
          token: customerToken,
        );
        expect(entries.statusCode, HttpStatus.ok);
        expect(jsonEncode(entries.body), contains('t050-synthetic-points-001'));
        expect(
          await _send(
            client,
            server.port,
            'POST',
            '/api/loyalty/me/entries',
            token: customerToken,
            body: {'pointsDelta': '999'},
          ),
          predicate<_HttpResult>(
            (result) => result.statusCode == HttpStatus.notFound,
          ),
        );

        final coupons = await _send(
          client,
          server.port,
          'GET',
          '/api/admin/promotions/coupons',
          token: managerToken,
        );
        expect(coupons.statusCode, HttpStatus.ok);
        final listed = (coupons.body['coupons'] as List).single as Map;
        expect(listed['couponId'], data['couponId']);
        expect(listed['usedCount'], 1);
        expect(listed['reservedCount'], 0);
        final useHistory = await _send(
          client,
          server.port,
          'GET',
          '/api/admin/promotions/coupons/${data['couponId']}/uses',
          token: managerToken,
        );
        expect(useHistory.statusCode, HttpStatus.ok);
        final use = (useHistory.body['uses'] as List).single as Map;
        expect(use['operationReference'], data['couponOperationReference']);
        expect(use['status'], 'consumed');
        expect(use['discountByCurrency'], {'USD': '125'});
        expect(use, isNot(contains('idempotencyKey')));

        final customerCoupons = await _send(
          client,
          server.port,
          'GET',
          '/api/admin/promotions/coupons',
          token: customerToken,
        );
        expect(customerCoupons.statusCode, HttpStatus.unauthorized);
        final forgedQuote = await _send(
          client,
          server.port,
          'POST',
          '/api/customer/quotes',
          token: customerToken,
          body: {
            'lines': [
              {
                'storeId': data['storeId'],
                'branchId': data['branchId'],
                'productId': data['productId'],
                'quantity': 1,
                'unitPriceMinor': '1',
              },
            ],
            'deliveryRegionKey': 't050-region',
            'reportCurrency': 'USD',
            'optionalCustomerFeeAccepted': false,
            'discountMinor': '999999',
          },
        );
        expect(forgedQuote.statusCode, HttpStatus.badRequest);
        final privateResponse = jsonEncode(coupons.body);
        expect(privateResponse, isNot(contains(managerToken)));
        expect(privateResponse, isNot(contains('accessKey')));
      } finally {
        client?.close(force: true);
        if (server != null) await server.close(force: true);
        if (schemaCreated)
          await connection.execute('DROP SCHEMA "$schema" CASCADE');
        await closePostgresConnection(connection);
      }
    },
  );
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
  if (token != null) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  }
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close();
  final text = await utf8.decoder.bind(response).join();
  return _HttpResult(
    response.statusCode,
    text.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(text) as Map<String, dynamic>,
    response.headers.value(HttpHeaders.cacheControlHeader),
  );
}

final class _HttpResult {
  const _HttpResult(this.statusCode, this.body, this.cacheControl);
  final int statusCode;
  final Map<String, dynamic> body;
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
  String generate({required int length}) => '123456'.substring(0, length);
}

Future<Connection> _connect(Map<String, String> env) => openPostgresConnection(
  host: env['PGHOST'] ?? (throw StateError('PGHOST is required')),
  port: int.parse(env['PGPORT'] ?? '5432'),
  database: env['PGDATABASE'] ?? (throw StateError('PGDATABASE is required')),
  username: env['PGUSER'] ?? (throw StateError('PGUSER is required')),
  password: _requiredSetting(env, 'PGPASSWORD'),
  sslMode: switch (env['PGSSLMODE'] ?? 'disable') {
    'disable' => SslMode.disable,
    'require' => SslMode.require,
    _ => throw StateError('T050 test supports PGSSLMODE=disable or require.'),
  },
);

String _requiredSetting(Map<String, String> env, String name) {
  final value = env[name];
  if (value == null || value.isEmpty) {
    throw StateError('$name is required.');
  }
  return value;
}
