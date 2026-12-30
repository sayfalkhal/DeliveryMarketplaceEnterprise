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

  test(
    'transition service enforces actor, versions, idempotency and aggregate',
    () async {
      final connection = await _connect(Platform.environment);
      final schema =
          't061_transition_${pid}_${DateTime.now().microsecondsSinceEpoch}';
      var schemaCreated = false;
      try {
        await connection.execute('CREATE SCHEMA "$schema"');
        schemaCreated = true;
        await connection.execute('SET search_path TO "$schema"');
        await applyMigrations(
          connection: connection,
          migrationsDirectory: Directory('lib/database/migrations'),
        );

        final fixture = await _seedTransitionOrder(connection, unitCount: 2);
        final service = DeliveryOrderExecutionService(connection);
        final firstUnit = fixture.unitIds[0];
        final secondUnit = fixture.unitIds[1];
        await expectLater(
          connection.execute(
            Sql.named('''
            INSERT INTO customer_order_events
              (order_id, event_key, event_kind, actor_account_id,
               event_snapshot, delivery_unit_id)
            VALUES (@orderId, 't061-invalid-superseded-audit',
                    'unit_superseded', @actorId, '{}'::jsonb, @unitId)
          '''),
            parameters: {
              'orderId': fixture.orderId,
              'actorId': fixture.assignmentActorId,
              'unitId': firstUnit,
            },
          ),
          throwsA(isA<ServerException>()),
        );
        await expectLater(
          service.transition(
            context: _context(
              fixture,
              unitId: firstUnit,
              actorId: fixture.assignmentActorId,
              actorKind: DeliveryOrderExecutionActorKind.assignmentService,
              reference: 'fixture-assignment-scope',
            ),
            command: _command(
              orderId: fixture.orderId,
              unitId: firstUnit,
              orderVersion: 0,
              unitVersion: 0,
              orderStatus: 'confirmed',
              unitStatus: 'available',
              operation: DeliveryUnitTransitionOperation.startPurchase,
              idempotencyKey: 't061-illegal-start-purchase',
              operationReference: 'fixture-invalid-edge',
            ),
          ),
          throwsA(isA<DeliveryOrderExecutionAuthorizationException>()),
        );

        final offerFirst = _command(
          orderId: fixture.orderId,
          unitId: firstUnit,
          orderVersion: 0,
          unitVersion: 0,
          orderStatus: 'confirmed',
          unitStatus: 'available',
          operation: DeliveryUnitTransitionOperation.offer,
          idempotencyKey: 't061-first-offer',
          operationReference: 'fixture-offer-first',
          targetAccountId: fixture.courierAId,
        );
        final assignmentContext = _context(
          fixture,
          unitId: firstUnit,
          actorId: fixture.assignmentActorId,
          actorKind: DeliveryOrderExecutionActorKind.assignmentService,
          reference: 'fixture-assignment-scope',
        );
        final offeredFirst = await service.transition(
          context: assignmentContext,
          command: offerFirst,
        );
        expect(offeredFirst.unitStatus, 'offered');
        expect(offeredFirst.orderStatus, 'confirmed');
        expect(offeredFirst.unitVersion, 1);
        expect(offeredFirst.orderVersion, 1);

        final replay = await service.transition(
          context: assignmentContext,
          command: offerFirst,
        );
        expect(replay.idempotentReplay, isTrue);
        expect(replay.eventId, offeredFirst.eventId);
        expect(replay.unitVersion, offeredFirst.unitVersion);
        expect(replay.orderVersion, offeredFirst.orderVersion);

        await expectLater(
          service.transition(
            context: assignmentContext,
            command: _command(
              orderId: fixture.orderId,
              unitId: firstUnit,
              orderVersion: 0,
              unitVersion: 0,
              orderStatus: 'confirmed',
              unitStatus: 'available',
              operation: DeliveryUnitTransitionOperation.offer,
              idempotencyKey: 't061-first-offer',
              operationReference: 'fixture-offer-first',
              targetAccountId: fixture.courierBId,
            ),
          ),
          throwsA(
            isA<DeliveryOrderExecutionConflictException>().having(
              (error) => error.code,
              'code',
              'idempotency_key_conflict',
            ),
          ),
        );

        final offeredCourierContext = _context(
          fixture,
          unitId: firstUnit,
          actorId: fixture.courierAId,
          actorKind: DeliveryOrderExecutionActorKind.courier,
          reference: 'fixture-courier-session',
        );
        final wrongCourierContext = _context(
          fixture,
          unitId: firstUnit,
          actorId: fixture.courierBId,
          actorKind: DeliveryOrderExecutionActorKind.courier,
          reference: 'fixture-wrong-courier-session',
        );
        final acceptFirst = _command(
          orderId: fixture.orderId,
          unitId: firstUnit,
          orderVersion: offeredFirst.orderVersion,
          unitVersion: offeredFirst.unitVersion,
          orderStatus: offeredFirst.orderStatus,
          unitStatus: offeredFirst.unitStatus,
          operation: DeliveryUnitTransitionOperation.acceptOffer,
          idempotencyKey: 't061-first-accept',
          operationReference: 'fixture-offer-first',
        );
        await expectLater(
          service.transition(
            context: wrongCourierContext,
            command: acceptFirst,
          ),
          throwsA(isA<DeliveryOrderExecutionAuthorizationException>()),
        );
        await expectLater(
          service.transition(
            context: offeredCourierContext,
            command: _command(
              orderId: fixture.orderId,
              unitId: firstUnit,
              orderVersion: 0,
              unitVersion: offeredFirst.unitVersion,
              orderStatus: offeredFirst.orderStatus,
              unitStatus: offeredFirst.unitStatus,
              operation: DeliveryUnitTransitionOperation.acceptOffer,
              idempotencyKey: 't061-stale-accept',
              operationReference: 'fixture-offer-first',
            ),
          ),
          throwsA(
            isA<DeliveryOrderExecutionConflictException>().having(
              (error) => error.code,
              'code',
              'state_changed',
            ),
          ),
        );

        final acceptedFirst = await service.transition(
          context: offeredCourierContext,
          command: acceptFirst,
        );
        expect(acceptedFirst.unitStatus, 'accepted');
        expect(acceptedFirst.orderStatus, 'in_progress');

        final purchasingFirst = await service.transition(
          context: offeredCourierContext,
          command: _command(
            orderId: fixture.orderId,
            unitId: firstUnit,
            orderVersion: acceptedFirst.orderVersion,
            unitVersion: acceptedFirst.unitVersion,
            orderStatus: acceptedFirst.orderStatus,
            unitStatus: acceptedFirst.unitStatus,
            operation: DeliveryUnitTransitionOperation.startPurchase,
            idempotencyKey: 't061-first-start-purchase',
            operationReference: 'fixture-purchase-start-first',
          ),
        );
        expect(purchasingFirst.unitStatus, 'purchasing');

        final beforeRollbackCount = await _transitionEventCount(
          connection,
          fixture.orderId,
        );
        await connection.execute(r'''
        CREATE FUNCTION t061_fail_purchased_event() RETURNS trigger
        LANGUAGE plpgsql AS $$
        BEGIN
          IF NEW.operation_key = 'markPurchased' THEN
            RAISE EXCEPTION 'T061 rollback fixture';
          END IF;
          RETURN NEW;
        END;
        $$
      ''', queryMode: QueryMode.simple);
        await connection.execute('''
        CREATE TRIGGER t061_fail_purchased_event
        BEFORE INSERT ON customer_order_events
        FOR EACH ROW EXECUTE FUNCTION t061_fail_purchased_event()
      ''', queryMode: QueryMode.simple);
        await expectLater(
          service.transition(
            context: offeredCourierContext,
            command: _command(
              orderId: fixture.orderId,
              unitId: firstUnit,
              orderVersion: purchasingFirst.orderVersion,
              unitVersion: purchasingFirst.unitVersion,
              orderStatus: purchasingFirst.orderStatus,
              unitStatus: purchasingFirst.unitStatus,
              operation: DeliveryUnitTransitionOperation.markPurchased,
              idempotencyKey: 't061-first-mark-purchased-rollback',
              operationReference: 'fixture-purchase-evidence-first',
            ),
          ),
          throwsA(isA<ServerException>()),
        );
        await connection.execute(
          'DROP TRIGGER t061_fail_purchased_event ON customer_order_events',
          queryMode: QueryMode.simple,
        );
        await connection.execute(
          'DROP FUNCTION t061_fail_purchased_event()',
          queryMode: QueryMode.simple,
        );
        final afterRollback = await connection.execute(
          Sql.named('''
          SELECT status, state_version FROM delivery_units
          WHERE delivery_unit_id=@unitId
        '''),
          parameters: {'unitId': firstUnit},
        );
        expect(afterRollback.single[0], 'purchasing');
        expect(afterRollback.single[1], purchasingFirst.unitVersion);
        expect(
          await _transitionEventCount(connection, fixture.orderId),
          beforeRollbackCount,
        );

        final purchasedFirst = await service.transition(
          context: offeredCourierContext,
          command: _command(
            orderId: fixture.orderId,
            unitId: firstUnit,
            orderVersion: purchasingFirst.orderVersion,
            unitVersion: purchasingFirst.unitVersion,
            orderStatus: purchasingFirst.orderStatus,
            unitStatus: purchasingFirst.unitStatus,
            operation: DeliveryUnitTransitionOperation.markPurchased,
            idempotencyKey: 't061-first-mark-purchased',
            operationReference: 'fixture-purchase-evidence-first',
          ),
        );
        final deliveredFirst = await service.transition(
          context: offeredCourierContext,
          command: _command(
            orderId: fixture.orderId,
            unitId: firstUnit,
            orderVersion: purchasedFirst.orderVersion,
            unitVersion: purchasedFirst.unitVersion,
            orderStatus: purchasedFirst.orderStatus,
            unitStatus: purchasedFirst.unitStatus,
            operation: DeliveryUnitTransitionOperation.markDelivered,
            idempotencyKey: 't061-first-mark-delivered',
            operationReference: 'fixture-delivery-proof-first',
          ),
        );
        expect(deliveredFirst.unitStatus, 'delivered');
        expect(deliveredFirst.orderStatus, 'in_progress');
        final partialOrder = await service.readForCustomer(
          customerAccountId: fixture.customerId,
          orderId: fixture.orderId,
        );
        expect(partialOrder['orderStatus'], 'in_progress');
        expect(
          (partialOrder['deliveryUnits'] as List)
              .map((unit) => (unit as Map)['status'])
              .toList(),
          ['delivered', 'available'],
        );

        var unitTwoOrderVersion = deliveredFirst.orderVersion;
        var unitTwoVersion = 0;
        var unitTwoStatus = 'available';
        var unitTwoOrderStatus = 'in_progress';
        var serial = 0;
        Future<DeliveryOrderExecutionTransitionResult> transitionUnitTwo({
          required DeliveryOrderExecutionActorKind actorKind,
          required int actorId,
          required DeliveryUnitTransitionOperation operation,
          required String fromStatus,
          required String toReference,
          int? targetAccountId,
        }) async {
          final result = await service.transition(
            context: _context(
              fixture,
              unitId: secondUnit,
              actorId: actorId,
              actorKind: actorKind,
              reference: 'fixture-unit-two-${actorKind.name}',
            ),
            command: _command(
              orderId: fixture.orderId,
              unitId: secondUnit,
              orderVersion: unitTwoOrderVersion,
              unitVersion: unitTwoVersion,
              orderStatus: unitTwoOrderStatus,
              unitStatus: fromStatus,
              operation: operation,
              idempotencyKey: 't061-unit-two-${serial++}-${operation.name}',
              operationReference: toReference,
              targetAccountId: targetAccountId,
            ),
          );
          unitTwoOrderVersion = result.orderVersion;
          unitTwoVersion = result.unitVersion;
          unitTwoStatus = result.unitStatus;
          unitTwoOrderStatus = result.orderStatus;
          return result;
        }

        final offerForReject = await transitionUnitTwo(
          actorKind: DeliveryOrderExecutionActorKind.assignmentService,
          actorId: fixture.assignmentActorId,
          operation: DeliveryUnitTransitionOperation.offer,
          fromStatus: unitTwoStatus,
          toReference: 'fixture-unit-two-reject-offer',
          targetAccountId: fixture.courierBId,
        );
        expect(offerForReject.unitStatus, 'offered');
        final rejected = await transitionUnitTwo(
          actorKind: DeliveryOrderExecutionActorKind.courier,
          actorId: fixture.courierBId,
          operation: DeliveryUnitTransitionOperation.rejectOffer,
          fromStatus: offerForReject.unitStatus,
          toReference: 'fixture-unit-two-reject-offer',
        );
        expect(rejected.unitStatus, 'available');

        await transitionUnitTwo(
          actorKind: DeliveryOrderExecutionActorKind.assignmentService,
          actorId: fixture.assignmentActorId,
          operation: DeliveryUnitTransitionOperation.offer,
          fromStatus: unitTwoStatus,
          toReference: 'fixture-unit-two-unavailable-offer',
          targetAccountId: fixture.courierBId,
        );
        final unavailable = await transitionUnitTwo(
          actorKind: DeliveryOrderExecutionActorKind.assignmentService,
          actorId: fixture.assignmentActorId,
          operation: DeliveryUnitTransitionOperation.reportUnavailable,
          fromStatus: unitTwoStatus,
          toReference: 'fixture-unit-two-unavailable-offer',
        );
        expect(unavailable.unitStatus, 'available');

        await transitionUnitTwo(
          actorKind: DeliveryOrderExecutionActorKind.assignmentService,
          actorId: fixture.assignmentActorId,
          operation: DeliveryUnitTransitionOperation.offer,
          fromStatus: unitTwoStatus,
          toReference: 'fixture-unit-two-expire-offer',
          targetAccountId: fixture.courierBId,
        );
        await connection.execute(
          Sql.named('''
            UPDATE delivery_units
            SET offer_expires_at = now() - INTERVAL '1 second'
            WHERE delivery_unit_id=@unitId
          '''),
          parameters: {'unitId': secondUnit},
        );
        final expired = await transitionUnitTwo(
          actorKind: DeliveryOrderExecutionActorKind.assignmentService,
          actorId: fixture.assignmentActorId,
          operation: DeliveryUnitTransitionOperation.expireOffer,
          fromStatus: unitTwoStatus,
          toReference: 'fixture-unit-two-expire-offer',
        );
        expect(expired.unitStatus, 'available');

        await transitionUnitTwo(
          actorKind: DeliveryOrderExecutionActorKind.assignmentService,
          actorId: fixture.assignmentActorId,
          operation: DeliveryUnitTransitionOperation.offer,
          fromStatus: unitTwoStatus,
          toReference: 'fixture-unit-two-final-offer',
          targetAccountId: fixture.courierBId,
        );
        final acceptedTwo = await transitionUnitTwo(
          actorKind: DeliveryOrderExecutionActorKind.courier,
          actorId: fixture.courierBId,
          operation: DeliveryUnitTransitionOperation.acceptOffer,
          fromStatus: unitTwoStatus,
          toReference: 'fixture-unit-two-final-offer',
        );
        expect(acceptedTwo.unitStatus, 'accepted');
        await transitionUnitTwo(
          actorKind: DeliveryOrderExecutionActorKind.courier,
          actorId: fixture.courierBId,
          operation: DeliveryUnitTransitionOperation.startPurchase,
          fromStatus: unitTwoStatus,
          toReference: 'fixture-unit-two-delivery-proof',
        );
        await transitionUnitTwo(
          actorKind: DeliveryOrderExecutionActorKind.courier,
          actorId: fixture.courierBId,
          operation: DeliveryUnitTransitionOperation.markPurchased,
          fromStatus: unitTwoStatus,
          toReference: 'fixture-unit-two-final-offer',
        );
        final deliveredTwo = await transitionUnitTwo(
          actorKind: DeliveryOrderExecutionActorKind.courier,
          actorId: fixture.courierBId,
          operation: DeliveryUnitTransitionOperation.markDelivered,
          fromStatus: unitTwoStatus,
          toReference: 'fixture-unit-two-final-offer',
        );
        expect(deliveredTwo.unitStatus, 'delivered');
        expect(deliveredTwo.orderStatus, 'delivered');

        final closureOne = await service.transition(
          context: _context(
            fixture,
            unitId: firstUnit,
            actorId: fixture.closureActorId,
            actorKind: DeliveryOrderExecutionActorKind.closureService,
            reference: 'fixture-closure-scope',
          ),
          command: _command(
            orderId: fixture.orderId,
            unitId: firstUnit,
            orderVersion: deliveredTwo.orderVersion,
            unitVersion: deliveredFirst.unitVersion,
            orderStatus: deliveredTwo.orderStatus,
            unitStatus: 'delivered',
            operation: DeliveryUnitTransitionOperation.close,
            idempotencyKey: 't061-close-first',
            operationReference: 'fixture-close-reference-first',
          ),
        );
        expect(closureOne.orderStatus, 'in_progress');
        final closureTwo = await service.transition(
          context: _context(
            fixture,
            unitId: secondUnit,
            actorId: fixture.closureActorId,
            actorKind: DeliveryOrderExecutionActorKind.closureService,
            reference: 'fixture-closure-scope',
          ),
          command: _command(
            orderId: fixture.orderId,
            unitId: secondUnit,
            orderVersion: closureOne.orderVersion,
            unitVersion: deliveredTwo.unitVersion,
            orderStatus: closureOne.orderStatus,
            unitStatus: 'delivered',
            operation: DeliveryUnitTransitionOperation.close,
            idempotencyKey: 't061-close-second',
            operationReference: 'fixture-close-reference-second',
          ),
        );
        expect(closureTwo.orderStatus, 'closed');

        final events = await connection.execute(
          Sql.named('''
          SELECT count(*), count(DISTINCT event_key),
                 count(*) FILTER (WHERE event_kind='unit_transition')
          FROM customer_order_events WHERE order_id=@orderId
        '''),
          parameters: {'orderId': fixture.orderId},
        );
        expect(events.single[0], events.single[1]);
        expect(events.single[2], 18);
        await expectLater(
          connection.execute(
            Sql.named('''
            UPDATE customer_order_events SET to_status='available'
            WHERE order_id=@orderId AND event_kind='unit_transition'
          '''),
            parameters: {'orderId': fixture.orderId},
          ),
          throwsA(isA<ServerException>()),
        );
        await expectLater(
          connection.execute(
            Sql.named('''
            DELETE FROM customer_order_events
            WHERE order_id=@orderId AND event_kind='unit_transition'
          '''),
            parameters: {'orderId': fixture.orderId},
          ),
          throwsA(isA<ServerException>()),
        );
        await expectLater(
          service.readForCustomer(
            customerAccountId: fixture.otherCustomerId,
            orderId: fixture.orderId,
          ),
          throwsA(isA<DeliveryOrderExecutionNotFoundException>()),
        );
      } finally {
        if (schemaCreated) {
          await connection.execute('DROP SCHEMA "$schema" CASCADE');
        }
        await connection.close();
      }
    },
  );

  test('concurrent competing offers produce one state and one event', () async {
    final connection = await _connect(Platform.environment);
    final schema =
        't061_offer_race_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;
    Connection? firstConnection;
    Connection? secondConnection;
    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );
      final fixture = await _seedTransitionOrder(connection);

      firstConnection = await _connect(Platform.environment);
      secondConnection = await _connect(Platform.environment);
      await firstConnection.execute('SET search_path TO "$schema"');
      await secondConnection.execute('SET search_path TO "$schema"');
      final firstService = DeliveryOrderExecutionService(firstConnection);
      final secondService = DeliveryOrderExecutionService(secondConnection);
      final context = _context(
        fixture,
        unitId: fixture.unitIds.single,
        actorId: fixture.assignmentActorId,
        actorKind: DeliveryOrderExecutionActorKind.assignmentService,
        reference: 'fixture-race-scope',
      );

      Future<Object> attempt(
        DeliveryOrderExecutionService service,
        int targetAccountId,
        String key,
      ) async {
        try {
          return await service.transition(
            context: context,
            command: _command(
              orderId: fixture.orderId,
              unitId: fixture.unitIds.single,
              orderVersion: 0,
              unitVersion: 0,
              orderStatus: 'confirmed',
              unitStatus: 'available',
              operation: DeliveryUnitTransitionOperation.offer,
              idempotencyKey: key,
              operationReference: 'fixture-race-offer-$key',
              targetAccountId: targetAccountId,
            ),
          );
        } on Object catch (error) {
          return error;
        }
      }

      final outcomes = await Future.wait([
        attempt(firstService, fixture.courierAId, 't061-race-offer-a'),
        attempt(secondService, fixture.courierBId, 't061-race-offer-b'),
      ]);
      final winners = outcomes
          .whereType<DeliveryOrderExecutionTransitionResult>()
          .toList();
      final failures = outcomes
          .where(
            (outcome) => outcome is! DeliveryOrderExecutionTransitionResult,
          )
          .toList();
      expect(winners, hasLength(1));
      expect(failures, hasLength(1));
      expect(failures.single, isA<DeliveryOrderExecutionConflictException>());
      final current = await connection.execute(
        Sql.named('''
          SELECT status, state_version, offered_to_account_id
          FROM delivery_units WHERE delivery_unit_id=@unitId
        '''),
        parameters: {'unitId': fixture.unitIds.single},
      );
      expect(current.single[0], 'offered');
      expect(current.single[1], 1);
      expect(current.single[2], anyOf(fixture.courierAId, fixture.courierBId));
      final eventCount = await connection.execute(
        Sql.named('''
          SELECT count(*) FROM customer_order_events
          WHERE order_id=@orderId AND event_kind='unit_transition'
        '''),
        parameters: {'orderId': fixture.orderId},
      );
      expect(eventCount.single[0], 1);
    } finally {
      await firstConnection?.close();
      await secondConnection?.close();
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

DeliveryUnitTransitionCommand _command({
  required int orderId,
  required int unitId,
  required int orderVersion,
  required int unitVersion,
  required String orderStatus,
  required String unitStatus,
  required DeliveryUnitTransitionOperation operation,
  required String idempotencyKey,
  required String operationReference,
  int? targetAccountId,
}) => DeliveryUnitTransitionCommand(
  orderId: orderId,
  deliveryUnitId: unitId,
  expectedOrderVersion: orderVersion,
  expectedUnitVersion: unitVersion,
  expectedOrderStatus: orderStatus,
  expectedUnitStatus: unitStatus,
  operation: operation,
  idempotencyKey: idempotencyKey,
  operationReference: operationReference,
  targetAccountId: targetAccountId,
  offerExpiresAtUtc: operation == DeliveryUnitTransitionOperation.offer
      ? DateTime.now().toUtc().add(const Duration(minutes: 1))
      : null,
);

TrustedDeliveryOrderExecutionContext _context(
  _TransitionFixture fixture, {
  required int unitId,
  required int actorId,
  required DeliveryOrderExecutionActorKind actorKind,
  required String reference,
}) => TrustedDeliveryOrderExecutionContext(
  actorAccountId: actorId,
  actorKind: actorKind,
  orderId: fixture.orderId,
  deliveryUnitId: unitId,
  authorizationReference: reference,
);

Future<_TransitionFixture> _seedTransitionOrder(
  Connection connection, {
  int unitCount = 1,
}) async {
  final accounts = AccountRepository(connection);
  final customer = await accounts.createAccount(
    roleKey: 'customer',
    status: 't061-transition-fixture-active',
  );
  final otherCustomer = await accounts.createAccount(
    roleKey: 'customer',
    status: 't061-transition-fixture-active',
  );
  final assignmentActor = await accounts.createAccount(
    roleKey: 'supervisor',
    status: 't061-transition-fixture-active',
  );
  final courierA = await accounts.createAccount(
    roleKey: 'delivery',
    status: 't061-transition-fixture-active',
  );
  final courierB = await accounts.createAccount(
    roleKey: 'delivery',
    status: 't061-transition-fixture-active',
  );
  final closureActor = await accounts.createAccount(
    roleKey: 'admin',
    status: 't061-transition-fixture-active',
  );
  final address = await CustomerAddressRepository(connection).createOwned(
    customerAccountId: customer.accountId,
    input: const CustomerAddressInput(
      label: 'Home',
      addressText: 'T061 transition fixture address',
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
      VALUES (@customerId, @quoteId, 't061-transition-confirm', @requestHash,
              0, 0, @addressId, '{}'::jsonb, 'cash_on_delivery', 'USD',
              'immediate', 'Asia/Beirut', 'confirmed')
      RETURNING order_id
    '''),
    parameters: {
      'customerId': customer.accountId,
      'quoteId': quote.single[0],
      'addressId': address.addressId,
      'requestHash': List.filled(64, 'b').join(),
    },
  );
  final orderId = order.single[0] as int;
  await connection.execute(
    Sql.named('''
      INSERT INTO customer_order_events
        (order_id, event_key, event_kind, actor_account_id, event_snapshot)
      VALUES (@orderId, 't061-transition-confirmed', 'confirmed', @customerId,
              jsonb_build_object('quoteId', @quoteId::bigint))
    '''),
    parameters: {
      'orderId': orderId,
      'customerId': customer.accountId,
      'quoteId': quote.single[0],
    },
  );

  final unitIds = <int>[];
  for (var number = 1; number <= unitCount; number++) {
    late final Result result;
    if (number == 1) {
      result = await _insertTransitionUnit(
        connection,
        orderId: orderId,
        unitNumber: number,
      );
    } else {
      result = await connection.runTx((tx) async {
        await tx.execute(
          Sql.named('''
            SELECT set_config('app.delivery_unit_actor_account_id', @actorId, TRUE),
                   set_config('app.delivery_unit_actor_kind', 'assignment_service', TRUE)
          '''),
          parameters: {'actorId': '${assignmentActor.accountId}'},
        );
        return _insertTransitionUnit(tx, orderId: orderId, unitNumber: number);
      });
    }
    unitIds.add(result.single[0] as int);
  }
  return _TransitionFixture(
    orderId: orderId,
    customerId: customer.accountId,
    otherCustomerId: otherCustomer.accountId,
    assignmentActorId: assignmentActor.accountId,
    courierAId: courierA.accountId,
    courierBId: courierB.accountId,
    closureActorId: closureActor.accountId,
    unitIds: unitIds,
  );
}

Future<Result> _insertTransitionUnit(
  Session session, {
  required int orderId,
  required int unitNumber,
}) => session.execute(
  Sql.named('''
        INSERT INTO delivery_units
          (order_id, unit_number, status, snapshot)
        VALUES (@orderId, @unitNumber, 'available', '{}'::jsonb)
        RETURNING delivery_unit_id
      '''),
  parameters: {'orderId': orderId, 'unitNumber': unitNumber},
);

Future<int> _transitionEventCount(Connection connection, int orderId) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT count(*) FROM customer_order_events
      WHERE order_id=@orderId AND event_kind='unit_transition'
    '''),
    parameters: {'orderId': orderId},
  );
  return rows.single[0] as int;
}

final class _TransitionFixture {
  const _TransitionFixture({
    required this.orderId,
    required this.customerId,
    required this.otherCustomerId,
    required this.assignmentActorId,
    required this.courierAId,
    required this.courierBId,
    required this.closureActorId,
    required this.unitIds,
  });

  final int orderId;
  final int customerId;
  final int otherCustomerId;
  final int assignmentActorId;
  final int courierAId;
  final int courierBId;
  final int closureActorId;
  final List<int> unitIds;
}
