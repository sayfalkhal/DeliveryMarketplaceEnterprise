import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/admin/admin_account_management_service.dart';
import 'package:delivery_marketplace_api/approvals/sensitive_approval_service.dart';
import 'package:delivery_marketplace_api/auth/otp/otp_service.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_service.dart';
import 'package:delivery_marketplace_api/security/privacy/suspicious_events_api.dart';

import 'api_server_tls_config.dart';

import 'admin_accounts/admin_account_routes.dart';
import 'checkout/admin_checkout_pricing_request_routes.dart';
import 'admin_accounts/employee_auth_routes.dart';
import 'approvals/sensitive_approval_routes.dart';
import 'stores/branch_routes.dart';
import 'stores/store_media_routes.dart';
import 'stores/store_routes.dart';
import 'catalog/product_routes.dart';
import 'catalog/variant_routes.dart';
import 'catalog/product_media_routes.dart';
import 'catalog/branch_item_routes.dart';
import 'catalog/bulk_price_routes.dart';
import 'catalog/catalog_excel_import_routes.dart';
import 'catalog/catalog_read_routes.dart';
import 'catalog/catalog_search_routes.dart';
import 'authentication/bearer_token_middleware.dart';
import 'pricing/fx/fx_rate_routes.dart';
import 'pricing/fees/delivery_fee_routes.dart';
import 'pricing/agreements/merchant_agreement_routes.dart';
import 'promotions/definitions/promotion_definition_routes.dart';
import 'promotions/coupons/promotion_coupon_routes.dart';
import 'loyalty/loyalty_routes.dart';
import 'pricing/quotes/quote_routes.dart';
import 'customer_addresses/customer_addresses_routes.dart';
import 'customer_discovery/customer_nearby_stores_routes.dart';
import 'cart/customer_cart_routes.dart';
import 'customer_checkout/customer_checkout_routes.dart';
import 'checkout/admin_checkout_settings_routes.dart';
import 'delivery_orders/delivery_unit_split_routes.dart';
import 'delivery_orders/delivery_assignment_routes.dart';
import 'checkout/customer_checkout_pricing_request_routes.dart';
import 'checkout/customer_order_confirmation_routes.dart';
import 'checkout/customer_order_history_routes.dart';
import 'checkout/customer_purchase_change_routes.dart';
import 'checkout/delivery_available_orders_routes.dart';
import 'delivery_orders/delivery_order_execution_routes.dart';
import 'delivery_orders/delivery_purchase_progress_routes.dart';
import 'cart/customer_custom_cart_routes.dart';
import 'favorites/customer_favorites_routes.dart';
import 'promotions/customer_offers_routes.dart';
import 'promotions/customer_promotion_segment_routes.dart';

