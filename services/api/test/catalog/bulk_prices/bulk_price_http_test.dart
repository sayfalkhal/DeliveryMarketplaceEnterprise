import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/catalog/branch_items/branch_item_repository.dart';
import 'package:delivery_marketplace_api/catalog/branch_items/branch_item_service.dart';
import 'package:delivery_marketplace_api/catalog/bulk_prices/bulk_price_repository.dart';
import 'package:delivery_marketplace_api/catalog/bulk_prices/bulk_price_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/catalog/branch_item_routes.dart';
import 'package:delivery_marketplace_api/http/catalog/bulk_price_routes.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test('PostgreSQL/HTTP bulk prices preserve branch scope, audit context, and all-or-nothing writes', () async {
    final settings = _settings(Platform.environment);
    final connection = await _connect(settings);
    HttpServer? server;
    HttpClient? client;
    final schema =
        't038_bulk_prices_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;
    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );

      final adminRole = await connection.execute(
        "SELECT role_id FROM roles WHERE role_key='admin'",
      );
      final roleIds = <String, int>{};
      for (final key in ['view-only', 'add-only', 'edit-only', 'no-access']) {
        final row = await connection.execute(
          Sql.named('''
            INSERT INTO roles (role_key, display_name, is_system_role, is_staff_role)
            VALUES (@key, @label, FALSE, TRUE) RETURNING role_id
          '''),
          parameters: {'key': 't038.$pid.$key', 'label': 'T038 $key'},
        );
        roleIds[key] = row.single[0] as int;
      }
      final admin = await AccountRepository(connection)
          .createAccount(roleKey: 'admin', status: 'test-staff-active');
      Future<int> createAccount(String key) async {
        final row = await connection.execute(
          Sql.named('''
            INSERT INTO accounts (role_id, status)
            VALUES (@roleId, 'test-staff-active') RETURNING account_id
          '''),
          parameters: {'roleId': roleIds[key]},
        );
        return row.single[0] as int;
      }

      for (final action in ['view', 'edit']) {
        await _grant(connection, adminRole.single[0] as int, action);
      }
      await _grant(connection, roleIds['view-only']!, 'view');
      await _grant(connection, roleIds['add-only']!, 'add');
      await _grant(connection, roleIds['edit-only']!, 'edit');
      final viewOnly = await createAccount('view-only');
      final addOnly = await createAccount('add-only');
      final editOnly = await createAccount('edit-only');
      final noAccess = await createAccount('no-access');

      final store = await connection.execute(
        "INSERT INTO stores (name_en,name_ar,status) VALUES ('T038 test','اختبار T038','open') RETURNING store_id",
      );
      Future<int> createBranch(String suffix) async {
        final row = await connection.execute(
          Sql.named('''
            INSERT INTO store_branches
              (store_id,address,latitude,longitude,phone,opening_hours,delivery_zone)
            VALUES (@storeId,@address,33.9,35.5,@phone,'08:00-20:00','zone') RETURNING branch_id
          '''),
          parameters: {
            'storeId': store.single[0],
            'address': 'T038 branch $suffix',
            'phone': '+961700000$suffix',
          },
        );
        return row.single[0] as int;
      }

      Future<int> createProduct(String suffix) async {
        final category = await connection.execute(
          Sql.named(
            'INSERT INTO catalog_categories (name_ar,name_en) VALUES (@ar,@en) RETURNING category_id',
          ),
          parameters: {'ar': 'فئة $suffix', 'en': 'Category $suffix'},
        );
        final row = await connection.execute(
          Sql.named('''
            INSERT INTO catalog_products (name_ar,name_en,barcode,internal_code,category_id)
            VALUES (@ar,@en,@barcode,@code,@categoryId) RETURNING product_id
          '''),
          parameters: {
            'ar': 'منتج $suffix',
            'en': 'Product $suffix',
            'barcode': 'T038-$suffix',
            'code': 'T038-CODE-$suffix',
            'categoryId': category.single[0],
          },
        );
        return row.single[0] as int;
      }

      final branchOne = await createBranch('one');
      final branchTwo = await createBranch('two');
      final productOne = await createProduct('one');
      final productTwo = await createProduct('two');
      await _seedBranchItem(
        connection,
        branchOne,
        productOne,
        1299,
        1099,
        11000000,
        10000000,
      );
      await _seedBranchItem(
        connection,
        branchOne,
        productTwo,
        2499,
        null,
        22000000,
        20000000,
      );
      await _seedBranchItem(
        connection,
        branchTwo,
        productOne,
        999,
        null,
        9000000,
        null,
      );
      final boundaryProducts = <int>[];
      for (var index = 0; index < 100; index++) {
        final id = await createProduct('boundary-$index');
        boundaryProducts.add(id);
        await _seedBranchItem(
          connection,
          branchOne,
          id,
          1000 + index,
          null,
          10000000 + index,
          null,
        );
      }

      final authorization = AuthorizationService(
        AuthorizationRepository(connection),
      );
      final branchRoutes = BranchItemRoutes(
        BranchItemService(BranchItemRepository(connection), authorization),
      );
      final bulkRoutes = BulkPriceRoutes(
        BulkPriceService(BulkPriceRepository(connection), authorization),
      );
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final actor =
            int.tryParse(request.headers.value('x-test-actor') ?? '') ?? 0;
        if (bulkRoutes.matches(request)) {
          await bulkRoutes.handle(request, actorAccountId: actor);
        } else if (branchRoutes.matches(request)) {
          await branchRoutes.handle(request, actorAccountId: actor);
        } else {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
        }
      });
      client = HttpClient();
      final base = Uri(
        scheme: 'http',
        host: server.address.address,
        port: server.port,
      );

      final payload = _payload('INV-038-A', [
        _entry(
          productOne,
          usd: 1399,
          usdDiscount: 1199,
          lbp: 12000000,
          lbpDiscount: 11000000,
        ),
        _entry(
          productTwo,
          usd: 2599,
          usdDiscount: null,
          lbp: 22000000,
          lbpDiscount: 20000000,
        ),
      ]);
      final applied = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/branches/$branchOne/items/bulk-prices',
        admin.accountId,
        payload,
      );
      expect(applied.statusCode, HttpStatus.ok);
      expect(applied.body['count'], 2);
      final updated = applied.body['updated'] as List;
      expect(updated.map((row) => (row as Map)['productId']).toSet(), {
        productOne,
        productTwo,
      });
      final itemOne = updated.cast<Map>().singleWhere(
        (row) => row['productId'] == productOne,
      );
      expect(itemOne['branchId'], branchOne);
      expect(
        (itemOne['prices'] as List).firstWhere(
          (p) => p['currency'] == 'USD',
        )['originalMinor'],
        1399,
      );

      final historyOne = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items/$productOne/price-history',
        admin.accountId,
      );
      final history = historyOne.body['history'] as List;
      expect(history, hasLength(2));
      for (final entry in history) {
        expect((entry as Map)['branchId'], branchOne);
        expect(entry['productId'], productOne);
        expect(entry['changedByAccountId'], admin.accountId);
        expect(entry['changeReference'], 'INV-038-A');
        expect(DateTime.tryParse(entry['changedAt'] as String), isNotNull);
      }
      final usdHistory = history.cast<Map>().singleWhere(
        (row) => row['currency'] == 'USD',
      );
      expect(usdHistory['oldOriginalMinor'], 1299);
      expect(usdHistory['oldDiscountedMinor'], 1099);
      expect(usdHistory['newOriginalMinor'], 1399);
      expect(usdHistory['newDiscountedMinor'], 1199);
      final historyTwo = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items/$productTwo/price-history',
        admin.accountId,
      );
      expect(historyTwo.body['history'], hasLength(1));

      final otherBranch = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchTwo/items',
        admin.accountId,
      );
      final branchTwoPrices =
          ((otherBranch.body['items'] as List).single as Map)['prices'] as List;
      expect(
        branchTwoPrices.firstWhere(
          (p) => p['currency'] == 'USD',
        )['originalMinor'],
        999,
      );
      expect(
        branchTwoPrices.firstWhere(
          (p) => p['currency'] == 'LBP',
        )['originalMinor'],
        9000000,
      );

      final unchanged = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/branches/$branchOne/items/bulk-prices',
        admin.accountId,
        payload,
      );
      expect(unchanged.statusCode, HttpStatus.ok);
      final stableHistory = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items/$productOne/price-history',
        admin.accountId,
      );
      expect(
        stableHistory.body['history'],
        hasLength(2),
        reason: 'reapplying identical prices must not duplicate history',
      );

      final invalidPrice = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/branches/$branchOne/items/bulk-prices',
        admin.accountId,
        _payload('INV-INVALID', [
          _entry(
            productOne,
            usd: 1500,
            usdDiscount: null,
            lbp: 12000000,
            lbpDiscount: 12000001,
          ),
        ]),
      );
      expect(invalidPrice.statusCode, HttpStatus.badRequest);
      final duplicateIds = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/branches/$branchOne/items/bulk-prices',
        admin.accountId,
        _payload('INV-DUP', [
          _entry(
            productOne,
            usd: 1500,
            usdDiscount: null,
            lbp: 12000000,
            lbpDiscount: null,
          ),
          _entry(
            productOne,
            usd: 1600,
            usdDiscount: null,
            lbp: 13000000,
            lbpDiscount: null,
          ),
        ]),
      );
      expect(duplicateIds.statusCode, HttpStatus.badRequest);

      final invalidAfterValid = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/branches/$branchOne/items/bulk-prices',
        admin.accountId,
        _payload('INV-ROLLBACK-VALIDATION', [
          _entry(
            productOne,
            usd: 1500,
            usdDiscount: null,
            lbp: 13000000,
            lbpDiscount: null,
          ),
          _entry(
            productTwo,
            usd: 1000,
            usdDiscount: 2000,
            lbp: 10000000,
            lbpDiscount: null,
          ),
        ]),
      );
      expect(invalidAfterValid.statusCode, HttpStatus.badRequest);
      final afterInvalid = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items',
        admin.accountId,
      );
      expect(
        _price((afterInvalid.body['items'] as List), productOne, 'USD'),
        1399,
      );
      final afterInvalidHistory = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items/$productOne/price-history',
        admin.accountId,
      );
      expect(afterInvalidHistory.body['history'], hasLength(2));

      final missingSecond = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/branches/$branchTwo/items/bulk-prices',
        admin.accountId,
        _payload('INV-WRONG-BRANCH', [
          _entry(
            productOne,
            usd: 1099,
            usdDiscount: null,
            lbp: 10000000,
            lbpDiscount: null,
          ),
          _entry(
            productTwo,
            usd: 2999,
            usdDiscount: null,
            lbp: 24000000,
            lbpDiscount: null,
          ),
        ]),
      );
      expect(missingSecond.statusCode, HttpStatus.notFound);
      final branchTwoAfter = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchTwo/items',
        admin.accountId,
      );
      expect(
        _price(branchTwoAfter.body['items'] as List, productOne, 'USD'),
        999,
      );
      final branchTwoHistory = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchTwo/items/$productOne/price-history',
        admin.accountId,
      );
      expect(branchTwoHistory.body['history'], isEmpty);

      final boundaryBatch = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/branches/$branchOne/items/bulk-prices',
        admin.accountId,
        _payload('INV-BOUNDARY', [
          for (var index = 0; index < boundaryProducts.length; index++)
            _entry(
              boundaryProducts[index],
              usd: 1000 + index,
              usdDiscount: null,
              lbp: 10000000 + index,
              lbpDiscount: null,
            ),
        ]),
      );
      expect(boundaryBatch.statusCode, HttpStatus.ok);
      expect(boundaryBatch.body['count'], 100);
      final oversizedBatch = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/branches/$branchOne/items/bulk-prices',
        admin.accountId,
        _payload('INV-TOO-LARGE', [
          _entry(
            productOne,
            usd: 1399,
            usdDiscount: 1199,
            lbp: 12000000,
            lbpDiscount: 11000000,
          ),
          for (var index = 0; index < boundaryProducts.length; index++)
            _entry(
              boundaryProducts[index],
              usd: 1000 + index,
              usdDiscount: null,
              lbp: 10000000 + index,
              lbpDiscount: null,
            ),
        ]),
      );
      expect(oversizedBatch.statusCode, HttpStatus.badRequest);
      final afterOversize = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items',
        admin.accountId,
      );
      expect(
        _price(afterOversize.body['items'] as List, productOne, 'USD'),
        1399,
      );
      const maxSignedBigint = 0x7fffffffffffffff;
      final maxBoundaryBulk = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/branches/$branchOne/items/bulk-prices',
        admin.accountId,
        _payload('BIGINT-MAX', [
          _entry(
            productOne,
            usd: maxSignedBigint,
            usdDiscount: maxSignedBigint,
            lbp: maxSignedBigint,
            lbpDiscount: null,
          ),
        ]),
      );
      expect(maxBoundaryBulk.statusCode, HttpStatus.ok);
      final historyAtMax = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items/$productOne/price-history',
        admin.accountId,
      );
      final historyCountAtMax = (historyAtMax.body['history'] as List).length;
      final aboveMaxBulk = await _sendJson(
        client,
        base,
        'POST',
        '/api/admin/catalog/branches/$branchOne/items/bulk-prices',
        admin.accountId,
        '{"changeReference":"BIGINT-ABOVE-MAX","entries":[{'
            '"productId":$productOne,"prices":[{"currency":"USD",'
            '"originalMinor":9223372036854775808,"discountedMinor":null},'
            '{"currency":"LBP","originalMinor":12000000,'
            '"discountedMinor":null}]}]}',
      );
      expect(aboveMaxBulk.statusCode, HttpStatus.badRequest);
      final afterAboveMaxBulk = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items',
        admin.accountId,
      );
      expect(
        _price(afterAboveMaxBulk.body['items'] as List, productOne, 'USD'),
        maxSignedBigint,
      );
      final historyAfterAboveMax = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items/$productOne/price-history',
        admin.accountId,
      );
      expect(
        (historyAfterAboveMax.body['history'] as List),
        hasLength(historyCountAtMax),
        reason: 'out-of-range bulk input must not update prices or history',
      );

      final addDenied = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/branches/$branchOne/items/bulk-prices',
        addOnly,
        payload,
      );
      final noEditDenied = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/branches/$branchOne/items/bulk-prices',
        viewOnly,
        payload,
      );
      final noViewHistory = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items/$productOne/price-history',
        editOnly,
      );
      final noViewItems = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items',
        editOnly,
      );
      final noPermissionHistory = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items/$productOne/price-history',
        noAccess,
      );
      expect(addDenied.statusCode, HttpStatus.forbidden);
      expect(noEditDenied.statusCode, HttpStatus.forbidden);
      expect(noViewHistory.statusCode, HttpStatus.forbidden);
      expect(noViewItems.statusCode, HttpStatus.forbidden);
      expect(noPermissionHistory.statusCode, HttpStatus.forbidden);
      final viewOnlyHistory = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items/$productOne/price-history',
        viewOnly,
      );
      expect(viewOnlyHistory.statusCode, HttpStatus.ok);
      final editOnlyBulk = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/branches/$branchOne/items/bulk-prices',
        editOnly,
        _payload('INV-EDITOR', [
          _entry(
            productOne,
            usd: 1400,
            usdDiscount: null,
            lbp: 12000000,
            lbpDiscount: null,
          ),
        ]),
      );
      expect(editOnlyBulk.statusCode, HttpStatus.ok);
      final editorHistory = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items/$productOne/price-history',
        admin.accountId,
      );
      expect(
        (editorHistory.body['history'] as List).first['changeReference'],
        'INV-EDITOR',
      );
      expect(
        (editorHistory.body['history'] as List).first['changedByAccountId'],
        editOnly,
      );
    } finally {
      client?.close(force: true);
      await server?.close(force: true);
      try {
        if (schemaCreated)
          await connection.execute('DROP SCHEMA "$schema" CASCADE');
      } finally {
        await closePostgresConnection(connection);
      }
    }
  });
}

