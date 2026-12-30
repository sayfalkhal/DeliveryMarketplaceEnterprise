import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address_repository.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/delivery_orders/delivery_assignment_service.dart';
import 'package:delivery_marketplace_api/delivery_orders/delivery_purchase_progress_service.dart';
import 'package:delivery_marketplace_api/http/delivery_orders/delivery_purchase_progress_routes.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test(
    'T064 purchase progress events enforce exact actuals and stay append-only',
    () async {
      final connection = await _connect(Platform.environment);
      final schema =
          't064_progress_${pid}_${DateTime.now().microsecondsSinceEpoch}';
      var schemaCreated = false;
      try {
        await connection.execute('CREATE SCHEMA "$schema"');
        schemaCreated = true;
        await connection.execute('SET search_path TO "$schema"');
        await applyMigrations(
          connection: connection,
          migrationsDirectory: Directory('lib/database/migrations'),
        );
        final fixture = await _seedOrder(connection);
        final originalOrderSnapshot = await connection.execute(
          Sql.named('SELECT snapshot FROM customer_orders WHERE order_id=@id'),
          parameters: {'id': fixture.orderId},
        );
        final originalUnitSnapshot = await connection.execute(
          Sql.named(
            'SELECT snapshot FROM delivery_units WHERE delivery_unit_id=@id',
          ),
          parameters: {'id': fixture.unitId},
        );

        await connection.execute(
          Sql.named('''
          INSERT INTO delivery_unit_purchase_progress_events
            (order_id, delivery_unit_id, actor_account_id, event_kind,
             event_key, request_hash, operation_reference, branch_id,
             event_snapshot)
          VALUES (@orderId, @unitId, @actorId, 'branch_visit', @eventKey,
                  @hash, 'fixture-visit', 701, '{"source":"fixture"}'::jsonb)
        '''),
          parameters: {
            'orderId': fixture.orderId,
            'unitId': fixture.unitId,
            'actorId': fixture.courierId,
            'eventKey': 'fixture-visit-once',
            'hash': _hash('visit'),
          },
        );

        final usd = await _insertActual(
          connection,
          fixture,
          key: 'fixture-usd-v1',
          sourceLineKey: 'catalog:41',
          lineRevision: 1,
          quantity: 2,
          priceMinor: 1234567890123,
          currency: 'USD',
        );
        final lbp = await _insertActual(
          connection,
          fixture,
          key: 'fixture-lbp-v1',
          sourceLineKey: 'catalog:42',
          lineRevision: 1,
          quantity: 3,
          priceMinor: 9876543210123,
          currency: 'LBP',
        );
        expect(usd.single[0], 1234567890123);
        expect(usd.single[1], 'USD');
        expect(lbp.single[0], 9876543210123);
        expect(lbp.single[1], 'LBP');

        final unavailable = await _insertActual(
          connection,
          fixture,
          key: 'fixture-unavailable-v1',
          sourceLineKey: 'catalog:43',
          lineRevision: 1,
          quantity: 0,
          priceMinor: null,
          currency: null,
        );
        expect(unavailable.single[0], isNull);
        expect(unavailable.single[1], isNull);
        expect(unavailable.single[2], 0);

        await expectLater(
          _insertActual(
            connection,
            fixture,
            key: 'fixture-negative-qty',
            sourceLineKey: 'catalog:44',
            lineRevision: 1,
            quantity: -1,
            priceMinor: 1,
            currency: 'USD',
          ),
          throwsA(anything),
        );
        await expectLater(
          _insertActual(
            connection,
            fixture,
            key: 'fixture-negative-price',
            sourceLineKey: 'catalog:45',
            lineRevision: 1,
            quantity: 1,
            priceMinor: -1,
            currency: 'USD',
          ),
          throwsA(anything),
        );
        await expectLater(
          _insertActual(
            connection,
            fixture,
            key: 'fixture-unknown-currency',
            sourceLineKey: 'catalog:46',
            lineRevision: 1,
            quantity: 1,
            priceMinor: 1,
            currency: 'EUR',
          ),
          throwsA(anything),
        );
        await expectLater(
          _insertActual(
            connection,
            fixture,
            key: 'fixture-zero-with-price',
            sourceLineKey: 'catalog:47',
            lineRevision: 1,
            quantity: 0,
            priceMinor: 0,
            currency: 'USD',
          ),
          throwsA(anything),
        );

        await expectLater(
          _insertActual(
            connection,
            fixture,
            key: 'fixture-duplicate-line-revision',
            sourceLineKey: 'catalog:41',
            lineRevision: 1,
            quantity: 2,
            priceMinor: 1234567890123,
            currency: 'USD',
          ),
          throwsA(anything),
        );
        await expectLater(
          _insertActual(
            connection,
            fixture,
            key: 'fixture-duplicate-key',
            sourceLineKey: 'catalog:48',
            lineRevision: 1,
            quantity: 1,
            priceMinor: 3,
            currency: 'USD',
            eventKey: 'fixture-usd-v1',
          ),
          throwsA(anything),
        );
        final revised = await _insertActual(
          connection,
          fixture,
          key: 'fixture-usd-v2',
          sourceLineKey: 'catalog:41',
          lineRevision: 2,
          quantity: 2,
          priceMinor: 1234567890124,
          currency: 'USD',
        );
        expect(revised.single[0], 1234567890124);

        final beforeMutationAttempt = await connection.execute(
          Sql.named('''
          SELECT count(*) FROM delivery_unit_purchase_progress_events
          WHERE order_id=@orderId
        '''),
          parameters: {'orderId': fixture.orderId},
        );
        expect(beforeMutationAttempt.single[0], 5);
        await expectLater(
          connection.execute(
            Sql.named('''
            UPDATE delivery_unit_purchase_progress_events
            SET actual_quantity=99 WHERE event_key='fixture-usd-v1'
          '''),
          ),
          throwsA(anything),
        );
        await expectLater(
          connection.execute(
            Sql.named('''
            DELETE FROM delivery_unit_purchase_progress_events
            WHERE event_key='fixture-usd-v1'
          '''),
          ),
          throwsA(anything),
        );

        final currentOrderSnapshot = await connection.execute(
          Sql.named('SELECT snapshot FROM customer_orders WHERE order_id=@id'),
          parameters: {'id': fixture.orderId},
        );
        final currentUnitSnapshot = await connection.execute(
          Sql.named(
            'SELECT snapshot FROM delivery_units WHERE delivery_unit_id=@id',
          ),
          parameters: {'id': fixture.unitId},
        );
        expect(currentOrderSnapshot.single[0], originalOrderSnapshot.single[0]);
        expect(currentUnitSnapshot.single[0], originalUnitSnapshot.single[0]);
      } finally {
        if (schemaCreated) {
          await connection.execute('DROP SCHEMA "$schema" CASCADE');
        }
        await connection.close();
      }
    },
  );

  test('assigned courier reads only allocated stores and records immutable exact actuals', () async {
    final connection = await _connect(Platform.environment);
    final schema =
        't064_service_${pid}_${DateTime.now().microsecondsSinceEpoch}';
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
      final fixture = await _seedOrder(connection);
      final authorization = AuthorizationService(
        AuthorizationRepository(connection),
      );
      final assignment = DeliveryAssignmentService(
        connection: connection,
        authorization: authorization,
        eligibility: _EligibleFixture(),
      );
      await _grantScope(
        connection,
        accountId: fixture.adminId,
        resourceKey: DeliveryAssignmentService.settingsResourceKey,
        recordKey: DeliveryAssignmentService.settingsRecordKey,
      );
      await _grantScope(
        connection,
        accountId: fixture.adminId,
        resourceKey: DeliveryAssignmentService.dispatchResourceKey,
        recordKey: '${fixture.orderId}:${fixture.unitId}',
      );
      await _grantScope(
        connection,
        accountId: fixture.adminId,
        resourceKey: DeliveryAssignmentService.dispatchResourceKey,
        recordKey: '${fixture.orderId}:${fixture.secondUnitId}',
      );
      await assignment.updateSettings(
        actorAccountId: fixture.adminId,
        expectedRevision: 0,
        timeoutSeconds: 60,
      );
      final offered = await assignment.offer(
        actorAccountId: fixture.adminId,
        orderId: fixture.orderId,
        deliveryUnitId: fixture.unitId,
        targetAccountId: fixture.courierId,
        expectedOrderVersion: 0,
        expectedUnitVersion: 0,
        expectedOrderStatus: 'confirmed',
        expectedUnitStatus: 'available',
        idempotencyKey: 't064-assignment-offer',
        operationReference: 'fixture-t064-offer',
      );
      final acceptedFirst = await assignment.respond(
        courierAccountId: fixture.courierId,
        orderId: fixture.orderId,
        deliveryUnitId: fixture.unitId,
        offerReference: offered.offerReference,
        accept: true,
        expectedOrderVersion: offered.orderVersion,
        expectedUnitVersion: offered.unitVersion,
        expectedOrderStatus: offered.orderStatus,
        expectedUnitStatus: offered.unitStatus,
        idempotencyKey: 't064-assignment-accept',
      );
      final secondOffer = await assignment.offer(
        actorAccountId: fixture.adminId,
        orderId: fixture.orderId,
        deliveryUnitId: fixture.secondUnitId,
        targetAccountId: fixture.otherCourierId,
        expectedOrderVersion: acceptedFirst.orderVersion,
        expectedUnitVersion: 0,
        expectedOrderStatus: acceptedFirst.orderStatus,
        expectedUnitStatus: 'available',
        idempotencyKey: 't064-assignment-offer-unit-two',
        operationReference: 'fixture-t064-offer-unit-two',
      );
      final acceptedSecond = await assignment.respond(
        courierAccountId: fixture.otherCourierId,
        orderId: fixture.orderId,
        deliveryUnitId: fixture.secondUnitId,
        offerReference: secondOffer.offerReference,
        accept: true,
        expectedOrderVersion: secondOffer.orderVersion,
        expectedUnitVersion: secondOffer.unitVersion,
        expectedOrderStatus: secondOffer.orderStatus,
        expectedUnitStatus: secondOffer.unitStatus,
        idempotencyKey: 't064-assignment-accept-unit-two',
      );

      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) {
        unawaited(_handleHttpRequest(request, schema, fixture));
      });
      client = HttpClient();
      final base = Uri(
        scheme: 'http',
        host: server.address.address,
        port: server.port,
      );
      final progress = DeliveryPurchaseProgressService(connection: connection);
      final checklistPath =
          '/api/delivery/orders/${fixture.orderId}/units/${fixture.unitId}/purchase-checklist';
      final deniedChecklist = await _send(
        client,
        base,
        'GET',
        checklistPath,
        token: 't064-courier-b',
      );
      expect(deniedChecklist.statusCode, HttpStatus.forbidden);
      final otherUnitChecklist = await _send(
        client,
        base,
        'GET',
        '/api/delivery/orders/${fixture.orderId}/units/${fixture.secondUnitId}/purchase-checklist',
        token: 't064-courier-b',
      );
      expect(otherUnitChecklist.statusCode, HttpStatus.ok);
      expect(
        ((otherUnitChecklist.body['stores'] as List).single
            as Map<String, dynamic>)['storeId'],
        7030,
      );
      final wrongUnitChecklist = await _send(
        client,
        base,
        'GET',
        '/api/delivery/orders/${fixture.orderId}/units/${fixture.secondUnitId}/purchase-checklist',
        token: 't064-courier-a',
      );
      expect(wrongUnitChecklist.statusCode, HttpStatus.forbidden);
      final customerChecklist = await _send(
        client,
        base,
        'GET',
        checklistPath,
        token: 't064-customer',
      );
      expect(customerChecklist.statusCode, HttpStatus.unauthorized);
      final httpChecklist = await _send(
        client,
        base,
        'GET',
        checklistPath,
        token: 't064-courier-a',
      );
      expect(httpChecklist.statusCode, HttpStatus.ok);
      expect(httpChecklist.body.keys, {
        'orderId',
        'deliveryUnitId',
        'orderVersion',
        'unitVersion',
        'orderStatus',
        'unitStatus',
        'stores',
        'unresolvedLines',
      });
      final httpStores = httpChecklist.body['stores'] as List;
      expect(httpStores, hasLength(2));
      final httpLines = httpStores
          .expand((store) => (store as Map<String, dynamic>)['lines'] as List)
          .cast<Map<String, dynamic>>()
          .toList();
      expect(httpLines.map((line) => line['lineKey']).toSet(), {
        'catalog:41',
        'catalog:42',
      });
      expect(
        (httpLines.singleWhere(
                  (line) => line['lineKey'] == 'catalog:41',
                )['originalPrices']
                as List)
            .first,
        {
          'currency': 'USD',
          'originalUnitPriceMinor': '1000',
          'effectiveUnitPriceMinor': '1000',
        },
      );
      final checklist = await progress.readChecklist(
        courierAccountId: fixture.courierId,
        orderId: fixture.orderId,
        deliveryUnitId: fixture.unitId,
      );
      expect(checklist.stores, hasLength(2));
      expect(
        checklist.stores.map((store) => '${store.storeId}:${store.branchId}'),
        {'700:701', '702:703'},
      );
      expect(
        checklist.stores
            .expand((store) => store.lines)
            .map((line) => line.sourceLineKey)
            .toSet(),
        {'catalog:41', 'catalog:42'},
      );
      expect(checklist.unresolvedLines.single.sourceLineKey, 'custom:91');
      expect(checklist.orderVersion, acceptedSecond.orderVersion);
      final wrongUnitActual = await _send(
        client,
        base,
        'PUT',
        '$checklistPath/lines/catalog:43',
        token: 't064-courier-a',
        body: {
          'expectedOrderVersion': checklist.orderVersion,
          'expectedUnitVersion': checklist.unitVersion,
          'expectedActualRevision': 0,
          'actualQuantity': 1,
          'actualUnitPriceMinor': '2000',
          'currency': 'USD',
          'idempotencyKey': 't064-wrong-unit-line',
        },
      );
      expect(wrongUnitActual.statusCode, HttpStatus.forbidden);
      final stillAccepted = await connection.execute(
        Sql.named(
          'SELECT status FROM delivery_units WHERE delivery_unit_id=@id',
        ),
        parameters: {'id': fixture.unitId},
      );
      expect(stillAccepted.single[0], 'accepted');
      final otherCourierChecklist = await progress.readChecklist(
        courierAccountId: fixture.otherCourierId,
        orderId: fixture.orderId,
        deliveryUnitId: fixture.secondUnitId,
      );
      expect(otherCourierChecklist.stores, hasLength(1));
      expect(otherCourierChecklist.stores.single.storeId, 7030);
      expect(
        otherCourierChecklist.stores.single.lines.single.sourceLineKey,
        'catalog:43',
      );
      await expectLater(
        progress.readChecklist(
          courierAccountId: fixture.otherCourierId,
          orderId: fixture.orderId,
          deliveryUnitId: fixture.unitId,
        ),
        throwsA(isA<DeliveryPurchaseProgressAuthorizationException>()),
      );
      final initialOrderSnapshot = await connection.execute(
        Sql.named('SELECT snapshot FROM customer_orders WHERE order_id=@id'),
        parameters: {'id': fixture.orderId},
      );
      final initialUnitSnapshot = await connection.execute(
        Sql.named(
          'SELECT snapshot FROM delivery_units WHERE delivery_unit_id=@id',
        ),
        parameters: {'id': fixture.unitId},
      );

      final wrongCourierVisit = await _send(
        client,
        base,
        'PUT',
        '$checklistPath/stores/700/branches/701/visit',
        token: 't064-courier-b',
        body: {
          'visited': true,
          'expectedOrderVersion': checklist.orderVersion,
          'expectedUnitVersion': checklist.unitVersion,
          'idempotencyKey': 't064-wrong-courier-visit',
        },
      );
      expect(wrongCourierVisit.statusCode, HttpStatus.forbidden);

      final visit = await progress.recordBranchVisit(
        courierAccountId: fixture.courierId,
        orderId: fixture.orderId,
        deliveryUnitId: fixture.unitId,
        storeId: 700,
        branchId: 701,
        expectedOrderVersion: checklist.orderVersion,
        expectedUnitVersion: checklist.unitVersion,
        idempotencyKey: 't064-visit-branch-701',
      );
      expect(visit.idempotentReplay, isFalse);
      final replayedVisit = await progress.recordBranchVisit(
        courierAccountId: fixture.courierId,
        orderId: fixture.orderId,
        deliveryUnitId: fixture.unitId,
        storeId: 700,
        branchId: 701,
        expectedOrderVersion: checklist.orderVersion,
        expectedUnitVersion: checklist.unitVersion,
        idempotencyKey: 't064-visit-branch-701',
      );
      expect(replayedVisit.idempotentReplay, isTrue);
      expect(replayedVisit.visitedAtUtc, visit.visitedAtUtc);
      final purchaseChecklist = await progress.readChecklist(
        courierAccountId: fixture.courierId,
        orderId: fixture.orderId,
        deliveryUnitId: fixture.unitId,
      );
      expect(purchaseChecklist.unitStatus, 'purchasing');
      final httpVisit = await _send(
        client,
        base,
        'PUT',
        '$checklistPath/stores/702/branches/703/visit',
        token: 't064-courier-a',
        body: {
          'visited': true,
          'expectedOrderVersion': purchaseChecklist.orderVersion,
          'expectedUnitVersion': purchaseChecklist.unitVersion,
          'idempotencyKey': 't064-http-visit-branch-703',
        },
      );
      expect(httpVisit.statusCode, HttpStatus.ok);
      expect(httpVisit.body.keys, {'visit'});
      expect((httpVisit.body['visit'] as Map)['branchId'], 703);
      final malformedVisit = await _send(
        client,
        base,
        'PUT',
        '$checklistPath/stores/702/branches/703/visit',
        token: 't064-courier-a',
        body: {
          'visited': true,
          'expectedOrderVersion': purchaseChecklist.orderVersion,
          'expectedUnitVersion': purchaseChecklist.unitVersion,
          'idempotencyKey': 't064-http-visit-spoof',
          'actorAccountId': fixture.adminId,
        },
      );
      expect(malformedVisit.statusCode, HttpStatus.badRequest);
      final staleVisit = await _send(
        client,
        base,
        'PUT',
        '$checklistPath/stores/702/branches/703/visit',
        token: 't064-courier-a',
        body: {
          'visited': true,
          'expectedOrderVersion': checklist.orderVersion,
          'expectedUnitVersion': checklist.unitVersion,
          'idempotencyKey': 't064-http-stale-visit',
        },
      );
      expect(staleVisit.statusCode, HttpStatus.conflict);

      final actual = await progress.recordLineActual(
        courierAccountId: fixture.courierId,
        orderId: fixture.orderId,
        deliveryUnitId: fixture.unitId,
        sourceLineKey: 'catalog:41',
        expectedOrderVersion: purchaseChecklist.orderVersion,
        expectedUnitVersion: purchaseChecklist.unitVersion,
        expectedActualRevision: 0,
        actualQuantity: 2,
        actualUnitPriceMinor: '1001',
        currency: 'USD',
        idempotencyKey: 't064-line-41-actual-v1',
      );
      expect(actual.actual.unitPriceMinor, '1001');
      expect(actual.actual.currency, 'USD');
      expect(actual.actual.quantity, 2);
      expect(actual.requiresCustomerApproval, isTrue);
      final replay = await progress.recordLineActual(
        courierAccountId: fixture.courierId,
        orderId: fixture.orderId,
        deliveryUnitId: fixture.unitId,
        sourceLineKey: 'catalog:41',
        expectedOrderVersion: purchaseChecklist.orderVersion,
        expectedUnitVersion: purchaseChecklist.unitVersion,
        expectedActualRevision: 0,
        actualQuantity: 2,
        actualUnitPriceMinor: '1001',
        currency: 'USD',
        idempotencyKey: 't064-line-41-actual-v1',
      );
      expect(replay.idempotentReplay, isTrue);
      final httpUsdReplay = await _send(
        client,
        base,
        'PUT',
        '$checklistPath/lines/catalog:41',
        token: 't064-courier-a',
        body: {
          'expectedOrderVersion': purchaseChecklist.orderVersion,
          'expectedUnitVersion': purchaseChecklist.unitVersion,
          'expectedActualRevision': 0,
          'actualQuantity': 2,
          'actualUnitPriceMinor': '1001',
          'currency': 'USD',
          'idempotencyKey': 't064-line-41-actual-v1',
        },
      );
      expect(httpUsdReplay.statusCode, HttpStatus.ok);
      expect(httpUsdReplay.body['requiresCustomerApproval'], isTrue);
      final usdReplayActual = httpUsdReplay.body['actual'] as Map;
      expect(usdReplayActual['unitPriceMinor'], '1001');
      expect(usdReplayActual['currency'], 'USD');
      expect(usdReplayActual['quantity'], 2);
      await expectLater(
        progress.recordLineActual(
          courierAccountId: fixture.courierId,
          orderId: fixture.orderId,
          deliveryUnitId: fixture.unitId,
          sourceLineKey: 'catalog:41',
          expectedOrderVersion: purchaseChecklist.orderVersion,
          expectedUnitVersion: purchaseChecklist.unitVersion,
          expectedActualRevision: 0,
          actualQuantity: 2,
          actualUnitPriceMinor: '1002',
          currency: 'USD',
          idempotencyKey: 't064-line-41-actual-v1',
        ),
        throwsA(isA<DeliveryPurchaseProgressConflictException>()),
      );

      final wrongCourierActual = await _send(
        client,
        base,
        'PUT',
        '$checklistPath/lines/catalog:42',
        token: 't064-courier-b',
        body: {
          'expectedOrderVersion': purchaseChecklist.orderVersion,
          'expectedUnitVersion': purchaseChecklist.unitVersion,
          'expectedActualRevision': 0,
          'actualQuantity': 0,
          'actualUnitPriceMinor': null,
          'currency': null,
          'idempotencyKey': 't064-http-wrong-courier-actual',
        },
      );
      expect(wrongCourierActual.statusCode, HttpStatus.forbidden);
      final unavailable = await _send(
        client,
        base,
        'PUT',
        '$checklistPath/lines/catalog:42',
        token: 't064-courier-a',
        body: {
          'expectedOrderVersion': purchaseChecklist.orderVersion,
          'expectedUnitVersion': purchaseChecklist.unitVersion,
          'expectedActualRevision': 0,
          'actualQuantity': 0,
          'actualUnitPriceMinor': null,
          'currency': null,
          'idempotencyKey': 't064-http-line-42-unavailable',
        },
      );
      expect(unavailable.statusCode, HttpStatus.ok);
      expect(unavailable.body['requiresCustomerApproval'], isTrue);
      final unavailableActual = unavailable.body['actual'] as Map;
      expect(unavailableActual.keys, {
        'revision',
        'quantity',
        'unitPriceMinor',
        'currency',
        'updatedAtUtc',
      });
      expect(unavailableActual['quantity'], 0);
      expect(unavailableActual['unitPriceMinor'], isNull);
      expect(unavailableActual['currency'], isNull);
      final exactLbp = await _send(
        client,
        base,
        'PUT',
        '$checklistPath/lines/catalog:42',
        token: 't064-courier-a',
        body: {
          'expectedOrderVersion': purchaseChecklist.orderVersion,
          'expectedUnitVersion': purchaseChecklist.unitVersion,
          'expectedActualRevision': 1,
          'actualQuantity': 3,
          'actualUnitPriceMinor': '1234567890123',
          'currency': 'LBP',
          'idempotencyKey': 't064-http-line-42-lbp-v2',
        },
      );
      expect(exactLbp.statusCode, HttpStatus.ok);
      expect(exactLbp.body['requiresCustomerApproval'], isFalse);
      final lbpActual = exactLbp.body['actual'] as Map;
      expect(lbpActual['unitPriceMinor'], '1234567890123');
      expect(lbpActual['currency'], 'LBP');
      expect(lbpActual['quantity'], 3);
      final exactLbpReplay = await _send(
        client,
        base,
        'PUT',
        '$checklistPath/lines/catalog:42',
        token: 't064-courier-a',
        body: {
          'expectedOrderVersion': purchaseChecklist.orderVersion,
          'expectedUnitVersion': purchaseChecklist.unitVersion,
          'expectedActualRevision': 1,
          'actualQuantity': 3,
          'actualUnitPriceMinor': '1234567890123',
          'currency': 'LBP',
          'idempotencyKey': 't064-http-line-42-lbp-v2',
        },
      );
      expect(exactLbpReplay.statusCode, HttpStatus.ok);
      expect(exactLbpReplay.body.keys, {'actual', 'requiresCustomerApproval'});
      expect(
        (exactLbpReplay.body['actual'] as Map)['revision'],
        (exactLbp.body['actual'] as Map)['revision'],
      );
      final replayEventCount = await connection.execute(
        Sql.named('''
          SELECT count(*) FROM delivery_unit_purchase_progress_events
          WHERE order_id=@orderId AND actor_account_id=@actorId
            AND delivery_unit_id=@unitId AND source_line_key='catalog:42'
            AND event_kind='line_actual' AND line_revision=2
        '''),
        parameters: {
          'orderId': fixture.orderId,
          'actorId': fixture.courierId,
          'unitId': fixture.unitId,
        },
      );
      expect(replayEventCount.single[0], 1);
      final malformedAmount = await _send(
        client,
        base,
        'PUT',
        '$checklistPath/lines/catalog:42',
        token: 't064-courier-a',
        body: {
          'expectedOrderVersion': purchaseChecklist.orderVersion,
          'expectedUnitVersion': purchaseChecklist.unitVersion,
          'expectedActualRevision': 2,
          'actualQuantity': 3,
          'actualUnitPriceMinor': '1.2',
          'currency': 'LBP',
          'idempotencyKey': 't064-http-line-42-malformed',
        },
      );
      expect(malformedAmount.statusCode, HttpStatus.badRequest);
      final negativeQuantity = await _send(
        client,
        base,
        'PUT',
        '$checklistPath/lines/catalog:42',
        token: 't064-courier-a',
        body: {
          'expectedOrderVersion': purchaseChecklist.orderVersion,
          'expectedUnitVersion': purchaseChecklist.unitVersion,
          'expectedActualRevision': 2,
          'actualQuantity': -1,
          'actualUnitPriceMinor': '100',
          'currency': 'LBP',
          'idempotencyKey': 't064-http-line-42-negative-quantity',
        },
      );
      expect(negativeQuantity.statusCode, HttpStatus.badRequest);
      final concurrentActuals = await Future.wait([
        _send(
          client,
          base,
          'PUT',
          '$checklistPath/lines/catalog:42',
          token: 't064-courier-a',
          body: {
            'expectedOrderVersion': purchaseChecklist.orderVersion,
            'expectedUnitVersion': purchaseChecklist.unitVersion,
            'expectedActualRevision': 2,
            'actualQuantity': 3,
            'actualUnitPriceMinor': '1234567890124',
            'currency': 'LBP',
            'idempotencyKey': 't064-http-line-42-race-a',
          },
        ),
        _send(
          client,
          base,
          'PUT',
          '$checklistPath/lines/catalog:42',
          token: 't064-courier-a',
          body: {
            'expectedOrderVersion': purchaseChecklist.orderVersion,
            'expectedUnitVersion': purchaseChecklist.unitVersion,
            'expectedActualRevision': 2,
            'actualQuantity': 3,
            'actualUnitPriceMinor': '1234567890125',
            'currency': 'LBP',
            'idempotencyKey': 't064-http-line-42-race-b',
          },
        ),
      ]);
      expect(
        concurrentActuals.map((response) => response.statusCode).toList()
          ..sort(),
        [HttpStatus.ok, HttpStatus.conflict],
      );

      final refreshed = await progress.readChecklist(
        courierAccountId: fixture.courierId,
        orderId: fixture.orderId,
        deliveryUnitId: fixture.unitId,
      );
      expect(refreshed.unitStatus, 'purchasing');
      expect(
        refreshed.stores
            .expand((store) => store.lines)
            .firstWhere((line) => line.sourceLineKey == 'catalog:41')
            .actual
            ?.unitPriceMinor,
        '1001',
      );
      final currentOrderSnapshot = await connection.execute(
        Sql.named('SELECT snapshot FROM customer_orders WHERE order_id=@id'),
        parameters: {'id': fixture.orderId},
      );
      final currentUnitSnapshot = await connection.execute(
        Sql.named(
          'SELECT snapshot FROM delivery_units WHERE delivery_unit_id=@id',
        ),
        parameters: {'id': fixture.unitId},
      );
      expect(currentOrderSnapshot.single[0], initialOrderSnapshot.single[0]);
      expect(currentUnitSnapshot.single[0], initialUnitSnapshot.single[0]);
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

