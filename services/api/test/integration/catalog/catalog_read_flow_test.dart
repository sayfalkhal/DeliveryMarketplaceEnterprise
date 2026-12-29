import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/accounts/admin/admin_account_management_service.dart';
import 'package:delivery_marketplace_api/accounts/employee_credentials_repository.dart';
import 'package:delivery_marketplace_api/accounts/eligibility/account_eligibility_policy.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/auth/otp/customer_otp_challenges.dart';
import 'package:delivery_marketplace_api/auth/otp/otp_service.dart';
import 'package:delivery_marketplace_api/auth/otp_transport/testing/fake_otp_transport.dart';
import 'package:delivery_marketplace_api/auth/password/password_hasher.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_policy.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_policy.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_service.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/catalog/read/catalog_read_repository.dart';
import 'package:delivery_marketplace_api/catalog/read/catalog_read_service.dart';
import 'package:delivery_marketplace_api/catalog/read/catalog_search_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/catalog/catalog_read_routes.dart';
import 'package:delivery_marketplace_api/http/catalog/catalog_search_routes.dart';
import 'package:delivery_marketplace_api/http/server.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test(
    'public catalog reads hide stores, branches, products, and media refs',
    () async {
      final connection = await _connect(Platform.environment);
      HttpServer? server;
      HttpClient? client;
      final schema =
          't040_catalog_${pid}_${DateTime.now().microsecondsSinceEpoch}';
      var schemaCreated = false;
      try {
        await connection.execute('CREATE SCHEMA "$schema"');
        schemaCreated = true;
        await connection.execute('SET search_path TO "$schema"');
        await applyMigrations(
          connection: connection,
          migrationsDirectory: Directory('lib/database/migrations'),
        );

        final visibleStoreId = await _insertStore(
          connection,
          key: 'visible',
          visible: true,
        );
        final hiddenStoreId = await _insertStore(
          connection,
          key: 'hidden',
          visible: false,
        );
        final secondVisibleStoreId = await _insertStore(
          connection,
          key: 'visible-second',
          visible: true,
        );
        final visibleBranchId = await _insertBranch(
          connection,
          storeId: visibleStoreId,
          key: 'visible',
          visible: true,
        );
        final secondVisibleBranchId = await _insertBranch(
          connection,
          storeId: visibleStoreId,
          key: 'visible-second',
          visible: true,
        );
        final hiddenBranchId = await _insertBranch(
          connection,
          storeId: visibleStoreId,
          key: 'hidden',
          visible: false,
        );
        final hiddenParentBranchId = await _insertBranch(
          connection,
          storeId: hiddenStoreId,
          key: 'hidden-parent',
          visible: true,
        );
        final secondVisibleStoreBranchId = await _insertBranch(
          connection,
          storeId: secondVisibleStoreId,
          key: 'visible-second-store',
          visible: true,
        );
        final categoryId = await _insertCatalogCategory(connection);
        final visibleProductId = await _insertProduct(
          connection,
          categoryId: categoryId,
          key: 'visible',
          visible: true,
        );
        final hiddenProductId = await _insertProduct(
          connection,
          categoryId: categoryId,
          key: 'hidden',
          visible: false,
        );
        final unavailableProductId = await _insertProduct(
          connection,
          categoryId: categoryId,
          key: 'unavailable',
          visible: true,
        );
        await _insertBranchItem(
          connection,
          branchId: visibleBranchId,
          productId: visibleProductId,
          available: true,
        );
        await _insertBranchItem(
          connection,
          branchId: visibleBranchId,
          productId: hiddenProductId,
          available: true,
        );
        await _insertBranchItem(
          connection,
          branchId: visibleBranchId,
          productId: unavailableProductId,
          available: false,
        );
        final noPriceProductId = await _insertProduct(
          connection,
          categoryId: categoryId,
          key: 'no-price',
          visible: true,
        );
        final usdOnlyProductId = await _insertProduct(
          connection,
          categoryId: categoryId,
          key: 'usd-only',
          visible: true,
        );
        await _insertBranchItem(
          connection,
          branchId: visibleBranchId,
          productId: noPriceProductId,
          available: true,
        );
        await _insertBranchItem(
          connection,
          branchId: visibleBranchId,
          productId: usdOnlyProductId,
          available: true,
        );
        await _insertBranchItem(
          connection,
          branchId: secondVisibleBranchId,
          productId: visibleProductId,
          available: true,
        );
        await _insertBranchItem(
          connection,
          branchId: hiddenBranchId,
          productId: visibleProductId,
          available: true,
        );
        await _insertBranchItem(
          connection,
          branchId: hiddenParentBranchId,
          productId: visibleProductId,
          available: true,
        );
        await _insertBranchItem(
          connection,
          branchId: secondVisibleStoreBranchId,
          productId: visibleProductId,
          available: true,
        );
        await _insertPrices(connection, visibleBranchId, visibleProductId);
        await _insertPrices(
          connection,
          secondVisibleBranchId,
          visibleProductId,
        );
        await _insertPrices(connection, visibleBranchId, hiddenProductId);
        await _insertPrices(connection, hiddenBranchId, visibleProductId);
        await _insertPrices(connection, hiddenParentBranchId, visibleProductId);
        await _insertPrices(
          connection,
          secondVisibleStoreBranchId,
          visibleProductId,
        );
        await connection.execute(
          Sql.named('''
            INSERT INTO branch_item_prices
              (branch_id, product_id, currency, original_minor, discounted_minor)
            VALUES (@branchId, @productId, 'USD', 1250, NULL)
          '''),
          parameters: {
            'branchId': visibleBranchId,
            'productId': usdOnlyProductId,
          },
        );
        await _insertProductMedia(connection, visibleProductId);

        final catalog = CatalogReadService(CatalogReadRepository(connection));
        final auditEvents = AuditEventStore(connection);
        final customerPolicy = AccountEligibilityPolicy(
          eligibleStatusKeys: const ['catalog-customer-active'],
        );
        final employeePolicy = EmployeeAuthenticationPolicy(
          eligibleStatusKeys: const ['catalog-staff-active'],
          maxAttempts: 5,
          window: const Duration(minutes: 5),
          rateLimitKey: List<int>.filled(32, 7),
        );
        final authorization = AuthorizationService(
          AuthorizationRepository(connection),
        );
        final sessions = SessionService(
          connection: connection,
          auditEvents: auditEvents,
          policy: const SessionPolicy(ttl: Duration(minutes: 30)),
          customerEligibilityPolicy: customerPolicy,
          employeeEligibilityPolicy: employeePolicy,
        );
        final passwordHasher = Argon2idPasswordHasher();
        final credentials = EmployeeCredentialsRepository(connection);
        final employeeAuthentication = EmployeeAuthenticationService(
          auditEvents: auditEvents,
          credentials: credentials,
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
          roleScreenKey: 'admin.roles',
          roleResourceKey: 'roles',
          accountScreenKey: 'admin.accounts',
          accountResourceKey: 'accounts',
        );
        final customerOtp = CustomerOtpService(
          auditEvents: auditEvents,
          challenges: CustomerOtpChallenges(
            connection: connection,
            auditEvents: auditEvents,
            hmacKey: List<int>.filled(32, 3),
            eligibilityPolicy: customerPolicy,
            now: DateTime.now,
          ),
          transport: FakeOtpTransport(),
          policy: OtpPolicy(
            validFor: const Duration(minutes: 5),
            maxAttempts: 4,
            codeLength: 6,
            requestWindow: const Duration(minutes: 10),
            maxRequests: 3,
          ),
          codeGenerator: SecureOtpCodeGenerator(),
        );
        final employee = await AccountRepository(connection)
            .createAccount(roleKey: 'admin', status: 'catalog-staff-active');
        final employeeSession = await sessions.createEmployeeSession(
          accountId: employee.accountId,
          deviceId: 't040-catalog-test',
        );
        expect(employeeSession, isNotNull);
        final sessionValue = employeeSession!.token;
        server = await startApiServer(
          customerOtpService: customerOtp,
          sessionService: sessions,
          employeeAuthenticationService: employeeAuthentication,
          adminAccountManagementService: adminAccounts,
          catalogReadRoutes: CatalogReadRoutes(catalog),
          catalogSearchRoutes: CatalogSearchRoutes(
            CatalogSearchService(CatalogReadRepository(connection)),
          ),
          allowInsecureHttpForTests: true,
          address: InternetAddress.loopbackIPv4,
          port: 0,
        );
        client = HttpClient();
        final stores = await catalog.listVisibleStores();
        expect(stores.map((store) => store.storeId), [
          visibleStoreId,
          secondVisibleStoreId,
        ]);
        expect(await catalog.getVisibleStore(hiddenStoreId), isNull);

        final branches = await catalog.listVisibleBranches(visibleStoreId);
        expect(branches.map((branch) => branch.branchId), [
          visibleBranchId,
          secondVisibleBranchId,
        ]);
        expect(await catalog.listVisibleBranches(hiddenStoreId), isEmpty);

        final products = await catalog.listAvailableProducts(visibleBranchId);
        expect(products.map((product) => product.productId), [
          visibleProductId,
          noPriceProductId,
          usdOnlyProductId,
        ]);
        final publicProduct = products.singleWhere(
          (product) => product.productId == visibleProductId,
        );
        final publicNoPriceProduct = products.singleWhere(
          (product) => product.productId == noPriceProductId,
        );
        final publicUsdOnlyProduct = products.singleWhere(
          (product) => product.productId == usdOnlyProductId,
        );
        expect(publicProduct.isAvailable, isTrue);
        expect(publicProduct.prices.map((price) => price.currency).toSet(), {
          'USD',
          'LBP',
        });
        expect(publicProduct.media, hasLength(2));
        expect(publicNoPriceProduct.prices, isEmpty);
        expect(publicUsdOnlyProduct.prices.map((price) => price.currency), [
          'USD',
        ]);
        expect(
          publicProduct.media.map((image) => image.url),
          contains('/api/catalog/products/$visibleProductId/media/1'),
        );
        expect(await catalog.listAvailableProducts(hiddenBranchId), isEmpty);
        expect(
          await catalog.listAvailableProducts(hiddenParentBranchId),
          isEmpty,
        );

        final publicStoresResponse = await _getJson(
          client,
          server.port,
          '/api/stores',
        );
        expect(publicStoresResponse.$1, HttpStatus.ok);
        expect(publicStoresResponse.$2['stores'], hasLength(2));
        expect(
          (publicStoresResponse.$2['stores'] as List).map(
            (store) => (store as Map)['storeId'],
          ),
          [visibleStoreId, secondVisibleStoreId],
        );
        final employeeStoresResponse = await _getJson(
          client,
          server.port,
          '/api/stores',
          token: sessionValue,
        );
        expect(employeeStoresResponse.$1, HttpStatus.ok);

        final publicBranchesResponse = await _getJson(
          client,
          server.port,
          '/api/stores/$visibleStoreId/branches',
        );
        expect(publicBranchesResponse.$1, HttpStatus.ok);
        expect(publicBranchesResponse.$2['branches'], hasLength(2));
        final publicProductsResponse = await _getJson(
          client,
          server.port,
          '/api/branches/$visibleBranchId/products',
        );
        expect(publicProductsResponse.$1, HttpStatus.ok);
        final publicProducts = publicProductsResponse.$2['products'] as List;
        expect(publicProducts, hasLength(3));
        final publicVisibleProduct = publicProducts.singleWhere(
          (product) => (product as Map)['productId'] == visibleProductId,
        ) as Map;
        final publicNoPriceProductJson = publicProducts.singleWhere(
          (product) => (product as Map)['productId'] == noPriceProductId,
        ) as Map;
        final publicUsdOnlyProductJson = publicProducts.singleWhere(
          (product) => (product as Map)['productId'] == usdOnlyProductId,
        ) as Map;
        expect(publicVisibleProduct['prices'], hasLength(2));
        expect(publicVisibleProduct['media'], hasLength(2));
        expect(publicNoPriceProductJson['prices'], isEmpty);
        expect(publicNoPriceProductJson['media'], isEmpty);
        expect(publicUsdOnlyProductJson['prices'], [
          {'currency': 'USD', 'originalMinor': 1250, 'discountedMinor': null},
        ]);
        expect(
          (publicVisibleProduct['media'] as List).map((media) => media['url']),
          everyElement(
            startsWith('/api/catalog/products/$visibleProductId/media/'),
          ),
        );
        expect(
          publicProducts.map((product) => product['productId']),
          allOf(isNot(contains(hiddenProductId)), contains(noPriceProductId)),
        );
        final hiddenBranchResponse = await _getJson(
          client,
          server.port,
          '/api/branches/$hiddenBranchId/products',
        );
        expect(hiddenBranchResponse.$2['products'], isEmpty);

        for (final query in [
          'منتج visible',
          'Product visible',
          'barcode-visible',
        ]) {
          final searchResponse = await _getJson(
            client,
            server.port,
            '/api/catalog/products/search?q=${Uri.encodeQueryComponent(query)}',
          );
          expect(searchResponse.$1, HttpStatus.ok);
          final searchProducts = searchResponse.$2['products'] as List;
          expect(searchProducts, hasLength(3), reason: 'query: $query');
          expect(
            searchProducts.map((product) => (product as Map)['productId']),
            everyElement(visibleProductId),
          );
          expect(
            searchProducts.map((product) => (product as Map)['branchId']),
            [
              visibleBranchId,
              secondVisibleBranchId,
              secondVisibleStoreBranchId,
            ],
          );
          final prices = (searchProducts.first as Map)['prices'] as List;
          expect(prices.map((price) => (price as Map)['currency']), [
            'USD',
            'LBP',
          ]);
          expect(prices.map((price) => (price as Map)['originalMinor']), [
            10000,
            10000,
          ]);
          expect(prices.map((price) => (price as Map)['discountedMinor']), [
            9000,
            9000,
          ]);
          expect(
            searchProducts,
            everyElement(isNot(contains('convertedMinor'))),
          );
        }

        final noPriceSearch = await _getJson(
          client,
          server.port,
          '/api/catalog/products/search?q=barcode-no-price',
        );
        expect(noPriceSearch.$1, HttpStatus.ok);
        expect(noPriceSearch.$2['products'], isEmpty);

        final comparisonResponse = await _postJson(
          client,
          server.port,
          '/api/catalog/products/compare',
          {
            'productIds': [
              visibleProductId,
              hiddenProductId,
              unavailableProductId,
              noPriceProductId,
              usdOnlyProductId,
            ],
          },
        );
        expect(comparisonResponse.$1, HttpStatus.ok);
        final comparisonProducts = comparisonResponse.$2['products'] as List;
        expect(comparisonProducts, hasLength(4));
        expect(
          comparisonProducts.map((product) => (product as Map)['branchId']),
          [
            visibleBranchId,
            secondVisibleBranchId,
            secondVisibleStoreBranchId,
            visibleBranchId,
          ],
        );
        expect(
          comparisonProducts
              .take(3)
              .map((product) => (product as Map)['productId']),
          everyElement(visibleProductId),
        );
        final usdOnlyRow = comparisonProducts.last as Map<String, dynamic>;
        expect(usdOnlyRow['productId'], usdOnlyProductId);
        expect(usdOnlyRow['prices'], [
          {'currency': 'USD', 'originalMinor': 1250, 'discountedMinor': null},
        ]);
        expect(
          comparisonProducts,
          everyElement(isNot(contains('convertedMinor'))),
          reason: 'USD and LBP are compared as separate raw prices without FX conversion',
        );

        final invalidCompare = await _postJson(
          client,
          server.port,
          '/api/catalog/products/compare',
          {
            'productIds': [visibleProductId, visibleProductId],
          },
        );
        expect(invalidCompare.$1, HttpStatus.badRequest);
      } finally {
        client?.close(force: true);
        await server?.close(force: true);
        if (schemaCreated) {
          await connection.execute('DROP SCHEMA "$schema" CASCADE');
        }
        await closePostgresConnection(connection);
      }
    },
  );
}

