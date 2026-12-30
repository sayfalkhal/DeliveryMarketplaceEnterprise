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
import 'package:delivery_marketplace_api/delivery_orders/delivery_assignment_service.dart';
import 'package:delivery_marketplace_api/delivery_orders/delivery_order_execution_service.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/http/delivery_orders/delivery_assignment_routes.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test(
    'assignment fails closed without timeout policy or trusted eligibility',
    () async {
      final connection = await _connect(Platform.environment);
      final schema =
          't063_policy_${pid}_${DateTime.now().microsecondsSinceEpoch}';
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
        await _grantScope(
          connection,
          accountId: fixture.adminId,
          resourceKey: DeliveryAssignmentService.dispatchResourceKey,
          recordKey: '${fixture.orderId}:${fixture.unitId}',
        );
        final eligibility = _FixtureEligibility(
          DeliveryCourierEligibilityResult.eligible,
        );
        final service = _service(connection, eligibility);

        final settings = await service.readSettings(
          actorAccountId: fixture.adminId,
        );
        expect(settings.timeoutSeconds, isNull);
        await expectLater(
          service.offer(
            actorAccountId: fixture.adminId,
            orderId: fixture.orderId,
            deliveryUnitId: fixture.unitId,
            targetAccountId: fixture.courierAId,
            expectedOrderVersion: 0,
            expectedUnitVersion: 0,
            expectedOrderStatus: 'confirmed',
            expectedUnitStatus: 'available',
            idempotencyKey: 't063-unconfigured-timeout',
            operationReference: 'fixture-unconfigured-timeout',
          ),
          throwsA(isA<DeliveryAssignmentPolicyNotConfiguredException>()),
        );
        expect(eligibility.calls, 0);
        expect(await _unitState(connection, fixture.unitId), [
          'available',
          0,
          null,
        ]);

        await service.updateSettings(
          actorAccountId: fixture.adminId,
          expectedRevision: settings.revision,
          timeoutSeconds: 30,
        );
        final unavailable = _service(
          connection,
          _FixtureEligibility(DeliveryCourierEligibilityResult.unavailable),
        );
        await expectLater(
          unavailable.offer(
            actorAccountId: fixture.adminId,
            orderId: fixture.orderId,
            deliveryUnitId: fixture.unitId,
            targetAccountId: fixture.courierAId,
            expectedOrderVersion: 0,
            expectedUnitVersion: 0,
            expectedOrderStatus: 'confirmed',
            expectedUnitStatus: 'available',
            idempotencyKey: 't063-unavailable-eligibility',
            operationReference: 'fixture-unavailable-eligibility',
          ),
          throwsA(isA<DeliveryAssignmentEligibilityUnavailableException>()),
        );
        expect(await _unitState(connection, fixture.unitId), [
          'available',
          0,
          null,
        ]);

        final ineligible = _service(
          connection,
          _FixtureEligibility(DeliveryCourierEligibilityResult.ineligible),
        );
        await expectLater(
          ineligible.offer(
            actorAccountId: fixture.adminId,
            orderId: fixture.orderId,
            deliveryUnitId: fixture.unitId,
            targetAccountId: fixture.courierAId,
            expectedOrderVersion: 0,
            expectedUnitVersion: 0,
            expectedOrderStatus: 'confirmed',
            expectedUnitStatus: 'available',
            idempotencyKey: 't063-ineligible-courier',
            operationReference: 'fixture-ineligible-courier',
          ),
          throwsA(isA<DeliveryAssignmentIneligibleException>()),
        );
        expect(await _unitState(connection, fixture.unitId), [
          'available',
          0,
          null,
        ]);
        expect(await _transitionCount(connection, fixture.orderId), 0);
      } finally {
        if (schemaCreated)
          await connection.execute('DROP SCHEMA "$schema" CASCADE');
        await connection.close();
      }
    },
  );

  test('exact dispatch scope and caller-only offer listing', () async {
    final connection = await _connect(Platform.environment);
    final schema = 't063_scope_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;
    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );
      final first = await _seedOrder(connection);
      final second = await _seedOrder(connection);
      final service = _service(
        connection,
        _FixtureEligibility(DeliveryCourierEligibilityResult.eligible),
      );
      await service.updateSettings(
        actorAccountId: first.adminId,
        expectedRevision: 0,
        timeoutSeconds: 60,
      );

      // A permission without exact order/unit scope cannot dispatch.
      await expectLater(
        service.offer(
          actorAccountId: first.adminId,
          orderId: first.orderId,
          deliveryUnitId: first.unitId,
          targetAccountId: first.courierAId,
          expectedOrderVersion: 0,
          expectedUnitVersion: 0,
          expectedOrderStatus: 'confirmed',
          expectedUnitStatus: 'available',
          idempotencyKey: 't063-denied-scope',
          operationReference: 'fixture-denied-scope',
        ),
        throwsA(isA<DeliveryAssignmentAuthorizationException>()),
      );
      expect(await _unitState(connection, first.unitId), [
        'available',
        0,
        null,
      ]);

      await _grantScope(
        connection,
        accountId: first.adminId,
        resourceKey: DeliveryAssignmentService.dispatchResourceKey,
        recordKey: '${first.orderId}:${first.unitId}',
      );
      await _grantScope(
        connection,
        accountId: first.adminId,
        resourceKey: DeliveryAssignmentService.dispatchResourceKey,
        recordKey: '${second.orderId}:${second.unitId}',
      );
      final firstOffer = await service.offer(
        actorAccountId: first.adminId,
        orderId: first.orderId,
        deliveryUnitId: first.unitId,
        targetAccountId: first.courierAId,
        expectedOrderVersion: 0,
        expectedUnitVersion: 0,
        expectedOrderStatus: 'confirmed',
        expectedUnitStatus: 'available',
        idempotencyKey: 't063-offer-courier-a',
        operationReference: 'fixture-offer-courier-a',
      );
      final secondOffer = await service.offer(
        actorAccountId: first.adminId,
        orderId: second.orderId,
        deliveryUnitId: second.unitId,
        targetAccountId: second.courierBId,
        expectedOrderVersion: 0,
        expectedUnitVersion: 0,
        expectedOrderStatus: 'confirmed',
        expectedUnitStatus: 'available',
        idempotencyKey: 't063-offer-courier-b',
        operationReference: 'fixture-offer-courier-b',
      );
      expect(firstOffer.expiresAtUtc.isAfter(firstOffer.offeredAtUtc), isTrue);
      expect(
        secondOffer.expiresAtUtc.isAfter(secondOffer.offeredAtUtc),
        isTrue,
      );

      final courierAOffers = await service.listOffers(
        courierAccountId: first.courierAId,
      );
      final courierBOffers = await service.listOffers(
        courierAccountId: second.courierBId,
      );
      final noOffers = await service.listOffers(
        courierAccountId: first.courierBId,
      );
      expect(courierAOffers.map((offer) => offer.orderId), [first.orderId]);
      expect(courierBOffers.map((offer) => offer.orderId), [second.orderId]);
      expect(noOffers, isEmpty);
      await expectLater(
        service.listOffers(courierAccountId: first.adminId),
        throwsA(isA<DeliveryAssignmentAuthorizationException>()),
      );

      final eventActors = await connection.execute(
        Sql.named('''
          SELECT actor_account_id FROM customer_order_events
          WHERE order_id=@orderId AND operation_key='offer'
        '''),
        parameters: {'orderId': first.orderId},
      );
      expect(eventActors.single[0], first.adminId);
    } finally {
      if (schemaCreated)
        await connection.execute('DROP SCHEMA "$schema" CASCADE');
      await connection.close();
    }
  });

  test(
    'expired offer rejects accept, expires once, and can be reassigned',
    () async {
      final connection = await _connect(Platform.environment);
      final schema =
          't063_expiry_${pid}_${DateTime.now().microsecondsSinceEpoch}';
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
        await _grantScope(
          connection,
          accountId: fixture.adminId,
          resourceKey: DeliveryAssignmentService.dispatchResourceKey,
          recordKey: '${fixture.orderId}:${fixture.unitId}',
        );
        final service = _service(
          connection,
          _FixtureEligibility(DeliveryCourierEligibilityResult.eligible),
        );
        await service.updateSettings(
          actorAccountId: fixture.adminId,
          expectedRevision: 0,
          timeoutSeconds: 60,
        );
        final offer = await service.offer(
          actorAccountId: fixture.adminId,
          orderId: fixture.orderId,
          deliveryUnitId: fixture.unitId,
          targetAccountId: fixture.courierAId,
          expectedOrderVersion: 0,
          expectedUnitVersion: 0,
          expectedOrderStatus: 'confirmed',
          expectedUnitStatus: 'available',
          idempotencyKey: 't063-expiring-offer',
          operationReference: 'fixture-expiring-offer',
        );
        await connection.execute(
          Sql.named('''
          UPDATE delivery_units SET offer_expires_at=now() - INTERVAL '1 second'
          WHERE delivery_unit_id=@unitId
        '''),
          parameters: {'unitId': fixture.unitId},
        );
        expect(
          await service.listOffers(courierAccountId: fixture.courierAId),
          isEmpty,
        );
        await expectLater(
          service.respond(
            courierAccountId: fixture.courierAId,
            orderId: fixture.orderId,
            deliveryUnitId: fixture.unitId,
            offerReference: offer.offerReference,
            accept: true,
            expectedOrderVersion: offer.orderVersion,
            expectedUnitVersion: offer.unitVersion,
            expectedOrderStatus: offer.orderStatus,
            expectedUnitStatus: offer.unitStatus,
            idempotencyKey: 't063-expired-accept-after-list',
          ),
          throwsA(isA<DeliveryOrderExecutionConflictException>()),
        );
        final state = await _unitState(connection, fixture.unitId);
        expect(state, ['available', 2, null]);
        final expiredEvents = await connection.execute(
          Sql.named('''
          SELECT count(*) FROM customer_order_events
          WHERE order_id=@orderId AND operation_key='expireOffer'
        '''),
          parameters: {'orderId': fixture.orderId},
        );
        expect(expiredEvents.single[0], 1);
        expect(await _orderCount(connection, fixture.orderId), 1);

        final reassigned = await service.offer(
          actorAccountId: fixture.adminId,
          orderId: fixture.orderId,
          deliveryUnitId: fixture.unitId,
          targetAccountId: fixture.courierBId,
          expectedOrderVersion: state[1] as int,
          expectedUnitVersion: state[1] as int,
          expectedOrderStatus: 'confirmed',
          expectedUnitStatus: 'available',
          idempotencyKey: 't063-reassign-after-expiry',
          operationReference: 'fixture-reassigned-offer',
        );
        expect(reassigned.offerReference, isNot(offer.offerReference));
        expect(reassigned.unitStatus, 'offered');
        expect(await _orderCount(connection, fixture.orderId), 1);
      } finally {
        if (schemaCreated)
          await connection.execute('DROP SCHEMA "$schema" CASCADE');
        await connection.close();
      }
    },
  );

  test('HTTP scopes offers to the session courier and expires them atomically', () async {
    final connection = await _connect(Platform.environment);
    final schema = 't063_http_${pid}_${DateTime.now().microsecondsSinceEpoch}';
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
      final first = await _seedOrder(connection);
      final second = await _seedOrder(connection);
      final third = await _seedOrder(connection);
      final fourth = await _seedOrder(connection);
      final eligibility = _FixtureEligibility(
        DeliveryCourierEligibilityResult.eligible,
      );
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) {
        unawaited(() async {
          Connection? requestConnection;
          try {
            final token = request.headers.value(
              HttpHeaders.authorizationHeader,
            );
            final claims = _httpClaims(token, [first, second, third, fourth]);
            if (claims == null) {
              request.response.statusCode = HttpStatus.unauthorized;
              unawaited(request.response.close());
            } else {
              requestConnection = await _connect(Platform.environment);
              await requestConnection.execute('SET search_path TO "$schema"');
              await DeliveryAssignmentRoutes(
                _service(requestConnection, eligibility),
              ).handle(request, claims: claims);
            }
          } catch (_) {
            try {
              request.response.statusCode = HttpStatus.internalServerError;
              await request.response.close();
            } on Object {
              // The request may already have been answered by the route.
            }
          } finally {
            await requestConnection?.close();
          }
        }());
      });
      client = HttpClient();
      final base = Uri(
        scheme: 'http',
        host: server.address.address,
        port: server.port,
      );

      await _grantScope(
        connection,
        accountId: first.adminId,
        resourceKey: DeliveryAssignmentService.dispatchResourceKey,
        recordKey: '${first.orderId}:${first.unitId}',
      );
      final unconfigured = await _send(
        client,
        base,
        'POST',
        '/api/admin/orders/${first.orderId}/delivery-units/${first.unitId}/offers',
        token: 't063-admin',
        body: _offerBody(first, 't063-http-unconfigured'),
      );
      expect(unconfigured.statusCode, HttpStatus.conflict);
      expect(unconfigured.body, {'error': 'offer_timeout_not_configured'});
      expect(await _unitState(connection, first.unitId), [
        'available',
        0,
        null,
      ]);

      final saved = await _send(
        client,
        base,
        'PUT',
        DeliveryAssignmentRoutes.settingsPath,
        token: 't063-admin',
        body: {'expectedRevision': 0, 'timeoutSeconds': 60},
      );
      expect(saved.statusCode, HttpStatus.ok);
      expect(saved.body.keys, {'settings'});
      expect(saved.body['settings'], {'revision': 1, 'timeoutSeconds': 60});

      // Role permission without exact unit scope cannot dispatch.
      final withoutScope = await _send(
        client,
        base,
        'POST',
        '/api/admin/orders/${second.orderId}/delivery-units/${second.unitId}/offers',
        token: 't063-admin',
        body: _offerBody(second, 't063-http-no-scope'),
      );
      expect(withoutScope.statusCode, HttpStatus.forbidden);
      expect(await _unitState(connection, second.unitId), [
        'available',
        0,
        null,
      ]);
      await _grantScope(
        connection,
        accountId: first.adminId,
        resourceKey: DeliveryAssignmentService.dispatchResourceKey,
        recordKey: '${second.orderId}:${second.unitId}',
      );

      final spoofedActor = await _send(
        client,
        base,
        'POST',
        '/api/admin/orders/${first.orderId}/delivery-units/${first.unitId}/offers',
        token: 't063-customer',
        body: {
          ..._offerBody(first, 't063-http-spoof'),
          'actorAccountId': first.adminId,
        },
      );
      expect(spoofedActor.statusCode, HttpStatus.unauthorized);
      expect(await _unitState(connection, first.unitId), [
        'available',
        0,
        null,
      ]);
      final malformedActor = await _send(
        client,
        base,
        'POST',
        '/api/admin/orders/${first.orderId}/delivery-units/${first.unitId}/offers',
        token: 't063-admin',
        body: {
          ..._offerBody(first, 't063-http-extra-actor'),
          'actorAccountId': first.adminId,
        },
      );
      expect(malformedActor.statusCode, HttpStatus.badRequest);
      expect(await _unitState(connection, first.unitId), [
        'available',
        0,
        null,
      ]);

      final offered = await _send(
        client,
        base,
        'POST',
        '/api/admin/orders/${first.orderId}/delivery-units/${first.unitId}/offers',
        token: 't063-admin',
        body: _offerBody(first, 't063-http-offer-a'),
      );
      expect(offered.statusCode, HttpStatus.ok);
      expect(offered.body.keys, {'offer'});
      final offerA = offered.body['offer'] as Map<String, dynamic>;
      expect(offerA.keys, {
        'orderId',
        'deliveryUnitId',
        'unitNumber',
        'offerReference',
        'offeredAtUtc',
        'expiresAtUtc',
        'orderVersion',
        'unitVersion',
        'orderStatus',
        'unitStatus',
      });
      expect(offerA['unitStatus'], 'offered');

      final courierAList = await _send(
        client,
        base,
        'GET',
        DeliveryAssignmentRoutes.courierOffersPath,
        token: 't063-courier-a',
      );
      final courierBList = await _send(
        client,
        base,
        'GET',
        DeliveryAssignmentRoutes.courierOffersPath,
        token: 't063-courier-b',
      );
      expect(courierAList.statusCode, HttpStatus.ok);
      expect(courierAList.body.keys, {'offers'});
      expect((courierAList.body['offers'] as List), hasLength(1));
      expect(courierBList.statusCode, HttpStatus.ok);
      expect(courierBList.body['offers'], isEmpty);

      final wrongCourier = await _send(
        client,
        base,
        'POST',
        '/api/delivery/orders/${first.orderId}/units/${first.unitId}/offers/${offerA['offerReference']}/accept',
        token: 't063-courier-b',
        body: _respondBody(offerA, 't063-cross-courier'),
      );
      expect(wrongCourier.statusCode, HttpStatus.forbidden);
      final accepted = await _send(
        client,
        base,
        'POST',
        '/api/delivery/orders/${first.orderId}/units/${first.unitId}/offers/${offerA['offerReference']}/accept',
        token: 't063-courier-a',
        body: _respondBody(offerA, 't063-http-accept-a'),
      );
      expect(accepted.statusCode, HttpStatus.ok);
      expect(accepted.body.keys, {'transition'});
      final acceptedTransition =
          accepted.body['transition'] as Map<String, dynamic>;
      expect(acceptedTransition.keys, {
        'orderId',
        'deliveryUnitId',
        'unitStatus',
        'orderStatus',
        'unitVersion',
        'orderVersion',
        'eventId',
        'idempotentReplay',
      });
      expect(acceptedTransition['unitStatus'], 'accepted');
      final acceptActor = await _lastTransitionActor(connection, first.orderId);
      expect(acceptActor, first.courierAId);

      // Distinct units in the same customer order may be dispatched to
      // distinct couriers without duplicating the customer order.
      final secondUnit = await connection.runTx((tx) async {
        await tx.execute(
          Sql.named('''
            SELECT set_config(
              'app.delivery_unit_actor_account_id', @actorId, TRUE),
              set_config('app.delivery_unit_actor_kind', 'assignment_service', TRUE),
              set_config('app.delivery_unit_operation_key', 't063-fixture-unit', TRUE)
          '''),
          parameters: {'actorId': '${first.adminId}'},
        );
        return tx.execute(
          Sql.named('''
            INSERT INTO delivery_units (order_id, unit_number, status, snapshot)
            VALUES (@orderId, 2, 'available', '{}'::jsonb)
            RETURNING delivery_unit_id
          '''),
          parameters: {'orderId': first.orderId},
        );
      });
      final secondUnitId = secondUnit.single[0] as int;
      await _grantScope(
        connection,
        accountId: first.adminId,
        resourceKey: DeliveryAssignmentService.dispatchResourceKey,
        recordKey: '${first.orderId}:$secondUnitId',
      );
      final offeredSecondUnit = await _send(
        client,
        base,
        'POST',
        '/api/admin/orders/${first.orderId}/delivery-units/$secondUnitId/offers',
        token: 't063-admin',
        body: {
          'targetAccountId': first.courierBId,
          'expectedOrderVersion': acceptedTransition['orderVersion'],
          'expectedUnitVersion': 0,
          'expectedOrderStatus': acceptedTransition['orderStatus'],
          'expectedUnitStatus': 'available',
          'idempotencyKey': 't063-http-second-unit-offer',
          'operationReference': 'fixture-second-unit-offer',
        },
      );
      expect(offeredSecondUnit.statusCode, HttpStatus.ok);
      final secondUnitOffer =
          offeredSecondUnit.body['offer'] as Map<String, dynamic>;
      final acceptedSecondUnit = await _send(
        client,
        base,
        'POST',
        '/api/delivery/orders/${first.orderId}/units/$secondUnitId/offers/${secondUnitOffer['offerReference']}/accept',
        token: 't063-courier-b',
        body: _respondBody(secondUnitOffer, 't063-http-second-unit-accept'),
      );
      expect(acceptedSecondUnit.statusCode, HttpStatus.ok);
      expect((await _unitState(connection, first.unitId)).first, 'accepted');
      expect((await _unitState(connection, secondUnitId)).first, 'accepted');
      expect(await _orderCount(connection, first.orderId), 1);

      await _grantScope(
        connection,
        accountId: first.adminId,
        resourceKey: DeliveryAssignmentService.dispatchResourceKey,
        recordKey: '${second.orderId}:${second.unitId}',
      );
      final offeredB = await _send(
        client,
        base,
        'POST',
        '/api/admin/orders/${second.orderId}/delivery-units/${second.unitId}/offers',
        token: 't063-admin',
        body: _offerBody(
          second,
          't063-http-offer-b',
          targetAccountId: first.courierBId,
        ),
      );
      expect(offeredB.statusCode, HttpStatus.ok);
      final offerB = offeredB.body['offer'] as Map<String, dynamic>;
      final wrongCourierReject = await _send(
        client,
        base,
        'POST',
        '/api/delivery/orders/${second.orderId}/units/${second.unitId}/offers/${offerB['offerReference']}/reject',
        token: 't063-courier-a',
        body: _respondBody(offerB, 't063-cross-courier-reject'),
      );
      expect(wrongCourierReject.statusCode, HttpStatus.forbidden);
      final rejected = await _send(
        client,
        base,
        'POST',
        '/api/delivery/orders/${second.orderId}/units/${second.unitId}/offers/${offerB['offerReference']}/reject',
        token: 't063-courier-b',
        body: _respondBody(offerB, 't063-http-reject-b'),
      );
      expect(rejected.statusCode, HttpStatus.ok);
      expect(rejected.body.keys, {'transition'});
      expect((rejected.body['transition'] as Map)['unitStatus'], 'available');
      expect(await _orderCount(connection, second.orderId), 1);

      await _grantScope(
        connection,
        accountId: first.adminId,
        resourceKey: DeliveryAssignmentService.dispatchResourceKey,
        recordKey: '${fourth.orderId}:${fourth.unitId}',
      );
      final offeredForAcceptRace = await _send(
        client,
        base,
        'POST',
        '/api/admin/orders/${fourth.orderId}/delivery-units/${fourth.unitId}/offers',
        token: 't063-admin',
        body: _offerBody(
          fourth,
          't063-http-concurrent-accept-offer',
          targetAccountId: first.courierAId,
        ),
      );
      expect(offeredForAcceptRace.statusCode, HttpStatus.ok);
      final concurrentOffer =
          offeredForAcceptRace.body['offer'] as Map<String, dynamic>;
      final acceptRace = await Future.wait([
        _send(
          client,
          base,
          'POST',
          '/api/delivery/orders/${fourth.orderId}/units/${fourth.unitId}/offers/${concurrentOffer['offerReference']}/accept',
          token: 't063-courier-a',
          body: _respondBody(concurrentOffer, 't063-http-accept-race-a'),
        ),
        _send(
          client,
          base,
          'POST',
          '/api/delivery/orders/${fourth.orderId}/units/${fourth.unitId}/offers/${concurrentOffer['offerReference']}/accept',
          token: 't063-courier-a',
          body: _respondBody(concurrentOffer, 't063-http-accept-race-b'),
        ),
      ]);
      expect(
        acceptRace.map((response) => response.statusCode).toList()..sort(),
        [HttpStatus.ok, HttpStatus.conflict],
      );
      expect((await _unitState(connection, fourth.unitId)).first, 'accepted');
      expect(await _orderCount(connection, fourth.orderId), 1);

      // An expired offer is removed from the courier inbox and released by
      // the expiry transition. Race that list-triggered expiry with accept.
      await _grantScope(
        connection,
        accountId: first.adminId,
        resourceKey: DeliveryAssignmentService.dispatchResourceKey,
        recordKey: '${third.orderId}:${third.unitId}',
      );
      final offeredForExpiry = await _send(
        client,
        base,
        'POST',
        '/api/admin/orders/${third.orderId}/delivery-units/${third.unitId}/offers',
        token: 't063-admin',
        body: _offerBody(
          third,
          't063-http-expiring',
          targetAccountId: first.courierAId,
        ),
      );
      expect(offeredForExpiry.statusCode, HttpStatus.ok);
      final expiringOffer =
          offeredForExpiry.body['offer'] as Map<String, dynamic>;
      await connection.execute(
        Sql.named('''
          UPDATE delivery_units SET offer_expires_at=now() - INTERVAL '1 second'
          WHERE delivery_unit_id=@unitId
        '''),
        parameters: {'unitId': third.unitId},
      );
      final raced = await Future.wait([
        _send(
          client,
          base,
          'GET',
          DeliveryAssignmentRoutes.courierOffersPath,
          token: 't063-courier-a',
        ),
        _send(
          client,
          base,
          'POST',
          '/api/delivery/orders/${third.orderId}/units/${third.unitId}/offers/${expiringOffer['offerReference']}/accept',
          token: 't063-courier-a',
          body: _respondBody(expiringOffer, 't063-http-expire-accept-race'),
        ),
      ]);
      expect(raced[0].statusCode, HttpStatus.ok);
      expect(
        (raced[0].body['offers'] as List).where(
          (offer) => (offer as Map)['orderId'] == third.orderId,
        ),
        isEmpty,
      );
      expect(raced[1].statusCode, HttpStatus.conflict);
      expect(await _unitState(connection, third.unitId), [
        'available',
        2,
        null,
      ]);
      expect(await _expireEventCount(connection, third.orderId), 1);
      expect(await _orderCount(connection, third.orderId), 1);
    } finally {
      client?.close(force: true);
      await server?.close(force: true);
      if (schemaCreated)
        await connection.execute('DROP SCHEMA "$schema" CASCADE');
      await connection.close();
    }
  });
}

