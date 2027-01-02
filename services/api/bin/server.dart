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
import 'package:delivery_marketplace_api/config/environment.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/favorites/favorite_repository.dart';
import 'package:delivery_marketplace_api/favorites/favorite_service.dart';
import 'package:delivery_marketplace_api/catalog/read/catalog_search_service.dart';
import 'package:delivery_marketplace_api/http/api_server_tls_config.dart';
import 'package:delivery_marketplace_api/http/server.dart';
import 'package:delivery_marketplace_api/http/stores/branch_routes.dart';
import 'package:delivery_marketplace_api/http/stores/store_media_routes.dart';
import 'package:delivery_marketplace_api/http/stores/store_routes.dart';
import 'package:delivery_marketplace_api/http/catalog/product_routes.dart';
import 'package:delivery_marketplace_api/http/catalog/variant_routes.dart';
import 'package:delivery_marketplace_api/http/catalog/product_media_routes.dart';
import 'package:delivery_marketplace_api/http/catalog/catalog_read_routes.dart';
import 'package:delivery_marketplace_api/http/catalog/catalog_search_routes.dart';
import 'package:delivery_marketplace_api/http/pricing/fx/fx_rate_routes.dart';
import 'package:delivery_marketplace_api/http/pricing/fees/delivery_fee_routes.dart';
import 'package:delivery_marketplace_api/http/pricing/agreements/merchant_agreement_routes.dart';
import 'package:delivery_marketplace_api/http/promotions/definitions/promotion_definition_routes.dart';
import 'package:delivery_marketplace_api/http/promotions/coupons/promotion_coupon_routes.dart';
import 'package:delivery_marketplace_api/http/loyalty/loyalty_routes.dart';
import 'package:delivery_marketplace_api/http/pricing/quotes/quote_routes.dart';
import 'package:delivery_marketplace_api/http/customer_addresses/customer_addresses_routes.dart';
import 'package:delivery_marketplace_api/http/customer_discovery/customer_nearby_stores_routes.dart';
import 'package:delivery_marketplace_api/http/cart/customer_cart_routes.dart';
import 'package:delivery_marketplace_api/http/cart/customer_custom_cart_routes.dart';
import 'package:delivery_marketplace_api/http/customer_checkout/customer_checkout_routes.dart';
import 'package:delivery_marketplace_api/cart/customer_cart_repository.dart';
import 'package:delivery_marketplace_api/cart/customer_cart_service.dart';
import 'package:delivery_marketplace_api/cart/customer_custom_cart_image_repository.dart';
import 'package:delivery_marketplace_api/cart/customer_custom_cart_image_service.dart';
import 'package:delivery_marketplace_api/cart/customer_custom_cart_service.dart';
import 'package:delivery_marketplace_api/checkout/customer_checkout_repository.dart';
import 'package:delivery_marketplace_api/checkout/customer_checkout_quote_service.dart';
import 'package:delivery_marketplace_api/checkout/checkout_policy_settings_repository.dart';
import 'package:delivery_marketplace_api/checkout/checkout_policy_settings_service.dart';
import 'package:delivery_marketplace_api/checkout/customer_order_service.dart';
import 'package:delivery_marketplace_api/checkout/customer_order_history_service.dart';
import 'package:delivery_marketplace_api/checkout/customer_purchase_change_service.dart';
import 'package:delivery_marketplace_api/checkout/checkout_pricing_request_service.dart';
import 'package:delivery_marketplace_api/checkout/delivery_available_orders_service.dart';
import 'package:delivery_marketplace_api/delivery_orders/delivery_order_execution_service.dart';
import 'package:delivery_marketplace_api/delivery_orders/delivery_purchase_progress_service.dart';
import 'package:delivery_marketplace_api/delivery_orders/delivery_unit_split_service.dart';
import 'package:delivery_marketplace_api/http/checkout/admin_checkout_settings_routes.dart';
import 'package:delivery_marketplace_api/http/checkout/admin_checkout_pricing_request_routes.dart';
import 'package:delivery_marketplace_api/http/checkout/customer_checkout_pricing_request_routes.dart';
import 'package:delivery_marketplace_api/http/checkout/customer_order_confirmation_routes.dart';
import 'package:delivery_marketplace_api/http/checkout/customer_order_history_routes.dart';
import 'package:delivery_marketplace_api/http/checkout/customer_purchase_change_routes.dart';
import 'package:delivery_marketplace_api/http/checkout/delivery_available_orders_routes.dart';
import 'package:delivery_marketplace_api/http/delivery_orders/delivery_order_execution_routes.dart';
import 'package:delivery_marketplace_api/http/delivery_orders/delivery_purchase_progress_routes.dart';
import 'package:delivery_marketplace_api/http/delivery_orders/delivery_unit_split_routes.dart';
import 'package:delivery_marketplace_api/delivery_orders/delivery_assignment_service.dart';
import 'package:delivery_marketplace_api/http/delivery_orders/delivery_assignment_routes.dart';
import 'package:delivery_marketplace_api/http/favorites/customer_favorites_routes.dart';
import 'package:delivery_marketplace_api/http/promotions/customer_offers_routes.dart';
import 'package:delivery_marketplace_api/http/promotions/customer_promotion_segment_routes.dart';
import 'package:delivery_marketplace_api/security/privacy/suspicious_event_policy.dart';
import 'package:delivery_marketplace_api/security/privacy/suspicious_events_api.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_repository.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_service.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_repository.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_service.dart';
import 'package:delivery_marketplace_api/pricing/merchant_agreements/merchant_agreement_repository.dart';
import 'package:delivery_marketplace_api/pricing/merchant_agreements/merchant_agreement_service.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_repository.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_service.dart';
import 'package:delivery_marketplace_api/promotions/customer/customer_offer_repository.dart';
import 'package:delivery_marketplace_api/promotions/customer/customer_offer_service.dart';
import 'package:delivery_marketplace_api/promotions/customer/customer_promotion_context.dart';
import 'package:delivery_marketplace_api/promotions/customer/customer_promotion_segment_service.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_repository.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_service.dart';
import 'package:delivery_marketplace_api/loyalty/loyalty_repository.dart';
import 'package:delivery_marketplace_api/loyalty/loyalty_service.dart';
import 'package:delivery_marketplace_api/pricing/quotes/postgres_quote_context_provider.dart';
import 'package:delivery_marketplace_api/pricing/quotes/postgres_quote_source_provider.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_repository.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_service.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address_repository.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address_service.dart';
import 'package:delivery_marketplace_api/customer_discovery/customer_nearby_stores_repository.dart';
import 'package:delivery_marketplace_api/customer_discovery/customer_nearby_stores_service.dart';
import 'package:delivery_marketplace_api/stores/store_repository.dart';
import 'package:delivery_marketplace_api/stores/store_service.dart';
import 'package:delivery_marketplace_api/catalog/products/product_catalog_repository.dart';
import 'package:delivery_marketplace_api/catalog/products/product_catalog_service.dart';
import 'package:delivery_marketplace_api/catalog/read/catalog_read_repository.dart';
import 'package:delivery_marketplace_api/catalog/read/catalog_read_service.dart';
import 'package:delivery_marketplace_api/catalog/variants/product_variant_repository.dart';
import 'package:delivery_marketplace_api/catalog/variants/product_variant_service.dart';
import 'package:delivery_marketplace_api/stores/branches/branch_repository.dart';
import 'package:delivery_marketplace_api/stores/branches/branch_service.dart';
import 'package:delivery_marketplace_api/media/store_media_config.dart';
import 'package:delivery_marketplace_api/media/store_media_repository.dart';
import 'package:delivery_marketplace_api/media/store_media_service.dart';
import 'package:delivery_marketplace_api/catalog/product_media/product_media_config.dart';
import 'package:delivery_marketplace_api/catalog/product_media/product_media_repository.dart';
import 'package:delivery_marketplace_api/catalog/product_media/product_media_service.dart';
import 'package:delivery_marketplace_api/storage/object_storage.dart';
import 'package:postgres/postgres.dart';