Future<void> _handleHttpRequest(
  HttpRequest request,
  String schema,
  _ProgressFixture fixture,
) async {
  Connection? connection;
  try {
    final token = request.headers.value(HttpHeaders.authorizationHeader);
    final claims = _httpClaims(token, fixture);
    if (claims == null) {
      request.response.statusCode = HttpStatus.unauthorized;
      await request.response.close();
      return;
    }
    connection = await _connect(Platform.environment);
    await connection.execute('SET search_path TO "$schema"');
    await DeliveryPurchaseProgressRoutes(
      DeliveryPurchaseProgressService(connection: connection),
    ).handle(request, claims: claims);
  } catch (_) {
    try {
      request.response.statusCode = HttpStatus.internalServerError;
      await request.response.close();
    } on Object {
      // The route may have already closed the response.
    }
  } finally {
    await connection?.close();
  }
}

SessionClaims? _httpClaims(String? authorization, _ProgressFixture fixture) {
  if (authorization == null || !authorization.startsWith('Bearer ')) {
    return null;
  }
  final token = authorization.substring('Bearer '.length);
  final principal = switch (token) {
    't064-courier-a' => (fixture.courierId, SessionPrincipalKind.employee),
    't064-courier-b' => (fixture.otherCourierId, SessionPrincipalKind.employee),
    't064-customer' => (fixture.courierId, SessionPrincipalKind.customer),
    _ => null,
  };
  if (principal == null) return null;
  return SessionClaims(
    sessionId: 1,
    accountId: principal.$1,
    deviceId: null,
    expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
    principalKind: principal.$2,
  );
}

