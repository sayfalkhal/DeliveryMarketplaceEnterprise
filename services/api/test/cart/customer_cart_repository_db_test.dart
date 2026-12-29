import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/cart/customer_cart.dart';
import 'package:delivery_marketplace_api/cart/customer_cart_repository.dart';
import 'package:delivery_marketplace_api/cart/customer_cart_service.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/cart/customer_cart_routes.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test(
    'cart ownership, multi-store lines, prices, notes, and version conflicts',
    () async {
      final connection = await _connect(Platform.environment);
      final schema =
          't055_customer_cart_${pid}_${DateTime.now().microsecondsSinceEpoch}';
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
        final owner = await accounts.createAccount(
          roleKey: 'customer',
          status: 't055-customer-active',
        );
        final other = await accounts.createAccount(
          roleKey: 'customer',
          status: 't055-customer-active',
        );
        final stores = <int>[];
        final branches = <int>[];
        for (var index = 0; index < 2; index++) {
          final storeRows = await connection.execute(
            Sql.named('''INSERT INTO stores(name_ar,name_en,status,is_visible)
            VALUES (@ar,@en,'open',TRUE) RETURNING store_id'''),
            parameters: {'ar': 'متجر $index', 'en': 'Store $index'},
          );
          final storeId = storeRows.single[0] as int;
          stores.add(storeId);
          final branchRows = await connection.execute(
            Sql.named('''INSERT INTO store_branches
            (store_id,address,latitude,longitude,phone,opening_hours,delivery_zone,is_visible)
            VALUES (@storeId,'Fixture address',33.9,35.5,'+15550000000','always','t055-zone',TRUE)
            RETURNING branch_id'''),
            parameters: {'storeId': storeId},
          );
          branches.add(branchRows.single[0] as int);
        }
        final category = await connection.execute(
          Sql.named('''INSERT INTO catalog_categories(name_ar,name_en)
          VALUES ('فئة','Category') RETURNING category_id'''),
        );
        final product = await connection.execute(
          Sql.named('''INSERT INTO catalog_products
          (name_ar,name_en,barcode,internal_code,category_id,is_visible)
          VALUES ('صنف','Product','fixture-t055-barcode','fixture-t055-code',@categoryId,TRUE)
          RETURNING product_id'''),
          parameters: {'categoryId': category.single[0]},
        );
        final productId = product.single[0] as int;
        for (var index = 0; index < 2; index++) {
          await connection.execute(
            Sql.named(
              '''INSERT INTO branch_items(branch_id,product_id,is_available)
            VALUES (@branchId,@productId,TRUE)''',
            ),
            parameters: {'branchId': branches[index], 'productId': productId},
          );
          await connection.execute(
            Sql.named('''INSERT INTO branch_item_prices
            (branch_id,product_id,currency,original_minor)
            VALUES (@branchId,@productId,'USD',@minor)'''),
            parameters: {
              'branchId': branches[index],
              'productId': productId,
              'minor': 1200 + index,
            },
          );
          await connection.execute(
            Sql.named('''INSERT INTO branch_item_prices
            (branch_id,product_id,currency,original_minor)
            VALUES (@branchId,@productId,'LBP',@minor)'''),
            parameters: {
              'branchId': branches[index],
              'productId': productId,
              'minor': 1500000 + index,
            },
          );
        }

        final repository = CustomerCartRepository(connection);
        final empty = await repository.read(owner.accountId);
        expect(empty.version, 0);
        expect(empty.lines, isEmpty);
        final first = await repository.add(
          customerAccountId: owner.accountId,
          expectedVersion: empty.version,
          input: CustomerCartLineInput(
            storeId: stores[0],
            branchId: branches[0],
            productId: productId,
            quantity: 2,
            customerNote: 'no onions',
          ),
        );
        expect(first.version, 1);
        expect(first.lines.single.prices, hasLength(2));
        expect(
          first.lines.single.prices
              .firstWhere((price) => price.currency == 'USD')
              .originalUnitPriceMinor,
          '1200',
        );
        expect(first.lines.single.customerNote, 'no onions');
        final second = await repository.add(
          customerAccountId: owner.accountId,
          expectedVersion: first.version,
          input: CustomerCartLineInput(
            storeId: stores[1],
            branchId: branches[1],
            productId: productId,
            quantity: 1,
            customerNote: 'separate note',
          ),
        );
        expect(second.lines, hasLength(2));
        expect(
          second.lines.map((line) => line.storeId).toSet(),
          stores.toSet(),
        );
        expect(second.lines.map((line) => line.customerNote).toSet(), {
          'no onions',
          'separate note',
        });
        final updated = await repository.update(
          customerAccountId: owner.accountId,
          expectedVersion: second.version,
          cartLineId: second.lines.first.cartLineId,
          quantity: 4,
          customerNote: 'updated note',
        );
        expect(updated.version, second.version + 1);
        await expectLater(
          repository.remove(
            customerAccountId: owner.accountId,
            expectedVersion: second.version,
            cartLineId: second.lines.first.cartLineId,
          ),
          throwsA(isA<CustomerCartConflictException>()),
        );
        expect((await repository.read(other.accountId)).lines, isEmpty);
        await connection.execute(
          Sql.named('''UPDATE branch_items SET is_available=FALSE
          WHERE branch_id=@branchId AND product_id=@productId'''),
          parameters: {'branchId': branches[0], 'productId': productId},
        );
        final repriced = await repository.read(owner.accountId);
        expect(repriced.lines.first.available, isFalse);
        await expectLater(
          repository.update(
            customerAccountId: owner.accountId,
            expectedVersion: repriced.version,
            cartLineId: repriced.lines.first.cartLineId,
            quantity: repriced.lines.first.quantity + 1,
            customerNote: repriced.lines.first.customerNote,
          ),
          throwsA(isA<CustomerCartItemUnavailableException>()),
        );
        final routes = CustomerCartRoutes(CustomerCartService(repository));
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) {
          final employee =
              request.headers.value(HttpHeaders.authorizationHeader) ==
              'Bearer fixture-employee';
          unawaited(
            routes.handle(
              request,
              claims: SessionClaims(
                sessionId: 1,
                accountId: employee ? other.accountId : owner.accountId,
                deviceId: null,
                expiresAt: DateTime.utc(2030),
                principalKind: employee
                    ? SessionPrincipalKind.employee
                    : SessionPrincipalKind.customer,
              ),
            ),
          );
        });
        client = HttpClient();
        final cartResponse = await _send(
          client,
          server.port,
          'GET',
          '/api/customer/cart',
        );
        expect(cartResponse.statusCode, HttpStatus.ok);
        expect(cartResponse.body['version'], updated.version);
        final employeeResponse = await _send(
          client,
          server.port,
          'GET',
          '/api/customer/cart',
          token: 'fixture-employee',
        );
        expect(employeeResponse.statusCode, HttpStatus.unauthorized);
        final conflictResponse = await _send(
          client,
          server.port,
          'PATCH',
          '/api/customer/cart/lines/${updated.lines.first.cartLineId}',
          body: {'expectedVersion': 0, 'quantity': 1, 'customerNote': ''},
        );
        expect(conflictResponse.statusCode, HttpStatus.conflict);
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