const _accountScreenKey = 'admin.accounts';
const _roleScreenKey = 'admin.roles';
const _auditScreenKey = 'admin.audit.suspicious_events';

Future<void> main(List<String> args) async {
  Connection? connection;
  var serverStarted = false;
  try {
    final environment = Platform.environment;
    final runtimeConfig = RuntimeConfig.fromEnvironment(
      environment,
      args: args,
    );
    final tlsConfig = ApiServerTlsConfig.fromEnvironment(environment);
    // Validate files, validity dates, key pairing, and OpenSSL before the
    // database connection or any listener is opened.
    tlsConfig.createSecurityContext();
    final resourceKeys = _resourceKeys(environment);
    _requireDisabledOtpDelivery(environment);
    final postgresConfig = _postgresConfig(environment, runtimeConfig.appEnv);
    connection = await openPostgresConnection(
      host: postgresConfig.host,
      port: postgresConfig.port,
      database: postgresConfig.database,
      username: postgresConfig.username,
      password: postgresConfig.password,
      sslMode: postgresConfig.sslMode,
      sslRootCertFile: postgresConfig.sslRootCertFile,
    );
    await _verifySchemaReady(connection);

    final auditEvents = AuditEventStore(connection);
    final customerEligibilityPolicy = AccountEligibilityPolicy.fromEnvironment(
      environment,
    );
    final employeePolicy = EmployeeAuthenticationPolicy.fromEnvironment(
      environment,
    );
    final sessionPolicy = SessionPolicy.fromEnvironment(environment);
    final otpPolicy = OtpPolicy.fromEnvironment(environment);
    final otpHmacKey = otpHmacKeyFromEnvironment(environment);
    final suspiciousPolicy = SuspiciousEventPolicy.fromEnvironment(environment);
    final authorization = AuthorizationService(
      AuthorizationRepository(connection),
    );
    final sessions = SessionService(
      connection: connection,
      auditEvents: auditEvents,
      policy: sessionPolicy,
      customerEligibilityPolicy: customerEligibilityPolicy,
      employeeEligibilityPolicy: employeePolicy,
    );
    final approvals = SensitiveApprovalService(
      connection: connection,
      policy: DatabaseApprovalPolicy(
        connection: connection,
        eligibleStatusKeys: employeePolicy.eligibleStatusKeys,
        accountResourceKey: resourceKeys.account,
        accountScreenKey: _accountScreenKey,
      ),
      auditEvents: auditEvents,
    );
    final credentials = EmployeeCredentialsRepository(connection);
    final passwordHasher = Argon2idPasswordHasher();
    final employeeAuthentication = EmployeeAuthenticationService(
      credentials: credentials,
      auditEvents: auditEvents,
      passwordHasher: passwordHasher,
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
      passwordHasher: passwordHasher,
      roleScreenKey: _roleScreenKey,
      roleResourceKey: resourceKeys.role,
      accountScreenKey: _accountScreenKey,
      accountResourceKey: resourceKeys.account,
      sensitiveApprovalService: approvals,
    );
    final fxRateRepository = FxRateRepository(connection);
    final fxRates = FxRateService(
      repository: fxRateRepository,
      authorization: authorization,
      approvals: approvals,
    );
    final deliveryFees = DeliveryFeeService(
      repository: DeliveryFeeRepository(connection),
      authorization: authorization,
      approvals: approvals,
      fxRates: fxRateRepository,
    );
    final merchantAgreements = MerchantAgreementService(
      repository: MerchantAgreementRepository(connection),
      authorization: authorization,
      approvals: approvals,
      fxRates: fxRateRepository,
    );
    final promotionDefinitionRepository = PromotionDefinitionRepository(
      connection,
    );
    final promotionDefinitions = PromotionDefinitionService(
      repository: promotionDefinitionRepository,
      authorization: authorization,
      approvals: approvals,
    );
    final promotionCoupons = PromotionCouponService(
      repository: PromotionCouponRepository(connection),
      definitions: promotionDefinitionRepository,
      authorization: authorization,
      auditEvents: auditEvents,
    );
    final loyalty = LoyaltyService(
      repository: LoyaltyRepository(connection),
      authorization: authorization,
      auditEvents: auditEvents,
    );
    final customerPromotionContext = PostgresCustomerPromotionContextProvider(
      connection,
    );
    final quotes = QuoteService(
      repository: QuoteRepository(connection),
      contextProvider: PostgresQuoteContextProvider(
        connection,
        promotionContextProvider: customerPromotionContext,
      ),
      sourceProvider: PostgresQuoteSourceProvider(connection),
      pointsBalanceProvider: PostgresQuotePointsBalanceProvider(connection),
      couponService: promotionCoupons,
    );
    final customerOtp = CustomerOtpService(
      auditEvents: auditEvents,
      challenges: CustomerOtpChallenges(
        connection: connection,
        auditEvents: auditEvents,
        hmacKey: otpHmacKey,
        eligibilityPolicy: customerEligibilityPolicy,
        now: DateTime.now,
      ),
      transport: const _UnavailableOtpTransport(),
      policy: otpPolicy,
      codeGenerator: SecureOtpCodeGenerator(),
    );
    final suspiciousEvents = SuspiciousEventsApi(
      connection: connection,
      authorization: authorization,
      auditEvents: auditEvents,
      policy: suspiciousPolicy,
      reviewScreenKey: _auditScreenKey,
      eventResourceKey: resourceKeys.auditEvent,
    );
    final stores = StoreService(
      repository: StoreRepository(connection),
      authorization: authorization,
    );
    final branches = BranchService(
      repository: PostgresBranchRepository(connection),
      authorization: authorization,
    );
    final productCatalog = ProductCatalogService(
      ProductCatalogRepository(connection),
      authorization,
    );
    final productVariants = ProductVariantService(
      ProductVariantRepository(connection),
      authorization,
    );
    final storeMediaConfig = StoreMediaConfig.fromEnvironment(environment);
    final productMediaConfig = ProductMediaConfig.fromEnvironment(environment);
    final mediaEndpoint = Uri.parse(
      _requiredSetting(environment, 'S3_ENDPOINT'),
    );
    final objectStorage = ObjectStorageClient(
      endpoint: mediaEndpoint,
      accessKeyId: _requiredSetting(environment, 'S3_ACCESS_KEY_ID'),
      secretAccessKey: _requiredSetting(
        environment,
        'S3_SECRET_ACCESS_KEY',
        trim: false,
      ),
      region: _s3Region(environment),
      usePathStyle: _s3UsePathStyle(environment),
    );
    final storeMedia = StoreMediaService(
      repository: StoreMediaRepository(connection),
      objectStorage: objectStorage,
      bucket: _requiredSetting(environment, 'S3_BUCKET'),
      config: storeMediaConfig,
      authorization: authorization,
    );
    final productMedia = ProductMediaService(
      repository: ProductMediaRepository(connection),
      objectStorage: objectStorage,
      bucket: _requiredSetting(environment, 'S3_BUCKET'),
      config: productMediaConfig,
      authorization: authorization,
    );
    final customerAddresses = CustomerAddressService(
      CustomerAddressRepository(connection),
    );
    final customerNearbyStores = CustomerNearbyStoresService(
      CustomerNearbyStoresRepository(connection),
    );
    final customerCart = CustomerCartService(
      CustomerCartRepository(connection),
    );
    final checkoutPolicySettings = CheckoutPolicySettingsService(
      repository: CheckoutPolicySettingsRepository(connection),
      authorization: authorization,
    );
    final customerCheckout = CustomerCheckoutQuoteService(
      repository: CustomerCheckoutRepository(
        connection: connection,
        cartRepository: CustomerCartRepository(connection),
        addressRepository: CustomerAddressRepository(connection),
      ),
      quoteService: quotes,
      policySettings: checkoutPolicySettings,
    );
    final checkoutPricingRequests = CheckoutPricingRequestService(
      connection: connection,
      authorization: authorization,
      settingsRepository: CheckoutPolicySettingsRepository(connection),
    );
    final customerOrderService = CustomerOrderService(
      connection: connection,
      checkoutRepository: CustomerCheckoutRepository(
        connection: connection,
        cartRepository: CustomerCartRepository(connection),
        addressRepository: CustomerAddressRepository(connection),
      ),
      quoteService: quotes,
      settingsRepository: CheckoutPolicySettingsRepository(connection),
      couponService: promotionCoupons,
    );
    final customerOrderHistory = CustomerOrderHistoryService(
      connection: connection,
      cartRepository: CustomerCartRepository(connection),
    );
    final customerPurchaseChanges = CustomerPurchaseChangeService(
      connection: connection,
      quotes: quotes,
    );
    final deliveryUnitSplitting = DeliveryUnitSplitService(
      connection: connection,
    );
    final deliveryAvailableOrders = DeliveryAvailableOrdersService(
      connection: connection,
      authorization: authorization,
    );
    final customerCustomCart = CustomerCustomCartService(
      repository: CustomerCartRepository(connection),
    );
    final customerCustomCartImages = CustomerCustomCartImageService(
      repository: CustomerCustomCartImageRepository(connection),
      objectStorage: objectStorage,
      bucket: _requiredSetting(environment, 'S3_BUCKET'),
      config: productMediaConfig,
    );
    final customerOfferRepository = CustomerOfferRepository(
      connection,
      targetAccountResourceKey: resourceKeys.account,
    );
    final customerOffers = CustomerOfferService(
      repository: customerOfferRepository,
      promotionContextProvider: customerPromotionContext,
    );
    final customerPromotionSegments = CustomerPromotionSegmentService(
      repository: customerOfferRepository,
      authorization: authorization,
    );

    final server = await startApiServer(
      customerOtpService: customerOtp,
      sessionService: sessions,
      employeeAuthenticationService: employeeAuthentication,
      adminAccountManagementService: adminAccounts,
      sensitiveApprovalService: approvals,
      suspiciousEventsApi: suspiciousEvents,
      storeRoutes: StoreRoutes(stores),
      branchRoutes: BranchRoutes(branches),
      storeMediaRoutes: StoreMediaRoutes(storeMedia),
      productCatalogRoutes: ProductCatalogRoutes(productCatalog),
      catalogReadRoutes: CatalogReadRoutes(
        CatalogReadService(CatalogReadRepository(connection)),
      ),
      catalogSearchRoutes: CatalogSearchRoutes(
        CatalogSearchService(CatalogReadRepository(connection)),
      ),
      fxRateRoutes: FxRateRoutes(fxRates),
      deliveryFeeRoutes: DeliveryFeeRoutes(deliveryFees),
      merchantAgreementRoutes: MerchantAgreementRoutes(merchantAgreements),
      promotionDefinitionRoutes: PromotionDefinitionRoutes(
        promotionDefinitions,
      ),
      promotionCouponRoutes: PromotionCouponRoutes(promotionCoupons),
      loyaltyRoutes: LoyaltyRoutes(loyalty),
      quoteRoutes: QuoteRoutes(quotes),
      customerAddressesRoutes: CustomerAddressesRoutes(customerAddresses),
      customerNearbyStoresRoutes: CustomerNearbyStoresRoutes(
        customerNearbyStores,
      ),
      customerCartRoutes: CustomerCartRoutes(customerCart),
      customerCustomCartRoutes: CustomerCustomCartRoutes(
        customCart: customerCustomCart,
        images: customerCustomCartImages,
      ),
      customerCheckoutRoutes: CustomerCheckoutRoutes(customerCheckout),
      adminCheckoutSettingsRoutes: AdminCheckoutSettingsRoutes(
        checkoutPolicySettings,
      ),
      deliveryUnitSplitRoutes: DeliveryUnitSplitRoutes(deliveryUnitSplitting),
      customerOrderConfirmationRoutes: CustomerOrderConfirmationRoutes(
        customerOrderService,
      ),
      customerOrderHistoryRoutes: CustomerOrderHistoryRoutes(
        customerOrderHistory,
      ),
      deliveryOrderExecutionRoutes: DeliveryOrderExecutionRoutes(
        DeliveryOrderExecutionService(
          connection,
          purchaseChangeService: customerPurchaseChanges,
        ),
      ),
      deliveryPurchaseProgressRoutes: DeliveryPurchaseProgressRoutes(
        DeliveryPurchaseProgressService(connection: connection),
      ),
      customerPurchaseChangeRoutes: CustomerPurchaseChangeRoutes(
        customerPurchaseChanges,
      ),
      deliveryAssignmentRoutes: DeliveryAssignmentRoutes(
        DeliveryAssignmentService(
          connection: connection,
          authorization: authorization,
          eligibility: const UnavailableDeliveryCourierEligibilityProvider(),
        ),
      ),
      customerCheckoutPricingRequestRoutes:
          CustomerCheckoutPricingRequestRoutes(checkoutPricingRequests),
      adminCheckoutPricingRequestRoutes: AdminCheckoutPricingRequestRoutes(
        checkoutPricingRequests,
      ),
      deliveryAvailableOrdersRoutes: DeliveryAvailableOrdersRoutes(
        deliveryAvailableOrders,
      ),
      customerFavoritesRoutes: CustomerFavoritesRoutes(
        FavoriteService(FavoriteRepository(connection)),
      ),
      customerOffersRoutes: CustomerOffersRoutes(customerOffers),
      customerPromotionSegmentRoutes: CustomerPromotionSegmentRoutes(
        customerPromotionSegments,
      ),
      productVariantRoutes: ProductVariantRoutes(productVariants),
      productMediaRoutes: ProductMediaRoutes(productMedia),
      tlsConfig: tlsConfig,
      port: runtimeConfig.apiPort,
      address: InternetAddress.anyIPv4,
    );
    serverStarted = true;
    stdout.writeln(
      'API service listening with TLS on ${server.address.address}:${server.port}.',
    );
    stdout.writeln(
      'Customer OTP delivery is disabled until an approved provider is configured.',
    );
  } on FormatException catch (error) {
    stderr.writeln('API startup configuration error: ${error.message}');
    exitCode = 64;
  } catch (_) {
    stderr.writeln('API startup failed; check configuration and dependencies.');
    exitCode = 1;
  } finally {
    if (connection != null && !serverStarted) {
      try {
        await closePostgresConnection(connection);
      } catch (_) {
        stderr.writeln('API database connection cleanup failed.');
        exitCode = 1;
      }
    }
  }
}