Future<HttpServer> startApiServer({
  required CustomerOtpService customerOtpService,
  required SessionService sessionService,
  required EmployeeAuthenticationService employeeAuthenticationService,
  required AdminAccountManagementService adminAccountManagementService,
  SuspiciousEventsApi? suspiciousEventsApi,
  SensitiveApprovalService? sensitiveApprovalService,
  StoreRoutes? storeRoutes,
  BranchRoutes? branchRoutes,
  StoreMediaRoutes? storeMediaRoutes,
  ProductCatalogRoutes? productCatalogRoutes,
  ProductVariantRoutes? productVariantRoutes,
  ProductMediaRoutes? productMediaRoutes,
  BranchItemRoutes? branchItemRoutes,
  BulkPriceRoutes? bulkPriceRoutes,
  CatalogExcelImportRoutes? catalogExcelImportRoutes,
  CatalogReadRoutes? catalogReadRoutes,
  CatalogSearchRoutes? catalogSearchRoutes,
  FxRateRoutes? fxRateRoutes,
  DeliveryFeeRoutes? deliveryFeeRoutes,
  MerchantAgreementRoutes? merchantAgreementRoutes,
  PromotionDefinitionRoutes? promotionDefinitionRoutes,
  PromotionCouponRoutes? promotionCouponRoutes,
  LoyaltyRoutes? loyaltyRoutes,
  QuoteRoutes? quoteRoutes,
  CustomerAddressesRoutes? customerAddressesRoutes,
  CustomerNearbyStoresRoutes? customerNearbyStoresRoutes,
  CustomerCartRoutes? customerCartRoutes,
  CustomerCustomCartRoutes? customerCustomCartRoutes,
  CustomerCheckoutRoutes? customerCheckoutRoutes,
  AdminCheckoutSettingsRoutes? adminCheckoutSettingsRoutes,
  DeliveryUnitSplitRoutes? deliveryUnitSplitRoutes,
  CustomerOrderConfirmationRoutes? customerOrderConfirmationRoutes,
  CustomerOrderHistoryRoutes? customerOrderHistoryRoutes,
  DeliveryOrderExecutionRoutes? deliveryOrderExecutionRoutes,
  DeliveryPurchaseProgressRoutes? deliveryPurchaseProgressRoutes,
  CustomerPurchaseChangeRoutes? customerPurchaseChangeRoutes,
  DeliveryAssignmentRoutes? deliveryAssignmentRoutes,
  CustomerCheckoutPricingRequestRoutes? customerCheckoutPricingRequestRoutes,
  AdminCheckoutPricingRequestRoutes? adminCheckoutPricingRequestRoutes,
  DeliveryAvailableOrdersRoutes? deliveryAvailableOrdersRoutes,
  CustomerFavoritesRoutes? customerFavoritesRoutes,
  CustomerOffersRoutes? customerOffersRoutes,
  CustomerPromotionSegmentRoutes? customerPromotionSegmentRoutes,
  ApiServerTlsConfig? tlsConfig,
  bool allowInsecureHttpForTests = false,
  int port = 8080,
  InternetAddress? address,
}) async {
  final authentication = BearerTokenMiddleware(
    verifySession: sessionService.authenticate,
  );
  final employeeRoutes = EmployeeAuthRoutes(employeeAuthenticationService);
  final adminAccountRoutes = AdminAccountRoutes(adminAccountManagementService);
  final approvalRoutes = sensitiveApprovalService == null
      ? null
      : SensitiveApprovalRoutes(
          sensitiveApprovalService,
          adminAccountManagementService,
        );
  final bindAddress = address ?? InternetAddress.anyIPv4;
  final HttpServer server;
  if (tlsConfig != null) {
    // Build and validate every external TLS input before opening a listener.
    final context = tlsConfig.createSecurityContext();
    server = await HttpServer.bindSecure(bindAddress, port, context);
  } else {
    if (!allowInsecureHttpForTests ||
        !bindAddress.isLoopback ||
        Platform.environment['APP_ENV'] == 'prod') {
      throw StateError(
        'API TLS configuration is required; HTTP is limited to explicit loopback test fixtures.',
      );
    }
    server = await HttpServer.bind(bindAddress, port);
  }

  server.listen((request) {
    unawaited(
      _handleRequest(
        request,
        customerOtpService,
        sessionService,
        employeeRoutes,
        adminAccountRoutes,
        storeRoutes,
        branchRoutes,
        storeMediaRoutes,
        productCatalogRoutes,
        productVariantRoutes,
        productMediaRoutes,
        branchItemRoutes,
        bulkPriceRoutes,
        catalogExcelImportRoutes,
        catalogReadRoutes,
        catalogSearchRoutes,
        fxRateRoutes,
        deliveryFeeRoutes,
        merchantAgreementRoutes,
        promotionDefinitionRoutes,
        promotionCouponRoutes,
        loyaltyRoutes,
        quoteRoutes,
        customerAddressesRoutes,
        customerNearbyStoresRoutes,
        customerCartRoutes,
        customerCustomCartRoutes,
        customerCheckoutRoutes,
        adminCheckoutSettingsRoutes,
        deliveryUnitSplitRoutes,
        customerOrderConfirmationRoutes,
        customerOrderHistoryRoutes,
        deliveryOrderExecutionRoutes,
        deliveryPurchaseProgressRoutes,
        customerPurchaseChangeRoutes,
        deliveryAssignmentRoutes,
        customerCheckoutPricingRequestRoutes,
        adminCheckoutPricingRequestRoutes,
        deliveryAvailableOrdersRoutes,
        customerFavoritesRoutes,
        customerOffersRoutes,
        customerPromotionSegmentRoutes,
        suspiciousEventsApi,
        approvalRoutes,
        authentication,
      ),
    );
  });
  return server;
}