Future<_HttpResult> _send(
  HttpClient client,
  int port,
  String method,
  String path, {
  String? token = 'fixture-customer',
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(
    method,
    Uri.parse('http://127.0.0.1:$port$path'),
  );
  if (token != null) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  }
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close();
  final text = await utf8.decoder.bind(response).join();
  return _HttpResult(
    response.statusCode,
    jsonDecode(text) as Map<String, dynamic>,
  );
}

final class _HttpResult {
  const _HttpResult(this.statusCode, this.body);
  final int statusCode;
  final Map<String, dynamic> body;
}

Future<Connection> _connect(Map<String, String> environment) async {
  final values = <String, String>{};
  for (final key in ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD']) {
    final value = environment[key]?.trim();
    if (value == null || value.isEmpty) throw FormatException('Missing $key.');
    values[key] = value;
  }
  final sslMode = switch (environment['PGSSLMODE']) {
    null || 'require' => SslMode.require,
    'disable' => SslMode.disable,
    'verify-full' => SslMode.verifyFull,
    _ => throw const FormatException('Unsupported PGSSLMODE.'),
  };
  return openPostgresConnection(
    host: values['PGHOST']!,
    port: int.tryParse(environment['PGPORT'] ?? '5432') ?? 5432,
    database: values['PGDATABASE']!,
    username: values['PGUSER']!,
    password: values['PGPASSWORD']!,
    sslMode: sslMode,
    sslRootCertFile: sslMode == SslMode.verifyFull
        ? environment['PGSSLROOTCERT_FILE']
        : null,
  );
}