_ResourceKeys _resourceKeys(Map<String, String> environment) => _ResourceKeys(
  account: _requiredSetting(environment, 'API_ACCOUNT_RESOURCE_KEY'),
  role: _requiredSetting(environment, 'API_ROLE_RESOURCE_KEY'),
  auditEvent: _requiredSetting(environment, 'API_AUDIT_EVENT_RESOURCE_KEY'),
);

void _requireDisabledOtpDelivery(Map<String, String> environment) {
  if (environment['OTP_DELIVERY_MODE'] != 'disabled') {
    throw const FormatException(
      'OTP_DELIVERY_MODE must be explicitly set to disabled until an approved delivery provider is available.',
    );
  }
}

_PostgresConfig _postgresConfig(
  Map<String, String> environment,
  String appEnv,
) {
  final rawPort = environment['PGPORT'];
  final port = rawPort == null ? 5432 : int.tryParse(rawPort);
  if (port == null || port < 1 || port > 65535) {
    throw const FormatException('PGPORT must be from 1 to 65535.');
  }
  final rawSslMode = environment['PGSSLMODE'];
  final String? sslRootCertFile;
  final SslMode sslMode;
  if (appEnv == 'prod') {
    if (rawSslMode != 'verify-full') {
      throw const FormatException('Production requires PGSSLMODE=verify-full.');
    }
    sslMode = SslMode.verifyFull;
    sslRootCertFile = _requiredSetting(environment, 'PGSSLROOTCERT_FILE');
  } else {
    switch (rawSslMode) {
      case 'disable':
        if (environment.containsKey('PGSSLROOTCERT_FILE')) {
          throw const FormatException(
            'PGSSLROOTCERT_FILE is only valid with PostgreSQL TLS verify-full.',
          );
        }
        sslMode = SslMode.disable;
        sslRootCertFile = null;
      case 'require':
        if (environment.containsKey('PGSSLROOTCERT_FILE')) {
          throw const FormatException(
            'PGSSLROOTCERT_FILE is only valid with PostgreSQL TLS verify-full.',
          );
        }
        sslMode = SslMode.require;
        sslRootCertFile = null;
      case 'verify-full':
        sslMode = SslMode.verifyFull;
        sslRootCertFile = _requiredSetting(environment, 'PGSSLROOTCERT_FILE');
      case null:
      default:
        throw const FormatException(
          'Non-production PGSSLMODE must be explicitly set to disable, require, or verify-full.',
        );
    }
  }
  return _PostgresConfig(
    host: _requiredSetting(environment, 'PGHOST'),
    port: port,
    database: _requiredSetting(environment, 'PGDATABASE'),
    username: _requiredSetting(environment, 'PGUSER'),
    password: _requiredSetting(environment, 'PGPASSWORD', trim: false),
    sslMode: sslMode,
    sslRootCertFile: sslRootCertFile,
  );
}