Future<void> _grant(Connection connection, int roleId, String action) async {
  final permission = await connection.execute(
    Sql.named('''
      SELECT permission_id FROM permissions
      WHERE screen_key='admin.catalog.products' AND action_key=@action
    '''),
    parameters: {'action': action},
  );
  await connection.execute(
    Sql.named('''
      INSERT INTO role_permission_grants (role_id,permission_id)
      VALUES (@roleId,@permissionId) ON CONFLICT DO NOTHING
    '''),
    parameters: {'roleId': roleId, 'permissionId': permission.single[0]},
  );
}

Future<void> _seedBranchItem(
  Connection connection,
  int branchId,
  int productId,
  int usd,
  int? usdDiscount,
  int lbp,
  int? lbpDiscount,
) async {
  await connection.execute(
    Sql.named('''
      INSERT INTO branch_items (branch_id,product_id,is_available)
      VALUES (@branchId,@productId,TRUE)
    '''),
    parameters: {'branchId': branchId, 'productId': productId},
  );
  for (final row in [
    {'currency': 'USD', 'original': usd, 'discount': usdDiscount},
    {'currency': 'LBP', 'original': lbp, 'discount': lbpDiscount},
  ]) {
    await connection.execute(
      Sql.named('''
        INSERT INTO branch_item_prices
          (branch_id,product_id,currency,original_minor,discounted_minor)
        VALUES (@branchId,@productId,@currency,@original,@discount)
      '''),
      parameters: {
        'branchId': branchId,
        'productId': productId,
        'currency': row['currency'],
        'original': row['original'],
        'discount': row['discount'],
      },
    );
  }
}

