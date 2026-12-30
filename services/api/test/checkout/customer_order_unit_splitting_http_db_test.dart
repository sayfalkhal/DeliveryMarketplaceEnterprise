import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address_repository.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/delivery_orders/delivery_order_execution_service.dart';
import 'package:delivery_marketplace_api/delivery_orders/delivery_unit_split_service.dart';
import 'package:delivery_marketplace_api/http/delivery_orders/delivery_order_execution_routes.dart';
import 'package:delivery_marketplace_api/http/delivery_orders/delivery_unit_split_routes.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test(
    '0038 backfills exact line allocations and keeps split history immutable',
    () async {
      final connection = await _connect(Platform.environment);
      final schema =
          't062_split_${pid}_${DateTime.now().microsecondsSinceEpoch}';
      final partialMigrations = await Directory.systemTemp.createTemp(
        't062-migrations-',
      );
      var schemaCreated = false;
      try {
        await connection.execute('CREATE SCHEMA "$schema"');
        schemaCreated = true;
        await connection.execute('SET search_path TO "$schema"');

        final migrationsDirectory = Directory('lib/database/migrations');
        await for (final entity in migrationsDirectory.list()) {
          if (entity is! File ||
              entity.uri.pathSegments.last.startsWith('0038_')) {
            continue;
          }
          await entity.copy(
            '${partialMigrations.path}/${entity.uri.pathSegments.last}',
          );
        }
        await applyMigrations(
          connection: connection,
          migrationsDirectory: partialMigrations,
        );
        final fixture = await _seedPreSplitOrder(connection);

        await applyMigrations(
          connection: connection,
          migrationsDirectory: migrationsDirectory,
        );

        final settings = await connection.execute('''
        SELECT revision, enabled, updated_by_account_id
        FROM delivery_unit_split_settings WHERE settings_id=1
      ''');
        expect(settings.single.toList(), [0, false, null]);
        final scopes = await connection.execute(
          Sql.named('''
            SELECT resource_key, record_key
            FROM account_resource_scopes WHERE account_id=@accountId
            ORDER BY resource_key, record_key
          '''),
          parameters: {'accountId': fixture.adminId},
        );
        final scopedResources = scopes.map((row) => row.toList()).toList();
        expect(
          scopedResources.any(
            (row) =>
                row[0] == 'delivery.unit.split.settings' && row[1] == 'global',
          ),
          isTrue,
        );
        expect(
          scopedResources.any(
            (row) =>
                row[0] == 'delivery.order.split' &&
                row[1] == fixture.orderId.toString(),
          ),
          isFalse,
        );

        final allocated = await connection.execute(
          Sql.named('''
          SELECT source_line_key, quantity
          FROM delivery_unit_lines WHERE delivery_unit_id=@unitId
          ORDER BY source_line_key
        '''),
          parameters: {'unitId': fixture.unitId},
        );
        expect(allocated.map((row) => row.toList()).toList(), [
          ['catalog:41', 3],
          ['catalog:42', 2],
          ['custom:91', 4],
        ]);

        await expectLater(
          connection.execute(
            Sql.named('''
            UPDATE delivery_unit_lines SET quantity=4
            WHERE delivery_unit_id=@unitId AND source_line_key='catalog:41'
          '''),
            parameters: {'unitId': fixture.unitId},
          ),
          throwsA(isA<ServerException>()),
        );
        await expectLater(
          connection.execute(
            Sql.named('''
            DELETE FROM delivery_unit_lines
            WHERE delivery_unit_id=@unitId AND source_line_key='catalog:41'
          '''),
            parameters: {'unitId': fixture.unitId},
          ),
          throwsA(isA<ServerException>()),
        );

        await connection.execute(
          Sql.named('''
          INSERT INTO delivery_unit_split_operations
            (order_id, source_delivery_unit_id, actor_account_id,
             idempotency_key, request_hash, split_reference, result_snapshot)
          VALUES (@orderId, @unitId, @actorId, 't062-fixture-operation',
                  @hash, 't062-fixture-reference', '{}'::jsonb)
        '''),
          parameters: {
            'orderId': fixture.orderId,
            'unitId': fixture.unitId,
            'actorId': fixture.customerId,
            'hash': List.filled(64, 'a').join(),
          },
        );
        await expectLater(
          connection.execute(
            Sql.named('''
            UPDATE delivery_unit_split_operations SET split_reference='changed'
            WHERE order_id=@orderId
          '''),
            parameters: {'orderId': fixture.orderId},
          ),
          throwsA(isA<ServerException>()),
        );

        await applyMigrations(
          connection: connection,
          migrationsDirectory: migrationsDirectory,
        );
        final counts = await connection.execute(
          Sql.named('''
          SELECT count(*) FROM delivery_unit_lines WHERE delivery_unit_id=@unitId
        '''),
          parameters: {'unitId': fixture.unitId},
        );
        expect(counts.single[0], 3);

        final migrationVersion = await connection.execute('''
        SELECT count(*) FROM schema_migrations
        WHERE version='0038_t062_manual_delivery_unit_splitting.sql'
      ''');
        expect(migrationVersion.single[0], 1);
      } finally {
        if (schemaCreated) {
          await connection.execute('DROP SCHEMA "$schema" CASCADE');
        }
        await connection.close();
        await partialMigrations.delete(recursive: true);
      }
    },
  );

  test(
    'HTTP split is scoped, explicit, idempotent, and visible to the owner',
    () async {
      final connection = await _connect(Platform.environment);
      final schema =
          't062_http_${pid}_${DateTime.now().microsecondsSinceEpoch}';
      final partialMigrations = await Directory.systemTemp.createTemp(
        't062-http-migrations-',
      );
      var schemaCreated = false;
      HttpServer? server;
      HttpClient? client;
      try {
        await connection.execute('CREATE SCHEMA "$schema"');
        schemaCreated = true;
        await connection.execute('SET search_path TO "$schema"');
        final migrationsDirectory = Directory('lib/database/migrations');
        await for (final entity in migrationsDirectory.list()) {
          if (entity is! File ||
              entity.uri.pathSegments.last.startsWith('0038_')) {
            continue;
          }
          await entity.copy(
            '${partialMigrations.path}/${entity.uri.pathSegments.last}',
          );
        }
        await applyMigrations(
          connection: connection,
          migrationsDirectory: partialMigrations,
        );
        final fixture = await _seedPreSplitOrder(connection);
        final previouslyOfferedFixture = await _seedPreSplitOrder(connection);
        await applyMigrations(
          connection: connection,
          migrationsDirectory: migrationsDirectory,
        );
        final unscopedAdmin = await AccountRepository(connection)
            .createAccount(roleKey: 'super_admin', status: 'active');

        final splitRoutes = DeliveryUnitSplitRoutes(
          DeliveryUnitSplitService(connection: connection),
        );
        final executionRoutes = DeliveryOrderExecutionRoutes(
          DeliveryOrderExecutionService(connection),
        );
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          final token = request.headers.value(HttpHeaders.authorizationHeader);
          final accountId = switch (token) {
            'Bearer fixture-admin' => fixture.adminId,
            'Bearer fixture-rejected-admin' => previouslyOfferedFixture.adminId,
            'Bearer fixture-unscoped-admin' => unscopedAdmin.accountId,
            _ => null,
          };
          if (splitRoutes.matches(request)) {
            if (accountId == null) {
              request.response.statusCode = HttpStatus.unauthorized;
              await request.response.close();
              return;
            }
            await splitRoutes.handle(request, actorAccountId: accountId);
            return;
          }
          if (executionRoutes.matches(request)) {
            final claims = switch (token) {
              'Bearer fixture-owner' => SessionClaims(
                sessionId: 11,
                accountId: fixture.customerId,
                deviceId: null,
                expiresAt: DateTime.utc(2030),
                principalKind: SessionPrincipalKind.customer,
              ),
              'Bearer fixture-other-owner' => SessionClaims(
                sessionId: 12,
                accountId: fixture.otherCustomerId,
                deviceId: null,
                expiresAt: DateTime.utc(2030),
                principalKind: SessionPrincipalKind.customer,
              ),
              _ => null,
            };
            if (claims == null) {
              request.response.statusCode = HttpStatus.unauthorized;
              await request.response.close();
            } else {
              await executionRoutes.handle(request, claims: claims);
            }
            return;
          }
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
        });
        client = HttpClient();
        final base = Uri(
          scheme: 'http',
          host: server.address.address,
          port: server.port,
        );

        final defaultSettings = await _send(
          client,
          base,
          'GET',
          DeliveryUnitSplitRoutes.settingsPath,
          token: 'fixture-admin',
        );
        expect(defaultSettings.statusCode, HttpStatus.ok);
        expect(defaultSettings.body['settings'], {
          'enabled': false,
          'revision': 0,
        });
        final noGlobalScope = await _send(
          client,
          base,
          'GET',
          DeliveryUnitSplitRoutes.settingsPath,
          token: 'fixture-unscoped-admin',
        );
        expect(noGlobalScope.statusCode, HttpStatus.forbidden);

        final orderScopeMissing = await _send(
          client,
          base,
          'GET',
          '/api/admin/orders/${fixture.orderId}/split-preview',
          token: 'fixture-admin',
        );
        expect(orderScopeMissing.statusCode, HttpStatus.forbidden);
        await _grantOrderScope(connection, fixture.adminId, fixture.orderId);
        await _grantOrderScope(
          connection,
          previouslyOfferedFixture.adminId,
          previouslyOfferedFixture.orderId,
        );
        final courier = await AccountRepository(connection)
            .createAccount(roleKey: 'delivery', status: 'active');
        final transitionService = DeliveryOrderExecutionService(connection);
        final offered = await transitionService.transition(
          context: TrustedDeliveryOrderExecutionContext(
            actorAccountId: previouslyOfferedFixture.adminId,
            actorKind: DeliveryOrderExecutionActorKind.assignmentService,
            orderId: previouslyOfferedFixture.orderId,
            deliveryUnitId: previouslyOfferedFixture.unitId,
            authorizationReference: 't062-assignment-scope',
          ),
          command: DeliveryUnitTransitionCommand(
            orderId: previouslyOfferedFixture.orderId,
            deliveryUnitId: previouslyOfferedFixture.unitId,
            expectedOrderVersion: 0,
            expectedUnitVersion: 0,
            expectedOrderStatus: 'confirmed',
            expectedUnitStatus: 'available',
            operation: DeliveryUnitTransitionOperation.offer,
            idempotencyKey: 't062-prior-offer',
            operationReference: 't062-prior-offer-reference',
            targetAccountId: courier.accountId,
            offerExpiresAtUtc: DateTime.now().toUtc().add(
              const Duration(minutes: 5),
            ),
          ),
        );
        final rejected = await transitionService.transition(
          context: TrustedDeliveryOrderExecutionContext(
            actorAccountId: courier.accountId,
            actorKind: DeliveryOrderExecutionActorKind.courier,
            orderId: previouslyOfferedFixture.orderId,
            deliveryUnitId: previouslyOfferedFixture.unitId,
            authorizationReference: 't062-courier-session',
          ),
          command: DeliveryUnitTransitionCommand(
            orderId: previouslyOfferedFixture.orderId,
            deliveryUnitId: previouslyOfferedFixture.unitId,
            expectedOrderVersion: offered.orderVersion,
            expectedUnitVersion: offered.unitVersion,
            expectedOrderStatus: offered.orderStatus,
            expectedUnitStatus: offered.unitStatus,
            operation: DeliveryUnitTransitionOperation.rejectOffer,
            idempotencyKey: 't062-prior-reject',
            operationReference: 't062-prior-offer-reference',
          ),
        );
        expect(rejected.unitStatus, 'available');
        final disabledSplit = await _send(
          client,
          base,
          'POST',
          '/api/admin/orders/${fixture.orderId}/split',
          token: 'fixture-admin',
          body: _splitBody(fixture, settingsRevision: 0),
        );
        expect(disabledSplit.statusCode, HttpStatus.conflict);
        expect(disabledSplit.body['error'], 'splitting_disabled');
        final settingEnabled = await _send(
          client,
          base,
          'PUT',
          DeliveryUnitSplitRoutes.settingsPath,
          token: 'fixture-admin',
          body: {'expectedRevision': 0, 'enabled': true},
        );
        expect(settingEnabled.statusCode, HttpStatus.ok);
        expect(settingEnabled.body['settings'], {
          'enabled': true,
          'revision': 1,
        });
        final staleSetting = await _send(
          client,
          base,
          'PUT',
          DeliveryUnitSplitRoutes.settingsPath,
          token: 'fixture-admin',
          body: {'expectedRevision': 0, 'enabled': false},
        );
        expect(staleSetting.statusCode, HttpStatus.conflict);

        final previouslyOffered = await _send(
          client,
          base,
          'GET',
          '/api/admin/orders/${previouslyOfferedFixture.orderId}/split-preview',
          token: 'fixture-rejected-admin',
        );
        expect(previouslyOffered.statusCode, HttpStatus.conflict);
        expect(previouslyOffered.body['error'], 'order_not_splittable');

        final previewResponse = await _send(
          client,
          base,
          'GET',
          '/api/admin/orders/${fixture.orderId}/split-preview',
          token: 'fixture-admin',
        );
        expect(previewResponse.statusCode, HttpStatus.ok);
        final preview = previewResponse.body['preview'] as Map<String, dynamic>;
        expect(preview['enabled'], isTrue);
        expect(preview['settingsRevision'], 1);
        expect(preview['sourceDeliveryUnitId'], fixture.unitId);
        expect(preview['lines'], hasLength(3));

        final validPlan = _splitBody(fixture, settingsRevision: 1);
        final incompletePlan = _splitBody(fixture, settingsRevision: 1)
          ..['groups'] = [
            {
              'lines': [
                {'lineId': 'catalog:41', 'quantity': 3},
              ],
            },
            {
              'lines': [
                {'lineId': 'custom:91', 'quantity': 4},
              ],
            },
          ];
        final incomplete = await _send(
          client,
          base,
          'POST',
          '/api/admin/orders/${fixture.orderId}/split',
          token: 'fixture-admin',
          body: incompletePlan,
        );
        expect(incomplete.statusCode, HttpStatus.badRequest);
        final duplicateWithinGroup = _splitBody(fixture, settingsRevision: 1)
          ..['groups'] = [
            {
              'lines': [
                {'lineId': 'catalog:41', 'quantity': 1},
                {'lineId': 'catalog:41', 'quantity': 2},
                {'lineId': 'custom:91', 'quantity': 4},
              ],
            },
            {
              'lines': [
                {'lineId': 'catalog:42', 'quantity': 2},
              ],
            },
          ];
        final duplicate = await _send(
          client,
          base,
          'POST',
          '/api/admin/orders/${fixture.orderId}/split',
          token: 'fixture-admin',
          body: duplicateWithinGroup,
        );
        expect(duplicate.statusCode, HttpStatus.badRequest);
        final staleOrderPlan = _splitBody(
          fixture,
          settingsRevision: 1,
          idempotencyKey: 't062-stale-order',
        )..['expectedOrderVersion'] = 7;
        final staleOrder = await _send(
          client,
          base,
          'POST',
          '/api/admin/orders/${fixture.orderId}/split',
          token: 'fixture-admin',
          body: staleOrderPlan,
        );
        expect(staleOrder.statusCode, HttpStatus.conflict);
        final staleUnitPlan = _splitBody(
          fixture,
          settingsRevision: 1,
          idempotencyKey: 't062-stale-unit',
        )..['expectedSourceUnitVersion'] = 8;
        final staleUnit = await _send(
          client,
          base,
          'POST',
          '/api/admin/orders/${fixture.orderId}/split',
          token: 'fixture-admin',
          body: staleUnitPlan,
        );
        expect(staleUnit.statusCode, HttpStatus.conflict);

        await connection.execute(r'''
          CREATE FUNCTION t062_fail_split_line_insert() RETURNS trigger
          LANGUAGE plpgsql AS $$
          BEGIN
            RAISE EXCEPTION 'T062 rollback fixture';
          END;
          $$
        ''', queryMode: QueryMode.simple);
        await connection.execute('''
        CREATE TRIGGER t062_fail_split_line_insert
        BEFORE INSERT ON delivery_unit_lines
        FOR EACH ROW EXECUTE FUNCTION t062_fail_split_line_insert()
      ''', queryMode: QueryMode.simple);
        final rolledBack = await _send(
          client,
          base,
          'POST',
          '/api/admin/orders/${fixture.orderId}/split',
          token: 'fixture-admin',
          body: _splitBody(
            fixture,
            settingsRevision: 1,
            idempotencyKey: 't062-rollback',
          ),
        );
        await connection.execute('''
        DROP TRIGGER t062_fail_split_line_insert ON delivery_unit_lines
      ''', queryMode: QueryMode.simple);
        await connection.execute(
          'DROP FUNCTION t062_fail_split_line_insert()',
          queryMode: QueryMode.simple,
        );
        expect(rolledBack.statusCode, HttpStatus.internalServerError);
        final afterRollback = await connection.execute(
          Sql.named('''
          SELECT orders.execution_version,
                 count(unit.delivery_unit_id),
                 count(unit.delivery_unit_id) FILTER (WHERE unit.is_active),
                 (SELECT count(*) FROM delivery_unit_split_operations op
                  WHERE op.order_id=orders.order_id)
          FROM customer_orders orders
          LEFT JOIN delivery_units unit USING (order_id)
          WHERE orders.order_id=@orderId
          GROUP BY orders.order_id, orders.execution_version
        '''),
          parameters: {'orderId': fixture.orderId},
        );
        expect(afterRollback.single.toList(), [0, 1, 1, 0]);

        final concurrentResults = await Future.wait([
          _send(
            client,
            base,
            'POST',
            '/api/admin/orders/${fixture.orderId}/split',
            token: 'fixture-admin',
            body: validPlan,
          ),
          _send(
            client,
            base,
            'POST',
            '/api/admin/orders/${fixture.orderId}/split',
            token: 'fixture-admin',
            body: validPlan,
          ),
        ]);
        expect(concurrentResults.map((result) => result.statusCode), [
          HttpStatus.ok,
          HttpStatus.ok,
        ]);
        final responses = concurrentResults
            .map((result) => result.body['split'] as Map<String, dynamic>)
            .toList();
        expect(responses.map((result) => result['idempotentReplay']).toSet(), {
          false,
          true,
        });
        final split = responses.singleWhere(
          (result) => result['idempotentReplay'] == false,
        );
        expect(split['orderVersion'], 1);
        expect(split['supersededDeliveryUnitId'], fixture.unitId);
        final children = split['deliveryUnits'] as List;
        expect(children, hasLength(2));
        expect(split.keys.toSet(), {
          'orderId',
          'orderVersion',
          'splitReference',
          'supersededDeliveryUnitId',
          'deliveryUnits',
          'idempotentReplay',
        });
        expect(split.keys, isNot(contains('deliveryFee')));
        expect(split.keys, isNot(contains('storeId')));

        final replay = responses.singleWhere(
          (result) => result['idempotentReplay'] == true,
        );
        expect(replay['splitReference'], split['splitReference']);
        final changedPlan = _splitBody(fixture, settingsRevision: 1)
          ..['groups'] = [
            {
              'lines': [
                {'lineId': 'catalog:42', 'quantity': 2},
                {'lineId': 'custom:91', 'quantity': 4},
              ],
            },
            {
              'lines': [
                {'lineId': 'catalog:41', 'quantity': 3},
              ],
            },
          ];
        final conflict = await _send(
          client,
          base,
          'POST',
          '/api/admin/orders/${fixture.orderId}/split',
          token: 'fixture-admin',
          body: changedPlan,
        );
        expect(conflict.statusCode, HttpStatus.conflict);
        expect(conflict.body['error'], 'idempotency_key_conflict');

        final state = await connection.execute(
          Sql.named('''
          SELECT delivery_unit_id, unit_number, status, is_active,
                 supersedes_delivery_unit_id
          FROM delivery_units WHERE order_id=@orderId
          ORDER BY unit_number
        '''),
          parameters: {'orderId': fixture.orderId},
        );
        expect(state, hasLength(3));
        expect(state.first.toList(), [
          fixture.unitId,
          1,
          'superseded',
          false,
          null,
        ]);
        expect(state.skip(1).map((row) => row[2]).toList(), [
          'available',
          'available',
        ]);
        expect(state.skip(1).map((row) => row[4]).toSet(), {fixture.unitId});
        final allocations = await connection.execute(
          Sql.named('''
          SELECT unit.unit_number, line.source_line_key, line.quantity
          FROM delivery_unit_lines line
          JOIN delivery_units unit USING (delivery_unit_id, order_id)
          WHERE line.order_id=@orderId AND unit.is_active
          ORDER BY unit.unit_number, line.source_line_key
        '''),
          parameters: {'orderId': fixture.orderId},
        );
        expect(allocations.map((row) => row.toList()).toList(), [
          [2, 'catalog:41', 1],
          [2, 'custom:91', 4],
          [3, 'catalog:41', 2],
          [3, 'catalog:42', 2],
        ]);
        final splitEvent = await connection.execute(
          Sql.named('''
          SELECT actor_account_id, actor_kind, operation_key, operation_reference,
                 from_status, to_status, request_hash, unit_version, order_version,
                 aggregate_from_status, aggregate_to_status, event_snapshot
          FROM customer_order_events
          WHERE order_id=@orderId AND event_kind='unit_superseded'
        '''),
          parameters: {'orderId': fixture.orderId},
        );
        expect(splitEvent, hasLength(1));
        expect(splitEvent.single[0], fixture.adminId);
        expect(splitEvent.single[1], 'authorized_admin');
        expect(splitEvent.single[2], 'manualSplit');
        expect(splitEvent.single[3], split['splitReference']);
        expect(splitEvent.single[4], 'available');
        expect(splitEvent.single[5], 'superseded');
        expect(splitEvent.single[6], isA<String>());
        expect(splitEvent.single[7], 1);
        expect(splitEvent.single[8], 1);
        expect(splitEvent.single[9], 'confirmed');
        expect(splitEvent.single[10], 'confirmed');
        final operationCount = await connection.execute(
          Sql.named('''
            SELECT count(*) FROM delivery_unit_split_operations
            WHERE order_id=@orderId
          '''),
          parameters: {'orderId': fixture.orderId},
        );
        expect(operationCount.single[0], 1);
        final childCreateEvents = await connection.execute(
          Sql.named('''
            SELECT count(*) FROM customer_order_events
            WHERE order_id=@orderId AND event_kind='unit_available'
              AND actor_account_id=@actorId
              AND operation_key='manual-split-create-unit'
          '''),
          parameters: {'orderId': fixture.orderId, 'actorId': fixture.adminId},
        );
        expect(childCreateEvents.single[0], 2);

        final ownerRead = await _send(
          client,
          base,
          'GET',
          '/api/customer/orders/${fixture.orderId}/execution',
          token: 'fixture-owner',
        );
        expect(ownerRead.statusCode, HttpStatus.ok);
        final execution = ownerRead.body['execution'] as Map<String, dynamic>;
        final units = execution['deliveryUnits'] as List;
        expect(units, hasLength(3));
        final active = units
            .cast<Map<String, dynamic>>()
            .where((unit) => unit['isActive'] == true)
            .toList();
        expect(active, hasLength(2));
        expect(
          active
              .expand((unit) => unit['items'] as List)
              .map((item) => '${item['lineId']}:${item['quantity']}')
              .toSet(),
          {'catalog:41:1', 'catalog:41:2', 'catalog:42:2', 'custom:91:4'},
        );
        expect(
          active.any(
            (unit) => (unit['items'] as List).any(
              (item) =>
                  item['lineId'] == 'custom:91' && item['storeId'] != null,
            ),
          ),
          isFalse,
        );
        expect(execution.keys, isNot(contains('deliveryFee')));
        expect(execution.keys, isNot(contains('courierAccountId')));
        final otherRead = await _send(
          client,
          base,
          'GET',
          '/api/customer/orders/${fixture.orderId}/execution',
          token: 'fixture-other-owner',
        );
        expect(otherRead.statusCode, HttpStatus.notFound);
      } finally {
        client?.close(force: true);
        await server?.close(force: true);
        if (schemaCreated) {
          await connection.execute('DROP SCHEMA "$schema" CASCADE');
        }
        await connection.close();
        await partialMigrations.delete(recursive: true);
      }
    },
  );
}