Future<(int, Map<String, Object?>)> _getJson(
  HttpClient client,
  int port,
  String path, {
  String? token,
}) async {
  final request = await client.getUrl(
    Uri.parse('http://${InternetAddress.loopbackIPv4.address}:$port$path'),
  );
  if (token != null)
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  final response = await request.close();
  final text = await response.transform(SystemEncoding().decoder).join();
  return (response.statusCode, jsonDecode(text) as Map<String, Object?>);
}

Future<(int, Map<String, Object?>)> _postJson(
  HttpClient client,
  int port,
  String path,
  Map<String, Object?> body,
) async {
  final request = await client.postUrl(
    Uri.parse('http://${InternetAddress.loopbackIPv4.address}:$port$path'),
  );
  request.headers.contentType = ContentType.json;
  request.write(jsonEncode(body));
  final response = await request.close();
  final text = await response.transform(SystemEncoding().decoder).join();
  return (response.statusCode, jsonDecode(text) as Map<String, Object?>);
}

Future<Connection> _connect(Map<String, String> environment) async {
  for (final name in const ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD']) {
    if ((environment[name] ?? '').trim().isEmpty) {
      throw FormatException('Missing PostgreSQL setting $name.');
    }
  }
  final sslMode = switch (environment['PGSSLMODE']) {
    null || 'require' => SslMode.require,
    'disable' => SslMode.disable,
    'verify-full' => SslMode.verifyFull,
    _ => throw const FormatException('Unsupported PGSSLMODE.'),
  };
  return openPostgresConnection(
    host: environment['PGHOST']!.trim(),
    port: int.tryParse(environment['PGPORT'] ?? '5432') ?? 5432,
    database: environment['PGDATABASE']!.trim(),
    username: environment['PGUSER']!.trim(),
    password: _requiredSetting(environment, 'PGPASSWORD'),
    sslMode: sslMode,
    sslRootCertFile: sslMode == SslMode.verifyFull
        ? environment['PGSSLROOTCERT_FILE']
        : null,
  );
}