Map<String, Object?> _entry(
  int productId, {
  required int usd,
  required int? usdDiscount,
  required int lbp,
  required int? lbpDiscount,
}) => {
  'productId': productId,
  'prices': [
    {'currency': 'USD', 'originalMinor': usd, 'discountedMinor': usdDiscount},
    {'currency': 'LBP', 'originalMinor': lbp, 'discountedMinor': lbpDiscount},
  ],
};

Map<String, Object?> _payload(
  String reference,
  List<Map<String, Object?>> entries,
) => {'changeReference': reference, 'entries': entries};

int _price(List items, int productId, String currency) =>
    (((items.cast<Map>().singleWhere(
                  (item) => item['productId'] == productId,
                )['prices']
                as List)
            .cast<Map>()
            .singleWhere(
              (price) => price['currency'] == currency,
            ))['originalMinor']
        as int);

Future<_Response> _send(
  HttpClient client,
  Uri base,
  String method,
  String path,
  int actorId, [
  Map<String, Object?>? body,
]) async {
  final request = await client.openUrl(method, base.resolve(path));
  request.headers.set('x-test-actor', '$actorId');
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close();
  final text = await response.transform(utf8.decoder).join();
  return _Response(
    response.statusCode,
    text.isEmpty
        ? <String, Object?>{}
        : jsonDecode(text) as Map<String, Object?>,
  );
}