Future<void> _handleRequest(
  HttpRequest request,
  CustomerOtpService customerOtpService,
  SessionService sessionService,
  EmployeeAuthRoutes employeeRoutes,
  AdminAccountRoutes adminAccountRoutes,
  StoreRoutes? storeRoutes,
  BranchRoutes? branchRoutes,
  StoreMediaRoutes? storeMediaRoutes,
  ProductCatalogRoutes? productCatalogRoutes,
  ProductVariantRoutes? productVariantRoutes,
  ProductMediaRoutes? productMediaRoutes,
  BranchItemRoutes? branchItemRoutes,
  BulkPriceRoutes? bulkPriceRoutes,
  CatalogExcelImportRoutes? catalogExcelImportRoutes,
  CatalogReadRoutes? catalogReadRoutes,
  CatalogSearchRoutes? catalogSearchRoutes,
  FxRateRoutes? fxRateRoutes,
  DeliveryFeeRoutes? deliveryFeeRoutes,
  MerchantAgreementRoutes? merchantAgreementRoutes,
  PromotionDefinitionRoutes? promotionDefinitionRoutes,
  PromotionCouponRoutes? promotionCouponRoutes,
  LoyaltyRoutes? loyaltyRoutes,
  QuoteRoutes? quoteRoutes,
  CustomerAddressesRoutes? customerAddressesRoutes,
  CustomerNearbyStoresRoutes? customerNearbyStoresRoutes,
  CustomerCartRoutes? customerCartRoutes,
  CustomerCustomCartRoutes? customerCustomCartRoutes,
  CustomerCheckoutRoutes? customerCheckoutRoutes,
  AdminCheckoutSettingsRoutes? adminCheckoutSettingsRoutes,
  DeliveryUnitSplitRoutes? deliveryUnitSplitRoutes,
  CustomerOrderConfirmationRoutes? customerOrderConfirmationRoutes,
  CustomerOrderHistoryRoutes? customerOrderHistoryRoutes,
  DeliveryOrderExecutionRoutes? deliveryOrderExecutionRoutes,
  DeliveryPurchaseProgressRoutes? deliveryPurchaseProgressRoutes,
  CustomerPurchaseChangeRoutes? customerPurchaseChangeRoutes,
  DeliveryAssignmentRoutes? deliveryAssignmentRoutes,
  CustomerCheckoutPricingRequestRoutes? customerCheckoutPricingRequestRoutes,
  AdminCheckoutPricingRequestRoutes? adminCheckoutPricingRequestRoutes,
  DeliveryAvailableOrdersRoutes? deliveryAvailableOrdersRoutes,
  CustomerFavoritesRoutes? customerFavoritesRoutes,
  CustomerOffersRoutes? customerOffersRoutes,
  CustomerPromotionSegmentRoutes? customerPromotionSegmentRoutes,
  SuspiciousEventsApi? suspiciousEventsApi,
  SensitiveApprovalRoutes? approvalRoutes,
  BearerTokenMiddleware authentication,
) async {
  try {
    if (await employeeRoutes.handle(request)) return;

    if (request.method == 'GET' && request.uri.path == '/health') {
      await _respond(request.response, HttpStatus.ok, {'status': 'ok'});
      return;
    }

    if (request.method == 'GET' && request.uri.path == '/ws') {
      try {
        final webSocket = await WebSocketTransformer.upgrade(request);
        webSocket.listen((_) {}, onError: (_) {});
      } catch (_) {
        try {
          request.response.statusCode = HttpStatus.badRequest;
          await request.response.close();
        } catch (_) {
          // The failed WebSocket upgrade may already have closed the response.
        }
      }
      return;
    }

    if (request.method == 'POST' &&
        request.uri.path == '/api/auth/request-otp') {
      await _requestOtp(request, customerOtpService);
      return;
    }

    if (request.method == 'POST' && request.uri.path == '/api/auth/verify') {
      await _verifyOtpAndCreateSession(
        request,
        customerOtpService,
        sessionService,
      );
      return;
    }

    final path = request.uri.path;
    final activeCatalogReadRoutes = catalogReadRoutes;
    if (activeCatalogReadRoutes != null &&
        activeCatalogReadRoutes.matches(request)) {
      await activeCatalogReadRoutes.handle(request);
      return;
    }
    final activeCatalogSearchRoutes = catalogSearchRoutes;
    if (activeCatalogSearchRoutes != null &&
        activeCatalogSearchRoutes.matches(request)) {
      await activeCatalogSearchRoutes.handle(request);
      return;
    }
    final activeBranchRoutes = branchRoutes;
    if (activeBranchRoutes != null &&
        activeBranchRoutes.matchesPublic(request)) {
      await activeBranchRoutes.handlePublic(request);
      return;
    }
    final activeStoreMediaRoutes = storeMediaRoutes;
    if (activeStoreMediaRoutes != null &&
        activeStoreMediaRoutes.matchesPublic(request)) {
      await activeStoreMediaRoutes.handlePublic(request);
      return;
    }
    final activeProductMediaRoutes = productMediaRoutes;
    if (activeProductMediaRoutes != null &&
        activeProductMediaRoutes.matchesPublic(request)) {
      await activeProductMediaRoutes.handlePublic(request);
      return;
    }
    final isAdminIdentityRoute =
        request.method == 'GET' && path == '/api/admin/auth/me';
    final isAdminManagementRoute = adminAccountRoutes.matches(request);
    final activeStoreRoutes = storeRoutes;
    final isStoreManagementRoute =
        activeStoreRoutes != null && activeStoreRoutes.matches(request);
    final isBranchManagementRoute =
        activeBranchRoutes != null && activeBranchRoutes.matchesAdmin(request);
    final isStoreMediaManagementRoute =
        activeStoreMediaRoutes != null &&
        activeStoreMediaRoutes.matchesAdmin(request);
    final activeProductCatalogRoutes = productCatalogRoutes;
    final isProductCatalogRoute =
        activeProductCatalogRoutes != null &&
        activeProductCatalogRoutes.matches(request);
    final activeProductVariantRoutes = productVariantRoutes;
    final isProductVariantRoute =
        activeProductVariantRoutes != null &&
        activeProductVariantRoutes.matches(request);
    final isProductMediaRoute =
        activeProductMediaRoutes != null &&
        activeProductMediaRoutes.matchesAdmin(request);
    final activeBranchItemRoutes = branchItemRoutes;
    final isBranchItemRoute =
        activeBranchItemRoutes != null &&
        activeBranchItemRoutes.matches(request);
    final activeBulkPriceRoutes = bulkPriceRoutes;
    final isBulkPriceRoute =
        activeBulkPriceRoutes != null && activeBulkPriceRoutes.matches(request);
    final activeCatalogExcelImportRoutes = catalogExcelImportRoutes;
    final isCatalogExcelImportRoute =
        activeCatalogExcelImportRoutes != null &&
        activeCatalogExcelImportRoutes.matches(request);
    final activeFxRateRoutes = fxRateRoutes;
    final isFxRateRoute =
        activeFxRateRoutes != null && activeFxRateRoutes.matches(request);
    final activeDeliveryFeeRoutes = deliveryFeeRoutes;
    final isDeliveryFeeRoute =
        activeDeliveryFeeRoutes != null &&
        activeDeliveryFeeRoutes.matches(request);
    final activeMerchantAgreementRoutes = merchantAgreementRoutes;
    final isMerchantAgreementRoute =
        activeMerchantAgreementRoutes != null &&
        activeMerchantAgreementRoutes.matches(request);
    final activePromotionDefinitionRoutes = promotionDefinitionRoutes;
    final isPromotionDefinitionRoute =
        activePromotionDefinitionRoutes != null &&
        activePromotionDefinitionRoutes.matches(request);
    final activePromotionCouponRoutes = promotionCouponRoutes;
    final isPromotionCouponRoute =
        activePromotionCouponRoutes != null &&
        activePromotionCouponRoutes.matches(request);
    final activeLoyaltyRoutes = loyaltyRoutes;
    final isLoyaltyRoute =
        activeLoyaltyRoutes != null && activeLoyaltyRoutes.matches(request);
    final activeQuoteRoutes = quoteRoutes;
    final isQuoteRoute =
        activeQuoteRoutes != null && activeQuoteRoutes.matches(request);
    final activeCustomerAddressesRoutes = customerAddressesRoutes;
    final isCustomerAddressesRoute =
        activeCustomerAddressesRoutes != null &&
        activeCustomerAddressesRoutes.matches(request);
    final activeCustomerNearbyStoresRoutes = customerNearbyStoresRoutes;
    final isCustomerNearbyStoresRoute =
        activeCustomerNearbyStoresRoutes != null &&
        activeCustomerNearbyStoresRoutes.matches(request);
    final activeCustomerCartRoutes = customerCartRoutes;
    final isCustomerCartRoute =
        activeCustomerCartRoutes != null &&
        activeCustomerCartRoutes.matches(request);
    final activeCustomerCustomCartRoutes = customerCustomCartRoutes;
    final isCustomerCustomCartRoute =
        activeCustomerCustomCartRoutes != null &&
        activeCustomerCustomCartRoutes.matches(request);
    final activeCustomerCheckoutRoutes = customerCheckoutRoutes;
    final isCustomerCheckoutRoute =
        activeCustomerCheckoutRoutes != null &&
        activeCustomerCheckoutRoutes.matches(request);
    final activeCustomerOrderConfirmationRoutes =
        customerOrderConfirmationRoutes;
    final isCustomerOrderConfirmationRoute =
        activeCustomerOrderConfirmationRoutes != null &&
        activeCustomerOrderConfirmationRoutes.matches(request);
    final activeCustomerOrderHistoryRoutes = customerOrderHistoryRoutes;
    final isCustomerOrderHistoryRoute =
        activeCustomerOrderHistoryRoutes != null &&
        activeCustomerOrderHistoryRoutes.matches(request);
    final activeDeliveryOrderExecutionRoutes = deliveryOrderExecutionRoutes;
    final isDeliveryOrderExecutionRoute =
        activeDeliveryOrderExecutionRoutes != null &&
        activeDeliveryOrderExecutionRoutes.matches(request);
    final activeDeliveryPurchaseProgressRoutes = deliveryPurchaseProgressRoutes;
    final isDeliveryPurchaseProgressRoute =
        activeDeliveryPurchaseProgressRoutes != null &&
        activeDeliveryPurchaseProgressRoutes.matches(request);
    final activeCustomerPurchaseChangeRoutes = customerPurchaseChangeRoutes;
    final isCustomerPurchaseChangeRoute =
        activeCustomerPurchaseChangeRoutes != null &&
        activeCustomerPurchaseChangeRoutes.matches(request);
    final activeDeliveryAssignmentRoutes = deliveryAssignmentRoutes;
    final isDeliveryAssignmentRoute =
        activeDeliveryAssignmentRoutes != null &&
        activeDeliveryAssignmentRoutes.matches(request);
    final activeCustomerCheckoutPricingRequestRoutes =
        customerCheckoutPricingRequestRoutes;
    final isCustomerCheckoutPricingRequestRoute =
        activeCustomerCheckoutPricingRequestRoutes != null &&
        activeCustomerCheckoutPricingRequestRoutes.matches(request);
    final activeAdminCheckoutPricingRequestRoutes =
        adminCheckoutPricingRequestRoutes;
    final isAdminCheckoutPricingRequestRoute =
        activeAdminCheckoutPricingRequestRoutes != null &&
        activeAdminCheckoutPricingRequestRoutes.matches(request);
    final activeDeliveryAvailableOrdersRoutes = deliveryAvailableOrdersRoutes;
    final isDeliveryAvailableOrdersRoute =
        activeDeliveryAvailableOrdersRoutes != null &&
        activeDeliveryAvailableOrdersRoutes.matches(request);
    final activeAdminCheckoutSettingsRoutes = adminCheckoutSettingsRoutes;
    final isAdminCheckoutSettingsRoute =
        activeAdminCheckoutSettingsRoutes != null &&
        activeAdminCheckoutSettingsRoutes.matches(request);
    final activeDeliveryUnitSplitRoutes = deliveryUnitSplitRoutes;
    final isDeliveryUnitSplitRoute =
        activeDeliveryUnitSplitRoutes != null &&
        activeDeliveryUnitSplitRoutes.matches(request);
    final activeCustomerFavoritesRoutes = customerFavoritesRoutes;
    final isCustomerFavoritesRoute =
        activeCustomerFavoritesRoutes != null &&
        activeCustomerFavoritesRoutes.matches(request);
    final activeCustomerOffersRoutes = customerOffersRoutes;
    final isCustomerOffersRoute =
        activeCustomerOffersRoutes != null &&
        activeCustomerOffersRoutes.matches(request);
    final activeCustomerPromotionSegmentRoutes = customerPromotionSegmentRoutes;
    final isCustomerPromotionSegmentRoute =
        activeCustomerPromotionSegmentRoutes != null &&
        activeCustomerPromotionSegmentRoutes.matches(request);
    final activeApprovalRoutes = approvalRoutes;
    final isSensitiveApprovalRoute =
        activeApprovalRoutes != null && activeApprovalRoutes.matches(request);
    final activeSuspiciousEventsApi = suspiciousEventsApi;
    final isSuspiciousEventsRoute =
        activeSuspiciousEventsApi != null && path == SuspiciousEventsApi.path;
    final isCustomerIdentityRoute =
        request.method == 'GET' && path == '/api/me';
    final isProtectedRoute =
        isAdminIdentityRoute ||
        isAdminManagementRoute ||
        isAdminCheckoutSettingsRoute ||
        isDeliveryUnitSplitRoute ||
        isStoreManagementRoute ||
        isBranchManagementRoute ||
        isStoreMediaManagementRoute ||
        isProductCatalogRoute ||
        isProductVariantRoute ||
        isProductMediaRoute ||
        isBranchItemRoute ||
        isBulkPriceRoute ||
        isCatalogExcelImportRoute ||
        isFxRateRoute ||
        isDeliveryFeeRoute ||
        isMerchantAgreementRoute ||
        isPromotionDefinitionRoute ||
        isPromotionCouponRoute ||
        isLoyaltyRoute ||
        isQuoteRoute ||
        isCustomerAddressesRoute ||
        isCustomerNearbyStoresRoute ||
        isCustomerCartRoute ||
        isCustomerCustomCartRoute ||
        isCustomerCheckoutRoute ||
        isCustomerOrderHistoryRoute ||
        isDeliveryOrderExecutionRoute ||
        isDeliveryPurchaseProgressRoute ||
        isCustomerPurchaseChangeRoute ||
        isDeliveryAssignmentRoute ||
        isCustomerOrderConfirmationRoute ||
        isCustomerCheckoutPricingRequestRoute ||
        isAdminCheckoutPricingRequestRoute ||
        isDeliveryAvailableOrdersRoute ||
        isCustomerFavoritesRoute ||
        isCustomerOffersRoute ||
        isCustomerPromotionSegmentRoute ||
        isSuspiciousEventsRoute ||
        isSensitiveApprovalRoute ||
        (request.method == 'GET' &&
            (path == '/api/me' || path == '/api/sessions')) ||
        (request.method == 'POST' &&
            (path == '/api/sessions/current/rotate' ||
                RegExp(r'^/api/sessions/[0-9]+/revoke$').hasMatch(path)));

    if (!isProtectedRoute) {
      await _respond(request.response, HttpStatus.notFound, {
        'error': 'not_found',
      });
      return;
    }

    final claims = await authentication.authenticate(request);
    if (isSuspiciousEventsRoute) {
      await activeSuspiciousEventsApi.handle(request, claims: claims);
      return;
    }

    if (isSensitiveApprovalRoute) {
      if (claims == null ||
          claims.principalKind != SessionPrincipalKind.employee) {
        await _respond(request.response, HttpStatus.unauthorized, {
          'error': 'unauthorized',
        });
        return;
      }
      await activeApprovalRoutes.handle(request, claims: claims);
      return;
    }

    if (claims == null ||
        ((isAdminIdentityRoute || isAdminManagementRoute) &&
            claims.principalKind != SessionPrincipalKind.employee) ||
        (isAdminCheckoutSettingsRoute &&
            claims.principalKind != SessionPrincipalKind.employee) ||
        (isDeliveryUnitSplitRoute &&
            claims.principalKind != SessionPrincipalKind.employee) ||
        (isStoreManagementRoute &&
            claims.principalKind != SessionPrincipalKind.employee) ||
        (isBranchManagementRoute &&
            claims.principalKind != SessionPrincipalKind.employee) ||
        (isStoreMediaManagementRoute &&
            claims.principalKind != SessionPrincipalKind.employee) ||
        (isProductCatalogRoute &&
            claims.principalKind != SessionPrincipalKind.employee) ||
        (isProductVariantRoute &&
            claims.principalKind != SessionPrincipalKind.employee) ||
        (isProductMediaRoute &&
            claims.principalKind != SessionPrincipalKind.employee) ||
        (isBranchItemRoute &&
            claims.principalKind != SessionPrincipalKind.employee) ||
        (isBulkPriceRoute &&
            claims.principalKind != SessionPrincipalKind.employee) ||
        (isCatalogExcelImportRoute &&
            claims.principalKind != SessionPrincipalKind.employee) ||
        (isFxRateRoute &&
            claims.principalKind != SessionPrincipalKind.employee) ||
        (isDeliveryFeeRoute &&
            claims.principalKind != SessionPrincipalKind.employee) ||
        (isMerchantAgreementRoute &&
            claims.principalKind != SessionPrincipalKind.employee) ||
        (isPromotionDefinitionRoute &&
            claims.principalKind != SessionPrincipalKind.employee) ||
        (isPromotionCouponRoute &&
            claims.principalKind != SessionPrincipalKind.employee) ||
        (isLoyaltyRoute &&
            ((path.startsWith('/api/admin/loyalty/') &&
                    claims.principalKind != SessionPrincipalKind.employee) ||
                (path.startsWith('/api/loyalty/') &&
                    claims.principalKind != SessionPrincipalKind.customer))) ||
        (isCustomerIdentityRoute &&
            claims.principalKind != SessionPrincipalKind.customer) ||
        (isQuoteRoute &&
            claims.principalKind != SessionPrincipalKind.customer) ||
        (isCustomerAddressesRoute &&
            claims.principalKind != SessionPrincipalKind.customer) ||
        (isCustomerCustomCartRoute &&
            claims.principalKind != SessionPrincipalKind.customer) ||
        (isCustomerCheckoutRoute &&
            claims.principalKind != SessionPrincipalKind.customer) ||
        (isCustomerOrderHistoryRoute &&
            claims.principalKind != SessionPrincipalKind.customer) ||
        (isDeliveryOrderExecutionRoute &&
            claims.principalKind != SessionPrincipalKind.customer) ||
        (isDeliveryPurchaseProgressRoute &&
            claims.principalKind != SessionPrincipalKind.employee) ||
        (isDeliveryAssignmentRoute &&
            claims.principalKind != SessionPrincipalKind.employee) ||
        (isCustomerFavoritesRoute &&
            claims.principalKind != SessionPrincipalKind.customer)) {
      await _respond(request.response, HttpStatus.unauthorized, {
        'error': 'unauthorized',
      });
      return;
    }

    if (isAdminManagementRoute) {
      await adminAccountRoutes.handle(
        request,
        actorAccountId: claims.accountId,
      );
      return;
    }

    if (isStoreManagementRoute) {
      await activeStoreRoutes.handle(request, actorAccountId: claims.accountId);
      return;
    }

    if (isBranchManagementRoute) {
      await activeBranchRoutes.handleAdmin(
        request,
        actorAccountId: claims.accountId,
      );
      return;
    }

    if (isStoreMediaManagementRoute) {
      await activeStoreMediaRoutes.handleAdmin(
        request,
        actorAccountId: claims.accountId,
      );
      return;
    }

    if (isProductCatalogRoute) {
      await activeProductCatalogRoutes.handle(
        request,
        actorAccountId: claims.accountId,
      );
      return;
    }

    if (isProductVariantRoute) {
      await activeProductVariantRoutes.handle(
        request,
        actorAccountId: claims.accountId,
      );
      return;
    }

    if (isProductMediaRoute) {
      await activeProductMediaRoutes.handleAdmin(
        request,
        actorAccountId: claims.accountId,
      );
      return;
    }

    if (isBranchItemRoute) {
      await activeBranchItemRoutes.handle(
        request,
        actorAccountId: claims.accountId,
      );
      return;
    }

    if (isBulkPriceRoute) {
      await activeBulkPriceRoutes.handle(
        request,
        actorAccountId: claims.accountId,
      );
      return;
    }

    if (isCatalogExcelImportRoute) {
      await activeCatalogExcelImportRoutes.handle(
        request,
        actorAccountId: claims.accountId,
      );
      return;
    }

    if (isFxRateRoute) {
      await activeFxRateRoutes.handle(
        request,
        actorAccountId: claims.accountId,
      );
      return;
    }

    if (isDeliveryFeeRoute) {
      await activeDeliveryFeeRoutes.handle(
        request,
        actorAccountId: claims.accountId,
      );
      return;
    }

    if (isMerchantAgreementRoute) {
      await activeMerchantAgreementRoutes.handle(
        request,
        actorAccountId: claims.accountId,
      );
      return;
    }

    if (isPromotionDefinitionRoute) {
      await activePromotionDefinitionRoutes.handle(
        request,
        actorAccountId: claims.accountId,
      );
      return;
    }

    if (isPromotionCouponRoute) {
      await activePromotionCouponRoutes.handle(
        request,
        actorAccountId: claims.accountId,
      );
      return;
    }

    if (isLoyaltyRoute) {
      await activeLoyaltyRoutes.handle(request, claims: claims);
      return;
    }

    if (isQuoteRoute) {
      await activeQuoteRoutes.handle(request, claims: claims);
      return;
    }

    if (isCustomerAddressesRoute) {
      await activeCustomerAddressesRoutes.handle(request, claims: claims);
      return;
    }

    if (isCustomerNearbyStoresRoute) {
      await activeCustomerNearbyStoresRoutes.handle(request, claims: claims);
      return;
    }

    if (isCustomerCartRoute) {
      await activeCustomerCartRoutes.handle(request, claims: claims);
      return;
    }

    if (isCustomerCustomCartRoute) {
      await activeCustomerCustomCartRoutes.handle(request, claims: claims);
      return;
    }

    if (isCustomerCheckoutRoute) {
      await activeCustomerCheckoutRoutes.handle(
        request,
        claims: claims,
        confirmationAvailable: activeCustomerOrderConfirmationRoutes != null,
      );
      return;
    }

    if (isCustomerOrderConfirmationRoute) {
      await activeCustomerOrderConfirmationRoutes.handle(
        request,
        claims: claims,
      );
      return;
    }

    if (isCustomerOrderHistoryRoute) {
      await activeCustomerOrderHistoryRoutes.handle(request, claims: claims);
      return;
    }

    if (isDeliveryOrderExecutionRoute) {
      await activeDeliveryOrderExecutionRoutes.handle(request, claims: claims);
      return;
    }

    if (isDeliveryPurchaseProgressRoute) {
      await activeDeliveryPurchaseProgressRoutes.handle(
        request,
        claims: claims,
      );
      return;
    }

    if (isCustomerPurchaseChangeRoute) {
      await activeCustomerPurchaseChangeRoutes.handle(request, claims: claims);
      return;
    }

    if (isDeliveryAssignmentRoute) {
      await activeDeliveryAssignmentRoutes.handle(request, claims: claims);
      return;
    }

    if (isCustomerCheckoutPricingRequestRoute) {
      await activeCustomerCheckoutPricingRequestRoutes.handle(
        request,
        claims: claims,
      );
      return;
    }

    if (isAdminCheckoutPricingRequestRoute) {
      await activeAdminCheckoutPricingRequestRoutes.handle(
        request,
        claims: claims,
      );
      return;
    }

    if (isDeliveryAvailableOrdersRoute) {
      await activeDeliveryAvailableOrdersRoutes.handle(request, claims: claims);
      return;
    }

    if (isAdminCheckoutSettingsRoute) {
      await activeAdminCheckoutSettingsRoutes.handle(
        request,
        actorAccountId: claims.accountId,
      );
      return;
    }

    if (isDeliveryUnitSplitRoute) {
      await activeDeliveryUnitSplitRoutes.handle(
        request,
        actorAccountId: claims.accountId,
      );
      return;
    }

    if (isCustomerFavoritesRoute) {
      await activeCustomerFavoritesRoutes.handle(request, claims: claims);
      return;
    }

    if (isCustomerOffersRoute) {
      await activeCustomerOffersRoutes.handle(request, claims: claims);
      return;
    }

    if (isCustomerPromotionSegmentRoute) {
      await activeCustomerPromotionSegmentRoutes.handle(
        request,
        claims: claims,
      );
      return;
    }

    if (isAdminIdentityRoute ||
        (request.method == 'GET' && path == '/api/me')) {
      await _respond(request.response, HttpStatus.ok, {
        'accountId': claims.accountId,
        'sessionId': claims.sessionId,
        'expiresAt': claims.expiresAt.toUtc().toIso8601String(),
      });
      return;
    }

    if (request.method == 'GET' && path == '/api/sessions') {
      final sessions = await sessionService.listOwnedSessions(
        accountId: claims.accountId,
        principalKind: claims.principalKind,
      );
      await _respond(request.response, HttpStatus.ok, {
        'sessions': [
          for (final session in sessions)
            {
              'sessionId': session.sessionId,
              'deviceId': session.deviceId,
              'createdAt': session.createdAt.toUtc().toIso8601String(),
              'expiresAt': session.expiresAt.toUtc().toIso8601String(),
              'revokedAt': session.revokedAt?.toUtc().toIso8601String(),
            },
        ],
      });
      return;
    }

    if (request.method == 'POST' && path == '/api/sessions/current/rotate') {
      final receipt = await sessionService.rotateSession(
        sessionId: claims.sessionId,
        accountId: claims.accountId,
        principalKind: claims.principalKind,
      );
      if (receipt == null) {
        await _respond(request.response, HttpStatus.unauthorized, {
          'error': 'unauthorized',
        });
        return;
      }

      await _respond(request.response, HttpStatus.ok, {
        'token': receipt.token,
        'sessionId': receipt.sessionId,
        'expiresAt': receipt.expiresAt.toUtc().toIso8601String(),
      });
      return;
    }

    final match = RegExp(r'^/api/sessions/([0-9]+)/revoke$').firstMatch(path);
    final sessionId = match == null ? null : int.tryParse(match.group(1)!);
    if (sessionId == null) {
      await _respond(request.response, HttpStatus.notFound, {
        'error': 'not_found',
      });
      return;
    }

    final revoked = await sessionService.revokeOwnedSession(
      accountId: claims.accountId,
      sessionId: sessionId,
      principalKind: claims.principalKind,
    );
    if (!revoked) {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
      return;
    }

    await _respond(request.response, HttpStatus.ok, {'revoked': true});
  } catch (_) {
    await _respond(request.response, HttpStatus.internalServerError, {
      'error': 'internal_server_error',
    });
  }
}