String _requiredSetting(Map<String, String> environment, String name) {
  final value = environment[name]?.trim();
  if (value == null || value.isEmpty) {
    throw FormatException('Missing PostgreSQL setting $name.');
  }
  return value;
}

Future<int> _insertStore(
  Connection connection, {
  required String key,
  required bool visible,
}) async {
  final categoryRows = await connection.execute(
    Sql.named('''
      INSERT INTO store_categories (name_ar, name_en)
      VALUES (@ar, @en) RETURNING store_category_id
    '''),
    parameters: {'ar': 'فئة $key', 'en': 'Category $key'},
  );
  final categoryId = categoryRows.single[0] as int;
  final storeRows = await connection.execute(
    Sql.named('''
      INSERT INTO stores (name_ar, name_en, status, is_visible)
      VALUES (@ar, @en, 'open', @visible) RETURNING store_id
    '''),
    parameters: {'ar': 'متجر $key', 'en': 'Store $key', 'visible': visible},
  );
  final storeId = storeRows.single[0] as int;
  await connection.execute(
    Sql.named('''
      INSERT INTO store_category_links (store_id, store_category_id)
      VALUES (@storeId, @categoryId)
    '''),
    parameters: {'storeId': storeId, 'categoryId': categoryId},
  );
  return storeId;
}

