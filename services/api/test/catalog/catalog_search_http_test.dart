import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/catalog/read/catalog_read_repository.dart';
import 'package:delivery_marketplace_api/catalog/read/catalog_search_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/catalog/catalog_search_routes.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test(
    'public search and compare expose only current visible branch prices',
    () async {
      final connection = await _connect(Platform.environment);
      final schema =
          't053_search_${pid}_${DateTime.now().microsecondsSinceEpoch}';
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
        final visible = await _seedProduct(
          connection,
          nameAr: 'قهوة عربية',
          nameEn: 'Arabic Coffee',
          barcode: '05300001',
          storeVisible: true,
          branchVisible: true,
          productVisible: true,
          available: true,
        );
        await _insertPrice(connection, visible, 'USD', 499, 450);
        await _insertPrice(connection, visible, 'LBP', 45000, null);
        final hiddenProduct = await _seedProduct(
          connection,
          nameAr: 'مخفي',
          nameEn: 'Hidden Coffee',
          barcode: '05300002',
          storeVisible: true,
          branchVisible: true,
          productVisible: false,
          available: true,
        );
        await _insertPrice(connection, hiddenProduct, 'USD', 10, null);
        final hiddenBranchProduct = await _seedProduct(
          connection,
          nameAr: 'فرع مخفي',
          nameEn: 'Hidden Branch Coffee',
          barcode: '05300003',
          storeVisible: true,
          branchVisible: false,
          productVisible: true,
          available: true,
        );
        await _insertPrice(connection, hiddenBranchProduct, 'USD', 20, null);

        final routes = CatalogSearchRoutes(
          CatalogSearchService(CatalogReadRepository(connection)),
        );
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          if (!await routes.handle(request)) {
            request.response.statusCode = HttpStatus.notFound;
            await request.response.close();
          }
        });
        client = HttpClient();

        final english = await _request(
          client,
          server.port,
          'GET',
          '/api/catalog/products/search?q=Coffee',
        );
        expect(english.statusCode, HttpStatus.ok);
        final englishRows = (english.body['products'] as List).cast<Map>();
        expect(englishRows.length, 1);
        expect(englishRows.single['productId'], visible.productId);
        expect(englishRows.single['isAvailable'], isTrue);
        expect(englishRows.single['prices'], [
          {'currency': 'USD', 'originalMinor': 499, 'discountedMinor': 450},
          {'currency': 'LBP', 'originalMinor': 45000, 'discountedMinor': null},
        ]);
        expect(english.cacheControl, 'no-store');

        final arabic = await _request(
          client,
          server.port,
          'GET',
          '/api/catalog/products/search?q=${Uri.encodeQueryComponent('قهوة')}',
        );
        expect(arabic.statusCode, HttpStatus.ok);
        expect((arabic.body['products'] as List), hasLength(1));

        final compare = await _request(
          client,
          server.port,
          'POST',
          '/api/catalog/products/compare',
          body: {
            'productIds': [
              visible.productId,
              hiddenProduct.productId,
              hiddenBranchProduct.productId,
            ],
          },
        );
        expect(compare.statusCode, HttpStatus.ok);
        final compared = (compare.body['products'] as List).cast<Map>();
        expect(compared.map((row) => row['productId']), [visible.productId]);
        expect(compared.single['branchId'], visible.branchId);

        final badIds = await _request(
          client,
          server.port,
          'POST',
          '/api/catalog/products/compare',
          body: {
            'productIds': [visible.productId, visible.productId],
          },
        );
        expect(badIds.statusCode, HttpStatus.badRequest);
        final unknownCurrencyRanking = await _request(
          client,
          server.port,
          'GET',
          '/api/catalog/products/search?q=Coffee&currency=USD',
        );
        expect(unknownCurrencyRanking.statusCode, HttpStatus.badRequest);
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

Future<({int storeId, int branchId, int productId})> _seedProduct(
  Connection connection, {
  required String nameAr,
  required String nameEn,
  required String barcode,
  required bool storeVisible,
  required bool branchVisible,
  required bool productVisible,
  required bool available,
}) async {
  final store = await connection.execute(
    Sql.named('''INSERT INTO stores(name_en,name_ar,status,is_visible)
      VALUES (@en,@ar,'open',@visible) RETURNING store_id'''),
    parameters: {'en': nameEn, 'ar': nameAr, 'visible': storeVisible},
  );
  final storeId = store.single[0] as int;
  final branch = await connection.execute(
    Sql.named('''INSERT INTO store_branches(store_id,address,latitude,longitude,
      phone,opening_hours,delivery_zone,is_visible)
      VALUES (@store,'Synthetic address',0,0,'+15550005300','09:00-17:00',
      'synthetic-region',@visible) RETURNING branch_id'''),
    parameters: {'store': storeId, 'visible': branchVisible},
  );
  final category = await connection.execute(
    Sql.named('''INSERT INTO catalog_categories(name_ar,name_en)
      VALUES ('فئة','Category') RETURNING category_id'''),
  );
  final product = await connection.execute(
    Sql.named('''INSERT INTO catalog_products(name_ar,name_en,barcode,
      internal_code,category_id,is_visible)
      VALUES (@ar,@en,@barcode,@code,@category,@visible)
      RETURNING product_id'''),
    parameters: {
      'ar': nameAr,
      'en': nameEn,
      'barcode': barcode,
      'code': 'T053-$barcode',
      'category': category.single[0],
      'visible': productVisible,
    },
  );
  final branchId = branch.single[0] as int;
  final productId = product.single[0] as int;
  await connection.execute(
    Sql.named('''INSERT INTO branch_items(branch_id,product_id,is_available)
      VALUES (@branch,@product,@available)'''),
    parameters: {
      'branch': branchId,
      'product': productId,
      'available': available,
    },
  );
  return (storeId: storeId, branchId: branchId, productId: productId);
}

Future<void> _insertPrice(
  Connection connection,
  ({int storeId, int branchId, int productId}) item,
  String currency,
  int originalMinor,
  int? discountedMinor,
) async {
  await connection.execute(
    Sql.named('''INSERT INTO branch_item_prices
      (branch_id,product_id,currency,original_minor,discounted_minor)
      VALUES (@branch,@product,@currency,@original,@discounted)'''),
    parameters: {
      'branch': item.branchId,
      'product': item.productId,
      'currency': currency,
      'original': originalMinor,
      'discounted': discountedMinor,
    },
  );
}

Future<_HttpResult> _request(
  HttpClient client,
  int port,
  String method,
  String path, {
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(
    method,
    Uri.parse('http://127.0.0.1:$port$path'),
  );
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

Future<Connection> _connect(Map<String, String> environment) async {
  final requiredSettings = <String, String>{};
  for (final key in ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD']) {
    final value = environment[key]?.trim();
    if (value == null || value.isEmpty) {
      throw FormatException('Missing PostgreSQL setting $key.');
    }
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