Future<void> _requestOtp(
  HttpRequest request,
  CustomerOtpService customerOtpService,
) async {
  final Object? decodedBody;
  try {
    decodedBody = jsonDecode(await utf8.decoder.bind(request).join());
  } catch (_) {
    await _respond(request.response, HttpStatus.badRequest, {
      'error': 'invalid_request',
    });
    return;
  }

  if (decodedBody is! Map<String, dynamic> ||
      decodedBody['phoneNumber'] is! String ||
      (decodedBody['phoneNumber'] as String).trim().isEmpty) {
    await _respond(request.response, HttpStatus.badRequest, {
      'error': 'invalid_request',
    });
    return;
  }

  final receipt = await customerOtpService.request(
    phoneNumber: decodedBody['phoneNumber'] as String,
  );
  if (receipt == null) {
    await _respond(request.response, HttpStatus.unauthorized, {
      'error': 'unauthorized',
    });
    return;
  }

  await _respond(request.response, HttpStatus.ok, {
    'challengeId': receipt.challengeId,
    'expiresAt': receipt.expiresAt.toUtc().toIso8601String(),
  });
}

Future<void> _verifyOtpAndCreateSession(
  HttpRequest request,
  CustomerOtpService customerOtpService,
  SessionService sessionService,
) async {
  final Object? decodedBody;
  try {
    decodedBody = jsonDecode(await utf8.decoder.bind(request).join());
  } catch (_) {
    await _respond(request.response, HttpStatus.badRequest, {
      'error': 'invalid_request',
    });
    return;
  }

  if (decodedBody is! Map<String, dynamic> ||
      decodedBody['challengeId'] is! int ||
      decodedBody['code'] is! String) {
    await _respond(request.response, HttpStatus.badRequest, {
      'error': 'invalid_request',
    });
    return;
  }

  final verified = await customerOtpService.verify(
    challengeId: decodedBody['challengeId'] as int,
    code: decodedBody['code'] as String,
  );
  if (verified == null) {
    await _respond(request.response, HttpStatus.unauthorized, {
      'error': 'unauthorized',
    });
    return;
  }

  final receipt = await sessionService.createSession(
    customer: verified,
    deviceId: request.headers.value('X-Device-Id'),
  );
  if (receipt == null) {
    await _respond(request.response, HttpStatus.unauthorized, {
      'error': 'unauthorized',
    });
    return;
  }

  await _respond(request.response, HttpStatus.ok, {
    'token': receipt.token,
    'sessionId': receipt.sessionId,
    'expiresAt': receipt.expiresAt.toUtc().toIso8601String(),
  });
}

Future<void> _respond(
  HttpResponse response,
  int statusCode,
  Map<String, Object?> body,
) async {
  response.statusCode = statusCode;
  response.headers.contentType = ContentType.json;
  response.write(jsonEncode(body));
  await response.close();
}