Future<_HttpResponse> _send(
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
  final text = await response.transform(utf8.decoder).join();
  return _HttpResponse(
    response.statusCode,
    text.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(text) as Map<String, dynamic>,
  );
}

final class _HttpResponse {
  const _HttpResponse(this.statusCode, this.body);

  final int statusCode;
  final Map<String, dynamic> body;
}

Future<Result> _insertActual(
  Connection connection,
  _ProgressFixture fixture, {
  required String key,
  required String sourceLineKey,
  required int lineRevision,
  required int quantity,
  required int? priceMinor,
  required String? currency,
  String? eventKey,
}) => connection.execute(
  Sql.named('''
    INSERT INTO delivery_unit_purchase_progress_events
      (order_id, delivery_unit_id, actor_account_id, event_kind, event_key,
       request_hash, operation_reference, branch_id, source_line_key,
       line_revision, actual_quantity, actual_unit_price_minor, currency,
       event_snapshot)
    VALUES (@orderId, @unitId, @actorId, 'line_actual', @eventKey, @hash,
            @operationReference, 701, @lineKey, @revision, @quantity,
            @priceMinor, @currency, @snapshot::jsonb)
    RETURNING actual_unit_price_minor, currency, actual_quantity
  '''),
  parameters: {
    'orderId': fixture.orderId,
    'unitId': fixture.unitId,
    'actorId': fixture.courierId,
    'eventKey': eventKey ?? key,
    'hash': _hash(key),
    'operationReference': key,
    'lineKey': sourceLineKey,
    'revision': lineRevision,
    'quantity': quantity,
    'priceMinor': priceMinor,
    'currency': currency,
    'snapshot': jsonEncode({'line': sourceLineKey, 'quantity': quantity}),
  },
);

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

