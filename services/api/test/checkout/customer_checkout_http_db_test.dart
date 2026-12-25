import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/cart/customer_cart.dart';
import 'package:delivery_marketplace_api/cart/customer_cart_repository.dart';
import 'package:delivery_marketplace_api/cart/customer_custom_cart_service.dart';
import 'package:delivery_marketplace_api/checkout/customer_checkout_quote_service.dart';
import 'package:delivery_marketplace_api/checkout/customer_checkout_repository.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address_repository.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/customer_checkout/customer_checkout_routes.dart';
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

void main() {
  test('checkout quotes use owned cart/address, preserve version context, and block unknown prices', () async {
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

      final accounts = AccountRepository(connection);
      final customer = await accounts.createAccount(
        roleKey: 'customer',
        status: 't057-customer-active',
      );
      final otherCustomer = await accounts.createAccount(
        roleKey: 'customer',
        status: 't057-customer-active',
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

      final storeRows = await connection.execute(
        "INSERT INTO stores(name_ar,name_en,status,is_visible) VALUES ('متجر','Fixture store','open',TRUE) RETURNING store_id",
      );
      final storeId = storeRows.single[0] as int;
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
      );
      final checkoutService = CustomerCheckoutQuoteService(
        repository: CustomerCheckoutRepository(
          connection: connection,
          cartRepository: cartRepository,
          addressRepository: addressRepository,
        ),
        quoteService: quoteService,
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
        1,
        reason:
            'Unknown custom items are rejected before reaching B05 pricing.',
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

final class _CheckoutContextProvider implements QuoteContextProvider {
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
    firstOrderEvidenceByKey: const {},
  );
}

final class _ZeroPointsBalanceProvider implements QuotePointsBalanceProvider {
  @override
  Future<BigInt> balanceForCustomer(int customerAccountId) async => BigInt.zero;
}

final class _CheckoutSourceProvider implements QuoteSourceProvider {
  QuoteRequest? lastRequest;
  int loadCount = 0;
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
      promotions: const <PromotionDefinitionVersion>[],
      bonusItemPrices: const <PromotionEvaluationBonusPriceInput>[],
      commissionScopes: const <PromotionMerchantStoreBranchScope>[],
      commissionResolutions: const <PromotionMerchantCommissionResolution>[],
      sourceVersions: const {'fixture': 1},
      publicVersionRefs: const {'fixturePriceVersion': 1},
      privateSnapshot: const {},
    );
  }
}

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