DeliveryAssignmentService _service(
  Connection connection,
  DeliveryCourierEligibilityProvider eligibility,
) => DeliveryAssignmentService(
  connection: connection,
  authorization: AuthorizationService(AuthorizationRepository(connection)),
  eligibility: eligibility,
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

Future<_AssignmentFixture> _seedOrder(Connection connection) async {
  final accounts = AccountRepository(connection);
  final customer = await accounts.createAccount(
    roleKey: 'customer',
    status: 't063-fixture-active',
  );
  final admin = await accounts.createAccount(
    roleKey: 'super_admin',
    status: 't063-fixture-active',
  );
  final courierA = await accounts.createAccount(
    roleKey: 'delivery',
    status: 't063-fixture-active',
  );
  final courierB = await accounts.createAccount(
    roleKey: 'delivery',
    status: 't063-fixture-active',
  );
  final address = await CustomerAddressRepository(connection).createOwned(
    customerAccountId: customer.accountId,
    input: const CustomerAddressInput(
      label: 'Home',
      addressText: 'T063 fixture address',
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
      VALUES (@customerId, '{}'::jsonb, '{}'::jsonb, '{}'::jsonb, '{}'::jsonb)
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
      VALUES (@customerId, @quoteId, @idempotencyKey, @requestHash, 0, 0,
              @addressId, '{}'::jsonb, 'cash_on_delivery', 'USD', 'immediate',
              'Asia/Beirut', 'confirmed') RETURNING order_id
    '''),
    parameters: {
      'customerId': customer.accountId,
      'quoteId': quote.single[0],
      'idempotencyKey': 't063-order-${DateTime.now().microsecondsSinceEpoch}',
      'requestHash': List.filled(64, 'c').join(),
      'addressId': address.addressId,
    },
  );
  final orderId = order.single[0] as int;
  await connection.execute(
    Sql.named('''
      INSERT INTO customer_order_events
        (order_id, event_key, event_kind, actor_account_id, event_snapshot)
      VALUES (@orderId, 't063-confirmed', 'confirmed', @customerId,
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
  await _grantScope(
    connection,
    accountId: admin.accountId,
    resourceKey: DeliveryAssignmentService.settingsResourceKey,
    recordKey: DeliveryAssignmentService.settingsRecordKey,
  );
  return _AssignmentFixture(
    orderId: orderId,
    unitId: unit.single[0] as int,
    adminId: admin.accountId,
    customerId: customer.accountId,
    courierAId: courierA.accountId,
    courierBId: courierB.accountId,
  );
}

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

Future<List<Object?>> _unitState(Connection connection, int unitId) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT status, state_version, offered_to_account_id
      FROM delivery_units WHERE delivery_unit_id=@unitId
    '''),
    parameters: {'unitId': unitId},
  );
  return rows.single.toList();
}

Future<int> _transitionCount(Connection connection, int orderId) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT count(*) FROM customer_order_events
      WHERE order_id=@orderId AND event_kind='unit_transition'
    '''),
    parameters: {'orderId': orderId},
  );
  return rows.single[0] as int;
}

Future<int> _expireEventCount(Connection connection, int orderId) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT count(*) FROM customer_order_events
      WHERE order_id=@orderId AND operation_key='expireOffer'
    '''),
    parameters: {'orderId': orderId},
  );
  return rows.single[0] as int;
}

Future<int> _lastTransitionActor(Connection connection, int orderId) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT actor_account_id FROM customer_order_events
      WHERE order_id=@orderId AND event_kind='unit_transition'
      ORDER BY order_event_id DESC LIMIT 1
    '''),
    parameters: {'orderId': orderId},
  );
  return rows.single[0] as int;
}