Future<_ProgressFixture> _seedOrder(Connection connection) async {
  final customer = await AccountRepository(connection)
      .createAccount(roleKey: 'customer', status: 't064-fixture-active');
  final courier = await AccountRepository(connection)
      .createAccount(roleKey: 'delivery', status: 't064-fixture-active');
  final otherCourier = await AccountRepository(connection)
      .createAccount(roleKey: 'delivery', status: 't064-fixture-active');
  final admin = await AccountRepository(connection)
      .createAccount(roleKey: 'super_admin', status: 't064-fixture-active');
  final address = await CustomerAddressRepository(connection).createOwned(
    customerAccountId: customer.accountId,
    input: const CustomerAddressInput(
      label: 'Home',
      addressText: 'T064 fixture address',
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
  final order = await connection.execute(
    Sql.named('''
      INSERT INTO customer_orders
        (customer_account_id, quote_id, idempotency_key, request_hash,
         settings_revision, customer_cart_version, customer_address_id,
         snapshot, payment_method, payment_currency, delivery_mode,
         delivery_timezone, status)
      VALUES (@customerId, @quoteId, @key, @hash, 0, 0, @addressId,
              @snapshot::jsonb,
              'cash_on_delivery', 'USD', 'immediate', 'Asia/Beirut',
              'confirmed')
      RETURNING order_id
    '''),
    parameters: {
      'customerId': customer.accountId,
      'quoteId': quote.single[0],
      'key': 't064-order-${DateTime.now().microsecondsSinceEpoch}',
      'hash': _hash('order-${DateTime.now().microsecondsSinceEpoch}'),
      'addressId': address.addressId,
      'snapshot': jsonEncode(_orderSnapshot()),
    },
  );
  final orderId = order.single[0] as int;
  await connection.execute(
    Sql.named('''
      INSERT INTO customer_order_events
        (order_id, event_key, event_kind, actor_account_id, event_snapshot)
      VALUES (@orderId, 't064-confirmed', 'confirmed', @customerId,
              '{}'::jsonb)
    '''),
    parameters: {'orderId': orderId, 'customerId': customer.accountId},
  );
  final unit = await connection.execute(
    Sql.named('''
      INSERT INTO delivery_units (order_id, unit_number, status, snapshot)
      VALUES (@orderId, 1, 'available', '{"original":"unit-snapshot"}'::jsonb)
      RETURNING delivery_unit_id
    '''),
    parameters: {'orderId': orderId},
  );
  final secondUnit = await connection.runTx((tx) async {
    await tx.execute(
      Sql.named('''
        SELECT set_config('app.delivery_unit_actor_account_id', @actorId, TRUE),
               set_config('app.delivery_unit_actor_kind', 'assignment_service', TRUE),
               set_config('app.delivery_unit_operation_key', 't064-fixture-unit', TRUE)
      '''),
      parameters: {'actorId': '${admin.accountId}'},
    );
    return tx.execute(
      Sql.named('''
        INSERT INTO delivery_units (order_id, unit_number, status, snapshot)
        VALUES (@orderId, 2, 'available', '{"original":"unit-two-snapshot"}'::jsonb)
        RETURNING delivery_unit_id
      '''),
      parameters: {'orderId': orderId},
    );
  });
  for (final allocation in [
    (unit.single[0] as int, 'catalog:41', 2),
    (unit.single[0] as int, 'catalog:42', 3),
    (unit.single[0] as int, 'custom:91', 4),
    (secondUnit.single[0] as int, 'catalog:43', 1),
  ]) {
    await connection.execute(
      Sql.named('''
        INSERT INTO delivery_unit_lines
          (delivery_unit_id, order_id, source_line_key, quantity)
        VALUES (@unitId, @orderId, @lineKey, @quantity)
      '''),
      parameters: {
        'unitId': allocation.$1,
        'orderId': orderId,
        'lineKey': allocation.$2,
        'quantity': allocation.$3,
      },
    );
  }
  return _ProgressFixture(
    orderId: orderId,
    unitId: unit.single[0] as int,
    secondUnitId: secondUnit.single[0] as int,
    courierId: courier.accountId,
    otherCourierId: otherCourier.accountId,
    adminId: admin.accountId,
  );
}

Map<String, Object?> _orderSnapshot() => {
  'original': 'order-snapshot',
  'cart': {
    'lines': [
      {
        'cartLineId': 41,
        'storeId': 700,
        'storeNameAr': 'متجر ألف',
        'storeNameEn': 'Store Alpha',
        'branchId': 701,
        'branchAddress': 'Address Alpha',
        'productId': 801,
        'productNameAr': 'صنف ألف',
        'productNameEn': 'Item Alpha',
        'customerNote': 'fixture note',
        'quantity': 2,
        'prices': [
          {
            'currency': 'USD',
            'originalUnitPriceMinor': '1000',
            'effectiveUnitPriceMinor': '1000',
          },
          {
            'currency': 'LBP',
            'originalUnitPriceMinor': '89000',
            'effectiveUnitPriceMinor': '89000',
          },
        ],
      },
      {
        'cartLineId': 42,
        'storeId': 702,
        'storeNameAr': 'متجر باء',
        'storeNameEn': 'Store Beta',
        'branchId': 703,
        'branchAddress': 'Address Beta',
        'productId': 802,
        'productNameAr': 'صنف باء',
        'productNameEn': 'Item Beta',
        'customerNote': '',
        'quantity': 3,
        'prices': [
          {
            'currency': 'LBP',
            'originalUnitPriceMinor': '1234567890123',
            'effectiveUnitPriceMinor': '1234567890123',
          },
        ],
      },
      {
        'cartLineId': 43,
        'storeId': 7030,
        'storeNameAr': 'متجر جيم',
        'storeNameEn': 'Store Gamma',
        'branchId': 7031,
        'branchAddress': 'Address Gamma',
        'productId': 803,
        'productNameAr': 'صنف جيم',
        'productNameEn': 'Item Gamma',
        'customerNote': '',
        'quantity': 1,
        'prices': [
          {
            'currency': 'USD',
            'originalUnitPriceMinor': '2000',
            'effectiveUnitPriceMinor': '2000',
          },
        ],
      },
    ],
    'customLines': [
      {
        'customLineId': 91,
        'quantity': 4,
        'sourceStoreName': 'User-entered source',
        'description': 'Custom requested line',
      },
    ],
  },
};

Future<void> _grantScope(
  Connection connection, {
  required int accountId,
  required String resourceKey,
  required String recordKey,
}) async {
  await connection.execute(
    Sql.named('''
      INSERT INTO account_resource_scopes (account_id, resource_key, record_key)
      VALUES (@accountId, @resourceKey, @recordKey)
      ON CONFLICT DO NOTHING
    '''),
    parameters: {
      'accountId': accountId,
      'resourceKey': resourceKey,
      'recordKey': recordKey,
    },
  );
}

final class _EligibleFixture implements DeliveryCourierEligibilityProvider {
  @override
  Future<DeliveryCourierEligibilityResult> assess({
    required int orderId,
    required int deliveryUnitId,
    required int courierAccountId,
  }) async => DeliveryCourierEligibilityResult.eligible;
}

String _hash(String value) => List.filled(64, 'a').join();

final class _ProgressFixture {
  const _ProgressFixture({
    required this.orderId,
    required this.unitId,
    required this.secondUnitId,
    required this.courierId,
    required this.otherCourierId,
    required this.adminId,
  });

  final int orderId;
  final int unitId;
  final int secondUnitId;
  final int courierId;
  final int otherCourierId;
  final int adminId;
}
