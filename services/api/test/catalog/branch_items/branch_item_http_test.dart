import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/catalog/branch_items/branch_item_repository.dart';
import 'package:delivery_marketplace_api/catalog/branch_items/branch_item_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/catalog/branch_item_routes.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test('PostgreSQL-backed HTTP keeps branch prices distinct and records each changed currency atomically', () async {
    final settings = _settings(Platform.environment);
    final connection = await _connect(settings);
    HttpServer? server;
    HttpClient? client;
    final schema =
        't037_branch_items_${pid}_${DateTime.now().microsecondsSinceEpoch}';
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
      final limitedRole = await connection.execute(
        Sql.named('''
          INSERT INTO roles (role_key, display_name, is_system_role, is_staff_role)
          VALUES (@key, 'T037 limited', FALSE, TRUE) RETURNING role_id
        '''),
        parameters: {'key': 't037.limited.$pid'},
      );
      final admin = await AccountRepository(connection)
          .createAccount(roleKey: 'admin', status: 'test-staff-active');
      final limited = await connection.execute(
        Sql.named(
          'INSERT INTO accounts (role_id, status) VALUES (@roleId, @status) RETURNING account_id',
        ),
        parameters: {
          'roleId': limitedRole.single[0],
          'status': 'test-staff-active',
        },
      );
      for (final action in ['view', 'add', 'edit', 'delete']) {
        final permission = await connection.execute(
          Sql.named('''
            SELECT permission_id FROM permissions
            WHERE screen_key='admin.catalog.products' AND action_key=@action
          '''),
          parameters: {'action': action},
        );
        await connection.execute(
          Sql.named('''
            INSERT INTO role_permission_grants (role_id, permission_id)
            VALUES (@roleId, @permissionId) ON CONFLICT DO NOTHING
          '''),
          parameters: {
            'roleId': adminRole.single[0],
            'permissionId': permission.single[0],
          },
        );
      }
      final store = await connection.execute(
        "INSERT INTO stores (name_en, name_ar, status) VALUES ('T037 test', 'اختبار T037', 'open') RETURNING store_id",
      );
      Future<int> createBranch(String suffix) async {
        final row = await connection.execute(
          Sql.named('''
            INSERT INTO store_branches
              (store_id,address,latitude,longitude,phone,opening_hours,delivery_zone)
            VALUES (@storeId,@address,33.9,35.5,@phone,'08:00-20:00','zone')
            RETURNING branch_id
          '''),
          parameters: {
            'storeId': store.single[0],
            'address': 'Test branch $suffix',
            'phone': '+961700000$suffix',
          },
        );
        return row.single[0] as int;
      }

      Future<int> createProduct(String suffix) async {
        final category = await connection.execute(
          Sql.named(
            "INSERT INTO catalog_categories (name_ar,name_en) VALUES (@ar,@en) RETURNING category_id",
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
            'barcode': 'T037-$suffix',
            'code': 'T037-CODE-$suffix',
            'categoryId': category.single[0],
          },
        );
        return row.single[0] as int;
      }

      final branchOne = await createBranch('one');
      final branchTwo = await createBranch('two');
      final productId = await createProduct('one');
      final substituteId = await createProduct('substitute');
      final routes = BranchItemRoutes(
        BranchItemService(
          BranchItemRepository(connection),
          AuthorizationService(AuthorizationRepository(connection)),
        ),
      );
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        if (!routes.matches(request)) {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
          return;
        }
        final actorId =
            int.tryParse(request.headers.value('x-test-actor') ?? '') ?? 0;
        await routes.handle(request, actorAccountId: actorId);
      });
      client = HttpClient();
      final base = Uri(
        scheme: 'http',
        host: server.address.address,
        port: server.port,
      );
      final pricesOne = [
        {'currency': 'USD', 'originalMinor': 1299, 'discountedMinor': 1099},
        {'currency': 'LBP', 'originalMinor': 11000000, 'discountedMinor': null},
      ];
      final pricesTwo = [
        {'currency': 'USD', 'originalMinor': 2499, 'discountedMinor': 1999},
        {
          'currency': 'LBP',
          'originalMinor': 22000000,
          'discountedMinor': 20000000,
        },
      ];
      final createdOne = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/branches/$branchOne/items',
        admin.accountId,
        {
          'productId': productId,
          'availability': 'available',
          'substituteProductId': substituteId,
          'prices': pricesOne,
        },
      );
      expect(createdOne.statusCode, HttpStatus.created);
      expect(
        (createdOne.body['item'] as Map)['substituteProductId'],
        substituteId,
      );
      final createdTwo = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/branches/$branchTwo/items',
        admin.accountId,
        {
          'productId': productId,
          'availability': 'unavailable',
          'substituteProductId': null,
          'prices': pricesTwo,
        },
      );
      expect(createdTwo.statusCode, HttpStatus.created);

      final listOne = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items',
        admin.accountId,
      );
      final listTwo = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchTwo/items',
        admin.accountId,
      );
      final itemOne = (listOne.body['items'] as List).single as Map;
      final itemTwo = (listTwo.body['items'] as List).single as Map;
      expect((itemOne['prices'] as List).first['originalMinor'], 1299);
      expect((itemTwo['prices'] as List).first['originalMinor'], 2499);
      expect(itemOne['availability'], 'available');
      expect(itemTwo['availability'], 'unavailable');

      final changedPrices = [
        {'currency': 'USD', 'originalMinor': 1399, 'discountedMinor': 1199},
        {'currency': 'LBP', 'originalMinor': 11000000, 'discountedMinor': null},
      ];
      final updated = await _send(
        client,
        base,
        'PUT',
        '/api/admin/catalog/branches/$branchOne/items/$productId',
        admin.accountId,
        {
          'availability': 'unavailable',
          'substituteProductId': substituteId,
          'prices': changedPrices,
        },
      );
      expect(updated.statusCode, HttpStatus.ok);
      expect((updated.body['item'] as Map)['availability'], 'unavailable');
      final history = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items/$productId/price-history',
        admin.accountId,
      );
      final changedRows = (history.body['history'] as List)
          .where((row) => (row as Map)['oldOriginalMinor'] != null)
          .toList();
      expect(
        changedRows,
        hasLength(1),
        reason: 'unchanged LBP price must not get a history row',
      );
      expect((changedRows.single as Map)['currency'], 'USD');
      expect((changedRows.single as Map)['oldOriginalMinor'], 1299);
      expect((changedRows.single as Map)['oldDiscountedMinor'], 1099);
      expect((changedRows.single as Map)['newOriginalMinor'], 1399);
      expect((changedRows.single as Map)['newDiscountedMinor'], 1199);

      await connection.execute('''
        CREATE FUNCTION t037_reject_lbp_history() RETURNS trigger AS \$\$
        BEGIN
          IF NEW.currency = 'LBP' AND NEW.new_original_minor = 12000000 THEN
            RAISE EXCEPTION 'injected test failure';
          END IF;
          RETURN NEW;
        END;
        \$\$ LANGUAGE plpgsql
      ''');
      await connection.execute('''
        CREATE TRIGGER t037_reject_lbp_history
        BEFORE INSERT ON branch_item_price_history
        FOR EACH ROW EXECUTE FUNCTION t037_reject_lbp_history()
      ''');
      final rolledBack = await _send(
        client,
        base,
        'PUT',
        '/api/admin/catalog/branches/$branchOne/items/$productId',
        admin.accountId,
        {
          'availability': 'available',
          'substituteProductId': null,
          'prices': [
            {'currency': 'USD', 'originalMinor': 1499, 'discountedMinor': 1299},
            {
              'currency': 'LBP',
              'originalMinor': 12000000,
              'discountedMinor': null,
            },
          ],
        },
      );
      expect(rolledBack.statusCode, HttpStatus.internalServerError);
      final afterRollback = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items',
        admin.accountId,
      );
      final unchanged = ((afterRollback.body['items'] as List).single as Map);
      expect(unchanged['availability'], 'unavailable');
      final unchangedPrices = unchanged['prices'] as List;
      expect(
        unchangedPrices
            .where((row) => (row as Map)['currency'] == 'USD')
            .single['originalMinor'],
        1399,
      );
      expect(
        unchangedPrices
            .where((row) => (row as Map)['currency'] == 'LBP')
            .single['originalMinor'],
        11000000,
      );
      final historyAfterRollback = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items/$productId/price-history',
        admin.accountId,
      );
      expect(
        (historyAfterRollback.body['history'] as List).where(
          (row) => (row as Map)['oldOriginalMinor'] != null,
        ),
        hasLength(1),
        reason: 'USD update and history must roll back when the later LBP history write fails',
      );
      await connection.execute(
        'DROP TRIGGER t037_reject_lbp_history ON branch_item_price_history',
      );
      await connection.execute('DROP FUNCTION t037_reject_lbp_history()');

      final rejectedMoney = await _send(
        client,
        base,
        'PUT',
        '/api/admin/catalog/branches/$branchOne/items/$productId',
        admin.accountId,
        {
          'availability': 'available',
          'substituteProductId': null,
          'prices': [
            {'currency': 'USD', 'originalMinor': 1000, 'discountedMinor': 1001},
            {
              'currency': 'LBP',
              'originalMinor': 1000000,
              'discountedMinor': null,
            },
          ],
        },
      );
      expect(rejectedMoney.statusCode, HttpStatus.badRequest);
      const maxSignedBigint = 0x7fffffffffffffff;
      final maxMoney = await _send(
        client,
        base,
        'PUT',
        '/api/admin/catalog/branches/$branchOne/items/$productId',
        admin.accountId,
        {
          'availability': 'unavailable',
          'substituteProductId': null,
          'prices': [
            {
              'currency': 'USD',
              'originalMinor': maxSignedBigint,
              'discountedMinor': maxSignedBigint,
            },
            {
              'currency': 'LBP',
              'originalMinor': maxSignedBigint,
              'discountedMinor': null,
            },
          ],
        },
      );
      expect(maxMoney.statusCode, HttpStatus.ok);
      final maxHistory = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items/$productId/price-history',
        admin.accountId,
      );
      final historyCountAtMax = (maxHistory.body['history'] as List)
          .where((row) => (row as Map)['oldOriginalMinor'] != null)
          .length;
      final aboveMaxMoney = await _sendJson(
        client,
        base,
        'PUT',
        '/api/admin/catalog/branches/$branchOne/items/$productId',
        admin.accountId,
        '{"availability":"available","substituteProductId":null,'
            '"prices":[{"currency":"USD",'
            '"originalMinor":9223372036854775808,"discountedMinor":null},'
            '{"currency":"LBP","originalMinor":11000000,'
            '"discountedMinor":null}]}',
      );
      expect(aboveMaxMoney.statusCode, HttpStatus.badRequest);
      final afterAboveMax = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items',
        admin.accountId,
      );
      final maxItem = (afterAboveMax.body['items'] as List).single as Map;
      expect(maxItem['availability'], 'unavailable');
      final maxUsd = (maxItem['prices'] as List).cast<Map>().singleWhere(
        (row) => row['currency'] == 'USD',
      );
      expect(maxUsd['originalMinor'], maxSignedBigint);
      expect(maxUsd['discountedMinor'], maxSignedBigint);
      final historyAfterAboveMax = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchOne/items/$productId/price-history',
        admin.accountId,
      );
      expect(
        (historyAfterAboveMax.body['history'] as List)
            .where((row) => (row as Map)['oldOriginalMinor'] != null)
            .length,
        historyCountAtMax,
        reason: 'out-of-range input must leave prices and history unchanged',
      );
      final selfSubstitute = await _send(
        client,
        base,
        'PUT',
        '/api/admin/catalog/branches/$branchOne/items/$productId',
        admin.accountId,
        {
          'availability': 'available',
          'substituteProductId': productId,
          'prices': changedPrices,
        },
      );
      expect(selfSubstitute.statusCode, HttpStatus.badRequest);
      final duplicate = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/branches/$branchOne/items',
        admin.accountId,
        {
          'productId': productId,
          'availability': 'available',
          'substituteProductId': null,
          'prices': pricesOne,
        },
      );
      expect(duplicate.statusCode, HttpStatus.conflict);
      final missing = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/999999/items',
        admin.accountId,
      );
      expect(missing.statusCode, HttpStatus.notFound);

      final deniedHeaders = limited.single[0] as int;
      final deniedCases = [
        await _send(
          client,
          base,
          'GET',
          '/api/admin/catalog/branches/$branchOne/items',
          deniedHeaders,
        ),
        await _send(
          client,
          base,
          'POST',
          '/api/admin/catalog/branches/$branchOne/items',
          deniedHeaders,
          {
            'productId': substituteId,
            'availability': 'available',
            'substituteProductId': null,
            'prices': pricesOne,
          },
        ),
        await _send(
          client,
          base,
          'PUT',
          '/api/admin/catalog/branches/$branchOne/items/$productId',
          deniedHeaders,
          {
            'availability': 'available',
            'substituteProductId': null,
            'prices': changedPrices,
          },
        ),
        await _send(
          client,
          base,
          'DELETE',
          '/api/admin/catalog/branches/$branchOne/items/$productId',
          deniedHeaders,
        ),
        await _send(
          client,
          base,
          'GET',
          '/api/admin/catalog/branches/$branchOne/items/$productId/price-history',
          deniedHeaders,
        ),
      ];
      expect(
        deniedCases.map((result) => result.statusCode),
        everyElement(HttpStatus.forbidden),
      );

      final deleted = await _send(
        client,
        base,
        'DELETE',
        '/api/admin/catalog/branches/$branchOne/items/$productId',
        admin.accountId,
      );
      expect(deleted.statusCode, HttpStatus.ok);
      final branchTwoStillExists = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/branches/$branchTwo/items',
        admin.accountId,
      );
      expect((branchTwoStillExists.body['items'] as List), hasLength(1));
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
