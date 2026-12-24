import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/favorites/favorite_repository.dart';
import 'package:delivery_marketplace_api/favorites/favorite_service.dart';
import 'package:delivery_marketplace_api/http/favorites/customer_favorites_routes.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test('customer favorites are owner-scoped and visibility-checked', () async {
    final connection = await _connect(Platform.environment);
    final schema =
        't054_favorites_${pid}_${DateTime.now().microsecondsSinceEpoch}';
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
      final a1 = await _customer(connection, 'T054 customer 1');
      final a2 = await _customer(connection, 'T054 customer 2');
      final visible = await _target(connection, visible: true);
      final hiddenStore = await _target(connection, visible: false);
      final visibleStoreId = visible.storeId;
      final visibleProductId = visible.productId;
      final hiddenStoreId = hiddenStore.storeId;
      final hiddenProductId = hiddenStore.productId;

      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final accountId = request.headers.value('x-test-customer') == 'two'
            ? a2
            : a1;
        await CustomerFavoritesRoutes(
          FavoriteService(FavoriteRepository(connection)),
        ).handle(
          request,
          claims: SessionClaims(
            sessionId: accountId,
            accountId: accountId,
            deviceId: null,
            expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 1)),
            principalKind:
                request.headers.value('x-test-principal') == 'employee'
                ? SessionPrincipalKind.employee
                : SessionPrincipalKind.customer,
          ),
        );
      });
      client = HttpClient();

      final productAdded = await _request(
        client,
        server.port,
        'POST',
        '/api/customer/favorites',
        body: {'productId': visibleProductId},
      );
      expect(productAdded.statusCode, HttpStatus.created);
      final productFavorite = productAdded.body['favorite'] as Map;
      expect(productFavorite['productId'], visibleProductId);
      expect(productFavorite['itemType'], 'product');

      final storeAdded = await _request(
        client,
        server.port,
        'POST',
        '/api/customer/favorites',
        body: {'storeId': visibleStoreId},
      );
      expect(storeAdded.statusCode, HttpStatus.created);
      final favoriteId =
          (storeAdded.body['favorite'] as Map)['favoriteId'] as int;
      final duplicate = await _request(
        client,
        server.port,
        'POST',
        '/api/customer/favorites',
        body: {'storeId': visibleStoreId},
      );
      expect(duplicate.statusCode, HttpStatus.conflict);

      final hidden = await _request(
        client,
        server.port,
        'POST',
        '/api/customer/favorites',
        body: {'storeId': hiddenStoreId},
      );
      expect(hidden.statusCode, HttpStatus.notFound);
      final hiddenProduct = await _request(
        client,
        server.port,
        'POST',
        '/api/customer/favorites',
        body: {'productId': hiddenProductId},
      );
      expect(hiddenProduct.statusCode, HttpStatus.notFound);
      final clientExtras = await _request(
        client,
        server.port,
        'POST',
        '/api/customer/favorites',
        body: {'productId': visibleProductId, 'storeId': visibleStoreId},
      );
      expect(clientExtras.statusCode, HttpStatus.badRequest);

      final list = await _request(
        client,
        server.port,
        'GET',
        '/api/customer/favorites',
      );
      expect(list.statusCode, HttpStatus.ok);
      expect((list.body['favorites'] as List), hasLength(2));
      final otherList = await _request(
        client,
        server.port,
        'GET',
        '/api/customer/favorites',
        customer: 'two',
      );
      expect((otherList.body['favorites'] as List), isEmpty);
      final employeeList = await _request(
        client,
        server.port,
        'GET',
        '/api/customer/favorites',
        principal: 'employee',
      );
      expect(employeeList.statusCode, HttpStatus.unauthorized);
      final foreignDelete = await _request(
        client,
        server.port,
        'DELETE',
        '/api/customer/favorites/$favoriteId',
        customer: 'two',
      );
      expect(foreignDelete.statusCode, HttpStatus.notFound);
      final deleted = await _request(
        client,
        server.port,
        'DELETE',
        '/api/customer/favorites/$favoriteId',
      );
      expect(deleted.statusCode, HttpStatus.ok);
      expect(deleted.body['deleted'], isTrue);
    } finally {
      client?.close(force: true);
      if (server != null) await server.close(force: true);
      if (schemaCreated)
        await connection.execute('DROP SCHEMA "$schema" CASCADE');
      await closePostgresConnection(connection);
    }
  });
}