Future<int> _insertBranch(
  Connection connection, {
  required int storeId,
  required String key,
  required bool visible,
}) async {
  final rows = await connection.execute(
    Sql.named('''
      INSERT INTO store_branches
        (store_id,address,latitude,longitude,phone,opening_hours,delivery_zone,is_visible)
      VALUES (@storeId,@address,33.9,35.5,@phone,'08:00-18:00','zone-$key',@visible)
      RETURNING branch_id
    '''),
    parameters: {
      'storeId': storeId,
      'address': 'Address $key',
      'phone': '+961000000$key',
      'visible': visible,
    },
  );
  return rows.single[0] as int;
}

Future<int> _insertCatalogCategory(Connection connection) async {
  final rows = await connection.execute('''
    INSERT INTO catalog_categories (name_ar, name_en)
    VALUES ('منتجات', 'Products') RETURNING category_id
  ''');
  return rows.single[0] as int;
}

Future<int> _insertProduct(
  Connection connection, {
  required int categoryId,
  required String key,
  required bool visible,
}) async {
  final rows = await connection.execute(
    Sql.named('''
      INSERT INTO catalog_products
        (name_ar,name_en,barcode,internal_code,category_id,is_visible)
      VALUES (@ar,@en,@barcode,@code,@categoryId,@visible)
      RETURNING product_id
    '''),
    parameters: {
      'ar': 'منتج $key',
      'en': 'Product $key',
      'barcode': 'barcode-$key',
      'code': 'code-$key',
      'categoryId': categoryId,
      'visible': visible,
    },
  );
  return rows.single[0] as int;
}

