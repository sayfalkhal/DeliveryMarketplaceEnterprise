import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/promotions/customer_offers_routes.dart';
import 'package:delivery_marketplace_api/http/promotions/customer_promotion_segment_routes.dart';
import 'package:delivery_marketplace_api/promotions/customer/customer_offer_repository.dart';
import 'package:delivery_marketplace_api/promotions/customer/customer_offer_models.dart';
import 'package:delivery_marketplace_api/promotions/customer/customer_offer_service.dart';
import 'package:delivery_marketplace_api/promotions/customer/customer_promotion_context.dart';
import 'package:delivery_marketplace_api/promotions/customer/customer_promotion_segment_service.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _customerAccountResourceKey = 'fixture.t054.account-resource';

void main() {
  test('customer offer list is scoped to owned address, live catalog and trusted segments', () async {
    final connection = await _connect(Platform.environment);
    final schema =
        't054_offers_${pid}_${DateTime.now().microsecondsSinceEpoch}';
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

      final customer = await _account(connection, 'customer');
      final otherCustomer = await _account(connection, 'customer');
      final employee = await _account(connection, 'admin');
      final otherEmployee = await _account(connection, 'admin');
      final delivery = await _account(connection, 'delivery');
      final target = await _target(connection, zone: 'fixture-north');
      final secondTarget = await _target(connection, zone: 'fixture-north');
      await connection.execute(
        Sql.named(
          '''UPDATE stores SET name_ar='متجر ثانٍ',name_en='Second store'
          WHERE store_id=@storeId''',
        ),
        parameters: {'storeId': secondTarget.storeId},
      );
      final otherBranchProduct = await _addBranchProduct(
        connection,
        target.storeId,
        zone: 'fixture-north',
      );
      final address = await _address(connection, customer, 'fixture-north');
      final foreignAddress = await _address(
        connection,
        otherCustomer,
        'fixture-north',
      );

      final publicVersion = await _createPromotion(
        connection,
        actorId: employee,
        reviewerId: otherEmployee,
        storeId: target.storeId,
        name: 'Public conditional discount',
        minimumMinor: '1500',
      );
      final fixedPerUnitVersion = await _createPromotion(
        connection,
        actorId: employee,
        reviewerId: otherEmployee,
        storeId: target.storeId,
        name: 'Fixed amount per unit',
        fixedDiscountMultiplicity: 'perEligibleUnit',
      );
      final sameNameOtherTargetVersion = await _createPromotion(
        connection,
        actorId: employee,
        reviewerId: otherEmployee,
        storeId: secondTarget.storeId,
        name: 'Public conditional discount',
        minimumMinor: '1500',
      );
      final targetedVersion = await _createPromotion(
        connection,
        actorId: employee,
        reviewerId: otherEmployee,
        storeId: target.storeId,
        name: 'Managed segment discount',
        segmentKeys: const ['fixture-member-group'],
      );
      final buyXGetYVersion = await _createPromotion(
        connection,
        actorId: employee,
        reviewerId: otherEmployee,
        storeId: target.storeId,
        name: 'Buy two get one',
        buyXGetY: true,
        buyProductId: target.productId,
        getProductId: otherBranchProduct.productId,
      );
      final offWindowVersion = await _createPromotion(
        connection,
        actorId: employee,
        reviewerId: otherEmployee,
        storeId: target.storeId,
        name: 'Expired discount',
        expired: true,
      );
      final disabledVersion = await _createPromotion(
        connection,
        actorId: employee,
        reviewerId: otherEmployee,
        storeId: target.storeId,
        name: 'Disabled discount',
        enabled: false,
      );
      final firstOrderVersion = await _createPromotion(
        connection,
        actorId: employee,
        reviewerId: otherEmployee,
        storeId: target.storeId,
        name: 'First delivery only',
        firstOrderKey: 'owner-approved-first-success',
      );
      final hiddenTarget = await _target(
        connection,
        zone: 'fixture-south',
        visible: false,
      );
      await _addExistingProductToBranch(
        connection,
        branchId: target.branchId,
        productId: hiddenTarget.productId,
      );
      final hiddenGetVersion = await _createPromotion(
        connection,
        actorId: employee,
        reviewerId: otherEmployee,
        storeId: target.storeId,
        name: 'Buy visible get hidden',
        buyXGetY: true,
        buyProductId: target.productId,
        getProductId: hiddenTarget.productId,
      );
      final hiddenVersion = await _createPromotion(
        connection,
        actorId: employee,
        reviewerId: otherEmployee,
        storeId: hiddenTarget.storeId,
        name: 'Hidden store discount',
      );

      await _grantSegmentPermissions(connection, employee);
      await _grantSegmentPermissions(connection, otherEmployee);
      final authorization = AuthorizationService(
        AuthorizationRepository(connection),
      );
      final offerRepository = CustomerOfferRepository(
        connection,
        targetAccountResourceKey: _customerAccountResourceKey,
      );
      final segmentService = CustomerPromotionSegmentService(
        repository: offerRepository,
        authorization: authorization,
      );
      await segmentService.create(
        actorAccountId: employee,
        segmentKey: 'fixture-member-group',
      );
      await _insertAccountScope(
        connection,
        employee,
        _customerAccountResourceKey,
        customer.toString(),
      );
      await segmentService.addMember(
        actorAccountId: employee,
        segmentKey: 'fixture-member-group',
        customerAccountId: customer,
      );
      await connection.execute(
        Sql.named('''
          DELETE FROM account_resource_scopes
          WHERE account_id=@employee AND resource_key=@resourceKey
            AND record_key=@customerKey
        '''),
        parameters: {
          'employee': employee,
          'resourceKey': _customerAccountResourceKey,
          'customerKey': customer.toString(),
        },
      );
      expect(
        await offerRepository.removeMember(
          actorAccountId: employee,
          segmentKey: 'fixture-member-group',
          customerAccountId: customer,
        ),
        isFalse,
      );
      await _insertAccountScope(
        connection,
        employee,
        _customerAccountResourceKey,
        customer.toString(),
      );
      await expectLater(
        () => segmentService.addMember(
          actorAccountId: otherEmployee,
          segmentKey: 'fixture-member-group',
          customerAccountId: otherCustomer,
        ),
        throwsA(isA<CustomerPromotionSegmentAuthorizationException>()),
      );
      await _insertAccountScope(
        connection,
        otherEmployee,
        CustomerPromotionSegmentService.resourceKey,
        'fixture-member-group',
      );
      await expectLater(
        () => segmentService.addMember(
          actorAccountId: otherEmployee,
          segmentKey: 'fixture-member-group',
          customerAccountId: otherCustomer,
        ),
        throwsA(isA<CustomerPromotionSegmentAuthorizationException>()),
      );
      await _insertAccountScope(
        connection,
        otherEmployee,
        _customerAccountResourceKey,
        otherCustomer.toString(),
      );
      await connection.execute(
        Sql.named('''
          DELETE FROM account_resource_scopes
          WHERE account_id=@employee AND resource_key=@resourceKey
            AND record_key=@segmentKey
        '''),
        parameters: {
          'employee': otherEmployee,
          'resourceKey': CustomerPromotionSegmentService.resourceKey,
          'segmentKey': 'fixture-member-group',
        },
      );
      await expectLater(
        () => segmentService.addMember(
          actorAccountId: otherEmployee,
          segmentKey: 'fixture-member-group',
          customerAccountId: otherCustomer,
        ),
        throwsA(isA<CustomerPromotionSegmentAuthorizationException>()),
      );
      await _insertAccountScope(
        connection,
        otherEmployee,
        CustomerPromotionSegmentService.resourceKey,
        'fixture-member-group',
      );
      await segmentService.addMember(
        actorAccountId: otherEmployee,
        segmentKey: 'fixture-member-group',
        customerAccountId: otherCustomer,
      );
      await segmentService.removeMember(
        actorAccountId: otherEmployee,
        segmentKey: 'fixture-member-group',
        customerAccountId: otherCustomer,
      );
      await connection.execute(
        Sql.named('''
          DELETE FROM account_resource_scopes
          WHERE account_id=@employee AND resource_key = ANY(@resourceKeys)
        '''),
        parameters: {
          'employee': otherEmployee,
          'resourceKeys': [
            CustomerPromotionSegmentService.resourceKey,
            _customerAccountResourceKey,
          ],
        },
      );
      await expectLater(
        () => segmentService.addMember(
          actorAccountId: employee,
          segmentKey: 'fixture-member-group',
          customerAccountId: delivery,
        ),
        throwsA(isA<CustomerPromotionSegmentAuthorizationException>()),
      );
      await _insertAccountScope(
        connection,
        employee,
        _customerAccountResourceKey,
        delivery.toString(),
      );
      await expectLater(
        () => segmentService.addMember(
          actorAccountId: employee,
          segmentKey: 'fixture-member-group',
          customerAccountId: delivery,
        ),
        throwsA(isA<CustomerPromotionSegmentNotFoundException>()),
      );
      await segmentService.create(
        actorAccountId: employee,
        segmentKey: 'fixture-second-group',
      );
      await segmentService.addMember(
        actorAccountId: employee,
        segmentKey: 'fixture-second-group',
        customerAccountId: customer,
      );
      await segmentService.removeMember(
        actorAccountId: employee,
        segmentKey: 'fixture-second-group',
        customerAccountId: customer,
      );

      final context = PostgresCustomerPromotionContextProvider(connection);
      final service = CustomerOfferService(
        repository: offerRepository,
        promotionContextProvider: context,
      );
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final routes = CustomerOffersRoutes(service);
      final segmentRoutes = CustomerPromotionSegmentRoutes(segmentService);
      server.listen((request) async {
        final accountId =
            int.tryParse(request.headers.value('x-test-account') ?? '') ??
            customer;
        final principal =
            request.headers.value('x-test-principal') == 'employee'
            ? SessionPrincipalKind.employee
            : SessionPrincipalKind.customer;
        final claims = SessionClaims(
          sessionId: accountId,
          accountId: accountId,
          deviceId: null,
          expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 1)),
          principalKind: principal,
        );
        if (segmentRoutes.matches(request)) {
          await segmentRoutes.handle(request, claims: claims);
        } else {
          await routes.handle(request, claims: claims);
        }
      });
      client = HttpClient();
      final listed = await _get(client, server.port, customer, address);
      expect(listed.status, HttpStatus.ok);
      expect(listed.cacheControl, 'no-store');
      final offers = (listed.body['offers'] as List)
          .cast<Map<String, dynamic>>();
      expect(offers.map((offer) => offer['promotionVersionId']).toSet(), {
        publicVersion,
        fixedPerUnitVersion,
        sameNameOtherTargetVersion,
        targetedVersion,
        firstOrderVersion,
      });
      final noAddress = await _getRaw(
        client,
        server.port,
        customer,
        '/api/customer/offers',
      );
      expect(noAddress.status, HttpStatus.badRequest);
      final repeatedAddress = await _getRaw(
        client,
        server.port,
        customer,
        '/api/customer/offers?addressId=$address&addressId=$address',
      );
      expect(repeatedAddress.status, HttpStatus.badRequest);
      final publicOffer = offers.singleWhere(
        (offer) => offer['promotionVersionId'] == publicVersion,
      );
      expect(publicOffer['name'], 'Public conditional discount');
      expect(publicOffer['scopeTarget'], {
        'kind': 'store',
        'refId': target.storeId,
        'nameAr': 'متجر تجريبي',
        'nameEn': 'Fixture store',
      });
      final sameNameOtherTarget = offers.singleWhere(
        (item) => item['promotionVersionId'] == sameNameOtherTargetVersion,
      );
      expect(sameNameOtherTarget['name'], publicOffer['name']);
      expect(sameNameOtherTarget['scopeTarget'], {
        'kind': 'store',
        'refId': secondTarget.storeId,
        'nameAr': 'متجر ثانٍ',
        'nameEn': 'Second store',
      });
      expect(publicOffer['applicability'], 'check_at_quote');
      expect(publicOffer['benefit'], {
        'type': 'percentage_discount',
        'numerator': '10',
        'denominator': '100',
      });
      expect(publicOffer['conditions'], [
        {
          'type': 'minimum_order',
          'minimumOrderMinor': '1500',
          'currency': 'USD',
        },
      ]);
      expect(publicOffer.keys.toSet(), {
        'promotionVersionId',
        'name',
        'scopeKind',
        'scopeTarget',
        'buyXGetYTargets',
        'fixedDiscountMultiplicity',
        'startsAt',
        'endsAt',
        'applicability',
        'conditions',
        'benefit',
      });
      expect(jsonEncode(publicOffer), isNot(contains('funding')));
      expect(jsonEncode(publicOffer), isNot(contains('firstOrder')));
      expect(jsonEncode(publicOffer), isNot(contains('segment')));

      final targetedOffer = offers.singleWhere(
        (offer) => offer['promotionVersionId'] == targetedVersion,
      );
      expect(targetedOffer['applicability'], 'available');
      expect(targetedOffer['conditions'], isEmpty);
      final foreign = await _get(client, server.port, customer, foreignAddress);
      expect(foreign.status, HttpStatus.unprocessableEntity);
      final anotherCustomer = await _get(
        client,
        server.port,
        otherCustomer,
        await _address(connection, otherCustomer, 'fixture-north'),
      );
      expect(
        ((anotherCustomer.body['offers'] as List).cast<Map<String, dynamic>>())
            .map((offer) => offer['promotionVersionId'])
            .toSet(),
        {
          publicVersion,
          fixedPerUnitVersion,
          sameNameOtherTargetVersion,
          firstOrderVersion,
        },
      );
      final employeeRequest = await _get(
        client,
        server.port,
        employee,
        address,
        principal: 'employee',
      );
      expect(employeeRequest.status, HttpStatus.unauthorized);
      final customerManagement = await _postRaw(
        client,
        server.port,
        customer,
        '/api/admin/customer-promotion-segments/fixture-member-group/members/$otherCustomer',
        principal: 'customer',
      );
      expect(customerManagement.status, HttpStatus.unauthorized);
      final unscopedEmployee = await _postRaw(
        client,
        server.port,
        otherEmployee,
        '/api/admin/customer-promotion-segments/fixture-member-group/members/$otherCustomer',
        principal: 'employee',
      );
      expect(unscopedEmployee.status, HttpStatus.forbidden);
      expect(
        offers.map((item) => item['promotionVersionId']),
        contains(firstOrderVersion),
      );
      expect(
        offers.map((item) => item['promotionVersionId']),
        isNot(contains(hiddenVersion)),
      );
      expect(
        offers.map((item) => item['promotionVersionId']),
        isNot(contains(hiddenGetVersion)),
      );
      expect(
        offers.map((item) => item['promotionVersionId']),
        isNot(contains(offWindowVersion)),
      );
      expect(
        offers.map((item) => item['promotionVersionId']),
        isNot(contains(disabledVersion)),
      );
      expect(
        offers.map((item) => item['promotionVersionId']),
        isNot(contains(buyXGetYVersion)),
      );

      await _addExistingProductToBranch(
        connection,
        branchId: target.branchId,
        productId: otherBranchProduct.productId,
      );
      final sameBranch = await _get(client, server.port, customer, address);
      final buyXGetY = (sameBranch.body['offers'] as List)
          .cast<Map<String, dynamic>>()
          .singleWhere((item) => item['promotionVersionId'] == buyXGetYVersion);
      expect(buyXGetY['applicability'], 'check_at_quote');
      expect(buyXGetY['conditions'], [
        {'type': 'buy_x_get_y', 'buyQuantity': 2, 'getQuantity': 1},
      ]);
      expect(buyXGetY['benefit'], {
        'type': 'buy_x_get_y',
        'buyQuantity': 2,
        'getQuantity': 1,
        'benefitKind': 'free',
      });
      expect(buyXGetY['buyXGetYTargets'], {
        'buyProduct': {
          'id': target.productId,
          'nameAr': 'عنصر',
          'nameEn': 'Item',
        },
        'getProduct': {
          'id': otherBranchProduct.productId,
          'nameAr': 'صنف آخر',
          'nameEn': 'Other item',
        },
      });
      final fixedPerUnit = offers.singleWhere(
        (item) => item['promotionVersionId'] == fixedPerUnitVersion,
      );
      expect(fixedPerUnit['fixedDiscountMultiplicity'], 'perEligibleUnit');
      expect(fixedPerUnit['scopeTarget']['refId'], target.storeId);

      final membershipRows = await connection.execute(
        Sql.named('''
          SELECT COUNT(*) FROM audit_events
          WHERE actor_account_id = @employee AND
            operation_key IN (
              'admin.customer_promotion_segments.create',
              'admin.customer_promotion_segments.assign'
            )
        '''),
        parameters: {'employee': employee},
      );
      expect(membershipRows.single[0], 4);
      final membershipEvents = await connection.execute(
        Sql.named('''
          SELECT segment_key, customer_account_id, action_key, audit_event_id
          FROM customer_promotion_segment_membership_events
          WHERE customer_account_id = @customer
          ORDER BY membership_event_id
        '''),
        parameters: {'customer': customer},
      );
      expect(membershipEvents, hasLength(3));
      expect(membershipEvents.map((row) => row[0]), [
        'fixture-member-group',
        'fixture-second-group',
        'fixture-second-group',
      ]);
      expect(membershipEvents.map((row) => row[2]), ['add', 'add', 'remove']);
      expect(
        membershipEvents.map((row) => row[3]).toSet().length,
        membershipEvents.length,
      );
      await expectLater(
        () => connection.execute(
          Sql.named('''
            UPDATE customer_promotion_segment_membership_events
            SET action_key='remove'
            WHERE audit_event_id=@auditEventId
          '''),
          parameters: {'auditEventId': membershipEvents.first[3]},
        ),
        throwsA(isA<ServerException>()),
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

Future<int> _account(Connection connection, String roleKey) async {
  final role = await connection.execute(
    Sql.named('SELECT role_id FROM roles WHERE role_key = @roleKey'),
    parameters: {'roleKey': roleKey},
  );
  final rows = await connection.execute(
    Sql.named('''INSERT INTO accounts(role_id, status)
      VALUES (@roleId, @status) RETURNING account_id'''),
    parameters: {
      'roleId': role.single[0],
      'status': 'fixture-customer-offer-active',
    },
  );
  return rows.single[0] as int;
}

Future<({int storeId, int branchId, int productId})> _target(
  Connection connection, {
  required String zone,
  bool visible = true,
}) async {
  final storeRows = await connection.execute(
    Sql.named('''INSERT INTO stores(name_en, name_ar, status, is_visible)
      VALUES ('Fixture store', 'متجر تجريبي', 'open', @visible)
      RETURNING store_id'''),
    parameters: {'visible': visible},
  );
  final storeId = storeRows.single[0] as int;
  final branchRows = await connection.execute(
    Sql.named('''INSERT INTO store_branches
      (store_id,address,latitude,longitude,phone,opening_hours,delivery_zone,is_visible)
      VALUES (@storeId,'Fixture address',33.9,35.5,'+15550005400','always',@zone,@visible)
      RETURNING branch_id'''),
    parameters: {'storeId': storeId, 'zone': zone, 'visible': visible},
  );
  final branchId = branchRows.single[0] as int;
  final categoryRows = await connection.execute(
    "INSERT INTO catalog_categories(name_ar,name_en) VALUES ('فئة','Category') RETURNING category_id",
  );
  final productRows = await connection.execute(
    Sql.named('''INSERT INTO catalog_products
      (name_ar,name_en,barcode,internal_code,category_id,is_visible)
      VALUES ('عنصر','Item',@barcode,@code,@category,@visible)
      RETURNING product_id'''),
    parameters: {
      'barcode': 'offer-barcode-$storeId',
      'code': 'offer-item-$storeId',
      'category': categoryRows.single[0],
      'visible': visible,
    },
  );
  final productId = productRows.single[0] as int;
  await connection.execute(
    Sql.named('''INSERT INTO branch_items(branch_id,product_id,is_available)
      VALUES (@branchId,@productId,@visible)'''),
    parameters: {
      'branchId': branchId,
      'productId': productId,
      'visible': visible,
    },
  );
  await connection.execute(
    Sql.named('''INSERT INTO branch_item_prices
      (branch_id,product_id,currency,original_minor)
      VALUES (@branchId,@productId,'USD',2500)'''),
    parameters: {'branchId': branchId, 'productId': productId},
  );
  return (storeId: storeId, branchId: branchId, productId: productId);
}

Future<int> _address(
  Connection connection,
  int customerId,
  String region,
) async {
  final rows = await connection.execute(
    Sql.named('''INSERT INTO customer_addresses
      (customer_account_id,label,address_text,delivery_region_key,location_source)
      VALUES (@customerId,'Home','Fixture address',@region,'manual')
      RETURNING address_id'''),
    parameters: {'customerId': customerId, 'region': region},
  );
  return rows.single[0] as int;
}

Future<({int branchId, int productId})> _addBranchProduct(
  Connection connection,
  int storeId, {
  required String zone,
}) async {
  final branchRows = await connection.execute(
    Sql.named('''INSERT INTO store_branches
      (store_id,address,latitude,longitude,phone,opening_hours,delivery_zone,is_visible)
      VALUES (@storeId,'Second fixture address',33.9,35.5,'+15550005401','always',@zone,TRUE)
      RETURNING branch_id'''),
    parameters: {'storeId': storeId, 'zone': zone},
  );
  final branchId = branchRows.single[0] as int;
  final category = await connection.execute(
    "INSERT INTO catalog_categories(name_ar,name_en) VALUES ('فئة ثانية','Second category') RETURNING category_id",
  );
  final product = await connection.execute(
    Sql.named('''INSERT INTO catalog_products
      (name_ar,name_en,barcode,internal_code,category_id,is_visible)
      VALUES ('صنف آخر','Other item',@barcode,@code,@category,TRUE)
      RETURNING product_id'''),
    parameters: {
      'barcode': 'offer-other-barcode-$storeId',
      'code': 'offer-other-item-$storeId',
      'category': category.single[0],
    },
  );
  final productId = product.single[0] as int;
  await _addExistingProductToBranch(
    connection,
    branchId: branchId,
    productId: productId,
  );
  return (branchId: branchId, productId: productId);
}

Future<void> _addExistingProductToBranch(
  Connection connection, {
  required int branchId,
  required int productId,
}) async {
  await connection.execute(
    Sql.named('''INSERT INTO branch_items(branch_id,product_id,is_available)
      VALUES (@branchId,@productId,TRUE)'''),
    parameters: {'branchId': branchId, 'productId': productId},
  );
  await connection.execute(
    Sql.named('''INSERT INTO branch_item_prices
      (branch_id,product_id,currency,original_minor)
      VALUES (@branchId,@productId,'USD',1250)'''),
    parameters: {'branchId': branchId, 'productId': productId},
  );
}

Future<int> _createPromotion(
  Connection connection, {
  required int actorId,
  required int reviewerId,
  required int storeId,
  required String name,
  String? minimumMinor,
  List<String> segmentKeys = const [],
  String? firstOrderKey,
  bool expired = false,
  bool enabled = true,
  bool buyXGetY = false,
  String? fixedDiscountMultiplicity,
  int? buyProductId,
  int? getProductId,
}) async {
  final definition = await connection.execute(
    Sql.named('''INSERT INTO promotion_definitions(created_by_account_id)
      VALUES (@actorId) RETURNING promotion_definition_id'''),
    parameters: {'actorId': actorId},
  );
  final now = DateTime.now().toUtc();
  final versions = await connection.execute(
    Sql.named('''INSERT INTO promotion_definition_versions (
      promotion_definition_id,version_number,name,kind,scope_kind,scope_ref_id,
      value_kind,value_numerator,value_denominator,value_currency,value_rounding_mode,
      fixed_discount_multiplicity,
      buy_product_id,buy_quantity,get_product_id,get_quantity,benefit_kind,enabled,
      first_order_eligibility_key,region_key,customer_segment_keys,
      minimum_order_minor,minimum_order_currency,starts_at,include_start,
      ends_at,include_end,funding_source,combination_rule,state,
      created_by_account_id
    ) VALUES (
      @definitionId,1,@name,@kind,'store',@storeId,@valueKind,@valueNumerator,
      @valueDenominator,@valueCurrency,@valueRounding,@fixedMultiplicity,
      @buyProductId,@buyQuantity,@getProductId,
      @getQuantity,@benefitKind,@enabled,@firstOrderKey,NULL,@segmentKeys::jsonb,
      @minimumMinor,@minimumCurrency,@startsAt,TRUE,@endsAt,@includeEnd,'platform',
      'combinable','draft',@actorId
    ) RETURNING promotion_version_id'''),
    parameters: {
      'definitionId': definition.single[0],
      'name': name,
      'kind': buyXGetY ? 'buyXGetY' : 'discount',
      'storeId': storeId,
      'valueKind': buyXGetY
          ? null
          : (fixedDiscountMultiplicity == null ? 'percentage' : 'fixed'),
      'valueNumerator': buyXGetY
          ? null
          : (fixedDiscountMultiplicity == null ? '10' : '250'),
      'valueDenominator': buyXGetY
          ? null
          : (fixedDiscountMultiplicity == null ? '100' : '1'),
      'valueCurrency': buyXGetY || fixedDiscountMultiplicity == null
          ? null
          : 'USD',
      'valueRounding': buyXGetY ? null : 'halfUp',
      'fixedMultiplicity': fixedDiscountMultiplicity ?? 'perCart',
      'buyProductId': buyProductId,
      'buyQuantity': buyXGetY ? 2 : null,
      'getProductId': getProductId,
      'getQuantity': buyXGetY ? 1 : null,
      'benefitKind': buyXGetY ? 'free' : null,
      'enabled': enabled,
      'firstOrderKey': firstOrderKey,
      'segmentKeys': jsonEncode(segmentKeys),
      'minimumMinor': minimumMinor,
      'minimumCurrency': minimumMinor == null ? null : 'USD',
      'startsAt': expired
          ? now.subtract(const Duration(days: 2))
          : now.subtract(const Duration(hours: 1)),
      'endsAt': expired ? now.subtract(const Duration(days: 1)) : null,
      'includeEnd': expired ? true : null,
      'actorId': actorId,
    },
  );
  final versionId = versions.single[0] as int;
  final requestAudit = await _audit(connection, actorId, 'requested', now);
  final approvalRows = await connection.execute(
    Sql.named('''INSERT INTO sensitive_approval_requests
      (operation_key,target_resource_key,target_record_key,operation_parameters,
       requester_account_id,requested_at,request_audit_event_id,status)
      VALUES ('admin.promotions.definitions.activate','promotion.definition.version',
        @recordKey,jsonb_build_object('versionId',@versionId::bigint),
        @actorId,@atUtc,@auditId,'pending') RETURNING approval_id'''),
    parameters: {
      'recordKey': versionId.toString(),
      'versionId': versionId,
      'actorId': actorId,
      'atUtc': now,
      'auditId': requestAudit,
    },
  );
  final approvalId = approvalRows.single[0] as int;
  await connection.execute(
    Sql.named('''UPDATE promotion_definition_versions
      SET state='pending',approval_id=@approvalId
      WHERE promotion_version_id=@versionId'''),
    parameters: {'approvalId': approvalId, 'versionId': versionId},
  );
  final reviewAudit = await _audit(connection, reviewerId, 'approved', now);
  await connection.execute(
    Sql.named('''UPDATE sensitive_approval_requests
      SET status='approved',reviewer_account_id=@reviewerId,
          reviewed_at=@atUtc,review_audit_event_id=@auditId
      WHERE approval_id=@approvalId'''),
    parameters: {
      'reviewerId': reviewerId,
      'atUtc': now,
      'auditId': reviewAudit,
      'approvalId': approvalId,
    },
  );
  await connection.execute(
    Sql.named('''UPDATE promotion_definition_versions
      SET state='approved' WHERE promotion_version_id=@versionId'''),
    parameters: {'versionId': versionId},
  );
  return versionId;
}

Future<int> _audit(
  Connection connection,
  int actorId,
  String result,
  DateTime atUtc,
) async {
  final rows = await connection.execute(
    Sql.named('''INSERT INTO audit_events
      (actor_account_id,operation_key,occurred_at,result_key)
      VALUES (@actorId,'fixture.promotion.approval',@atUtc,@result)
      RETURNING event_id'''),
    parameters: {'actorId': actorId, 'atUtc': atUtc, 'result': result},
  );
  return rows.single[0] as int;
}

Future<void> _grantSegmentPermissions(
  Connection connection,
  int accountId,
) async {
  final account = await connection.execute(
    Sql.named('SELECT role_id FROM accounts WHERE account_id=@accountId'),
    parameters: {'accountId': accountId},
  );
  final roleId = account.single[0];
  final permissions = await connection.execute('''
    SELECT permission_id FROM permissions
    WHERE screen_key='admin.customer-promotion-segments'
      AND action_key IN ('view','add','edit')
  ''');
  for (final permission in permissions) {
    await connection.execute(
      Sql.named('''INSERT INTO role_permission_grants(role_id,permission_id)
        VALUES (@roleId,@permissionId) ON CONFLICT DO NOTHING'''),
      parameters: {'roleId': roleId, 'permissionId': permission[0]},
    );
  }
}

Future<void> _insertAccountScope(
  Connection connection,
  int accountId,
  String resourceKey,
  String recordKey,
) async {
  await connection.execute(
    Sql.named('''
      INSERT INTO account_resource_scopes(account_id, resource_key, record_key)
      VALUES (@accountId, @resourceKey, @recordKey)
      ON CONFLICT DO NOTHING
    '''),
    parameters: {
      'accountId': accountId,
      'resourceKey': resourceKey,
      'recordKey': recordKey,
    },
  );
}

Future<_OfferResponse> _get(
  HttpClient client,
  int port,
  int accountId,
  int addressId, {
  String principal = 'customer',
}) async {
  return _getRaw(
    client,
    port,
    accountId,
    '/api/customer/offers?addressId=$addressId',
    principal: principal,
  );
}

Future<_OfferResponse> _getRaw(
  HttpClient client,
  int port,
  int accountId,
  String path, {
  String principal = 'customer',
}) async {
  final request = await client.getUrl(Uri.parse('http://127.0.0.1:$port$path'));
  request.headers.set('x-test-account', '$accountId');
  request.headers.set('x-test-principal', principal);
  final response = await request.close();
  final body = await utf8.decoder.bind(response).join();
  return _OfferResponse(
    response.statusCode,
    body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(body) as Map<String, dynamic>,
    response.headers.value(HttpHeaders.cacheControlHeader),
  );
}

Future<_OfferResponse> _postRaw(
  HttpClient client,
  int port,
  int accountId,
  String path, {
  required String principal,
}) async {
  final request = await client.postUrl(
    Uri.parse('http://127.0.0.1:$port$path'),
  );
  request.headers.set('x-test-account', '$accountId');
  request.headers.set('x-test-principal', principal);
  final response = await request.close();
  final body = await utf8.decoder.bind(response).join();
  return _OfferResponse(
    response.statusCode,
    body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(body) as Map<String, dynamic>,
    response.headers.value(HttpHeaders.cacheControlHeader),
  );
}

final class _OfferResponse {
  const _OfferResponse(this.status, this.body, this.cacheControl);
  final int status;
  final Map<String, dynamic> body;
  final String? cacheControl;
}

Future<Connection> _connect(Map<String, String> environment) async {
  final required = <String, String>{};
  for (final key in ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD']) {
    final value = environment[key]?.trim();
    if (value == null || value.isEmpty) {
      throw FormatException('Missing PostgreSQL setting $key.');
    }
    required[key] = value;
  }
  final sslMode = switch (environment['PGSSLMODE']) {
    null || 'require' => SslMode.require,
    'disable' => SslMode.disable,
    'verify-full' => SslMode.verifyFull,
    _ => throw const FormatException('Unsupported PGSSLMODE.'),
  };
  return openPostgresConnection(
    host: required['PGHOST']!,
    port: int.tryParse(environment['PGPORT'] ?? '5432') ?? 5432,
    database: required['PGDATABASE']!,
    username: required['PGUSER']!,
    password: required['PGPASSWORD']!,
    sslMode: sslMode,
    sslRootCertFile: sslMode == SslMode.verifyFull
        ? environment['PGSSLROOTCERT_FILE']
        : null,
  );
}