Future<_SplitHttpResponse> _send(
  HttpClient client,
  Uri base,
  String method,
  String path, {
  required String token,
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(method, base.resolve(path));
  request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close();
  final text = await utf8.decoder.bind(response).join();
  return _SplitHttpResponse(
    response.statusCode,
    jsonDecode(text) as Map<String, dynamic>,
  );
}

Map<String, Object?> _splitBody(
  _SplitFixture fixture, {
  required int settingsRevision,
  String idempotencyKey = 't062-manual-split',
}) => {
  'expectedOrderVersion': 0,
  'expectedSettingsRevision': settingsRevision,
  'sourceDeliveryUnitId': fixture.unitId,
  'expectedSourceUnitVersion': 0,
  'idempotencyKey': idempotencyKey,
  'groups': [
    {
      'lines': [
        {'lineId': 'catalog:41', 'quantity': 1},
        {'lineId': 'custom:91', 'quantity': 4},
      ],
    },
    {
      'lines': [
        {'lineId': 'catalog:41', 'quantity': 2},
        {'lineId': 'catalog:42', 'quantity': 2},
      ],
    },
  ],
};

Future<void> _grantOrderScope(
  Connection connection,
  int accountId,
  int orderId,
) async {
  await connection.execute(
    Sql.named('''
      INSERT INTO account_resource_scopes (account_id, resource_key, record_key)
      VALUES (@accountId, 'delivery.order.split', @orderId)
      ON CONFLICT DO NOTHING
    '''),
    parameters: {'accountId': accountId, 'orderId': orderId.toString()},
  );
}

final class _SplitHttpResponse {
  const _SplitHttpResponse(this.statusCode, this.body);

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

Future<_SplitFixture> _seedPreSplitOrder(Connection connection) async {
  final customer = await AccountRepository(connection)
      .createAccount(roleKey: 'customer', status: 't062-fixture-active');
  final otherCustomer = await AccountRepository(connection)
      .createAccount(roleKey: 'customer', status: 't062-fixture-active');
  final admin = await AccountRepository(connection)
      .createAccount(roleKey: 'super_admin', status: 'active');
  final address = await CustomerAddressRepository(connection).createOwned(
    customerAccountId: customer.accountId,
    input: const CustomerAddressInput(
      label: 'Home',
      addressText: 'T062 fixture address',
      deliveryRegionKey: 'fixture-region',
      latitude: null,
      longitude: null,
      locationSource: CustomerAddressLocationSource.manual,
    ),
  );
  final quote = await connection.execute('''
    INSERT INTO quote_snapshots
      (customer_account_id, request_snapshot, public_snapshot,
       private_snapshot, source_versions)
    VALUES (${customer.accountId}, '{}'::jsonb, '{}'::jsonb,
            '{}'::jsonb, '{}'::jsonb)
    RETURNING quote_id
  ''');
  final snapshot = jsonEncode({
    'cart': {
      'lines': [
        {'cartLineId': 41, 'quantity': 3, 'storeId': 700, 'branchId': 701},
        {'cartLineId': 42, 'quantity': 2, 'storeId': 702, 'branchId': 703},
      ],
      'customLines': [
        {'customLineId': 91, 'quantity': 4, 'storeId': 704, 'branchId': 705},
      ],
    },
  });
  final order = await connection.execute(
    Sql.named('''
      INSERT INTO customer_orders
        (customer_account_id, quote_id, idempotency_key, request_hash,
         settings_revision, customer_cart_version, customer_address_id,
         snapshot, payment_method, payment_currency, delivery_mode,
         delivery_timezone, status)
      VALUES (@customerId, @quoteId, 't062-confirm-order', @requestHash,
              0, 0, @addressId, @snapshot::jsonb, 'cash_on_delivery', 'USD',
              'immediate', 'Asia/Beirut', 'confirmed')
      RETURNING order_id
    '''),
    parameters: {
      'customerId': customer.accountId,
      'quoteId': quote.single[0],
      'addressId': address.addressId,
      'requestHash': List.filled(64, 'c').join(),
      'snapshot': snapshot,
    },
  );
  final orderId = order.single[0] as int;
  await connection.execute(
    Sql.named('''
      INSERT INTO customer_order_events
        (order_id, event_key, event_kind, actor_account_id, event_snapshot)
      VALUES (@orderId, 't062-confirmed', 'confirmed', @customerId,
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
  return _SplitFixture(
    orderId: orderId,
    unitId: unit.single[0] as int,
    customerId: customer.accountId,
    otherCustomerId: otherCustomer.accountId,
    adminId: admin.accountId,
  );
}

final class _SplitFixture {
  const _SplitFixture({
    required this.orderId,
    required this.unitId,
    required this.customerId,
    required this.otherCustomerId,
    required this.adminId,
  });

  final int orderId;
  final int unitId;
  final int customerId;
  final int otherCustomerId;
  final int adminId;
}