Future<int> _orderCount(Connection connection, int orderId) async {
  final rows = await connection.execute(
    Sql.named('SELECT count(*) FROM customer_orders WHERE order_id=@orderId'),
    parameters: {'orderId': orderId},
  );
  return rows.single[0] as int;
}

final class _FixtureEligibility implements DeliveryCourierEligibilityProvider {
  _FixtureEligibility(this.result);

  final DeliveryCourierEligibilityResult result;
  int calls = 0;

  @override
  Future<DeliveryCourierEligibilityResult> assess({
    required int orderId,
    required int deliveryUnitId,
    required int courierAccountId,
  }) async {
    calls++;
    return result;
  }
}

final class _AssignmentFixture {
  const _AssignmentFixture({
    required this.orderId,
    required this.unitId,
    required this.adminId,
    required this.customerId,
    required this.courierAId,
    required this.courierBId,
  });

  final int orderId;
  final int unitId;
  final int adminId;
  final int customerId;
  final int courierAId;
  final int courierBId;
}

SessionClaims? _httpClaims(
  String? authorization,
  List<_AssignmentFixture> fixtures,
) {
  final token = authorization?.replaceFirst('Bearer ', '');
  if (token == null || !authorization!.startsWith('Bearer ')) return null;
  final first = fixtures.first;
  final principal = switch (token) {
    't063-admin' => (first.adminId, SessionPrincipalKind.employee),
    't063-customer' => (first.customerId, SessionPrincipalKind.customer),
    't063-courier-a' => (first.courierAId, SessionPrincipalKind.employee),
    't063-courier-b' => (first.courierBId, SessionPrincipalKind.employee),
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

Future<_Response> _send(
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
  return _Response(
    response.statusCode,
    text.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(text) as Map<String, dynamic>,
  );
}

Map<String, Object?> _offerBody(
  _AssignmentFixture fixture,
  String key, {
  int? targetAccountId,
}) => {
  'targetAccountId': targetAccountId ?? fixture.courierAId,
  'expectedOrderVersion': 0,
  'expectedUnitVersion': 0,
  'expectedOrderStatus': 'confirmed',
  'expectedUnitStatus': 'available',
  'idempotencyKey': key,
  'operationReference': 'fixture-$key',
};

Map<String, Object?> _respondBody(Map<String, dynamic> offer, String key) => {
  'expectedOrderVersion': offer['orderVersion'],
  'expectedUnitVersion': offer['unitVersion'],
  'expectedOrderStatus': offer['orderStatus'],
  'expectedUnitStatus': offer['unitStatus'],
  'idempotencyKey': key,
};

final class _Response {
  const _Response(this.statusCode, this.body);

  final int statusCode;
  final Map<String, dynamic> body;
}