Future<int> _customer(Connection connection, String label) async {
  final role = await connection.execute(
    "SELECT role_id FROM roles WHERE role_key='customer'",
  );
  final row = await connection.execute(
    Sql.named(
      'INSERT INTO accounts(role_id,status) VALUES (@role,@status) RETURNING account_id',
    ),
    parameters: {'role': role.single[0], 'status': label},
  );
  return row.single[0] as int;
}

Future<({int storeId, int productId})> _target(
  Connection connection, {
  required bool visible,
}) async {
  final store = await connection.execute(
    Sql.named(
      "INSERT INTO stores(name_en,name_ar,status,is_visible) VALUES ('Store','متجر','open',@visible) RETURNING store_id",
    ),
    parameters: {'visible': visible},
  );
  final storeId = store.single[0] as int;
  final branch = await connection.execute(
    Sql.named(
      "INSERT INTO store_branches(store_id,address,latitude,longitude,phone,opening_hours,delivery_zone,is_visible) VALUES (@store,'Synthetic address',0,0,'+15550005400','09:00-17:00','region',@visible) RETURNING branch_id",
    ),
    parameters: {'store': storeId, 'visible': visible},
  );
  final category = await connection.execute(
    "INSERT INTO catalog_categories(name_ar,name_en) VALUES ('فئة','Category') RETURNING category_id",
  );
  final product = await connection.execute(
    Sql.named(
      "INSERT INTO catalog_products(name_ar,name_en,barcode,internal_code,category_id,is_visible) VALUES ('عنصر','Item',@barcode,@code,@category,@visible) RETURNING product_id",
    ),
    parameters: {
      'barcode': 'T054-${storeId}1',
      'code': 'T054-P-$storeId',
      'category': category.single[0],
      'visible': visible,
    },
  );
  final productId = product.single[0] as int;
  await connection.execute(
    Sql.named(
      'INSERT INTO branch_items(branch_id,product_id,is_available) VALUES (@branch,@product,true)',
    ),
    parameters: {'branch': branch.single[0], 'product': productId},
  );
  await connection.execute(
    Sql.named(
      "INSERT INTO branch_item_prices(branch_id,product_id,currency,original_minor) VALUES (@branch,@product,'USD',500)",
    ),
    parameters: {'branch': branch.single[0], 'product': productId},
  );
  return (storeId: storeId, productId: productId);
}

Future<_HttpResult> _request(
  HttpClient client,
  int port,
  String method,
  String path, {
  String customer = 'one',
  String principal = 'customer',
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(
    method,
    Uri.parse('http://127.0.0.1:$port$path'),
  );
  request.headers.set('x-test-customer', customer);
  request.headers.set('x-test-principal', principal);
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
  );
}

final class _HttpResult {
  const _HttpResult(this.statusCode, this.body);
  final int statusCode;
  final Map<String, dynamic> body;
}

Future<Connection> _connect(Map<String, String> env) => openPostgresConnection(
  host: env['PGHOST'] ?? (throw StateError('PGHOST is required')),
  port: int.parse(env['PGPORT'] ?? '5432'),
  database: env['PGDATABASE'] ?? (throw StateError('PGDATABASE is required')),
  username: env['PGUSER'] ?? (throw StateError('PGUSER is required')),
  password: env['PGPASSWORD'] ?? (throw StateError('PGPASSWORD is required')),
  sslMode: switch (env['PGSSLMODE'] ?? 'disable') {
    'disable' => SslMode.disable,
    'require' => SslMode.require,
    _ => throw StateError('T054 test supports PGSSLMODE=disable or require.'),
  },
);
