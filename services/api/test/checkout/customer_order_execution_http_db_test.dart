import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address_repository.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/delivery_orders/delivery_order_execution_service.dart';
import 'package:delivery_marketplace_api/http/delivery_orders/delivery_order_execution_routes.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test('customer execution timeline is owner scoped and append only', () async {
    final connection = await _connect(Platform.environment);
    final schema =
        't061_order_execution_${pid}_${DateTime.now().microsecondsSinceEpoch}';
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
        status: 't061-execution-active',
      );
      final otherCustomer = await accounts.createAccount(
        roleKey: 'customer',
        status: 't061-execution-active',
      );
      final employee = await accounts.createAccount(
        roleKey: 'admin',
        status: 't061-execution-active',
      );
      final addresses = CustomerAddressRepository(connection);
      final address = await addresses.createOwned(
        customerAccountId: customer.accountId,
        input: const CustomerAddressInput(
          label: 'Home',
          addressText: 'T061 fixture address',
          deliveryRegionKey: 'fixture-region',
          latitude: null,
          longitude: null,
          locationSource: CustomerAddressLocationSource.manual,
        ),
      );

      final quote = await connection.execute(
        Sql.named('''
          INSERT INTO quote_snapshots
            (customer_account_id, request_snapshot, public_snapshot,
             private_snapshot, source_versions)
          VALUES (@customerId, '{}'::jsonb, '{}'::jsonb, '{}'::jsonb,
                  '{}'::jsonb)
          RETURNING quote_id
        '''),
        parameters: {'customerId': customer.accountId},
      );
      final order = await connection.execute(
        Sql.named('''
          INSERT INTO customer_orders
            (customer_account_id, quote_id, idempotency_key, request_hash,
             settings_revision, customer_cart_version, customer_address_id,
             snapshot, payment_method, payment_currency, delivery_mode,
             delivery_timezone, status)
          VALUES (@customerId, @quoteId, 't061-order-confirm', @requestHash,
                  0, 0, @addressId, '{}'::jsonb, 'cash_on_delivery', 'USD',
                  'immediate', 'Asia/Beirut', 'confirmed')
          RETURNING order_id
        '''),
        parameters: {
          'customerId': customer.accountId,
          'quoteId': quote.single[0],
          'addressId': address.addressId,
          'requestHash': List.filled(64, 'a').join(),
        },
      );
      final orderId = order.single[0] as int;
      await connection.execute(
        Sql.named('''
          INSERT INTO customer_order_events
            (order_id, event_key, event_kind, actor_account_id, event_snapshot)
          VALUES (@orderId, 't061-confirmed', 'confirmed', @customerId,
                  jsonb_build_object('quoteId', @quoteId::bigint))
        '''),
        parameters: {
          'orderId': orderId,
          'customerId': customer.accountId,
          'quoteId': quote.single[0],
        },
      );
      final unit = await connection.execute(
        Sql.named('''
          INSERT INTO delivery_units (order_id, unit_number, status, snapshot)
          VALUES (@orderId, 1, 'available', '{}'::jsonb)
          RETURNING delivery_unit_id
        '''),
        parameters: {'orderId': orderId},
      );
      final unitId = unit.single[0] as int;

      final routes = DeliveryOrderExecutionRoutes(
        DeliveryOrderExecutionService(connection),
      );
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) {
        final token = request.headers.value(HttpHeaders.authorizationHeader);
        final claims = switch (token) {
          'Bearer fixture-owner' => SessionClaims(
            sessionId: 1,
            accountId: customer.accountId,
            deviceId: null,
            expiresAt: DateTime.utc(2030),
            principalKind: SessionPrincipalKind.customer,
          ),
          'Bearer fixture-other' => SessionClaims(
            sessionId: 2,
            accountId: otherCustomer.accountId,
            deviceId: null,
            expiresAt: DateTime.utc(2030),
            principalKind: SessionPrincipalKind.customer,
          ),
          'Bearer fixture-employee' => SessionClaims(
            sessionId: 3,
            accountId: employee.accountId,
            deviceId: null,
            expiresAt: DateTime.utc(2030),
            principalKind: SessionPrincipalKind.employee,
          ),
          _ => null,
        };
        if (claims == null) {
          request.response.statusCode = HttpStatus.unauthorized;
          unawaited(request.response.close());
        } else {
          unawaited(routes.handle(request, claims: claims));
        }
      });
      client = HttpClient();
      final base = Uri(
        scheme: 'http',
        host: server.address.address,
        port: server.port,
      );

      final ownExecution = await _get(
        client,
        base,
        '/api/customer/orders/$orderId/execution',
        token: 'fixture-owner',
      );
      expect(ownExecution.statusCode, HttpStatus.ok);
      final execution = ownExecution.body['execution'] as Map<String, dynamic>;
      expect(execution.keys.toSet(), {
        'orderId',
        'orderStatus',
        'deliveryUnits',
        'events',
      });
      expect(execution['orderId'], orderId);
      expect(execution['orderStatus'], 'confirmed');
      final units = execution['deliveryUnits'] as List<dynamic>;
      expect(units, hasLength(1));
      final unitView = units.single as Map<String, dynamic>;
      expect(unitView['deliveryUnitId'], unitId);
      expect(unitView['unitNumber'], 1);
      expect(unitView['status'], 'available');
      expect(unitView['createdAtUtc'], isA<String>());
      final events = execution['events'] as List<dynamic>;
      expect(events, hasLength(2));
      expect(
        events.map((event) => (event as Map<String, dynamic>)['eventKind']),
        ['confirmed', 'unit_available'],
      );
      expect(events.first, contains('occurredAtUtc'));
      expect(events.last, containsPair('deliveryUnitId', unitId));
      expect(events.last, contains('occurredAtUtc'));
      expect(execution.keys, isNot(contains('storeId')));
      expect(execution.keys, isNot(contains('courierAccountId')));

      final otherOwner = await _get(
        client,
        base,
        '/api/customer/orders/$orderId/execution',
        token: 'fixture-other',
      );
      expect(otherOwner.statusCode, HttpStatus.notFound);
      final employeeRead = await _get(
        client,
        base,
        '/api/customer/orders/$orderId/execution',
        token: 'fixture-employee',
      );
      expect(employeeRead.statusCode, HttpStatus.unauthorized);
      final extraQuery = await _get(
        client,
        base,
        '/api/customer/orders/$orderId/execution?debug=true',
        token: 'fixture-owner',
      );
      expect(extraQuery.statusCode, HttpStatus.badRequest);

      await expectLater(
        connection.execute(
          Sql.named('''
            UPDATE customer_order_events
            SET event_snapshot='{}'::jsonb
            WHERE order_id=@orderId AND event_kind='confirmed'
          '''),
          parameters: {'orderId': orderId},
        ),
        throwsA(isA<ServerException>()),
      );
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );
      final eventCount = await connection.execute(
        Sql.named('''
          SELECT count(*) FROM customer_order_events WHERE order_id=@orderId
        '''),
        parameters: {'orderId': orderId},
      );
      expect(
        eventCount.single[0],
        2,
        reason: 'reapplying migrations is a no-op',
      );
    } finally {
      client?.close(force: true);
      await server?.close(force: true);
      if (schemaCreated) {
        await connection.execute('DROP SCHEMA "$schema" CASCADE');
      }
      await connection.close();
    }
  });
}

Future<_Response> _get(
  HttpClient client,
  Uri base,
  String path, {
  required String token,
}) async {
  final request = await client.getUrl(base.resolve(path));
  request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  final response = await request.close();
  final text = await utf8.decoder.bind(response).join();
  return _Response(
    response.statusCode,
    jsonDecode(text) as Map<String, dynamic>,
  );
}

Future<Connection> _connect(Map<String, String> environment) async {
  final values = <String, String>{};
  for (final key in ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD']) {
    final value = environment[key]?.trim();
    if (value == null || value.isEmpty) throw FormatException('Missing $key.');
    values[key] = value;
  }
  return openPostgresConnection(
    host: values['PGHOST']!,
    port: int.parse(environment['PGPORT'] ?? '5432'),
    database: values['PGDATABASE']!,
    username: values['PGUSER']!,
    password: values['PGPASSWORD']!,
    sslMode: environment['PGSSLMODE'] == 'disable'
        ? SslMode.disable
        : SslMode.require,
  );
}

final class _Response {
  const _Response(this.statusCode, this.body);

  final int statusCode;
  final Map<String, dynamic> body;
}
