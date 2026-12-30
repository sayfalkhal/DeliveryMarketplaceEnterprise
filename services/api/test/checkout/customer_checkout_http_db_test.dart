import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/cart/customer_cart.dart';
import 'package:delivery_marketplace_api/cart/customer_cart_repository.dart';
import 'package:delivery_marketplace_api/cart/customer_custom_cart_service.dart';
import 'package:delivery_marketplace_api/checkout/customer_checkout_quote_service.dart';
import 'package:delivery_marketplace_api/checkout/customer_checkout_repository.dart';
import 'package:delivery_marketplace_api/checkout/checkout_policy_settings_repository.dart';
import 'package:delivery_marketplace_api/checkout/checkout_policy_settings_service.dart';
import 'package:delivery_marketplace_api/checkout/checkout_pricing_request_service.dart';
import 'package:delivery_marketplace_api/checkout/customer_order_service.dart';
import 'package:delivery_marketplace_api/checkout/customer_order_history_service.dart';
import 'package:delivery_marketplace_api/checkout/order_confirmation_models.dart';
import 'package:delivery_marketplace_api/checkout/delivery_available_orders_service.dart';
import 'package:delivery_marketplace_api/checkout/postgres_checkout_custom_line_price_source.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address_repository.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/customer_checkout/customer_checkout_routes.dart';
import 'package:delivery_marketplace_api/http/checkout/customer_checkout_pricing_request_routes.dart';
import 'package:delivery_marketplace_api/http/checkout/admin_checkout_pricing_request_routes.dart';
import 'package:delivery_marketplace_api/http/checkout/customer_order_confirmation_routes.dart';
import 'package:delivery_marketplace_api/http/checkout/customer_order_history_routes.dart';
import 'package:delivery_marketplace_api/http/checkout/delivery_available_orders_routes.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_models.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_repository.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_service.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_repository.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_models.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_repository.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_service.dart';
import 'package:delivery_marketplace_api/promotions/customer/customer_promotion_context.dart';
import 'package:delivery_marketplace_api/promotions/evaluation/promotion_evaluator_models.dart';
import 'package:delivery_marketplace_api/promotions/funding/promotion_funding_attributor.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test('checkout quote confirmation preserves multi-key first-order reservations and rolls back failures', () async {
    final connection = await _connect(Platform.environment);
    final schema =
        't057_checkout_${pid}_${DateTime.now().microsecondsSinceEpoch}';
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
      final checkoutMigrationVersions = await connection.execute('''
        SELECT count(*) FROM schema_migrations
        WHERE version IN (
          '0035_customer_checkout_orders.sql',
          '0036_t058_checkout_atomicity.sql'
        )
      ''');
      expect(checkoutMigrationVersions.single[0], 2);

      final accounts = AccountRepository(connection);
      final customer = await accounts.createAccount(
        roleKey: 'customer',
        status: 't057-customer-active',
      );
      final otherCustomer = await accounts.createAccount(
        roleKey: 'customer',
        status: 't057-customer-active',
      );
      final raceCustomerA = await accounts.createAccount(
        roleKey: 'customer',
        status: 't060-coupon-race-customer-active',
      );
      final raceCustomerB = await accounts.createAccount(
        roleKey: 'customer',
        status: 't060-coupon-race-customer-active',
      );
      final addressRepository = CustomerAddressRepository(connection);
      final address = await addressRepository.createOwned(
        customerAccountId: customer.accountId,
        input: const CustomerAddressInput(
          label: 'Home',
          addressText: 'Fixture address one',
          deliveryRegionKey: 'fixture-region',
          latitude: null,
          longitude: null,
          locationSource: CustomerAddressLocationSource.manual,
        ),
      );
      final secondAddress = await addressRepository.createOwned(
        customerAccountId: customer.accountId,
        input: const CustomerAddressInput(
          label: 'Work',
          addressText: 'Fixture address two',
          deliveryRegionKey: 'fixture-region',
          latitude: null,
          longitude: null,
          locationSource: CustomerAddressLocationSource.manual,
        ),
      );
      final otherAddress = await addressRepository.createOwned(
        customerAccountId: otherCustomer.accountId,
        input: const CustomerAddressInput(
          label: 'Other',
          addressText: 'Other customer address',
          deliveryRegionKey: 'fixture-region',
          latitude: null,
          longitude: null,
          locationSource: CustomerAddressLocationSource.manual,
        ),
      );
      final raceAddressA = await addressRepository.createOwned(
        customerAccountId: raceCustomerA.accountId,
        input: const CustomerAddressInput(
          label: 'Race A',
          addressText: 'Race customer A address',
          deliveryRegionKey: 'fixture-region',
          latitude: null,
          longitude: null,
          locationSource: CustomerAddressLocationSource.manual,
        ),
      );
      final raceAddressB = await addressRepository.createOwned(
        customerAccountId: raceCustomerB.accountId,
        input: const CustomerAddressInput(
          label: 'Race B',
          addressText: 'Race customer B address',
          deliveryRegionKey: 'fixture-region',
          latitude: null,
          longitude: null,
          locationSource: CustomerAddressLocationSource.manual,
        ),
      );

      final storeRows = await connection.execute(
        "INSERT INTO stores(name_ar,name_en,status,is_visible) VALUES ('متجر','Fixture store','open',TRUE) RETURNING store_id",
      );
      final storeId = storeRows.single[0] as int;
      final couponAdmin = await accounts.createAccount(
        roleKey: 'admin',
        status: 't060-coupon-fixture-active',
      );
      // Promotion approval validates that configured regions exist in the DB.
      await connection.execute(
        Sql.named('''INSERT INTO store_branches
          (store_id,address,latitude,longitude,phone,opening_hours,delivery_zone,is_visible)
          VALUES (@storeId,'Other region fixture',33.9,35.5,
                  '+15550000001','always','fixture-other-region',TRUE)'''),
        parameters: {'storeId': storeId},
      );
      final auditEvents = AuditEventStore(connection);
      final promotionDefinitions = PromotionDefinitionRepository(connection);
      final couponPromotionVersionId = await _approvedCouponPromotion(
        connection: connection,
        definitions: promotionDefinitions,
        auditEvents: auditEvents,
        actorAccountId: couponAdmin.accountId,
        storeId: storeId,
      );
      final couponPromotion = await promotionDefinitions.findByVersionId(
        couponPromotionVersionId,
      );
      expect(couponPromotion, isNotNull);
      final ineligiblePromotionVersionId = await _approvedCouponPromotion(
        connection: connection,
        definitions: promotionDefinitions,
        auditEvents: auditEvents,
        actorAccountId: couponAdmin.accountId,
        storeId: storeId,
        regionKey: 'fixture-other-region',
      );
      final ineligiblePromotion = await promotionDefinitions.findByVersionId(
        ineligiblePromotionVersionId,
      );
      expect(ineligiblePromotion, isNotNull);
      final couponRepository = PromotionCouponRepository(connection);
      final couponService = PromotionCouponService(
        repository: couponRepository,
        definitions: promotionDefinitions,
        authorization: AuthorizationService(
          AuthorizationRepository(connection),
        ),
        auditEvents: auditEvents,
      );
      final validCoupon = await couponRepository.create(
        PromotionCouponTerms(
          promotionVersionId: couponPromotionVersionId,
          code: 'fixture-checkout-coupon',
          enabled: true,
          startsAtUtc: DateTime.utc(2026, 12, 24),
          endsAtUtc: DateTime.utc(2026, 12, 26),
          maximumUses: 1,
        ),
      );
      final expiredCoupon = await couponRepository.create(
        PromotionCouponTerms(
          promotionVersionId: couponPromotionVersionId,
          code: 'fixture-expired-checkout-coupon',
          enabled: true,
          startsAtUtc: DateTime.utc(2026, 12, 23),
          endsAtUtc: DateTime.utc(2026, 12, 24),
          maximumUses: 1,
        ),
      );
      final rollbackCoupon = await couponRepository.create(
        PromotionCouponTerms(
          promotionVersionId: couponPromotionVersionId,
          code: 'fixture-rollback-checkout-coupon',
          enabled: true,
          startsAtUtc: DateTime.utc(2026, 12, 24),
          endsAtUtc: DateTime.utc(2026, 12, 26),
          maximumUses: null,
        ),
      );
      final ineligibleCoupon = await couponRepository.create(
        PromotionCouponTerms(
          promotionVersionId: ineligiblePromotionVersionId,
          code: 'fixture-ineligible-checkout-coupon',
          enabled: true,
          startsAtUtc: DateTime.utc(2026, 12, 24),
          endsAtUtc: DateTime.utc(2026, 12, 26),
          maximumUses: 1,
        ),
      );
      final raceCoupon = await couponRepository.create(
        PromotionCouponTerms(
          promotionVersionId: couponPromotionVersionId,
          code: 'fixture-race-checkout-coupon',
          enabled: true,
          startsAtUtc: DateTime.utc(2026, 12, 24),
          endsAtUtc: DateTime.utc(2026, 12, 26),
          maximumUses: 1,
        ),
      );
      final branchRows = await connection.execute(
        Sql.named('''INSERT INTO store_branches
          (store_id,address,latitude,longitude,phone,opening_hours,delivery_zone,is_visible)
          VALUES (@storeId,'Fixture branch',33.9,35.5,'+15550000000','always','fixture-region',TRUE)
          RETURNING branch_id'''),
        parameters: {'storeId': storeId},
      );
      final branchId = branchRows.single[0] as int;
      final categoryRows = await connection.execute(
        "INSERT INTO catalog_categories(name_ar,name_en) VALUES ('فئة','Category') RETURNING category_id",
      );
      final productRows = await connection.execute(
        Sql.named('''INSERT INTO catalog_products
          (name_ar,name_en,barcode,internal_code,category_id,is_visible)
          VALUES ('صنف','Fixture item','fixture-t057-barcode','fixture-t057-code',@categoryId,TRUE)
          RETURNING product_id'''),
        parameters: {'categoryId': categoryRows.single[0]},
      );
      final productId = productRows.single[0] as int;
      await connection.execute(
        Sql.named(
          'INSERT INTO branch_items(branch_id,product_id,is_available) VALUES (@branchId,@productId,TRUE)',
        ),
        parameters: {'branchId': branchId, 'productId': productId},
      );
      await connection.execute(
        Sql.named('''INSERT INTO branch_item_prices(branch_id,product_id,currency,original_minor)
          VALUES (@branchId,@productId,'USD',1500)'''),
        parameters: {'branchId': branchId, 'productId': productId},
      );

      final cartRepository = CustomerCartRepository(connection);
      final settingsRepository = CheckoutPolicySettingsRepository(connection);
      final checkoutPolicySettings = CheckoutPolicySettingsService(
        repository: settingsRepository,
        authorization: AuthorizationService(
          AuthorizationRepository(connection),
        ),
      );
      final cart = await cartRepository.add(
        customerAccountId: customer.accountId,
        expectedVersion: 0,
        input: CustomerCartLineInput(
          storeId: storeId,
          branchId: branchId,
          productId: productId,
          quantity: 2,
        ),
      );
      final contextProvider = _CheckoutContextProvider();
      final sourceProvider = _CheckoutSourceProvider();
      final quoteService = QuoteService(
        repository: QuoteRepository(connection),
        contextProvider: contextProvider,
        sourceProvider: sourceProvider,
        pointsBalanceProvider: _ZeroPointsBalanceProvider(),
        customLinePriceSource: PostgresCheckoutCustomLinePriceSource(
          connection,
        ),
        couponService: couponService,
      );
      final checkoutService = CustomerCheckoutQuoteService(
        repository: CustomerCheckoutRepository(
          connection: connection,
          cartRepository: cartRepository,
          addressRepository: addressRepository,
        ),
        quoteService: quoteService,
        policySettings: checkoutPolicySettings,
      );
      final routes = CustomerCheckoutRoutes(checkoutService);
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) {
        final token = request.headers.value(HttpHeaders.authorizationHeader);
        final isOther = token == 'Bearer fixture-other';
        final isEmployee = token == 'Bearer fixture-employee';
        unawaited(
          routes.handle(
            request,
            claims: SessionClaims(
              sessionId: 1,
              accountId: isOther ? otherCustomer.accountId : customer.accountId,
              deviceId: null,
              expiresAt: DateTime.utc(2030),
              principalKind: isEmployee
                  ? SessionPrincipalKind.employee
                  : SessionPrincipalKind.customer,
            ),
          ),
        );
      });
      client = HttpClient();
      final base = Uri(
        scheme: 'http',
        host: server.address.address,
        port: server.port,
      );

      final options = await _send(
        client,
        base,
        'GET',
        '/api/customer/checkout/options',
      );
      expect(options.statusCode, HttpStatus.ok);
      expect(options.body, {
        'supportedReportCurrencies': ['USD', 'LBP'],
        'settingsRevision': 0,
        'paymentMethods': [],
        'paymentCurrencies': [],
        'deliveryTimingModes': [],
        'deliverySchedule': {
          'timezone': 'Asia/Beirut',
          'windows': <Object?>[],
          'minimumLeadMinutes': null,
          'maximumBookingDays': null,
        },
        'customItemPricingPolicy': 'block_confirmation',
        'confirmationAvailable': false,
      });
      final employeeOptions = await _send(
        client,
        base,
        'GET',
        '/api/customer/checkout/options',
        token: 'fixture-employee',
      );
      expect(employeeOptions.statusCode, HttpStatus.unauthorized);
      final unavailableConfirmation = await _send(
        client,
        base,
        'POST',
        '/api/customer/checkout/confirm',
        body: const {},
      );
      expect(unavailableConfirmation.statusCode, HttpStatus.notFound);

      final createBody = {
        'expectedCartVersion': cart.version,
        'customerAddressId': address.addressId,
        'reportCurrency': 'LBP',
        'optionalCustomerFeeAccepted': false,
      };
      final invalidCoupon = await _send(
        client,
        base,
        'POST',
        '/api/customer/checkout/quote',
        body: {...createBody, 'couponCode': 'fixture-coupon'},
      );
      expect(invalidCoupon.statusCode, HttpStatus.unprocessableEntity);
      expect(invalidCoupon.body['error'], 'invalidCoupon');
      final unsupportedLoyalty = await _send(
        client,
        base,
        'POST',
        '/api/customer/checkout/quote',
        body: {...createBody, 'loyaltyRedemptionRequested': true},
      );
      expect(unsupportedLoyalty.statusCode, HttpStatus.badRequest);
      expect(sourceProvider.loadCount, 1);
      final unsupportedIntentWrites = await connection.execute('''
        SELECT
          (SELECT count(*) FROM promotion_coupon_uses),
          (SELECT count(*) FROM loyalty_ledger_entries)
      ''');
      expect(
        unsupportedIntentWrites.single.toList(),
        [0, 0],
        reason:
            'Unsupported coupon and loyalty intents must not consume value.',
      );
      // Invalid coupon validation loads trusted sources before rejecting it;
      // clear that observation so the injected-line assertion stays scoped.
      sourceProvider.lastRequest = null;

      final injectedLines = await _send(
        client,
        base,
        'POST',
        '/api/customer/checkout/quote',
        body: {
          ...createBody,
          'lines': [
            {
              'storeId': storeId,
              'branchId': branchId,
              'productId': productId,
              'quantity': 99,
              'unitPriceMinor': '1',
            },
          ],
        },
      );
      expect(injectedLines.statusCode, HttpStatus.badRequest);
      expect(sourceProvider.lastRequest, isNull);
      final created = await _send(
        client,
        base,
        'POST',
        '/api/customer/checkout/quote',
        body: createBody,
      );
      expect(created.statusCode, HttpStatus.created);
      final quote = created.body['quote'] as Map<String, dynamic>;
      final quoteId = quote['quoteId'] as int;
      expect(sourceProvider.lastRequest?.customerAddressId, address.addressId);
      expect(sourceProvider.lastRequest?.lines.single.storeId, storeId);
      expect(sourceProvider.lastRequest?.lines.single.branchId, branchId);
      expect(sourceProvider.lastRequest?.lines.single.productId, productId);
      expect(sourceProvider.lastRequest?.lines.single.quantity, 2);
      expect(created.body.toString(), isNot(contains('paymentMethod')));
      expect(created.body.toString(), isNot(contains('scheduledAt')));

      final wrongOwnerValidation = await _send(
        client,
        base,
        'POST',
        '/api/customer/checkout/quote/$quoteId/validate',
        token: 'fixture-other',
        body: {
          'expectedCartVersion': 0,
          'customerAddressId': otherAddress.addressId,
        },
      );
      expect(wrongOwnerValidation.statusCode, HttpStatus.conflict);

      final wrongAddressValidation = await _send(
        client,
        base,
        'POST',
        '/api/customer/checkout/quote/$quoteId/validate',
        body: {
          'expectedCartVersion': cart.version,
          'customerAddressId': secondAddress.addressId,
        },
      );
      expect(wrongAddressValidation.statusCode, HttpStatus.conflict);

      final sameLinesNewVersion = await cartRepository.update(
        customerAccountId: customer.accountId,
        expectedVersion: cart.version,
        cartLineId: cart.lines.single.cartLineId,
        quantity: cart.lines.single.quantity,
        customerNote: cart.lines.single.customerNote,
      );
      expect(
        sameLinesNewVersion.lines.single.quantity,
        cart.lines.single.quantity,
      );
      expect(sameLinesNewVersion.version, cart.version + 1);
      final staleContext = await _send(
        client,
        base,
        'POST',
        '/api/customer/checkout/quote/$quoteId/validate',
        body: {
          'expectedCartVersion': sameLinesNewVersion.version,
          'customerAddressId': address.addressId,
        },
      );
      expect(staleContext.statusCode, HttpStatus.conflict);
      expect(staleContext.body['error'], 'checkout_quote_context_changed');

      final withCustomLine =
          await CustomerCustomCartService(repository: cartRepository).add(
            customerAccountId: customer.accountId,
            expectedVersion: sameLinesNewVersion.version,
            sourceStoreName: 'Unlisted shop',
            itemDescription: 'Unknown-priced item',
            quantity: 1,
            customerNote: '',
          );
      final sourceLoadCountBeforeUnknownPrice = sourceProvider.loadCount;
      final unknownPrice = await _send(
        client,
        base,
        'POST',
        '/api/customer/checkout/quote',
        body: {
          'expectedCartVersion': withCustomLine.version,
          'customerAddressId': address.addressId,
          'reportCurrency': 'LBP',
          'optionalCustomerFeeAccepted': false,
        },
      );
      expect(unknownPrice.statusCode, HttpStatus.unprocessableEntity);
      expect(unknownPrice.body['error'], 'custom_item_price_unknown');
      expect(
        sourceProvider.loadCount,
        sourceLoadCountBeforeUnknownPrice,
        reason:
            'Unknown custom items are rejected before reaching B05 pricing.',
      );

      final customLine = withCustomLine.customLines.single;
      await connection.execute(
        Sql.named('''
          UPDATE checkout_policy_settings
          SET revision = 1,
              settings = @settings::jsonb,
              updated_at = now()
          WHERE settings_id = 1
        '''),
        parameters: {
          'settings': jsonEncode({
            'payment': {
              'cashOnDeliveryCurrencies': ['LBP'],
            },
            'delivery': {
              'immediateEnabled': true,
              'scheduledEnabled': false,
              'timezone': 'Asia/Beirut',
              'windows': [],
              'minimumLeadMinutes': null,
              'maximumBookingDays': null,
            },
            'customItemPricingPolicy': 'pending_pricing',
          }),
        },
      );
      final pricingService = CheckoutPricingRequestService(
        connection: connection,
        authorization: AuthorizationService(
          AuthorizationRepository(connection),
        ),
        settingsRepository: settingsRepository,
      );
      final pricingRoutes = CustomerCheckoutPricingRequestRoutes(
        pricingService,
      );
      final pricingServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      pricingServer.listen((request) {
        final isOther =
            request.headers.value(HttpHeaders.authorizationHeader) ==
            'Bearer fixture-other';
        unawaited(
          pricingRoutes.handle(
            request,
            claims: SessionClaims(
              sessionId: 1,
              accountId: isOther ? otherCustomer.accountId : customer.accountId,
              deviceId: null,
              expiresAt: DateTime.utc(2030),
              principalKind: SessionPrincipalKind.customer,
            ),
          ),
        );
      });
      final pricingBase = Uri(
        scheme: 'http',
        host: pricingServer.address.address,
        port: pricingServer.port,
      );
      final pricingBody = {
        'expectedCartVersion': withCustomLine.version,
        'customerAddressId': address.addressId,
        'reportCurrency': 'LBP',
        'customLineIds': [customLine.customLineId],
        'idempotencyKey': 't058-pricing-request-1',
      };
      late final int pricingRequestId;
      try {
        final pending = await _send(
          client,
          pricingBase,
          'POST',
          '/api/customer/checkout/pricing-requests',
          body: pricingBody,
        );
        expect(pending.statusCode, HttpStatus.accepted);
        final pendingRequest =
            pending.body['pricingRequest'] as Map<String, dynamic>;
        pricingRequestId = pendingRequest['requestId'] as int;
        expect(pendingRequest['status'], 'pending_pricing');
        expect(pendingRequest['revision'], 0);
        expect(pendingRequest['customLines'], [
          {
            'customLineId': customLine.customLineId,
            'pricingStatus': 'awaiting_price',
            'priceRevision': 0,
          },
        ]);
        final pendingCounts = await connection.execute('''
          SELECT
            (SELECT count(*) FROM customer_orders),
            (SELECT count(*) FROM delivery_units),
            (SELECT count(*) FROM first_order_promotion_reservations)
        ''');
        expect(pendingCounts.single.toList(), [0, 0, 0]);

        final wrongOwnerRead = await _send(
          client,
          pricingBase,
          'GET',
          '/api/customer/checkout/pricing-requests/$pricingRequestId',
          token: 'fixture-other',
        );
        expect(wrongOwnerRead.statusCode, HttpStatus.notFound);
        final replay = await _send(
          client,
          pricingBase,
          'POST',
          '/api/customer/checkout/pricing-requests',
          body: pricingBody,
        );
        expect(replay.statusCode, HttpStatus.accepted);
        expect(replay.body['idempotentReplay'], isTrue);
        expect(replay.body['pricingRequest']['requestId'], pricingRequestId);
        final changedReplay = await _send(
          client,
          pricingBase,
          'POST',
          '/api/customer/checkout/pricing-requests',
          body: {...pricingBody, 'customerAddressId': secondAddress.addressId},
        );
        expect(changedReplay.statusCode, HttpStatus.conflict);
      } finally {
        await pricingServer.close(force: true);
      }

      final pricingStaff = await accounts.createAccount(
        roleKey: 'admin',
        status: 't058-pricing-staff-active',
      );
      final unscopedPricingStaff = await accounts.createAccount(
        roleKey: 'admin',
        status: 't058-pricing-staff-unscoped-active',
      );
      await connection.execute(
        Sql.named('''
          INSERT INTO role_permission_grants (role_id, permission_id)
          SELECT @roleId, permission_id FROM permissions
          WHERE screen_key = 'admin.checkout.custom_item_prices'
            AND action_key IN ('view', 'edit')
          ON CONFLICT DO NOTHING
        '''),
        parameters: {'roleId': pricingStaff.role!.roleId},
      );
      await connection.execute(
        Sql.named('''
          INSERT INTO account_resource_scopes(account_id, resource_key, record_key)
          VALUES (@accountId, 'checkout.pending_pricing_request', 'queue')
        '''),
        parameters: {'accountId': pricingStaff.accountId},
      );
      final adminPricingRoutes = AdminCheckoutPricingRequestRoutes(
        pricingService,
      );
      final adminPricingServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      adminPricingServer.listen((request) {
        final isUnscoped =
            request.headers.value(HttpHeaders.authorizationHeader) ==
            'Bearer fixture-pricing-unscoped';
        unawaited(
          adminPricingRoutes.handle(
            request,
            claims: SessionClaims(
              sessionId: 1,
              accountId: isUnscoped
                  ? unscopedPricingStaff.accountId
                  : pricingStaff.accountId,
              deviceId: null,
              expiresAt: DateTime.utc(2030),
              principalKind: SessionPrincipalKind.employee,
            ),
          ),
        );
      });
      final adminPricingBase = Uri(
        scheme: 'http',
        host: adminPricingServer.address.address,
        port: adminPricingServer.port,
      );
      try {
        final unscopedQueue = await _send(
          client,
          adminPricingBase,
          'GET',
          '/api/admin/checkout/pricing-requests?status=pending_pricing',
          token: 'fixture-pricing-unscoped',
        );
        expect(unscopedQueue.statusCode, HttpStatus.forbidden);
        final queue = await _send(
          client,
          adminPricingBase,
          'GET',
          '/api/admin/checkout/pricing-requests?status=pending_pricing',
          token: 'fixture-pricing-staff',
        );
        expect(queue.statusCode, HttpStatus.ok);
        expect((queue.body['requests'] as List).length, 1);
        final priceUpdate = await _send(
          client,
          adminPricingBase,
          'PUT',
          '/api/admin/checkout/pricing-requests/$pricingRequestId/items/${customLine.customLineId}/price',
          token: 'fixture-pricing-staff',
          body: {
            'expectedRevision': 0,
            'unitPriceMinor': '250',
            'currency': 'LBP',
          },
        );
        expect(priceUpdate.statusCode, HttpStatus.ok);
        final updatedPricingRequest =
            priceUpdate.body['pricingRequest'] as Map<String, dynamic>;
        expect(
          updatedPricingRequest['status'],
          'priced_waiting_for_customer_quote',
        );
        expect(updatedPricingRequest['revision'], 1);
        expect(updatedPricingRequest['customLines'], [
          {
            'customLineId': customLine.customLineId,
            'pricingStatus': 'priced',
            'unitPriceMinor': '250',
            'currency': 'LBP',
            'priceRevision': 1,
            'pricedAtUtc': isA<String>(),
          },
        ]);
        final history = await connection.execute(
          Sql.named('''
            SELECT history.unit_price_minor, history.currency,
                   history.price_revision, history.priced_by_account_id
            FROM customer_checkout_pricing_request_item_price_history history
            JOIN customer_checkout_pricing_request_items item
              ON item.pricing_request_item_id = history.pricing_request_item_id
            WHERE item.pricing_request_id = @requestId
          '''),
          parameters: {'requestId': pricingRequestId},
        );
        expect(history.single.toList(), [
          250,
          'LBP',
          1,
          pricingStaff.accountId,
        ]);
      } finally {
        await adminPricingServer.close(force: true);
      }
      final customQuoteRequest = QuoteRequest(
        lines: [
          for (final line in withCustomLine.lines)
            QuoteLineRequest(
              storeId: line.storeId,
              branchId: line.branchId,
              productId: line.productId,
              quantity: line.quantity,
            ),
        ],
        customLineIds: [customLine.customLineId],
        pricingRequestId: pricingRequestId,
        pricingRequestRevision: 1,
        customerAddressId: address.addressId,
        reportCurrency: FxCurrency.LBP,
        optionalCustomerFeeAccepted: false,
        couponCode: validCoupon.code,
      );
      contextProvider.firstOrderEvidenceByKey = {
        'fixture-first-order-benefit': PromotionFirstOrderEvidence.eligible,
        'fixture-first-order-benefit-second':
            PromotionFirstOrderEvidence.eligible,
      };
      sourceProvider.promotions = [
        _firstOrderPromotion(productId),
        _firstOrderPromotion(
          productId,
          eligibilityKey: 'fixture-first-order-benefit-second',
          promotionDefinitionId: 9002,
          promotionVersionId: 9102,
        ),
        couponPromotion!,
        ineligiblePromotion!,
      ];
      await expectLater(
        quoteService.createQuote(
          customerAccountId: customer.accountId,
          request: QuoteRequest(
            lines: customQuoteRequest.lines,
            customLineIds: customQuoteRequest.customLineIds,
            pricingRequestId: customQuoteRequest.pricingRequestId,
            pricingRequestRevision: customQuoteRequest.pricingRequestRevision,
            customerAddressId: customQuoteRequest.customerAddressId,
            reportCurrency: customQuoteRequest.reportCurrency,
            optionalCustomerFeeAccepted:
                customQuoteRequest.optionalCustomerFeeAccepted,
            couponCode: expiredCoupon.code,
          ),
        ),
        throwsA(
          isA<QuotePricingException>().having(
            (error) => error.code,
            'code',
            QuoteError.invalidCoupon,
          ),
        ),
      );
      await expectLater(
        quoteService.createQuote(
          customerAccountId: customer.accountId,
          request: QuoteRequest(
            lines: customQuoteRequest.lines,
            customLineIds: customQuoteRequest.customLineIds,
            pricingRequestId: customQuoteRequest.pricingRequestId,
            pricingRequestRevision: customQuoteRequest.pricingRequestRevision,
            customerAddressId: customQuoteRequest.customerAddressId,
            reportCurrency: customQuoteRequest.reportCurrency,
            optionalCustomerFeeAccepted:
                customQuoteRequest.optionalCustomerFeeAccepted,
            couponCode: ineligibleCoupon.code,
          ),
        ),
        throwsA(
          isA<QuotePricingException>().having(
            (error) => error.code,
            'code',
            QuoteError.invalidCoupon,
          ),
        ),
      );
      final baselineCustomQuote = await quoteService.createQuote(
        customerAccountId: customer.accountId,
        request: QuoteRequest(
          lines: customQuoteRequest.lines,
          customLineIds: customQuoteRequest.customLineIds,
          pricingRequestId: customQuoteRequest.pricingRequestId,
          pricingRequestRevision: customQuoteRequest.pricingRequestRevision,
          customerAddressId: customQuoteRequest.customerAddressId,
          reportCurrency: customQuoteRequest.reportCurrency,
          optionalCustomerFeeAccepted:
              customQuoteRequest.optionalCustomerFeeAccepted,
        ),
      );
      final customQuoteHttp = await _send(
        client,
        base,
        'POST',
        '/api/customer/checkout/quote',
        body: {
          'expectedCartVersion': withCustomLine.version,
          'customerAddressId': address.addressId,
          'reportCurrency': 'LBP',
          'optionalCustomerFeeAccepted': false,
          'pricingRequestId': pricingRequestId,
          'pricingRequestRevision': 1,
          'couponCode': validCoupon.code,
        },
      );
      expect(customQuoteHttp.statusCode, HttpStatus.created);
      final customQuoteId =
          (customQuoteHttp.body['quote'] as Map<String, dynamic>)['quoteId']
              as int;
      final customQuote = await quoteService.getQuote(
        customerAccountId: customer.accountId,
        quoteId: customQuoteId,
      );
      final currentQuoteValidation = await _send(
        client,
        base,
        'POST',
        '/api/customer/checkout/quote/$customQuoteId/validate',
        body: {
          'expectedCartVersion': withCustomLine.version,
          'customerAddressId': address.addressId,
        },
      );
      expect(currentQuoteValidation.statusCode, HttpStatus.ok);
      expect(
        (currentQuoteValidation.body['validation']
            as Map<String, dynamic>)['status'],
        'current',
      );
      final pricedCustomSnapshot = customQuote.publicSnapshot.itemLines
          .singleWhere((line) => line['lineType'] == 'custom');
      expect(pricedCustomSnapshot['customLineId'], customLine.customLineId);
      expect(pricedCustomSnapshot['unitPriceMinor'], '250');
      expect(pricedCustomSnapshot['priceRevision'], 1);
      expect(
        customQuote.publicSnapshot.publicVersionRefs['pricingRequestId'],
        pricingRequestId,
      );
      expect(
        customQuote.publicSnapshot.publicVersionRefs['pricingRequestRevision'],
        1,
      );
      expect(
        customQuote
            .publicSnapshot
            .publicVersionRefs['customLinePriceRevisions'],
        [
          {'customLineId': customLine.customLineId, 'priceRevision': 1},
        ],
      );
      expect(
        customQuote.publicSnapshot.promotions,
        containsAll([
          containsPair(
            'firstOrderEligibilityKey',
            'fixture-first-order-benefit',
          ),
          containsPair(
            'firstOrderEligibilityKey',
            'fixture-first-order-benefit-second',
          ),
        ]),
      );
      final couponDiscount = BigInt.parse(
        customQuote.publicSnapshot.coupon!['customerDiscountMinor']! as String,
      );
      expect(couponDiscount, greaterThan(BigInt.zero));
      expect(
        customQuote.publicSnapshot.discountMinor,
        baselineCustomQuote.publicSnapshot.discountMinor + couponDiscount,
        reason: 'The coupon contributes its discount exactly once.',
      );
      expect(
        customQuote.publicSnapshot.totalMinor,
        baselineCustomQuote.publicSnapshot.totalMinor - couponDiscount,
      );
      await expectLater(
        quoteService.createQuote(
          customerAccountId: otherCustomer.accountId,
          request: customQuoteRequest,
        ),
        throwsA(isA<QuoteSourceUnavailableException>()),
      );
      await expectLater(
        quoteService.createQuote(
          customerAccountId: customer.accountId,
          request: QuoteRequest(
            lines: customQuoteRequest.lines,
            customLineIds: [customLine.customLineId + 999],
            pricingRequestId: pricingRequestId,
            pricingRequestRevision: 1,
            customerAddressId: address.addressId,
            reportCurrency: FxCurrency.LBP,
            optionalCustomerFeeAccepted: false,
          ),
        ),
        throwsA(isA<QuoteSourceUnavailableException>()),
      );

      final orderService = CustomerOrderService(
        connection: connection,
        checkoutRepository: CustomerCheckoutRepository(
          connection: connection,
          cartRepository: cartRepository,
          addressRepository: addressRepository,
        ),
        quoteService: quoteService,
        settingsRepository: settingsRepository,
        couponService: couponService,
      );
      final orderRoutes = CustomerOrderConfirmationRoutes(orderService);
      final historyService = CustomerOrderHistoryService(
        connection: connection,
        cartRepository: cartRepository,
      );
      final historyRoutes = CustomerOrderHistoryRoutes(historyService);
      final orderServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      orderServer.listen((request) {
        final isOther =
            request.headers.value(HttpHeaders.authorizationHeader) ==
            'Bearer fixture-other';
        final claims = SessionClaims(
          sessionId: 1,
          accountId: isOther ? otherCustomer.accountId : customer.accountId,
          deviceId: null,
          expiresAt: DateTime.utc(2030),
          principalKind: SessionPrincipalKind.customer,
        );
        if (historyRoutes.matches(request)) {
          unawaited(historyRoutes.handle(request, claims: claims));
        } else {
          unawaited(orderRoutes.handle(request, claims: claims));
        }
      });
      final orderBase = Uri(
        scheme: 'http',
        host: orderServer.address.address,
        port: orderServer.port,
      );
      final orderBody = {
        'quoteId': customQuote.quoteId,
        'expectedCartVersion': withCustomLine.version,
        'customerAddressId': address.addressId,
        'settingsRevision': 1,
        'paymentMethod': 'cash_on_delivery',
        'paymentCurrency': 'LBP',
        'deliveryTiming': {'mode': 'immediate'},
        'idempotencyKey': '00000000-0000-4000-8000-000000000058',
        'pricingRequestId': pricingRequestId,
        'pricingRequestRevision': 1,
      };
      try {
        final stalePolicy = await _send(
          client,
          orderBase,
          'POST',
          '/api/customer/checkout/confirm',
          body: {...orderBody, 'settingsRevision': 0},
        );
        expect(stalePolicy.statusCode, HttpStatus.conflict);
        expect(stalePolicy.body['error'], 'settings_changed');
        final wrongOwner = await _send(
          client,
          orderBase,
          'POST',
          '/api/customer/checkout/confirm',
          token: 'fixture-other',
          body: orderBody,
        );
        expect(wrongOwner.statusCode, HttpStatus.notFound);

        final concurrent = await Future.wait([
          _send(
            client,
            orderBase,
            'POST',
            '/api/customer/checkout/confirm',
            body: orderBody,
          ),
          _send(
            client,
            orderBase,
            'POST',
            '/api/customer/checkout/confirm',
            body: orderBody,
          ),
        ]);
        expect(
          concurrent.map((result) => result.statusCode).toSet(),
          {HttpStatus.created, HttpStatus.ok},
          reason:
              'Concurrent confirmation replies: ${concurrent.map((r) => '${r.statusCode}:${r.body}').join(' | ')}',
        );
        final orderId =
            (concurrent.first.body['order'] as Map<String, dynamic>)['orderId'];
        expect(
          (concurrent.last.body['order'] as Map<String, dynamic>)['orderId'],
          orderId,
        );
        expect(
          concurrent.map((result) => result.body['idempotentReplay']).toSet(),
          {false, true},
        );
        expect(concurrent.first.body.toString(), isNot(contains('merchant')));
        final replayCouponReservation =
            ((concurrent.first.body['order']
                        as Map<String, dynamic>)['snapshot']
                    as Map<String, dynamic>)['couponReservation']
                as Map<String, dynamic>;
        final replayOtherCouponReservation =
            ((concurrent.last.body['order'] as Map<String, dynamic>)['snapshot']
                    as Map<String, dynamic>)['couponReservation']
                as Map<String, dynamic>;
        expect(
          replayOtherCouponReservation['couponUseId'],
          replayCouponReservation['couponUseId'],
        );
        final couponUseCount = await connection.execute(
          Sql.named('''SELECT count(*) FROM promotion_coupon_uses
            WHERE coupon_id=@couponId AND status='reserved' '''),
          parameters: {'couponId': validCoupon.couponId},
        );
        expect(couponUseCount.single[0], 1);
        await expectLater(
          quoteService.createQuote(
            customerAccountId: customer.accountId,
            request: customQuoteRequest,
          ),
          throwsA(
            isA<QuotePricingException>().having(
              (error) => error.code,
              'code',
              QuoteError.invalidCoupon,
            ),
          ),
        );

        final changedReplay = await _send(
          client,
          orderBase,
          'POST',
          '/api/customer/checkout/confirm',
          body: {...orderBody, 'paymentCurrency': 'USD'},
        );
        expect(changedReplay.statusCode, HttpStatus.conflict);
        expect(changedReplay.body['error'], 'idempotency_key_conflict');

        // Two independently quoted customers race for a one-use coupon. Both
        // previews are valid, but confirmation must reserve only one use.
        contextProvider.firstOrderEvidenceByKey = const {};
        sourceProvider.promotions = [couponPromotion];
        final raceCartA = await cartRepository.add(
          customerAccountId: raceCustomerA.accountId,
          expectedVersion: 0,
          input: CustomerCartLineInput(
            storeId: storeId,
            branchId: branchId,
            productId: productId,
            quantity: 1,
          ),
        );
        final raceCartB = await cartRepository.add(
          customerAccountId: raceCustomerB.accountId,
          expectedVersion: 0,
          input: CustomerCartLineInput(
            storeId: storeId,
            branchId: branchId,
            productId: productId,
            quantity: 1,
          ),
        );
        final raceQuoteA = await checkoutService.createQuote(
          customerAccountId: raceCustomerA.accountId,
          expectedCartVersion: raceCartA.version,
          customerAddressId: raceAddressA.addressId,
          reportCurrency: FxCurrency.LBP,
          optionalCustomerFeeAccepted: false,
          couponCode: raceCoupon.code,
        );
        final raceQuoteB = await checkoutService.createQuote(
          customerAccountId: raceCustomerB.accountId,
          expectedCartVersion: raceCartB.version,
          customerAddressId: raceAddressB.addressId,
          reportCurrency: FxCurrency.LBP,
          optionalCustomerFeeAccepted: false,
          couponCode: raceCoupon.code,
        );
        Future<Object> raceConfirmation({
          required int customerId,
          required int addressId,
          required int cartVersion,
          required int quoteId,
          required String idempotencyKey,
        }) async {
          try {
            return await orderService.confirmCustomerOrder(
              customerId,
              CustomerOrderConfirmationRequest(
                quoteId: quoteId,
                expectedCartVersion: cartVersion,
                customerAddressId: addressId,
                settingsRevision: 1,
                paymentMethod: CustomerPaymentMethod.cash_on_delivery,
                paymentCurrency: FxCurrency.LBP,
                deliveryTiming:
                    const CustomerDeliveryTimingSelection.immediate(),
                idempotencyKey: idempotencyKey,
              ),
            );
          } catch (error) {
            return error;
          }
        }

        final racedConfirmations = await Future.wait([
          raceConfirmation(
            customerId: raceCustomerA.accountId,
            addressId: raceAddressA.addressId,
            cartVersion: raceCartA.version,
            quoteId: raceQuoteA.quoteId,
            idempotencyKey: '00000000-0000-4000-8000-000000000071',
          ),
          raceConfirmation(
            customerId: raceCustomerB.accountId,
            addressId: raceAddressB.addressId,
            cartVersion: raceCartB.version,
            quoteId: raceQuoteB.quoteId,
            idempotencyKey: '00000000-0000-4000-8000-000000000072',
          ),
        ]);
        expect(
          racedConfirmations.whereType<CustomerOrderConfirmationResult>(),
          hasLength(1),
          reason:
              'Race outcomes: ${racedConfirmations.map((r) => r is CustomerOrderConflictException ? '${r.runtimeType}: ${r.code}' : '${r.runtimeType}: $r').join(' | ')}',
        );
        final losingConfirmation = racedConfirmations
            .whereType<CustomerOrderConflictException>()
            .single;
        expect(losingConfirmation.code, 'quote_changed');
        final raceState = await connection.execute(
          Sql.named('''SELECT
              (SELECT count(*) FROM customer_orders
               WHERE customer_account_id IN (@customerA,@customerB)),
              (SELECT count(*) FROM promotion_coupon_uses
               WHERE coupon_id=@couponId AND status='reserved')'''),
          parameters: {
            'customerA': raceCustomerA.accountId,
            'customerB': raceCustomerB.accountId,
            'couponId': raceCoupon.couponId,
          },
        );
        expect(raceState.single.toList(), [1, 1]);

        final quoteReplay = await _send(
          client,
          orderBase,
          'POST',
          '/api/customer/checkout/confirm',
          body: {
            ...orderBody,
            'idempotencyKey': '00000000-0000-4000-8000-000000000059',
          },
        );
        expect(quoteReplay.statusCode, HttpStatus.conflict);
        expect(quoteReplay.body['error'], 'quote_already_confirmed');

        contextProvider.firstOrderEvidenceByKey = {
          'fixture-first-order-benefit': PromotionFirstOrderEvidence.eligible,
          'fixture-first-order-benefit-second':
              PromotionFirstOrderEvidence.eligible,
        };
        sourceProvider.promotions = [
          _firstOrderPromotion(productId),
          _firstOrderPromotion(
            productId,
            eligibilityKey: 'fixture-first-order-benefit-second',
            promotionDefinitionId: 9002,
            promotionVersionId: 9102,
          ),
        ];
        final cartWithoutCustom = await cartRepository.removeCustomLine(
          customerAccountId: customer.accountId,
          expectedVersion: withCustomLine.version,
          customLineId: customLine.customLineId,
        );
        final secondQuote = await checkoutService.createQuote(
          customerAccountId: customer.accountId,
          expectedCartVersion: cartWithoutCustom.version,
          customerAddressId: address.addressId,
          reportCurrency: FxCurrency.LBP,
          optionalCustomerFeeAccepted: false,
        );
        final duplicateReservation = await _send(
          client,
          orderBase,
          'POST',
          '/api/customer/checkout/confirm',
          body: {
            'quoteId': secondQuote.quoteId,
            'expectedCartVersion': cartWithoutCustom.version,
            'customerAddressId': address.addressId,
            'settingsRevision': 1,
            'paymentMethod': 'cash_on_delivery',
            'paymentCurrency': 'LBP',
            'deliveryTiming': {'mode': 'immediate'},
            'idempotencyKey': '00000000-0000-4000-8000-000000000060',
          },
        );
        expect(duplicateReservation.statusCode, HttpStatus.conflict);
        expect(duplicateReservation.body['error'], 'first_order_reserved');

        // A different first-order eligibility key must not let the same
        // customer reserve the benefit again on a later cart version/order.
        final laterCart = await cartRepository.update(
          customerAccountId: customer.accountId,
          expectedVersion: cartWithoutCustom.version,
          cartLineId: cartWithoutCustom.lines.single.cartLineId,
          quantity: cartWithoutCustom.lines.single.quantity,
          customerNote: cartWithoutCustom.lines.single.customerNote,
        );
        const secondFirstOrderKey = 'fixture-first-order-benefit-third';
        contextProvider.firstOrderEvidenceByKey = {
          'fixture-first-order-benefit': PromotionFirstOrderEvidence.ineligible,
          secondFirstOrderKey: PromotionFirstOrderEvidence.eligible,
        };
        sourceProvider.promotions = [
          _firstOrderPromotion(productId, eligibilityKey: secondFirstOrderKey),
        ];
        final secondKeyQuote = await checkoutService.createQuote(
          customerAccountId: customer.accountId,
          expectedCartVersion: laterCart.version,
          customerAddressId: address.addressId,
          reportCurrency: FxCurrency.LBP,
          optionalCustomerFeeAccepted: false,
        );
        await expectLater(
          orderService.confirmCustomerOrder(
            customer.accountId,
            CustomerOrderConfirmationRequest(
              quoteId: secondKeyQuote.quoteId,
              expectedCartVersion: laterCart.version,
              customerAddressId: address.addressId,
              settingsRevision: 1,
              paymentMethod: CustomerPaymentMethod.cash_on_delivery,
              paymentCurrency: FxCurrency.LBP,
              deliveryTiming: const CustomerDeliveryTimingSelection.immediate(),
              idempotencyKey: '00000000-0000-4000-8000-000000000061',
            ),
          ),
          throwsA(
            isA<CustomerOrderConflictException>().having(
              (error) => error.code,
              'code',
              'first_order_reserved',
            ),
          ),
        );

        // Force a failure after first-order reservation insertion but before
        // order completion. The transaction must roll back the order,
        // reservation, reservation event, and reservation audit together.
        final rollbackCart = await cartRepository.add(
          customerAccountId: otherCustomer.accountId,
          expectedVersion: 0,
          input: CustomerCartLineInput(
            storeId: storeId,
            branchId: branchId,
            productId: productId,
            quantity: 1,
          ),
        );
        const rollbackFirstOrderKey = 'fixture-first-order-rollback';
        contextProvider.firstOrderEvidenceByKey = {
          rollbackFirstOrderKey: PromotionFirstOrderEvidence.eligible,
        };
        sourceProvider.promotions = [
          _firstOrderPromotion(
            productId,
            eligibilityKey: rollbackFirstOrderKey,
          ),
          couponPromotion,
        ];
        final rollbackQuote = await checkoutService.createQuote(
          customerAccountId: otherCustomer.accountId,
          expectedCartVersion: rollbackCart.version,
          customerAddressId: otherAddress.addressId,
          reportCurrency: FxCurrency.LBP,
          optionalCustomerFeeAccepted: false,
          couponCode: rollbackCoupon.code,
        );
        await connection.execute('''
          CREATE FUNCTION fixture_fail_delivery_unit_insert() RETURNS trigger
          LANGUAGE plpgsql AS \$\$
          BEGIN
            RAISE EXCEPTION 'fixture failure after first-order reservation';
          END;
          \$\$
        ''');
        await connection.execute('''
          CREATE TRIGGER fixture_fail_delivery_unit_insert
          BEFORE INSERT ON delivery_units
          FOR EACH ROW EXECUTE FUNCTION fixture_fail_delivery_unit_insert()
        ''');
        try {
          await expectLater(
            orderService.confirmCustomerOrder(
              otherCustomer.accountId,
              CustomerOrderConfirmationRequest(
                quoteId: rollbackQuote.quoteId,
                expectedCartVersion: rollbackCart.version,
                customerAddressId: otherAddress.addressId,
                settingsRevision: 1,
                paymentMethod: CustomerPaymentMethod.cash_on_delivery,
                paymentCurrency: FxCurrency.LBP,
                deliveryTiming:
                    const CustomerDeliveryTimingSelection.immediate(),
                idempotencyKey: '00000000-0000-4000-8000-000000000062',
              ),
            ),
            throwsA(isA<ServerException>()),
          );
        } finally {
          await connection.execute('''
            DROP TRIGGER fixture_fail_delivery_unit_insert ON delivery_units
          ''');
          await connection.execute('''
            DROP FUNCTION fixture_fail_delivery_unit_insert()
          ''');
        }
        final rollbackCounts = await connection.execute(
          Sql.named('''
            SELECT
              (SELECT count(*) FROM customer_orders
               WHERE customer_account_id=@customerId),
              (SELECT count(*) FROM delivery_units unit
               JOIN customer_orders orders USING (order_id)
               WHERE orders.customer_account_id=@customerId),
              (SELECT count(*) FROM first_order_promotion_reservations
               WHERE customer_account_id=@customerId),
              (SELECT count(*) FROM first_order_promotion_reservation_events event
               JOIN first_order_promotion_reservations reservation
                 USING (reservation_id)
               WHERE reservation.customer_account_id=@customerId),
              (SELECT count(*) FROM audit_events
               WHERE actor_account_id=@customerId
                 AND operation_key='promotion.first_order.reserve')
          '''),
          parameters: {'customerId': otherCustomer.accountId},
        );
        expect(rollbackCounts.single.toList(), [0, 0, 0, 0, 0]);
        final rolledBackCouponUses = await connection.execute(
          Sql.named('''SELECT count(*) FROM promotion_coupon_uses
            WHERE coupon_id=@couponId'''),
          parameters: {'couponId': rollbackCoupon.couponId},
        );
        expect(rolledBackCouponUses.single[0], 0);

        final orderCounts = await connection.execute('''
          SELECT
            (SELECT count(*) FROM customer_orders),
            (SELECT count(*) FROM delivery_units),
            (SELECT count(*) FROM customer_order_events),
            (SELECT count(*) FROM first_order_promotion_reservations),
            (SELECT count(*) FROM first_order_promotion_reservation_events)
        ''');
        // Each confirmed order keeps its checkout event and now records the
        // initial available delivery-unit event in the same transaction.
        expect(orderCounts.single.toList(), [2, 2, 4, 2, 2]);
        final reservation = await connection.execute(
          Sql.named('''
            SELECT first_order_eligibility_key, status
            FROM first_order_promotion_reservations
            WHERE order_id = @orderId
            ORDER BY first_order_eligibility_key
          '''),
          parameters: {'orderId': orderId},
        );
        expect(reservation.map((row) => row.toList()).toList(), [
          ['fixture-first-order-benefit', 'reserved'],
          ['fixture-first-order-benefit-second', 'reserved'],
        ]);
        final pricingState = await connection.execute(
          Sql.named('''
            SELECT status, converted_order_id
            FROM customer_checkout_pricing_requests
            WHERE pricing_request_id = @requestId
          '''),
          parameters: {'requestId': pricingRequestId},
        );
        expect(pricingState.single.toList(), ['converted_to_order', orderId]);

        final history = await _send(
          client,
          orderBase,
          'GET',
          '/api/customer/orders',
        );
        expect(history.statusCode, HttpStatus.ok);
        final historyRows = (history.body['orders'] as List)
            .cast<Map<String, dynamic>>();
        expect(historyRows.length, 1);
        expect(historyRows.single['orderId'], orderId);
        final foreignDetail = await _send(
          client,
          orderBase,
          'GET',
          '/api/customer/orders/$orderId',
          token: 'fixture-other',
        );
        expect(foreignDetail.statusCode, HttpStatus.notFound);
        final historicalDetail = await _send(
          client,
          orderBase,
          'GET',
          '/api/customer/orders/$orderId',
        );
        expect(historicalDetail.statusCode, HttpStatus.ok);
        final wrongOwnerReorder = await _send(
          client,
          orderBase,
          'POST',
          '/api/customer/orders/$orderId/reorder',
          token: 'fixture-other',
          body: {'expectedCartVersion': rollbackCart.version},
        );
        expect(wrongOwnerReorder.statusCode, HttpStatus.notFound);
        final detailSnapshot =
            (historicalDetail.body['order'] as Map<String, dynamic>)['snapshot']
                as Map<String, dynamic>;
        final snapshotQuote =
            ((detailSnapshot['quote'] as Map<String, dynamic>)['quote']
                as Map<String, dynamic>);
        final snapshotItems = (snapshotQuote['itemLines'] as List)
            .cast<Map<String, dynamic>>();
        expect(snapshotItems, customQuote.publicSnapshot.itemLines);
        final oldProductLine = snapshotItems.singleWhere(
          (line) => line['productId'] == productId,
        );
        expect(oldProductLine['effectiveUnitPriceMinor'], '1500');

        await connection.execute(
          Sql.named('''
            UPDATE branch_item_prices
            SET original_minor = 2000
            WHERE branch_id = @branchId AND product_id = @productId
              AND currency = 'USD'
          '''),
          parameters: {'branchId': branchId, 'productId': productId},
        );
        final beforeReorder = await cartRepository.read(customer.accountId);
        final staleReorder = await _send(
          client,
          orderBase,
          'POST',
          '/api/customer/orders/$orderId/reorder',
          body: {'expectedCartVersion': beforeReorder.version + 1},
        );
        expect(staleReorder.statusCode, HttpStatus.conflict);
        expect(staleReorder.body['error'], 'cart_version_conflict');
        final reorder = await _send(
          client,
          orderBase,
          'POST',
          '/api/customer/orders/$orderId/reorder',
          body: {'expectedCartVersion': beforeReorder.version},
        );
        expect(reorder.statusCode, HttpStatus.ok);
        final reorderBody = reorder.body['reorder'] as Map<String, dynamic>;
        expect(reorderBody['sourceOrderId'], orderId);
        expect(reorderBody['autoConfirmed'], isFalse);
        final reorderItems = (reorderBody['items'] as List)
            .cast<Map<String, dynamic>>();
        final currentProduct = reorderItems.singleWhere(
          (line) => line['lineType'] == 'product',
        );
        expect(currentProduct['status'], 'price_changed');
        expect(currentProduct['currentUnitPriceMinor'], '2000');
        expect(
          reorderItems.singleWhere(
            (line) => line['lineType'] == 'custom',
          )['status'],
          'needs_pricing',
        );
        expect(
          reorderItems.singleWhere(
            (line) => line['lineType'] == 'custom',
          )['customLineId'],
          isNot(customLine.customLineId),
          reason: 'Reorder returns the newly-created draft custom line ID.',
        );
        final afterPriceChangeDetail = await _send(
          client,
          orderBase,
          'GET',
          '/api/customer/orders/$orderId',
        );
        final afterSnapshot =
            ((afterPriceChangeDetail.body['order']
                    as Map<String, dynamic>)['snapshot']
                as Map<String, dynamic>);
        final afterQuote =
            ((afterSnapshot['quote'] as Map<String, dynamic>)['quote']
                as Map<String, dynamic>);
        expect(afterQuote['itemLines'], customQuote.publicSnapshot.itemLines);

        final reorderCart = reorder.body['cart'] as Map<String, dynamic>;
        final productCartLine = (reorderCart['lines'] as List)
            .cast<Map<String, dynamic>>()
            .single;
        final filledCart = await cartRepository.update(
          customerAccountId: customer.accountId,
          expectedVersion: reorderCart['version'] as int,
          cartLineId: productCartLine['cartLineId'] as int,
          quantity: 99,
          customerNote: productCartLine['customerNote'] as String,
        );
        final quantityLimitedReorder = await _send(
          client,
          orderBase,
          'POST',
          '/api/customer/orders/$orderId/reorder',
          body: {'expectedCartVersion': filledCart.version},
        );
        expect(quantityLimitedReorder.statusCode, HttpStatus.ok);
        final quantityLimitedItems =
            ((quantityLimitedReorder.body['reorder']
                        as Map<String, dynamic>)['items']
                    as List)
                .cast<Map<String, dynamic>>();
        expect(
          quantityLimitedItems.singleWhere(
            (line) => line['lineType'] == 'product',
          )['status'],
          'unavailable',
        );
        final quantityLimitedCart =
            quantityLimitedReorder.body['cart'] as Map<String, dynamic>;
        await connection.execute(
          Sql.named('''
            UPDATE catalog_products SET is_visible = FALSE
            WHERE product_id = @productId
          '''),
          parameters: {'productId': productId},
        );
        final hiddenProductReorder = await _send(
          client,
          orderBase,
          'POST',
          '/api/customer/orders/$orderId/reorder',
          body: {'expectedCartVersion': quantityLimitedCart['version']},
        );
        expect(hiddenProductReorder.statusCode, HttpStatus.ok);
        final hiddenReorderItems =
            ((hiddenProductReorder.body['reorder']
                        as Map<String, dynamic>)['items']
                    as List)
                .cast<Map<String, dynamic>>();
        expect(
          hiddenReorderItems.singleWhere(
            (line) => line['lineType'] == 'product',
          )['status'],
          'unavailable',
        );
        await connection.execute(
          Sql.named('''
            UPDATE catalog_products SET is_visible = TRUE
            WHERE product_id = @productId
          '''),
          parameters: {'productId': productId},
        );
        final postReorderCounts = await connection.execute('''
          SELECT (SELECT count(*) FROM customer_orders),
                 (SELECT count(*) FROM delivery_units)
        ''');
        expect(postReorderCounts.single.toList(), [2, 2]);

        // Clear the draft fixture, then race a multi-line reorder against a
        // cart edit from a second PostgreSQL connection. Exactly one operation
        // may win the starting version; a losing reorder leaves no partial rows.
        await connection.execute(
          Sql.named('''
            DELETE FROM customer_cart_lines
            WHERE cart_id = (SELECT cart_id FROM customer_carts
                             WHERE customer_account_id=@customerId)
          '''),
          parameters: {'customerId': customer.accountId},
        );
        await connection.execute(
          Sql.named('''
            DELETE FROM customer_cart_custom_lines
            WHERE customer_account_id=@customerId
          '''),
          parameters: {'customerId': customer.accountId},
        );
        await connection.execute(
          Sql.named('''
            UPDATE customer_carts SET version=version+1
            WHERE customer_account_id=@customerId
          '''),
          parameters: {'customerId': customer.accountId},
        );
        final raceStartCart = await cartRepository.read(customer.accountId);
        final competingConnection = await _connect(Platform.environment);
        try {
          await competingConnection.execute('SET search_path TO "$schema"');
          final competingCartRepository = CustomerCartRepository(
            competingConnection,
          );
          final competingHistoryService = CustomerOrderHistoryService(
            connection: competingConnection,
            cartRepository: competingCartRepository,
          );
          Future<Object> reorderRace() async {
            try {
              return await historyService.reorderToDraft(
                customer.accountId,
                orderId,
                expectedCartVersion: raceStartCart.version,
              );
            } on CustomerOrderConflictException catch (error) {
              return error;
            }
          }

          Future<Object> editRace() async {
            try {
              return await competingCartRepository.addCustomLine(
                customerAccountId: customer.accountId,
                expectedVersion: raceStartCart.version,
                input: const CustomerCustomCartLineInput(
                  sourceStoreName: 'Concurrent edit',
                  description: 'Independent cart edit',
                  imageId: null,
                  quantity: 1,
                ),
              );
            } on CustomerCartConflictException catch (error) {
              return error;
            }
          }

          final raceResults = await Future.wait([reorderRace(), editRace()]);
          final successfulReorder = raceResults.whereType<Map>().toList();
          final reorderConflict = raceResults
              .whereType<CustomerOrderConflictException>()
              .toList();
          final successfulCartEdit = raceResults
              .whereType<CustomerCart>()
              .toList();
          final cartEditConflict = raceResults
              .whereType<CustomerCartConflictException>()
              .toList();
          expect(successfulReorder.length + reorderConflict.length, 1);
          expect(successfulCartEdit.length + cartEditConflict.length, 1);
          final finalRaceCart = await cartRepository.read(customer.accountId);
          if (successfulReorder.isNotEmpty) {
            expect(cartEditConflict, hasLength(1));
            expect(finalRaceCart.version, raceStartCart.version + 2);
            expect(finalRaceCart.lines, hasLength(1));
            expect(finalRaceCart.customLines, hasLength(1));
            expect(
              finalRaceCart.customLines.single.sourceStoreName,
              'Unlisted shop',
            );
          } else {
            expect(reorderConflict, hasLength(1));
            expect(successfulCartEdit, hasLength(1));
            expect(finalRaceCart.version, raceStartCart.version + 1);
            expect(finalRaceCart.lines, isEmpty);
            expect(finalRaceCart.customLines, hasLength(1));
            expect(
              finalRaceCart.customLines.single.sourceStoreName,
              'Concurrent edit',
            );
          }
          expect(
            (await competingHistoryService.listForCustomer(customer.accountId))
                .single['orderId'],
            orderId,
          );
        } finally {
          await closePostgresConnection(competingConnection);
        }

        final firstOrderProvider = PostgresCustomerPromotionContextProvider(
          connection,
        );
        final noHistoryEvidence = await firstOrderProvider
            .firstOrderEvidenceForCustomer(otherCustomer.accountId, {
              'fixture-first-order-benefit',
            });
        expect(
          noHistoryEvidence['fixture-first-order-benefit'],
          PromotionFirstOrderEvidence.eligible,
        );
        await connection.execute(
          Sql.named('''
            INSERT INTO customer_orders
              (customer_account_id, quote_id, idempotency_key, request_hash,
               settings_revision, customer_cart_version, customer_address_id,
               snapshot, payment_method, payment_currency, delivery_mode,
               delivery_timezone, status)
            VALUES (@customerId, @quoteId, @key, repeat('b', 64), 0, 0,
                    @addressId, '{}'::jsonb, 'cash_on_delivery', 'LBP',
                    'immediate', 'Asia/Beirut', 'delivered')
          '''),
          parameters: {
            'customerId': otherCustomer.accountId,
            'quoteId': quoteId,
            'key': 'fixture-delivered-without-promo',
            'addressId': otherAddress.addressId,
          },
        );
        final deliveredEvidence = await firstOrderProvider
            .firstOrderEvidenceForCustomer(otherCustomer.accountId, {
              'fixture-first-order-benefit',
            });
        expect(
          deliveredEvidence['fixture-first-order-benefit'],
          PromotionFirstOrderEvidence.ineligible,
          reason: 'A delivered order disqualifies first-order eligibility even when no reservation exists.',
        );
        final noReservation = await connection.execute(
          Sql.named('''
            SELECT count(*) FROM first_order_promotion_reservations
            WHERE customer_account_id = @customerId
          '''),
          parameters: {'customerId': otherCustomer.accountId},
        );
        expect(noReservation.single[0], 0);

        // Reconfirming a cart version with another quote and another key is
        // forbidden even when both attempts use independent PostgreSQL sessions.
        final raceCustomer = await accounts.createAccount(
          roleKey: 'customer',
          status: 't058-race-customer-active',
        );
        final raceAddress = await addressRepository.createOwned(
          customerAccountId: raceCustomer.accountId,
          input: const CustomerAddressInput(
            label: 'Race',
            addressText: 'Concurrent checkout fixture',
            deliveryRegionKey: 'fixture-region',
            latitude: null,
            longitude: null,
            locationSource: CustomerAddressLocationSource.manual,
          ),
        );
        final raceCart = await cartRepository.add(
          customerAccountId: raceCustomer.accountId,
          expectedVersion: 0,
          input: CustomerCartLineInput(
            storeId: storeId,
            branchId: branchId,
            productId: productId,
            quantity: 1,
          ),
        );
        sourceProvider.promotions = const [];
        final raceQuote1 = await checkoutService.createQuote(
          customerAccountId: raceCustomer.accountId,
          expectedCartVersion: raceCart.version,
          customerAddressId: raceAddress.addressId,
          reportCurrency: FxCurrency.LBP,
          optionalCustomerFeeAccepted: false,
        );
        final raceQuote2 = await checkoutService.createQuote(
          customerAccountId: raceCustomer.accountId,
          expectedCartVersion: raceCart.version,
          customerAddressId: raceAddress.addressId,
          reportCurrency: FxCurrency.LBP,
          optionalCustomerFeeAccepted: false,
        );
        expect(raceQuote1.quoteId, isNot(raceQuote2.quoteId));
        final raceConnection = await _connect(Platform.environment);
        try {
          await raceConnection.execute('SET search_path TO "$schema"');
          final raceOrderService = CustomerOrderService(
            connection: raceConnection,
            checkoutRepository: CustomerCheckoutRepository(
              connection: raceConnection,
              cartRepository: CustomerCartRepository(raceConnection),
              addressRepository: CustomerAddressRepository(raceConnection),
            ),
            quoteService: QuoteService(
              repository: QuoteRepository(raceConnection),
              contextProvider: contextProvider,
              sourceProvider: sourceProvider,
              pointsBalanceProvider: _ZeroPointsBalanceProvider(),
              customLinePriceSource: PostgresCheckoutCustomLinePriceSource(
                raceConnection,
              ),
            ),
            settingsRepository: CheckoutPolicySettingsRepository(
              raceConnection,
            ),
          );
          final primaryRaceOrderService = CustomerOrderService(
            connection: connection,
            checkoutRepository: CustomerCheckoutRepository(
              connection: connection,
              cartRepository: cartRepository,
              addressRepository: addressRepository,
            ),
            quoteService: quoteService,
            settingsRepository: settingsRepository,
          );
          Future<Object> confirm(
            CustomerOrderService service,
            int quoteId,
            String key,
          ) async {
            try {
              return await service.confirmCustomerOrder(
                raceCustomer.accountId,
                CustomerOrderConfirmationRequest(
                  quoteId: quoteId,
                  expectedCartVersion: raceCart.version,
                  customerAddressId: raceAddress.addressId,
                  settingsRevision: 1,
                  paymentMethod: CustomerPaymentMethod.cash_on_delivery,
                  paymentCurrency: FxCurrency.LBP,
                  deliveryTiming:
                      const CustomerDeliveryTimingSelection.immediate(),
                  idempotencyKey: key,
                ),
              );
            } on CustomerOrderConflictException catch (error) {
              return error;
            }
          }

          final results = await Future.wait([
            confirm(
              raceOrderService,
              raceQuote1.quoteId,
              '00000000-0000-4000-8000-000000000061',
            ),
            confirm(
              primaryRaceOrderService,
              raceQuote2.quoteId,
              '00000000-0000-4000-8000-000000000062',
            ),
          ]);
          expect(
            results.whereType<CustomerOrderConfirmationResult>().length,
            1,
          );
          expect(results.whereType<CustomerOrderConflictException>().length, 1);
          final raceOrders = await connection.execute(
            Sql.named('''
              SELECT count(*) FROM customer_orders
              WHERE customer_account_id = @customerId
                AND customer_cart_version = @cartVersion
            '''),
            parameters: {
              'customerId': raceCustomer.accountId,
              'cartVersion': raceCart.version,
            },
          );
          expect(raceOrders.single[0], 1);
        } finally {
          await closePostgresConnection(raceConnection);
        }

        final driftCart = await cartRepository.update(
          customerAccountId: raceCustomer.accountId,
          expectedVersion: raceCart.version,
          cartLineId: raceCart.lines.single.cartLineId,
          quantity: raceCart.lines.single.quantity,
          customerNote: raceCart.lines.single.customerNote,
        );
        contextProvider.firstOrderEvidenceByKey = {
          'fixture-first-order-benefit': PromotionFirstOrderEvidence.eligible,
        };
        sourceProvider.promotions = const [];
        final driftQuote = await checkoutService.createQuote(
          customerAccountId: raceCustomer.accountId,
          expectedCartVersion: driftCart.version,
          customerAddressId: raceAddress.addressId,
          reportCurrency: FxCurrency.LBP,
          optionalCustomerFeeAccepted: false,
        );
        // Make a trusted source revision change after quote creation but
        // before confirm. Transaction-local fresh validation must reject it.
        sourceProvider.promotions = [_firstOrderPromotion(productId)];
        final driftOrderService = CustomerOrderService(
          connection: connection,
          checkoutRepository: CustomerCheckoutRepository(
            connection: connection,
            cartRepository: cartRepository,
            addressRepository: addressRepository,
          ),
          quoteService: quoteService,
          settingsRepository: settingsRepository,
        );
        await expectLater(
          driftOrderService.confirmCustomerOrder(
            raceCustomer.accountId,
            CustomerOrderConfirmationRequest(
              quoteId: driftQuote.quoteId,
              expectedCartVersion: driftCart.version,
              customerAddressId: raceAddress.addressId,
              settingsRevision: 1,
              paymentMethod: CustomerPaymentMethod.cash_on_delivery,
              paymentCurrency: FxCurrency.LBP,
              deliveryTiming: const CustomerDeliveryTimingSelection.immediate(),
              idempotencyKey: '00000000-0000-4000-8000-000000000063',
            ),
          ),
          throwsA(
            isA<CustomerOrderConflictException>().having(
              (error) => error.code,
              'code',
              'quote_changed',
            ),
          ),
        );
        sourceProvider.promotions = const [];

        final addressDriftQuote = await checkoutService.createQuote(
          customerAccountId: raceCustomer.accountId,
          expectedCartVersion: driftCart.version,
          customerAddressId: raceAddress.addressId,
          reportCurrency: FxCurrency.LBP,
          optionalCustomerFeeAccepted: false,
        );
        final preflightFinished = Completer<void>();
        final continueConfirmation = Completer<void>();
        final barrierOrderService = CustomerOrderService(
          connection: connection,
          checkoutRepository: CustomerCheckoutRepository(
            connection: connection,
            cartRepository: cartRepository,
            addressRepository: addressRepository,
          ),
          quoteService: quoteService,
          settingsRepository: settingsRepository,
          afterPreflightValidation: () {
            preflightFinished.complete();
            return continueConfirmation.future;
          },
        );
        final addressWriter = await _connect(Platform.environment);
        try {
          await addressWriter.execute('SET search_path TO "$schema"');
          final confirmation = barrierOrderService.confirmCustomerOrder(
            raceCustomer.accountId,
            CustomerOrderConfirmationRequest(
              quoteId: addressDriftQuote.quoteId,
              expectedCartVersion: driftCart.version,
              customerAddressId: raceAddress.addressId,
              settingsRevision: 1,
              paymentMethod: CustomerPaymentMethod.cash_on_delivery,
              paymentCurrency: FxCurrency.LBP,
              deliveryTiming: const CustomerDeliveryTimingSelection.immediate(),
              idempotencyKey: '00000000-0000-4000-8000-000000000064',
            ),
          );
          await preflightFinished.future;
          await addressWriter.execute(
            Sql.named('''
              UPDATE customer_addresses
              SET updated_at = updated_at + interval '1 second'
              WHERE address_id = @addressId AND customer_account_id = @customerId
            '''),
            parameters: {
              'addressId': raceAddress.addressId,
              'customerId': raceCustomer.accountId,
            },
          );
          continueConfirmation.complete();
          await expectLater(
            confirmation,
            throwsA(
              isA<CustomerOrderConflictException>().having(
                (error) => error.code,
                'code',
                'quote_context_changed',
              ),
            ),
          );
          final staleAddressOrders = await connection.execute(
            Sql.named('''
              SELECT count(*) FROM customer_orders
              WHERE customer_account_id = @customerId
                AND customer_cart_version = @cartVersion
            '''),
            parameters: {
              'customerId': raceCustomer.accountId,
              'cartVersion': driftCart.version,
            },
          );
          expect(staleAddressOrders.single[0], 0);
          final staleAddressSideEffects = await connection.execute(
            Sql.named('''
              SELECT
                (SELECT count(*) FROM delivery_units unit
                 JOIN customer_orders orders USING (order_id)
                 WHERE orders.customer_account_id = @customerId
                   AND orders.customer_cart_version = @cartVersion),
                (SELECT count(*) FROM customer_order_events event
                 JOIN customer_orders orders USING (order_id)
                 WHERE orders.customer_account_id = @customerId
                   AND orders.customer_cart_version = @cartVersion),
                (SELECT count(*) FROM first_order_promotion_reservations
                 WHERE customer_account_id = @customerId
                   AND order_id IN (SELECT order_id FROM customer_orders
                     WHERE customer_account_id = @customerId
                       AND customer_cart_version = @cartVersion))
            '''),
            parameters: {
              'customerId': raceCustomer.accountId,
              'cartVersion': driftCart.version,
            },
          );
          expect(staleAddressSideEffects.single.toList(), [0, 0, 0]);
        } finally {
          if (!continueConfirmation.isCompleted)
            continueConfirmation.complete();
          await closePostgresConnection(addressWriter);
        }

        // A pending request is tied to the policy revision at creation. A
        // later policy change must require reapproval and reject quoting it.
        final policyChangeCart =
            await CustomerCustomCartService(repository: cartRepository).add(
              customerAccountId: raceCustomer.accountId,
              expectedVersion: driftCart.version,
              sourceStoreName: 'Policy fixture shop',
              itemDescription: 'Pending-price item',
              quantity: 1,
              customerNote: '',
            );
        final policyChangeLine = policyChangeCart.customLines.single;
        final policyChangeRequest = await pricingService.create(
          raceCustomer.accountId,
          CheckoutPricingRequestCreateRequest(
            expectedCartVersion: policyChangeCart.version,
            customerAddressId: raceAddress.addressId,
            reportCurrency: FxCurrency.LBP,
            customLineIds: [policyChangeLine.customLineId],
            idempotencyKey: 't058-policy-revision-request',
          ),
        );
        await connection.execute('''
          UPDATE checkout_policy_settings
          SET revision = revision + 1,
              settings = jsonb_set(settings, '{customItemPricingPolicy}', '"block_confirmation"'::jsonb),
              updated_at = now()
          WHERE settings_id = 1
        ''');
        await expectLater(
          checkoutService.createQuote(
            customerAccountId: raceCustomer.accountId,
            expectedCartVersion: policyChangeCart.version,
            customerAddressId: raceAddress.addressId,
            reportCurrency: FxCurrency.LBP,
            optionalCustomerFeeAccepted: false,
            pricingRequestId: policyChangeRequest.request.requestId,
            pricingRequestRevision: policyChangeRequest.request.revision,
          ),
          throwsA(isA<CustomerCheckoutUnknownCustomPriceException>()),
        );
        final pricingRequestState = await connection.execute(
          Sql.named('''
            SELECT status, settings_revision
            FROM customer_checkout_pricing_requests
            WHERE pricing_request_id = @requestId
          '''),
          parameters: {'requestId': policyChangeRequest.request.requestId},
        );
        expect(pricingRequestState.single.toList(), ['pending_pricing', 1]);
        await connection.execute('''
          UPDATE checkout_policy_settings
          SET revision = revision + 1,
              settings = jsonb_set(settings, '{customItemPricingPolicy}', '"pending_pricing"'::jsonb),
              updated_at = now()
          WHERE settings_id = 1
        ''');
        final reapprovedRequest = await pricingService.create(
          raceCustomer.accountId,
          CheckoutPricingRequestCreateRequest(
            expectedCartVersion: policyChangeCart.version,
            customerAddressId: raceAddress.addressId,
            reportCurrency: FxCurrency.LBP,
            customLineIds: [policyChangeLine.customLineId],
            idempotencyKey: 't058-policy-revision-reapproved',
          ),
        );
        expect(
          reapprovedRequest.request.requestId,
          isNot(policyChangeRequest.request.requestId),
        );
        final reapprovedSettingsRevision = await connection.execute(
          Sql.named('''
            SELECT settings_revision
            FROM customer_checkout_pricing_requests
            WHERE pricing_request_id = @requestId
          '''),
          parameters: {'requestId': reapprovedRequest.request.requestId},
        );
        expect(reapprovedSettingsRevision.single[0], 3);
        final pricedReapproval = await pricingService.setPrice(
          actorAccountId: pricingStaff.accountId,
          requestId: reapprovedRequest.request.requestId,
          customLineId: policyChangeLine.customLineId,
          expectedRevision: 0,
          unitPriceMinor: BigInt.from(250),
          currency: FxCurrency.LBP,
        );
        final pricedReapprovalQuote = await checkoutService.createQuote(
          customerAccountId: raceCustomer.accountId,
          expectedCartVersion: policyChangeCart.version,
          customerAddressId: raceAddress.addressId,
          reportCurrency: FxCurrency.LBP,
          optionalCustomerFeeAccepted: false,
          pricingRequestId: reapprovedRequest.request.requestId,
          pricingRequestRevision: pricedReapproval.revision,
        );
        await connection.execute('''
          UPDATE checkout_policy_settings
          SET revision = revision + 1,
              settings = jsonb_set(settings, '{customItemPricingPolicy}', '"block_confirmation"'::jsonb),
              updated_at = now()
          WHERE settings_id = 1
        ''');
        await expectLater(
          driftOrderService.confirmCustomerOrder(
            raceCustomer.accountId,
            CustomerOrderConfirmationRequest(
              quoteId: pricedReapprovalQuote.quoteId,
              expectedCartVersion: policyChangeCart.version,
              customerAddressId: raceAddress.addressId,
              settingsRevision: 3,
              paymentMethod: CustomerPaymentMethod.cash_on_delivery,
              paymentCurrency: FxCurrency.LBP,
              deliveryTiming: const CustomerDeliveryTimingSelection.immediate(),
              idempotencyKey: '00000000-0000-4000-8000-000000000065',
              pricingRequestId: reapprovedRequest.request.requestId,
              pricingRequestRevision: pricedReapproval.revision,
            ),
          ),
          throwsA(
            isA<CustomerOrderConflictException>().having(
              (error) => error.code,
              'code',
              'settings_changed',
            ),
          ),
        );

        // Exercise a real DB-backed settings-source change in the exact gap
        // after preflight validation and before the confirmation transaction.
        final settingsDriftCart = await cartRepository.add(
          customerAccountId: otherCustomer.accountId,
          expectedVersion: rollbackCart.version,
          input: CustomerCartLineInput(
            storeId: storeId,
            branchId: branchId,
            productId: productId,
            quantity: 1,
          ),
        );
        final settingsDriftQuote = await checkoutService.createQuote(
          customerAccountId: otherCustomer.accountId,
          expectedCartVersion: settingsDriftCart.version,
          customerAddressId: otherAddress.addressId,
          reportCurrency: FxCurrency.LBP,
          optionalCustomerFeeAccepted: false,
        );
        final settingsPreflightFinished = Completer<void>();
        final continueSettingsConfirmation = Completer<void>();
        final settingsBarrierOrderService = CustomerOrderService(
          connection: connection,
          checkoutRepository: CustomerCheckoutRepository(
            connection: connection,
            cartRepository: cartRepository,
            addressRepository: addressRepository,
          ),
          quoteService: quoteService,
          settingsRepository: settingsRepository,
          afterPreflightValidation: () {
            settingsPreflightFinished.complete();
            return continueSettingsConfirmation.future;
          },
        );
        final settingsWriter = await _connect(Platform.environment);
        try {
          await settingsWriter.execute('SET search_path TO "$schema"');
          final confirmation = settingsBarrierOrderService.confirmCustomerOrder(
            otherCustomer.accountId,
            CustomerOrderConfirmationRequest(
              quoteId: settingsDriftQuote.quoteId,
              expectedCartVersion: settingsDriftCart.version,
              customerAddressId: otherAddress.addressId,
              settingsRevision: 4,
              paymentMethod: CustomerPaymentMethod.cash_on_delivery,
              paymentCurrency: FxCurrency.LBP,
              deliveryTiming: const CustomerDeliveryTimingSelection.immediate(),
              idempotencyKey: '00000000-0000-4000-8000-000000000066',
            ),
          );
          await settingsPreflightFinished.future;
          await settingsWriter.execute('''
            UPDATE checkout_policy_settings
            SET revision = revision + 1, updated_at = now()
            WHERE settings_id = 1
          ''');
          continueSettingsConfirmation.complete();
          await expectLater(
            confirmation,
            throwsA(
              isA<CustomerOrderConflictException>().having(
                (error) => error.code,
                'code',
                'settings_changed',
              ),
            ),
          );
          final settingsDriftOrders = await connection.execute(
            Sql.named('''
              SELECT count(*) FROM customer_orders
              WHERE customer_account_id = @customerId
                AND customer_cart_version = @cartVersion
            '''),
            parameters: {
              'customerId': otherCustomer.accountId,
              'cartVersion': settingsDriftCart.version,
            },
          );
          expect(settingsDriftOrders.single[0], 0);
        } finally {
          if (!continueSettingsConfirmation.isCompleted) {
            continueSettingsConfirmation.complete();
          }
          await closePostgresConnection(settingsWriter);
        }

        final deliveryEmployee = await accounts.createAccount(
          roleKey: 'admin',
          status: 't058-delivery-employee-active',
        );
        await connection.execute(
          Sql.named('''
            INSERT INTO role_permission_grants(role_id, permission_id)
            SELECT @roleId, permission_id FROM permissions
            WHERE screen_key = 'delivery.orders.available'
              AND action_key = 'view'
            ON CONFLICT DO NOTHING
          '''),
          parameters: {'roleId': deliveryEmployee.role!.roleId},
        );
        final deliveryService = DeliveryAvailableOrdersService(
          connection: connection,
          authorization: AuthorizationService(
            AuthorizationRepository(connection),
          ),
        );
        final deliveryRoutes = DeliveryAvailableOrdersRoutes(deliveryService);
        final deliveryServer = await HttpServer.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        deliveryServer.listen((request) {
          final isCustomer =
              request.headers.value(HttpHeaders.authorizationHeader) ==
              'Bearer fixture-customer';
          unawaited(
            deliveryRoutes.handle(
              request,
              claims: SessionClaims(
                sessionId: 1,
                accountId: isCustomer
                    ? customer.accountId
                    : deliveryEmployee.accountId,
                deviceId: null,
                expiresAt: DateTime.utc(2030),
                principalKind: isCustomer
                    ? SessionPrincipalKind.customer
                    : SessionPrincipalKind.employee,
              ),
            ),
          );
        });
        final deliveryBase = Uri(
          scheme: 'http',
          host: deliveryServer.address.address,
          port: deliveryServer.port,
        );
        try {
          final unscopedDelivery = await _send(
            client,
            deliveryBase,
            'GET',
            '/api/delivery/orders/available',
            token: 'fixture-delivery-employee',
          );
          expect(unscopedDelivery.statusCode, HttpStatus.forbidden);
          await connection.execute(
            Sql.named('''
              INSERT INTO account_resource_scopes(account_id, resource_key, record_key)
              VALUES (@accountId, 'delivery.orders.available', 'queue')
            '''),
            parameters: {'accountId': deliveryEmployee.accountId},
          );
          final customerCannotReadDeliveryQueue = await _send(
            client,
            deliveryBase,
            'GET',
            '/api/delivery/orders/available',
          );
          expect(
            customerCannotReadDeliveryQueue.statusCode,
            HttpStatus.unauthorized,
          );
          final available = await _send(
            client,
            deliveryBase,
            'GET',
            '/api/delivery/orders/available',
            token: 'fixture-delivery-employee',
          );
          expect(available.statusCode, HttpStatus.ok);
          expect((available.body['orders'] as List).length, 3);
          expect(available.body.toString(), isNot(contains('merchant')));
        } finally {
          await deliveryServer.close(force: true);
        }
      } finally {
        await orderServer.close(force: true);
      }

      await connection.execute(
        Sql.named('''
          UPDATE customer_checkout_pricing_request_items
          SET price_revision = 2, unit_price_minor = 275
          WHERE pricing_request_id = @requestId AND custom_line_id = @lineId
        '''),
        parameters: {
          'requestId': pricingRequestId,
          'lineId': customLine.customLineId,
        },
      );
      await connection.execute(
        Sql.named('''
          UPDATE customer_checkout_pricing_requests
          SET revision = 2
          WHERE pricing_request_id = @requestId
        '''),
        parameters: {'requestId': pricingRequestId},
      );
      final stalePriceValidation = await quoteService.validateQuote(
        customerAccountId: customer.accountId,
        quoteId: baselineCustomQuote.quoteId,
      );
      expect(stalePriceValidation.status, QuoteValidationStatus.stale);
      expect(stalePriceValidation.repriceRequired, isTrue);
      expect(
        stalePriceValidation.changedPublicVersionRefs,
        contains('pricingRequestRevision'),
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

Future<_HttpResult> _send(
  HttpClient client,
  Uri base,
  String method,
  String path, {
  String? token = 'fixture-customer',
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(method, base.resolve(path));
  if (token != null)
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close();
  final text = await response.transform(utf8.decoder).join();
  return _HttpResult(
    response.statusCode,
    text.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(text) as Map<String, dynamic>,
  );
}

final class _HttpResult {
  const _HttpResult(this.statusCode, this.body);
  final int statusCode;
  final Map<String, dynamic> body;
}

Future<int> _approvedCouponPromotion({
  required Connection connection,
  required PromotionDefinitionRepository definitions,
  required AuditEventStore auditEvents,
  required int actorAccountId,
  required int storeId,
  String? regionKey,
}) async {
  final definitionId = await definitions.transaction(
    (transaction) => definitions.createDefinition(
      transaction: transaction,
      actorAccountId: actorAccountId,
    ),
  );
  final startsAt = DateTime.utc(2026, 12, 24);
  final version = await definitions.transaction(
    (transaction) => definitions.createVersion(
      transaction: transaction,
      promotionDefinitionId: definitionId,
      versionNumber: 1,
      actorAccountId: actorAccountId,
      terms: PromotionDefinitionTerms(
        name: 'Fixture checkout coupon discount',
        kind: PromotionKind.discount,
        scopeKind: PromotionScopeKind.store,
        scopeRefId: storeId,
        valueKind: PromotionValueKind.percentage,
        valueNumerator: BigInt.from(10),
        valueDenominator: BigInt.from(100),
        valueCurrency: null,
        valueRoundingMode: FxRoundingMode.halfUp,
        buyProductId: null,
        buyQuantity: null,
        getProductId: null,
        getQuantity: null,
        benefitKind: null,
        benefitNumerator: null,
        benefitDenominator: null,
        benefitCurrency: null,
        benefitRoundingMode: null,
        enabled: true,
        firstOrderEligibilityKey: null,
        regionKey: regionKey,
        customerSegmentKeys: const [],
        minimumOrderMinor: null,
        minimumOrderCurrency: null,
        startsAtUtc: startsAt,
        includeStart: true,
        endsAtUtc: DateTime.utc(2026, 12, 26),
        includeEnd: false,
        fundingSource: PromotionFundingSource.platform,
        fundingStoreId: null,
        combinationRule: PromotionCombinationRule.combinable,
      ),
    ),
  );
  final requestAudit = await auditEvents.append(
    actorAccountId: actorAccountId,
    operationKey: 'admin.approval.request',
    resultKey: 'success',
  );
  final approvalRows = await connection.execute(
    Sql.named('''INSERT INTO sensitive_approval_requests
      (operation_key,target_resource_key,target_record_key,requester_account_id,
       operation_parameters,status,request_audit_event_id)
      VALUES ('admin.promotions.definitions.activate',
              'promotion.definition.version',@record,@requester,
              jsonb_build_object('versionId',@versionId::BIGINT),
              'pending',@audit)
      RETURNING approval_id'''),
    parameters: {
      'record': version.promotionVersionId.toString(),
      'requester': actorAccountId,
      'versionId': version.promotionVersionId,
      'audit': requestAudit.eventId,
    },
  );
  final approvalId = approvalRows.single[0] as int;
  final reviewAudit = await auditEvents.append(
    actorAccountId: actorAccountId,
    operationKey: 'admin.approval.review',
    resultKey: 'approved',
  );
  final executionAudit = await auditEvents.append(
    actorAccountId: actorAccountId,
    operationKey: 'admin.promotions.definitions.activate',
    resultKey: 'success',
  );
  return definitions.transaction((transaction) async {
    await definitions.markPending(
      transaction: transaction,
      versionId: version.promotionVersionId,
      approvalId: approvalId,
    );
    await transaction.execute(
      Sql.named('''UPDATE sensitive_approval_requests
        SET status='approved', reviewer_account_id=@reviewer,
            reviewed_at=@reviewedAt, review_audit_event_id=@reviewAudit
        WHERE approval_id=@approvalId AND status='pending' '''),
      parameters: {
        'reviewer': actorAccountId,
        'reviewedAt': startsAt,
        'reviewAudit': reviewAudit.eventId,
        'approvalId': approvalId,
      },
    );
    final approved = await definitions.markApproved(
      transaction: transaction,
      versionId: version.promotionVersionId,
      approvalId: approvalId,
    );
    await transaction.execute(
      Sql.named('''UPDATE sensitive_approval_requests
        SET status='consumed', execution_audit_event_id=@executionAudit,
            executed_at=@executedAt
        WHERE approval_id=@approvalId AND status='approved' '''),
      parameters: {
        'executionAudit': executionAudit.eventId,
        'executedAt': startsAt,
        'approvalId': approvalId,
      },
    );
    return approved!.promotionVersionId;
  });
}

final class _CheckoutContextProvider
    implements QuoteContextProvider, TransactionalQuoteContextProvider {
  Map<String, PromotionFirstOrderEvidence> firstOrderEvidenceByKey = const {};

  @override
  Future<List<String>> listAvailableRegions() async => const ['fixture-region'];
  @override
  Future<QuoteTrustedContext> resolve({
    required int customerAccountId,
    required QuoteRequest request,
  }) async => QuoteTrustedContext(
    atUtc: DateTime.utc(2026, 12, 25),
    regionKey: 'fixture-region',
    feeQuantities: const {},
    customerSegmentKeys: const {},
    firstOrderEvidenceByKey: firstOrderEvidenceByKey,
  );

  @override
  Future<QuoteTrustedContext> resolveInTransaction({
    required Session session,
    required int customerAccountId,
    required QuoteRequest request,
  }) => resolve(customerAccountId: customerAccountId, request: request);
}

final class _ZeroPointsBalanceProvider
    implements
        QuotePointsBalanceProvider,
        TransactionalQuotePointsBalanceProvider {
  @override
  Future<BigInt> balanceForCustomer(int customerAccountId) async => BigInt.zero;

  @override
  Future<BigInt> balanceForCustomerInTransaction({
    required Session session,
    required int customerAccountId,
  }) => balanceForCustomer(customerAccountId);
}

final class _CheckoutSourceProvider
    implements QuoteSourceProvider, TransactionalQuoteSourceProvider {
  QuoteRequest? lastRequest;
  int loadCount = 0;
  List<PromotionDefinitionVersion> promotions = const [];
  Future<void> Function()? onTransactionLoad;
  @override
  Future<QuoteSourceBundle> load({
    required QuoteRequest request,
    required QuoteTrustedContext context,
  }) async {
    loadCount++;
    lastRequest = request;
    return QuoteSourceBundle(
      pricedLines: [
        for (final line in request.lines)
          QuotePricedLine(
            storeId: line.storeId,
            branchId: line.branchId,
            productId: line.productId,
            nameAr: 'صنف',
            nameEn: 'Fixture item',
            quantity: line.quantity,
            originalUnitPriceMinor: BigInt.from(1500),
            effectiveUnitPriceMinor: BigInt.from(1500),
            currency: FxCurrency.USD,
            priceFingerprint: 'fixture-t057-price',
          ),
      ],
      deliveryFeePolicy: _feePolicy(),
      deliveryFeeFxVersion: _fx(),
      fxVersions: [_fx()],
      promotions: promotions,
      bonusItemPrices: const <PromotionEvaluationBonusPriceInput>[],
      commissionScopes: const <PromotionMerchantStoreBranchScope>[],
      commissionResolutions: const <PromotionMerchantCommissionResolution>[],
      sourceVersions: const {'fixture': 1},
      publicVersionRefs: const {'fixturePriceVersion': 1},
      privateSnapshot: const {},
    );
  }

  @override
  Future<QuoteSourceBundle> loadInTransaction({
    required Session session,
    required QuoteRequest request,
    required QuoteTrustedContext context,
  }) async {
    await onTransactionLoad?.call();
    return load(request: request, context: context);
  }
}

PromotionDefinitionVersion _firstOrderPromotion(
  int productId, {
  String eligibilityKey = 'fixture-first-order-benefit',
  int promotionDefinitionId = 9001,
  int promotionVersionId = 9101,
}) => PromotionDefinitionVersion(
  promotionDefinitionId: promotionDefinitionId,
  promotionVersionId: promotionVersionId,
  versionNumber: 1,
  name: 'Fixture first order',
  kind: PromotionKind.discount,
  scopeKind: PromotionScopeKind.product,
  scopeRefId: productId,
  valueKind: PromotionValueKind.percentage,
  valueNumerator: BigInt.from(10),
  valueDenominator: BigInt.from(100),
  valueCurrency: null,
  valueRoundingMode: FxRoundingMode.halfUp,
  buyProductId: null,
  buyQuantity: null,
  getProductId: null,
  getQuantity: null,
  benefitKind: null,
  benefitNumerator: null,
  benefitDenominator: null,
  benefitCurrency: null,
  benefitRoundingMode: null,
  enabled: true,
  firstOrderEligibilityKey: eligibilityKey,
  regionKey: 'fixture-region',
  customerSegmentKeys: const [],
  minimumOrderMinor: null,
  minimumOrderCurrency: null,
  startsAtUtc: DateTime.utc(2026, 1, 1),
  includeStart: true,
  endsAtUtc: null,
  includeEnd: null,
  fundingSource: PromotionFundingSource.platform,
  fundingStoreId: null,
  combinationRule: PromotionCombinationRule.combinable,
  state: PromotionState.approved,
  approvalId: 9001,
  createdByAccountId: 1,
  createdAtUtc: DateTime.utc(2026, 1, 1),
);

FxRateVersion _fx() => FxRateVersion(
  fxRateVersionId: 701,
  policy: FxMoneyPolicy(
    sourceCurrency: FxCurrency.USD,
    targetCurrency: FxCurrency.LBP,
    rateNumerator: BigInt.from(2),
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

DeliveryFeePolicyVersion _feePolicy() => DeliveryFeePolicyVersion(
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
);

Future<Connection> _connect(Map<String, String> environment) async {
  final required = <String, String>{};
  for (final key in ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD']) {
    final value = environment[key]?.trim();
    if (value == null || value.isEmpty) throw FormatException('Missing $key.');
    required[key] = value;
  }
  final sslMode = environment['PGSSLMODE'] == 'disable'
      ? SslMode.disable
      : SslMode.require;
  return openPostgresConnection(
    host: required['PGHOST']!,
    port: int.parse(environment['PGPORT'] ?? '5432'),
    database: required['PGDATABASE']!,
    username: required['PGUSER']!,
    password: required['PGPASSWORD']!,
    sslMode: sslMode,
  );
}
