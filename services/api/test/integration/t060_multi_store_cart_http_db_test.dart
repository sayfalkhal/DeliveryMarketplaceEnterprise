import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/admin/admin_account_management_service.dart';
import 'package:delivery_marketplace_api/accounts/eligibility/account_eligibility_policy.dart';
import 'package:delivery_marketplace_api/accounts/employee_credentials_repository.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/auth/otp/otp_service.dart';
import 'package:delivery_marketplace_api/auth/otp_transport/otp_transport.dart';
import 'package:delivery_marketplace_api/auth/password/password_hasher.dart';
import 'package:delivery_marketplace_api/auth/otp/customer_otp_challenges.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_policy.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_service.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/cart/customer_cart_repository.dart';
import 'package:delivery_marketplace_api/cart/customer_custom_cart_image_repository.dart';
import 'package:delivery_marketplace_api/cart/customer_custom_cart_image_service.dart';
import 'package:delivery_marketplace_api/cart/customer_custom_cart_service.dart';
import 'package:delivery_marketplace_api/cart/customer_cart_service.dart';
import 'package:delivery_marketplace_api/checkout/checkout_policy_settings_repository.dart';
import 'package:delivery_marketplace_api/checkout/checkout_policy_settings_service.dart';
import 'package:delivery_marketplace_api/checkout/customer_checkout_quote_service.dart';
import 'package:delivery_marketplace_api/checkout/customer_checkout_repository.dart';
import 'package:delivery_marketplace_api/checkout/customer_order_service.dart';
import 'package:delivery_marketplace_api/checkout/customer_order_history_service.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address_repository.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address_service.dart';
import 'package:delivery_marketplace_api/catalog/product_media/product_media_config.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/cart/customer_cart_routes.dart';
import 'package:delivery_marketplace_api/http/cart/customer_custom_cart_routes.dart';
import 'package:delivery_marketplace_api/http/customer_addresses/customer_addresses_routes.dart';
import 'package:delivery_marketplace_api/http/customer_checkout/customer_checkout_routes.dart';
import 'package:delivery_marketplace_api/http/checkout/customer_order_confirmation_routes.dart';
import 'package:delivery_marketplace_api/http/checkout/customer_order_history_routes.dart';
import 'package:delivery_marketplace_api/http/server.dart';
import 'package:delivery_marketplace_api/pricing/quotes/postgres_quote_context_provider.dart';
import 'package:delivery_marketplace_api/pricing/quotes/postgres_quote_source_provider.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_repository.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_service.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_repository.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_service.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_repository.dart';
import 'package:delivery_marketplace_api/storage/object_storage.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test('customer HTTP cart keeps visible items from two stores isolated', () async {
    final connection = await _connect(Platform.environment);
    final schema =
        't060_multi_store_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;
    HttpServer? server;
    HttpClient? client;
    ObjectStorageClient? objectStorage;
    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );
      final customer = await _customer(
        connection,
        't060-customer',
        '+15550600101',
      );
      final other = await _customer(connection, 't060-other', '+15550600102');
      final customerEligibility = AccountEligibilityPolicy(
        eligibleStatusKeys: {'t060-customer', 't060-other'},
      );
      final employeeEligibility = EmployeeAuthenticationPolicy(
        eligibleStatusKeys: {'t060-staff'},
        maxAttempts: 4,
        window: const Duration(minutes: 15),
        rateLimitKey: List.filled(32, 7),
      );
      final sessions = SessionService(
        connection: connection,
        auditEvents: AuditEventStore(connection),
        policy: const SessionPolicy(ttl: Duration(minutes: 5)),
        customerEligibilityPolicy: customerEligibility,
        employeeEligibilityPolicy: employeeEligibility,
      );
      final customerSession = (await sessions.createSession(
        customer: VerifiedCustomerPhone(
          accountId: customer,
          phoneNumber: '+15550600101',
        ),
      ))!;
      final otherSession = (await sessions.createSession(
        customer: VerifiedCustomerPhone(
          accountId: other,
          phoneNumber: '+15550600102',
        ),
      ))!;
      final addressRepository = CustomerAddressRepository(connection);
      await addressRepository.createOwned(
        customerAccountId: customer,
        input: const CustomerAddressInput(
          label: 'T060 address',
          addressText: 'T060 integration address',
          deliveryRegionKey: 't060-region',
          latitude: null,
          longitude: null,
          locationSource: CustomerAddressLocationSource.manual,
        ),
      );
      final first = await _catalogItem(
        connection,
        'First store',
        'First product',
      );
      final second = await _catalogItem(
        connection,
        'Second store',
        'Second product',
      );
      final service = CustomerCartService(CustomerCartRepository(connection));
      final audit = AuditEventStore(connection);
      final employeeCredentials = EmployeeCredentialsRepository(connection);
      final passwordHasher = Argon2idPasswordHasher();
      final employeeAuthentication = EmployeeAuthenticationService(
        auditEvents: audit,
        credentials: employeeCredentials,
        passwordHasher: passwordHasher,
        policy: employeeEligibility,
        sessions: sessions,
        clock: DateTime.now,
      );
      final authorization = AuthorizationService(
        AuthorizationRepository(connection),
      );
      final adminAccounts = AdminAccountManagementService(
        connection: connection,
        auditEventStore: audit,
        authorization: authorization,
        employeeCredentialsRepository: employeeCredentials,
        employeeAuthenticationPolicy: employeeEligibility,
        passwordHasher: passwordHasher,
        roleScreenKey: 'admin.roles',
        roleResourceKey: 'role',
        accountScreenKey: 'admin.accounts',
        accountResourceKey: 'account',
      );
      final otpService = CustomerOtpService(
        auditEvents: audit,
        challenges: CustomerOtpChallenges(
          connection: connection,
          auditEvents: audit,
          hmacKey: utf8.encode('t060-test-only-otp-hmac-key-32-bytes'),
          eligibilityPolicy: customerEligibility,
          now: DateTime.now,
        ),
        transport: _NoopOtpTransport(),
        policy: OtpPolicy(
          validFor: const Duration(minutes: 5),
          maxAttempts: 3,
          codeLength: 6,
          requestWindow: const Duration(minutes: 5),
          maxRequests: 3,
        ),
        codeGenerator: SecureOtpCodeGenerator(),
      );
      objectStorage = ObjectStorageClient(
        endpoint: Uri.parse('http://127.0.0.1:1'),
        accessKeyId: 't060-test-only-access-key',
        secretAccessKey: 't060-test-only-secret-key',
      );
      final customCartImages = CustomerCustomCartImageService(
        repository: CustomerCustomCartImageRepository(connection),
        objectStorage: objectStorage,
        bucket: 't060-unused-image-bucket',
        config: ProductMediaConfig(
          maxInputBytes: 4096,
          allowedMimeTypes: const {'image/png'},
          maxDimension: 64,
          jpegQuality: 50,
          webpQuality: 50,
          pngCompressionLevel: 9,
        ),
      );
      final couponService = PromotionCouponService(
        repository: PromotionCouponRepository(connection),
        definitions: PromotionDefinitionRepository(connection),
        authorization: authorization,
        auditEvents: audit,
      );
      final quoteService = QuoteService(
        repository: QuoteRepository(connection),
        contextProvider: PostgresQuoteContextProvider(connection),
        sourceProvider: PostgresQuoteSourceProvider(connection),
        pointsBalanceProvider: PostgresQuotePointsBalanceProvider(connection),
        couponService: couponService,
      );
      final settingsRepository = CheckoutPolicySettingsRepository(connection);
      final checkoutRepository = CustomerCheckoutRepository(
        connection: connection,
        cartRepository: CustomerCartRepository(connection),
        addressRepository: addressRepository,
      );
      final checkoutService = CustomerCheckoutQuoteService(
        repository: checkoutRepository,
        quoteService: quoteService,
        policySettings: CheckoutPolicySettingsService(
          repository: settingsRepository,
          authorization: authorization,
        ),
      );
      final orderService = CustomerOrderService(
        connection: connection,
        checkoutRepository: checkoutRepository,
        quoteService: quoteService,
        settingsRepository: settingsRepository,
        couponService: couponService,
      );
      final historyRoutes = CustomerOrderHistoryRoutes(
        CustomerOrderHistoryService(
          connection: connection,
          cartRepository: CustomerCartRepository(connection),
        ),
      );
      Future<HttpServer> startTestServer({bool withConfirmation = false}) =>
          startApiServer(
            customerOtpService: otpService,
            sessionService: sessions,
            employeeAuthenticationService: employeeAuthentication,
            adminAccountManagementService: adminAccounts,
            customerCartRoutes: CustomerCartRoutes(service),
            customerCustomCartRoutes: CustomerCustomCartRoutes(
              customCart: CustomerCustomCartService(
                repository: CustomerCartRepository(connection),
              ),
              images: customCartImages,
            ),
            customerAddressesRoutes: CustomerAddressesRoutes(
              CustomerAddressService(addressRepository),
            ),
            customerCheckoutRoutes: CustomerCheckoutRoutes(checkoutService),
            customerOrderConfirmationRoutes: withConfirmation
                ? CustomerOrderConfirmationRoutes(orderService)
                : null,
            customerOrderHistoryRoutes: historyRoutes,
            allowInsecureHttpForTests: true,
            port: 0,
            address: InternetAddress.loopbackIPv4,
          );
      server = await startTestServer();
      client = HttpClient();
      final unauthenticated = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/cart',
        token: '',
      );
      expect(unauthenticated.statusCode, HttpStatus.unauthorized);
      final firstAdded = await _send(
        client,
        server.port,
        'POST',
        '/api/customer/cart',
        token: customerSession.token,
        body: {
          'expectedVersion': 0,
          'storeId': first.storeId,
          'branchId': first.branchId,
          'productId': first.productId,
          'quantity': 2,
          'customerNote': 'first store item',
        },
      );
      expect(firstAdded.statusCode, HttpStatus.ok);
      expect(firstAdded.body['version'], 1);
      final secondAdded = await _send(
        client,
        server.port,
        'POST',
        '/api/customer/cart',
        token: customerSession.token,
        body: {
          'expectedVersion': 1,
          'storeId': second.storeId,
          'branchId': second.branchId,
          'productId': second.productId,
          'quantity': 1,
          'customerNote': 'second store item',
        },
      );
      expect(secondAdded.statusCode, HttpStatus.ok);
      expect(secondAdded.body['version'], 2);
      final lines = (secondAdded.body['lines'] as List).cast<Map>();
      expect(lines, hasLength(2));
      expect(lines.map((line) => line['storeId']).toSet(), {
        first.storeId,
        second.storeId,
      });
      expect(lines.map((line) => line['customerNote']).toSet(), {
        'first store item',
        'second store item',
      });

      final ownerRead = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/cart',
        token: customerSession.token,
      );
      final otherRead = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/cart',
        token: otherSession.token,
      );
      expect((ownerRead.body['lines'] as List), hasLength(2));
      expect((otherRead.body['lines'] as List), isEmpty);

      final forgedPrice = await _send(
        client,
        server.port,
        'POST',
        '/api/customer/cart',
        token: customerSession.token,
        body: {
          'expectedVersion': 2,
          'storeId': first.storeId,
          'branchId': first.branchId,
          'productId': first.productId,
          'quantity': 1,
          'customerNote': '',
          'unitPriceMinor': 1,
        },
      );
      expect(forgedPrice.statusCode, HttpStatus.badRequest);
      expect(
        (await CustomerCartRepository(connection).read(customer)).version,
        2,
      );
      final customAdded = await _send(
        client,
        server.port,
        'POST',
        '/api/customer/cart/custom-lines',
        token: customerSession.token,
        body: {
          'expectedVersion': 2,
          'sourceStoreName': 'Synthetic custom item',
          'description': 'No image needed for this route-registration check',
          'quantity': 1,
          'customerNote': '',
        },
      );
      expect(customAdded.statusCode, HttpStatus.ok);
      expect(customAdded.body['version'], 3);
      expect(customAdded.body['customLines'], hasLength(1));
      final customLine =
          (customAdded.body['customLines'] as List).single as Map;
      final customRemoved = await _send(
        client,
        server.port,
        'DELETE',
        '/api/customer/cart/custom-lines/${customLine['customLineId']}?expectedVersion=3',
        token: customerSession.token,
      );
      expect(customRemoved.statusCode, HttpStatus.ok);
      expect(customRemoved.body['version'], 4);
      expect(customRemoved.body['customLines'], isEmpty);

      final checkoutOptions = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/checkout/options',
        token: customerSession.token,
      );
      final ownAddresses = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/addresses',
        token: customerSession.token,
      );
      final checkoutCart = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/cart',
        token: customerSession.token,
      );
      final emptyOrderHistory = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/orders',
        token: customerSession.token,
      );
      final anonymousOrderHistory = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/orders',
        token: '',
      );
      expect(checkoutOptions.statusCode, HttpStatus.ok);
      expect(checkoutOptions.body['confirmationAvailable'], isFalse);
      expect(ownAddresses.statusCode, HttpStatus.ok);
      expect((ownAddresses.body['addresses'] as List), hasLength(1));
      expect(checkoutCart.statusCode, HttpStatus.ok);
      expect((checkoutCart.body['lines'] as List), hasLength(2));
      expect((checkoutCart.body['customLines'] as List), isEmpty);
      expect(emptyOrderHistory.statusCode, HttpStatus.ok);
      expect(emptyOrderHistory.body['orders'], isEmpty);
      expect(anonymousOrderHistory.statusCode, HttpStatus.unauthorized);
      final customerOrderCount = await connection.execute(
        Sql.named(
          'SELECT count(*) FROM customer_orders WHERE customer_account_id=@customerId',
        ),
        parameters: {'customerId': customer},
      );
      expect(customerOrderCount.single[0], 0);
      final settingsRevisionBefore = (await settingsRepository.read()).revision;
      final cartVersionBefore = checkoutCart.body['version'];
      final unauthenticatedOptions = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/checkout/options',
        token: '',
      );
      expect(unauthenticatedOptions.statusCode, HttpStatus.unauthorized);
      expect(
        (await settingsRepository.read()).revision,
        settingsRevisionBefore,
      );
      expect(
        (await CustomerCartRepository(connection).read(customer)).version,
        cartVersionBefore,
      );

      await server.close(force: true);
      server = await startTestServer(withConfirmation: true);
      final confirmationEnabledOptions = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/checkout/options',
        token: customerSession.token,
      );
      expect(confirmationEnabledOptions.statusCode, HttpStatus.ok);
      expect(confirmationEnabledOptions.body['confirmationAvailable'], isTrue);
    } finally {
      client?.close(force: true);
      if (server != null) await server.close(force: true);
      if (objectStorage != null) await objectStorage.close();
      if (schemaCreated)
        await connection.execute('DROP SCHEMA "$schema" CASCADE');
      await closePostgresConnection(connection);
    }
  });
}