Future<_Response> _sendJson(
  HttpClient client,
  Uri base,
  String method,
  String path,
  int actorId,
  String body,
) async {
  final request = await client.openUrl(method, base.resolve(path));
  request.headers.set('x-test-actor', '$actorId');
  request.headers.contentType = ContentType.json;
  request.write(body);
  final response = await request.close();
  final text = await response.transform(utf8.decoder).join();
  return _Response(
    response.statusCode,
    text.isEmpty
        ? <String, Object?>{}
        : jsonDecode(text) as Map<String, Object?>,
  );
}

String _required(Map<String, String> environment, String name) {
  final value = environment[name]?.trim();
  if (value == null || value.isEmpty) throw FormatException('$name required.');
  return value;
}

_Settings _settings(Map<String, String> environment) => _Settings(
  _required(environment, 'PGHOST'),
  int.parse(environment['PGPORT'] ?? '5432'),
  _required(environment, 'PGDATABASE'),
  _required(environment, 'PGUSER'),
  _required(environment, 'PGPASSWORD'),
  environment['PGSSLMODE'] == 'disable' ? SslMode.disable : SslMode.require,
);

Future<Connection> _connect(_Settings settings) => openPostgresConnection(
  host: settings.host,
  port: settings.port,
  database: settings.database,
  username: settings.username,
  password: settings.password,
  sslMode: settings.sslMode,
);

final class _Settings {
  const _Settings(
    this.host,
    this.port,
    this.database,
    this.username,
    this.password,
    this.sslMode,
  );
  final String host;
  final int port;
  final String database;
  final String username;
  final String password;
  final SslMode sslMode;
}

final class _Response {
  const _Response(this.statusCode, this.body);
  final int statusCode;
  final Map<String, Object?> body;
}