Future<void> _insertBranchItem(
  Connection connection, {
  required int branchId,
  required int productId,
  required bool available,
}) async {
  await connection.execute(
    Sql.named('''
      INSERT INTO branch_items (branch_id,product_id,is_available)
      VALUES (@branchId,@productId,@available)
    '''),
    parameters: {
      'branchId': branchId,
      'productId': productId,
      'available': available,
    },
  );
}

Future<void> _insertPrices(
  Connection connection,
  int branchId,
  int productId,
) async {
  for (final currency in const ['USD', 'LBP']) {
    await connection.execute(
      Sql.named('''
        INSERT INTO branch_item_prices
          (branch_id,product_id,currency,original_minor,discounted_minor)
        VALUES (@branchId,@productId,@currency,10000,9000)
      '''),
      parameters: {
        'branchId': branchId,
        'productId': productId,
        'currency': currency,
      },
    );
  }
}

Future<void> _insertProductMedia(Connection connection, int productId) async {
  for (var position = 0; position < 2; position++) {
    await connection.execute(
      Sql.named('''
        INSERT INTO catalog_product_media
          (product_id,object_key,content_type,byte_size,position,is_primary)
        VALUES (@productId,@key,'image/jpeg',123,@position,@primary)
      '''),
      parameters: {
        'productId': productId,
        'key': 't040/product/$productId/$position',
        'position': position,
        'primary': position == 0,
      },
    );
  }
}