Future<int> _customer(
  Connection connection,
  String status,
  String phone,
) async {
  final role = await connection.execute(
    "SELECT role_id FROM roles WHERE role_key='customer'",
  );
  final rows = await connection.execute(
    Sql.named(
      'INSERT INTO accounts(role_id,status,phone_number) VALUES (@role,@status,@phone) RETURNING account_id',
    ),
    parameters: {'role': role.single[0], 'status': status, 'phone': phone},
  );
  return rows.single[0] as int;
}

Future<({int storeId, int branchId, int productId})> _catalogItem(
  Connection connection,
  String storeName,
  String productName,
) async {
  final storeRows = await connection.execute(
    Sql.named(
      "INSERT INTO stores(name_ar,name_en,status,is_visible) VALUES ('متجر',@name,'open',TRUE) RETURNING store_id",
    ),
    parameters: {'name': storeName},
  );
  final storeId = storeRows.single[0] as int;
  final branchRows = await connection.execute(
    Sql.named(
      "INSERT INTO store_branches(store_id,address,latitude,longitude,phone,opening_hours,delivery_zone,is_visible) VALUES (@store,@address,0,0,'+15550600000','09:00-17:00','t060-region',TRUE) RETURNING branch_id",
    ),
    parameters: {'store': storeId, 'address': '$storeName address'},
  );
  final categoryRows = await connection.execute(
    "INSERT INTO catalog_categories(name_ar,name_en) VALUES ('فئة','Category') RETURNING category_id",
  );
  final productRows = await connection.execute(
    Sql.named(
      "INSERT INTO catalog_products(name_ar,name_en,barcode,internal_code,category_id,is_visible) VALUES ('منتج',@name,@barcode,@code,@category,TRUE) RETURNING product_id",
    ),
    parameters: {
      'name': productName,
      'barcode': 'T060-$storeId-BAR',
      'code': 'T060-$storeId-CODE',
      'category': categoryRows.single[0],
    },
  );
  final branchId = branchRows.single[0] as int;
  final productId = productRows.single[0] as int;
  await connection.execute(
    Sql.named(
      'INSERT INTO branch_items(branch_id,product_id,is_available) VALUES (@branch,@product,TRUE)',
    ),
    parameters: {'branch': branchId, 'product': productId},
  );
  await connection.execute(
    Sql.named(
      "INSERT INTO branch_item_prices(branch_id,product_id,currency,original_minor) VALUES (@branch,@product,'USD',1500)",
    ),
    parameters: {'branch': branchId, 'product': productId},
  );
  return (storeId: storeId, branchId: branchId, productId: productId);
}

Future<_HttpResult> _send(
  HttpClient client,
  int port,
  String method,
  String path, {
  required String token,
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(
    method,
    Uri.parse('http://127.0.0.1:$port$path'),
  );
  if (token.isNotEmpty) {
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
    text.isEmpty ? {} : jsonDecode(text) as Map<String, dynamic>,
  );
}

final class _HttpResult {
  const _HttpResult(this.statusCode, this.body);
  final int statusCode;
  final Map<String, dynamic> body;
}

final class _NoopOtpTransport implements OtpTransport {
  @override
  Future<void> sendCode({
    required String phoneNumber,
    required String code,
  }) async {}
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
    _ => throw StateError('T060 test supports PGSSLMODE=disable or require.'),
  },
);

String _requiredSetting(Map<String, String> env, String name) {
  final value = env[name];
  if (value == null || value.isEmpty) {
    throw StateError('$name is required.');
  }
  return value;
}