String _requiredSetting(
  Map<String, String> environment,
  String name, {
  bool trim = true,
}) {
  final raw = environment[name];
  final value = trim ? raw?.trim() : raw;
  if (value == null || value.isEmpty) {
    throw FormatException('Required environment variable $name is missing.');
  }
  return value;
}

bool _s3UsePathStyle(Map<String, String> environment) =>
    switch (environment['S3_USE_PATH_STYLE']) {
      null || 'true' => true,
      'false' => false,
      _ => throw const FormatException(
        'S3_USE_PATH_STYLE must be true or false.',
      ),
    };

String _s3Region(Map<String, String> environment) {
  final rawRegion = environment['S3_REGION'];
  if (rawRegion == null) return 'us-east-1';
  final region = rawRegion.trim();
  if (region.isEmpty)
    throw const FormatException('S3_REGION must not be empty.');
  return region;
}

Future<void> _verifySchemaReady(Connection connection) async {
  final rows = await connection.execute('''
    SELECT to_regclass('accounts'),
           to_regclass('permissions'),
           to_regclass('role_permission_grants'),
           to_regclass('account_resource_scopes'),
           to_regclass('account_sessions'),
           to_regclass('account_credentials'),
           to_regclass('audit_events'),
           to_regclass('sensitive_approval_requests'),
           to_regclass('stores'),
           to_regclass('store_categories'),
           to_regclass('store_category_links'),
           to_regclass('store_branches'),
           to_regclass('store_media')
  ''');
  if (rows.length != 1 || rows.single.any((value) => value == null)) {
    throw const FormatException(
      'Database schema is not ready; apply migrations before starting the API.',
    );
  }
}

final class _PostgresConfig {
  const _PostgresConfig({
    required this.host,
    required this.port,
    required this.database,
    required this.username,
    required this.password,
    required this.sslMode,
    required this.sslRootCertFile,
  });

  final String host;
  final int port;
  final String database;
  final String username;
  final String password;
  final SslMode sslMode;
  final String? sslRootCertFile;
}

final class _ResourceKeys {
  const _ResourceKeys({
    required this.account,
    required this.role,
    required this.auditEvent,
  });

  final String account;
  final String role;
  final String auditEvent;
}

/// No provider has been authorized. Returning an error here causes the OTP
/// service to invalidate the challenge and respond with a generic failure;
/// this transport never sends or exposes a code.
final class _UnavailableOtpTransport implements OtpTransport {
  const _UnavailableOtpTransport();

  @override
  Future<void> sendCode({
    required String phoneNumber,
    required String code,
  }) async => throw const OtpDeliveryException();
}
