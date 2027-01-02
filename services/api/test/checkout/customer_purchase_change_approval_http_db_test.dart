import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address_repository.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/checkout/customer_purchase_change_service.dart';
import 'package:delivery_marketplace_api/delivery_orders/delivery_order_execution_service.dart';
import 'package:delivery_marketplace_api/http/checkout/customer_purchase_change_routes.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_repository.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_models.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_service.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test('T065 stale actual supersedes proposal and unchanged actual needs no approval', () async {
    final connection = await _connect(Platform.environment);
    final schema = 't065_stale_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;
    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );
      final fixture = await _seedFixture(connection);
      await connection.execute(
        Sql.named('''UPDATE delivery_units
          SET status='purchasing',assigned_to_account_id=@courierId,
              assignment_reference='t065-stale-assignment'
          WHERE delivery_unit_id=@unitId'''),
        parameters: {'courierId': fixture.courierId, 'unitId': fixture.unitId},
      );
      await _insertActualEvent(
        connection,
        fixture,
        unitId: fixture.unitId,
        revision: 1,
        quantity: 2,
        priceMinor: 1500,
        key: 't065-stale-actual-v1',
        requiresApproval: true,
      );
      final service = CustomerPurchaseChangeService(
        connection: connection,
        quotes: _quoteService(connection),
      );
      final created = await service.createProposal(
        courierAccountId: fixture.courierId,
        orderId: fixture.orderId,
        deliveryUnitId: fixture.unitId,
        expectedOrderVersion: 0,
        expectedUnitVersion: 0,
        sourceLineKey: 'catalog:41',
        expectedActualRevision: 1,
        changeKind: 'quantity',
        proposedQuantity: 2,
        idempotencyKey: 't065-stale-proposal',
      );
      final proposalId = ((created['proposal'] as Map)['proposalId'] as int);
      await _insertActualEvent(
        connection,
        fixture,
        unitId: fixture.unitId,
        revision: 2,
        quantity: 2,
        priceMinor: 1600,
        key: 't065-stale-actual-v2',
        requiresApproval: true,
      );
      final currentProposal = await service.createProposal(
        courierAccountId: fixture.courierId,
        orderId: fixture.orderId,
        deliveryUnitId: fixture.unitId,
        expectedOrderVersion: 0,
        expectedUnitVersion: 0,
        sourceLineKey: 'catalog:41',
        expectedActualRevision: 2,
        changeKind: 'quantity',
        proposedQuantity: 2,
        idempotencyKey: 't065-trusted-actual-price-v2',
      );
      expect(
        (((currentProposal['proposal'] as Map)['quote'] as Map)['itemLines']
                as List)
            .any(
              (line) =>
                  line['quantity'] == 2 &&
                  line['effectiveUnitPriceMinor'] == '1600' &&
                  line['sourceCurrency'] == 'USD',
            ),
        isTrue,
      );
      await expectLater(
        service.decide(
          customerAccountId: fixture.customerId,
          orderId: fixture.orderId,
          deliveryUnitId: fixture.unitId,
          proposalId: proposalId,
          expectedProposalRevision: 1,
          decision: 'approved',
          idempotencyKey: 't065-stale-approve',
        ),
        throwsA(
          isA<CustomerPurchaseChangeConflictException>().having(
            (error) => error.code,
            'code',
            'aggregate_quote_stale',
          ),
        ),
      );
      final listed = await service.listForCustomer(
        customerAccountId: fixture.customerId,
        orderId: fixture.orderId,
        deliveryUnitId: fixture.unitId,
      );
      final superseded = (listed as List).where(
        (proposal) => proposal['proposalId'] == proposalId,
      );
      expect(superseded, hasLength(1));
      expect(superseded.single['status'], 'superseded');

      final execution = DeliveryOrderExecutionService(
        connection,
        purchaseChangeService: service,
      );
      await expectLater(
        execution.transition(
          context: TrustedDeliveryOrderExecutionContext(
            actorAccountId: fixture.courierId,
            actorKind: DeliveryOrderExecutionActorKind.courier,
            orderId: fixture.orderId,
            deliveryUnitId: fixture.unitId,
            authorizationReference: 't065-stale-guard',
          ),
          command: DeliveryUnitTransitionCommand(
            orderId: fixture.orderId,
            deliveryUnitId: fixture.unitId,
            expectedOrderVersion: 0,
            expectedUnitVersion: 0,
            expectedOrderStatus: 'in_progress',
            expectedUnitStatus: 'purchasing',
            operation: DeliveryUnitTransitionOperation.markPurchased,
            idempotencyKey: 't065-stale-mark-purchased',
            operationReference: 't065-stale-guard',
          ),
        ),
        throwsA(
          isA<DeliveryOrderExecutionConflictException>().having(
            (error) => error.code,
            'code',
            'customer_approval_required',
          ),
        ),
      );

      final secondUnit = await connection.execute(
        Sql.named('''INSERT INTO delivery_units
          (order_id,unit_number,status,snapshot,assigned_to_account_id,assignment_reference)
          VALUES (@orderId,2,'purchasing','{}'::jsonb,@courierId,'t065-unchanged-assignment')
          RETURNING delivery_unit_id'''),
        parameters: {
          'orderId': fixture.orderId,
          'courierId': fixture.courierId,
        },
      );
      final unchanged = await execution.transition(
        context: TrustedDeliveryOrderExecutionContext(
          actorAccountId: fixture.courierId,
          actorKind: DeliveryOrderExecutionActorKind.courier,
          orderId: fixture.orderId,
          deliveryUnitId: secondUnit.single[0] as int,
          authorizationReference: 't065-unchanged-actual',
        ),
        command: DeliveryUnitTransitionCommand(
          orderId: fixture.orderId,
          deliveryUnitId: secondUnit.single[0] as int,
          expectedOrderVersion: 0,
          expectedUnitVersion: 0,
          expectedOrderStatus: 'in_progress',
          expectedUnitStatus: 'purchasing',
          operation: DeliveryUnitTransitionOperation.markPurchased,
          idempotencyKey: 't065-unchanged-mark-purchased',
          operationReference: 't065-unchanged-actual',
        ),
      );
      expect(unchanged.unitStatus, 'purchased');
    } finally {
      if (schemaCreated)
        await connection.execute('DROP SCHEMA "$schema" CASCADE');
      await connection.close();
    }
  });

  test(
    'T065 split allocations keep cumulative price approvals unit scoped',
    () async {
      final connection = await _connect(Platform.environment);
      final schema =
          't065_split_${pid}_${DateTime.now().microsecondsSinceEpoch}';
      var schemaCreated = false;
      Connection? concurrentConnection;
      try {
        await connection.execute('CREATE SCHEMA "$schema"');
        schemaCreated = true;
        await connection.execute('SET search_path TO "$schema"');
        await applyMigrations(
          connection: connection,
          migrationsDirectory: Directory('lib/database/migrations'),
        );
        final fixture = await _seedFixture(
          connection,
          quantity: 4,
          allocationQuantity: 2,
        );
        final second = await connection.execute(
          Sql.named('''INSERT INTO delivery_units
            (order_id,unit_number,status,snapshot,assigned_to_account_id,assignment_reference)
            VALUES (@orderId,2,'purchasing','{}'::jsonb,@courierId,'t065-split-2')
            RETURNING delivery_unit_id'''),
          parameters: {
            'orderId': fixture.orderId,
            'courierId': fixture.courierId,
          },
        );
        final secondUnitId = second.single[0] as int;
        await connection.execute(
          Sql.named('''UPDATE delivery_units
            SET status='purchasing',assigned_to_account_id=@courierId,
                assignment_reference='t065-split-1'
            WHERE delivery_unit_id=@unitId'''),
          parameters: {
            'courierId': fixture.courierId,
            'unitId': fixture.unitId,
          },
        );
        await connection.execute(
          Sql.named('''INSERT INTO delivery_unit_lines
            (delivery_unit_id,order_id,source_line_key,quantity)
            VALUES (@unitId,@orderId,'catalog:41',2)'''),
          parameters: {'unitId': secondUnitId, 'orderId': fixture.orderId},
        );
        for (final (unitId, revision, quantity, price, key) in [
          (fixture.unitId, 1, 2, 1600, 't065-split-a1'),
          (secondUnitId, 1, 2, 1500, 't065-split-b1'),
        ]) {
          await _insertActualEvent(
            connection,
            fixture,
            unitId: unitId,
            revision: revision,
            quantity: quantity,
            priceMinor: price,
            key: key,
            requiresApproval: true,
          );
        }

        concurrentConnection = await _connect(Platform.environment);
        await concurrentConnection.execute('SET search_path TO "$schema"');
        final sourceBarrier = _T065QuoteSourceBarrier(2);
        final higherActualService = CustomerPurchaseChangeService(
          connection: connection,
          quotes: _quoteService(
            connection,
            sourceProvider: _T065QuoteSource(beforeLoad: sourceBarrier.arrive),
          ),
        );
        final basePriceService = CustomerPurchaseChangeService(
          connection: concurrentConnection,
          quotes: _quoteService(
            concurrentConnection,
            sourceProvider: _T065QuoteSource(
              beforeLoad: sourceBarrier.arrive,
            ),
          ),
        );
        Future<Object> captureProposal(
          Future<Map<String, Object?>> proposal,
        ) async {
          try {
            return await proposal;
          } on CustomerPurchaseChangeConflictException catch (error) {
            return error;
          }
        }

        Future<Map<String, Object?>> createHigherProposal() =>
            higherActualService.createProposal(
              courierAccountId: fixture.courierId,
              orderId: fixture.orderId,
              deliveryUnitId: fixture.unitId,
              expectedOrderVersion: 0,
              expectedUnitVersion: 0,
              sourceLineKey: 'catalog:41',
              expectedActualRevision: 1,
              changeKind: 'quantity',
              proposedQuantity: 2,
              idempotencyKey: 't065-split-higher-price',
            );
        Future<Map<String, Object?>> createBaseProposal() =>
            basePriceService.createProposal(
              courierAccountId: fixture.courierId,
              orderId: fixture.orderId,
              deliveryUnitId: secondUnitId,
              expectedOrderVersion: 0,
              expectedUnitVersion: 0,
              sourceLineKey: 'catalog:41',
              expectedActualRevision: 1,
              changeKind: 'quantity',
              proposedQuantity: 2,
              idempotencyKey: 't065-split-base-price',
            );
        final attempts = await Future.wait([
          captureProposal(createHigherProposal()),
          captureProposal(createBaseProposal()),
        ]);
        final conflicts = attempts
            .whereType<CustomerPurchaseChangeConflictException>()
            .toList();
        expect(conflicts, hasLength(1));
        expect(conflicts.single.code, 'aggregate_quote_stale');
        final higherProposal = attempts[0] is Map<String, Object?>
            ? attempts[0] as Map<String, Object?>
            : await createHigherProposal();
        final baseProposal = attempts[1] is Map<String, Object?>
            ? attempts[1] as Map<String, Object?>
            : await createBaseProposal();
        final baseProposalId =
            ((baseProposal['proposal'] as Map)['proposalId'] as int);
        final higherProposalId =
            ((higherProposal['proposal'] as Map)['proposalId'] as int);
        final originalQuote = await connection.execute(
          Sql.named('SELECT snapshot FROM customer_orders WHERE order_id=@id'),
          parameters: {'id': fixture.orderId},
        );
        final storedQuote =
            ((originalQuote.single[0] as Map)['quote'] as Map)['quote'] as Map;
        final originalQuoteLines = storedQuote['itemLines'] as List;
        final originalQuoteLine = originalQuoteLines.singleWhere(
          (line) => line['productId'] == 41,
        ) as Map;
        expect(originalQuoteLine['effectiveUnitPriceMinor'], '1500');
        final higherLines =
            (((higherProposal['proposal'] as Map)['quote'] as Map)['itemLines']
                as List);
        expect(
          higherLines.any(
            (line) =>
                line['quantity'] == 2 &&
                line['effectiveUnitPriceMinor'] == '1600' &&
                line['sourceCurrency'] == 'USD',
          ),
          isTrue,
        );
        expect(
          higherLines.any(
            (line) =>
                line['quantity'] == 2 &&
                line['effectiveUnitPriceMinor'] == '1500' &&
                line['sourceCurrency'] == 'USD',
          ),
          isTrue,
        );
        final approved = await higherActualService.decide(
          customerAccountId: fixture.customerId,
          orderId: fixture.orderId,
          deliveryUnitId: fixture.unitId,
          proposalId: higherProposalId,
          expectedProposalRevision: 1,
          decision: 'approved',
          idempotencyKey: 't065-split-higher-approve',
        );
        expect((approved['decision'] as Map)['decision'], 'approved');

        final aggregateLines =
            (((baseProposal['proposal'] as Map)['quote'] as Map)['itemLines']
                as List);
        expect(
          aggregateLines.any(
            (line) =>
                line['quantity'] == 2 &&
                line['effectiveUnitPriceMinor'] == '1600' &&
                line['sourceCurrency'] == 'USD',
          ),
          isTrue,
        );
        expect(
          aggregateLines.any(
            (line) =>
                line['quantity'] == 2 &&
                line['effectiveUnitPriceMinor'] == '1500' &&
                line['sourceCurrency'] == 'USD',
          ),
          isTrue,
        );
        final baseApproved = await basePriceService.decide(
          customerAccountId: fixture.customerId,
          orderId: fixture.orderId,
          deliveryUnitId: secondUnitId,
          proposalId: baseProposalId,
          expectedProposalRevision: 1,
          decision: 'approved',
          idempotencyKey: 't065-split-base-approve',
        );
        expect((baseApproved['decision'] as Map)['decision'], 'approved');

        // A later actual on the first allocation gets a new proposal and does
        // not alter the prior customer decision or the other allocation.
        await _insertActualEvent(
          connection,
          fixture,
          unitId: fixture.unitId,
          revision: 2,
          quantity: 2,
          priceMinor: 1700,
          key: 't065-split-a2',
          requiresApproval: true,
        );
        final latestService = CustomerPurchaseChangeService(
          connection: connection,
          quotes: _quoteService(connection, includeCustom: true),
        );
        final latest = await latestService.createProposal(
          courierAccountId: fixture.courierId,
          orderId: fixture.orderId,
          deliveryUnitId: fixture.unitId,
          expectedOrderVersion: 0,
          expectedUnitVersion: 0,
          sourceLineKey: 'catalog:41',
          expectedActualRevision: 2,
          changeKind: 'quantity',
          proposedQuantity: 2,
          idempotencyKey: 't065-split-cumulative-v2',
        );
        expect(((latest['proposal'] as Map)['proposalRevision']), 2);
        final latestProposalId =
            ((latest['proposal'] as Map)['proposalId'] as int);
        final latestRejected = await latestService.decide(
          customerAccountId: fixture.customerId,
          orderId: fixture.orderId,
          deliveryUnitId: fixture.unitId,
          proposalId: latestProposalId,
          expectedProposalRevision: 2,
          decision: 'rejected',
          idempotencyKey: 't065-split-higher-price-reject',
        );
        expect((latestRejected['decision'] as Map)['decision'], 'rejected');
        final decisions = await connection.execute(
          Sql.named(
            '''SELECT decision FROM customer_purchase_change_decision_events
            WHERE proposal_id IN (@first,@second,@third) ORDER BY proposal_id''',
          ),
          parameters: {
            'first': higherProposalId,
            'second': baseProposalId,
            'third': latestProposalId,
          },
        );
        expect(decisions.map((row) => row[0]).toList(), [
          'approved',
          'approved',
          'rejected',
        ]);
      } finally {
        await concurrentConnection?.close();
        if (schemaCreated)
          await connection.execute('DROP SCHEMA "$schema" CASCADE');
        await connection.close();
      }
    },
  );

  test('T065 catalog changes preserve existing custom line snapshot', () async {
    final connection = await _connect(Platform.environment);
    final schema =
        't065_custom_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;
    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );
      final fixture = await _seedFixture(connection, includeCustom: true);
      await connection.execute(
        Sql.named('''UPDATE delivery_units
          SET status='purchasing',assigned_to_account_id=@courierId,
              assignment_reference='t065-custom-assignment'
          WHERE delivery_unit_id=@unitId'''),
        parameters: {
          'courierId': fixture.courierId,
          'unitId': fixture.unitId,
        },
      );
      await _insertActualEvent(
        connection,
        fixture,
        unitId: fixture.unitId,
        revision: 1,
        quantity: 2,
        priceMinor: 1600,
        key: 't065-custom-actual',
        requiresApproval: true,
      );
      final service = CustomerPurchaseChangeService(
        connection: connection,
        quotes: _quoteService(connection),
      );
      final proposal = await service.createProposal(
        courierAccountId: fixture.courierId,
        orderId: fixture.orderId,
        deliveryUnitId: fixture.unitId,
        expectedOrderVersion: 0,
        expectedUnitVersion: 0,
        sourceLineKey: 'catalog:41',
        expectedActualRevision: 1,
        changeKind: 'quantity',
        proposedQuantity: 2,
        idempotencyKey: 't065-custom-preserved',
      );
      final proposedLines =
          (((proposal['proposal'] as Map)['quote'] as Map)['itemLines']
              as List);
      expect(
        proposedLines.any(
          (line) =>
              line['lineType'] == 'custom' &&
              line['customLineId'] == 91 &&
              line['quantity'] == 1 &&
              line['unitPriceMinor'] == '700' &&
              line['priceRevision'] == 3,
        ),
        isTrue,
      );
    } finally {
      if (schemaCreated)
        await connection.execute('DROP SCHEMA "$schema" CASCADE');
      await connection.close();
    }
  });

  test(
    'T065 zero-quantity actual can be replaced by a B05-priced quote',
    () async {
      final connection = await _connect(Platform.environment);
      final schema =
          't065_replacement_${pid}_${DateTime.now().microsecondsSinceEpoch}';
      var schemaCreated = false;
      try {
        await connection.execute('CREATE SCHEMA "$schema"');
        schemaCreated = true;
        await connection.execute('SET search_path TO "$schema"');
        await applyMigrations(
          connection: connection,
          migrationsDirectory: Directory('lib/database/migrations'),
        );
        final fixture = await _seedFixture(connection);
        await connection.execute(
          Sql.named('''UPDATE delivery_units
          SET status='purchasing',assigned_to_account_id=@courierId,
              assignment_reference='t065-replacement-assignment'
          WHERE delivery_unit_id=@unitId'''),
          parameters: {
            'courierId': fixture.courierId,
            'unitId': fixture.unitId,
          },
        );
        await connection.execute(
          Sql.named('''INSERT INTO delivery_unit_purchase_progress_events
          (order_id,delivery_unit_id,actor_account_id,event_kind,event_key,
           request_hash,operation_reference,branch_id,source_line_key,
           line_revision,actual_quantity,actual_unit_price_minor,currency,event_snapshot)
          VALUES (@orderId,@unitId,@courierId,'line_actual','t065-unavailable-v1',@hash,
            't065-unavailable-ref',701,'catalog:41',1,0,NULL,NULL,
            '{"requiresCustomerApproval":true}'::jsonb)'''),
          parameters: {
            'orderId': fixture.orderId,
            'unitId': fixture.unitId,
            'courierId': fixture.courierId,
            'hash': _hash('unavailable-v1'),
          },
        );
        final originalSnapshot = await connection.execute(
          Sql.named(
            'SELECT snapshot FROM customer_orders WHERE order_id=@orderId',
          ),
          parameters: {'orderId': fixture.orderId},
        );
        final service = CustomerPurchaseChangeService(
          connection: connection,
          quotes: _quoteService(connection),
        );
        final created = await service.createProposal(
          courierAccountId: fixture.courierId,
          orderId: fixture.orderId,
          deliveryUnitId: fixture.unitId,
          expectedOrderVersion: 0,
          expectedUnitVersion: 0,
          sourceLineKey: 'catalog:41',
          expectedActualRevision: 1,
          changeKind: 'replacement',
          proposedProductId: 42,
          proposedQuantity: 2,
          idempotencyKey: 't065-replacement-proposal',
        );
        final proposalId = ((created['proposal'] as Map)['proposalId'] as int);
        final proposal = await connection.execute(
          Sql.named('''SELECT change_snapshot,quote_id FROM customer_purchase_change_proposals
          WHERE proposal_id=@proposalId'''),
          parameters: {'proposalId': proposalId},
        );
        final quoteSnapshot = (proposal.single[0] as Map)['quote'] as Map;
        expect((quoteSnapshot['itemLines'] as List).single['productId'], 42);
        expect((quoteSnapshot['itemLines'] as List).single['quantity'], 2);
        expect(((proposal.single[0] as Map)['actual'] as Map)['quantity'], 0);
        final decision = await service.decide(
          customerAccountId: fixture.customerId,
          orderId: fixture.orderId,
          deliveryUnitId: fixture.unitId,
          proposalId: proposalId,
          expectedProposalRevision: 1,
          decision: 'approved',
          idempotencyKey: 't065-replacement-approve',
        );
        expect((decision['decision'] as Map)['decision'], 'approved');

        final execution = DeliveryOrderExecutionService(
          connection,
          purchaseChangeService: service,
        );
        final purchased = await execution.transition(
          context: TrustedDeliveryOrderExecutionContext(
            actorAccountId: fixture.courierId,
            actorKind: DeliveryOrderExecutionActorKind.courier,
            orderId: fixture.orderId,
            deliveryUnitId: fixture.unitId,
            authorizationReference: 't065-replacement-approved-quote',
          ),
          command: DeliveryUnitTransitionCommand(
            orderId: fixture.orderId,
            deliveryUnitId: fixture.unitId,
            expectedOrderVersion: 0,
            expectedUnitVersion: 0,
            expectedOrderStatus: 'in_progress',
            expectedUnitStatus: 'purchasing',
            operation: DeliveryUnitTransitionOperation.markPurchased,
            idempotencyKey: 't065-replacement-mark-purchased',
            operationReference: 't065-replacement-approved-quote',
          ),
        );
        expect(purchased.unitStatus, 'purchased');
        final currentSnapshot = await connection.execute(
          Sql.named(
            'SELECT snapshot FROM customer_orders WHERE order_id=@orderId',
          ),
          parameters: {'orderId': fixture.orderId},
        );
        expect(currentSnapshot.single[0], originalSnapshot.single[0]);
      } finally {
        if (schemaCreated)
          await connection.execute('DROP SCHEMA "$schema" CASCADE');
        await connection.close();
      }
    },
  );

  test('T065 customer decision is owner scoped, versioned, and one-winner', () async {
    final connection = await _connect(Platform.environment);
    final schema = 't065_http_${pid}_${DateTime.now().microsecondsSinceEpoch}';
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
      final fixture = await _seedFixture(
        connection,
        quantity: 4,
        allocationQuantity: 2,
      );
      await connection.execute(
        Sql.named('''UPDATE delivery_units
          SET status='purchasing', assigned_to_account_id=@courierId,
              assignment_reference='t065-fixture-assigned'
          WHERE delivery_unit_id=@unitId'''),
        parameters: {'courierId': fixture.courierId, 'unitId': fixture.unitId},
      );
      await connection.execute(
        Sql.named('''INSERT INTO delivery_unit_purchase_progress_events
          (order_id,delivery_unit_id,actor_account_id,event_kind,event_key,
           request_hash,operation_reference,branch_id,source_line_key,
           line_revision,actual_quantity,actual_unit_price_minor,currency,event_snapshot)
          VALUES (@orderId,@unitId,@courierId,'line_actual','t065-actual-v1',@hash,
            't065-actual-ref',701,'catalog:41',1,2,1500,'USD',
            '{"requiresCustomerApproval":true}'::jsonb)'''),
        parameters: {
          'orderId': fixture.orderId,
          'unitId': fixture.unitId,
          'courierId': fixture.courierId,
          'hash': _hash('actual-v1'),
        },
      );
      final directProposal =
          await CustomerPurchaseChangeService(
            connection: connection,
            quotes: _quoteService(connection),
          ).createProposal(
            courierAccountId: fixture.courierId,
            orderId: fixture.orderId,
            deliveryUnitId: fixture.unitId,
            expectedOrderVersion: 0,
            expectedUnitVersion: 0,
            sourceLineKey: 'catalog:41',
            expectedActualRevision: 1,
            changeKind: 'quantity',
            proposedQuantity: 2,
            idempotencyKey: 'http-proposal-v1',
          );
      expect(directProposal['proposal'], isA<Map>());
      await expectLater(
        CustomerPurchaseChangeService(
          connection: connection,
          quotes: _quoteService(connection),
        ).createProposal(
          courierAccountId: fixture.courierId,
          orderId: fixture.orderId,
          deliveryUnitId: fixture.unitId,
          expectedOrderVersion: 0,
          expectedUnitVersion: 0,
          sourceLineKey: 'catalog:41',
          expectedActualRevision: 1,
          changeKind: 'quantity',
          proposedQuantity: 2,
          idempotencyKey: 'http-proposal-duplicate-pending',
        ),
        throwsA(
          isA<CustomerPurchaseChangeConflictException>().having(
            (error) => error.code,
            'code',
            'proposal_pending',
          ),
        ),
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
      final path =
          '/api/customer/orders/${fixture.orderId}/units/${fixture.unitId}/purchase-change-proposals';
      final courierCollection =
          '/api/delivery/orders/${fixture.orderId}/units/${fixture.unitId}/purchase-change-proposals';
      final createdProposal = await _send(
        client,
        base,
        'POST',
        courierCollection,
        token: 't065-courier',
        body: {
          'expectedOrderVersion': 0,
          'expectedUnitVersion': 0,
          'sourceLineKey': 'catalog:41',
          'expectedActualRevision': 1,
          'changeKind': 'quantity',
          'proposedQuantity': 2,
          'idempotencyKey': 'http-proposal-v1',
        },
      );
      expect(
        createdProposal.statusCode,
        HttpStatus.created,
        reason: '${createdProposal.body}',
      );
      final proposal =
          ((createdProposal.body['proposal'] as Map)['proposalId'] as int);
      final wrongOwner = await _send(
        client,
        base,
        'GET',
        path,
        token: 't065-other-customer',
      );
      expect(wrongOwner.statusCode, HttpStatus.forbidden);
      final employeeOnCustomerRoute = await _send(
        client,
        base,
        'GET',
        path,
        token: 't065-courier',
      );
      expect(employeeOnCustomerRoute.statusCode, HttpStatus.unauthorized);
      final employeeWithoutDeliveryRole = await _send(
        client,
        base,
        'GET',
        '/api/delivery/orders/${fixture.orderId}/units/${fixture.unitId}/purchase-change-proposals',
        token: 't065-customer-as-employee',
      );
      expect(employeeWithoutDeliveryRole.statusCode, HttpStatus.forbidden);
      await connection.execute('''DELETE FROM role_permission_grants
        WHERE role_id=(SELECT role_id FROM roles WHERE role_key='delivery')
          AND permission_id IN (
            SELECT permission_id FROM permissions
            WHERE screen_key='delivery.orders.purchase_progress'
          )''');
      final courierWithoutGrant = await _send(
        client,
        base,
        'GET',
        '/api/delivery/orders/${fixture.orderId}/units/${fixture.unitId}/purchase-change-proposals',
        token: 't065-courier',
      );
      expect(courierWithoutGrant.statusCode, HttpStatus.forbidden);
      await connection.execute(
        '''INSERT INTO role_permission_grants(role_id,permission_id)
        SELECT role.role_id,permission.permission_id FROM roles role
        JOIN permissions permission
          ON permission.screen_key='delivery.orders.purchase_progress'
          AND permission.action_key IN ('view','edit')
        WHERE role.role_key='delivery' ON CONFLICT DO NOTHING''',
      );
      final assignedCourierList = await _send(
        client,
        base,
        'GET',
        '/api/delivery/orders/${fixture.orderId}/units/${fixture.unitId}/purchase-change-proposals',
        token: 't065-courier',
      );
      expect(assignedCourierList.statusCode, HttpStatus.ok);
      final customerList = await _send(
        client,
        base,
        'GET',
        path,
        token: 't065-customer',
      );
      expect(customerList.statusCode, HttpStatus.ok);
      expect(customerList.body['proposals'], hasLength(1));
      expect(
        (customerList.body['proposals'] as List).single['proposalId'],
        proposal,
      );
      final priceInjection = await _send(
        client,
        base,
        'POST',
        courierCollection,
        token: 't065-courier',
        body: {
          'expectedOrderVersion': 2,
          'expectedUnitVersion': 3,
          'sourceLineKey': 'catalog:41',
          'expectedActualRevision': 1,
          'changeKind': 'quantity',
          'proposedQuantity': 2,
          'idempotencyKey': 't065-client-price-forbidden',
          'priceMinor': 1,
        },
      );
      expect(priceInjection.statusCode, HttpStatus.badRequest);

      final decisionPath = '$path/$proposal/approve';
      final stale = await _send(
        client,
        base,
        'POST',
        decisionPath,
        token: 't065-customer',
        body: {'expectedProposalRevision': 2, 'idempotencyKey': 't065-stale'},
      );
      expect(stale.statusCode, HttpStatus.conflict);
      final approval = await _send(
        client,
        base,
        'POST',
        decisionPath,
        token: 't065-customer',
        body: {
          'expectedProposalRevision': 1,
          'idempotencyKey': 't065-approve-a',
        },
      );
      expect(approval.statusCode, HttpStatus.ok, reason: '${approval.body}');
      final execution = DeliveryOrderExecutionService(
        connection,
        purchaseChangeService: CustomerPurchaseChangeService(
          connection: connection,
          quotes: _quoteService(connection),
        ),
      );
      final purchased = await execution.transition(
        context: TrustedDeliveryOrderExecutionContext(
          actorAccountId: fixture.courierId,
          actorKind: DeliveryOrderExecutionActorKind.courier,
          orderId: fixture.orderId,
          deliveryUnitId: fixture.unitId,
          authorizationReference: 't065-exact-approved-quote',
        ),
        command: DeliveryUnitTransitionCommand(
          orderId: fixture.orderId,
          deliveryUnitId: fixture.unitId,
          expectedOrderVersion: 0,
          expectedUnitVersion: 0,
          expectedOrderStatus: 'in_progress',
          expectedUnitStatus: 'purchasing',
          operation: DeliveryUnitTransitionOperation.markPurchased,
          idempotencyKey: 't065-mark-purchased-exact',
          operationReference: 't065-exact-approved-quote',
        ),
      );
      expect(purchased.unitStatus, 'purchased');
      final stored = await connection.execute(
        Sql.named(
          '''SELECT decision, actor_account_id, expected_proposal_revision
          FROM customer_purchase_change_decision_events WHERE proposal_id=@proposalId''',
        ),
        parameters: {'proposalId': proposal},
      );
      expect(stored, hasLength(1));
      expect(stored.single[1], fixture.customerId);
      expect(stored.single[2], 1);

      final replay = await _send(
        client,
        base,
        'POST',
        decisionPath,
        token: 't065-customer',
        body: {
          'expectedProposalRevision': 1,
          'idempotencyKey': 't065-approve-a',
        },
      );
      expect(replay.statusCode, HttpStatus.ok);
      final differentKeyReplay = await _send(
        client,
        base,
        'POST',
        decisionPath,
        token: 't065-customer',
        body: {
          'expectedProposalRevision': 1,
          'idempotencyKey': 't065-different-key',
        },
      );
      expect(differentKeyReplay.statusCode, HttpStatus.conflict);

      final raceUnit = await connection.execute(
        Sql.named('''INSERT INTO delivery_units
          (order_id,unit_number,status,snapshot,assigned_to_account_id,assignment_reference)
          VALUES (@orderId,2,'purchasing','{}'::jsonb,@courierId,'t065-race-assignment')
          RETURNING delivery_unit_id'''),
        parameters: {
          'orderId': fixture.orderId,
          'courierId': fixture.courierId,
        },
      );
      final raceUnitId = raceUnit.single[0] as int;
      await connection.execute(
        Sql.named('''INSERT INTO delivery_unit_lines
          (delivery_unit_id,order_id,source_line_key,quantity)
          VALUES (@unitId,@orderId,'catalog:41',2)'''),
        parameters: {'unitId': raceUnitId, 'orderId': fixture.orderId},
      );
      await _insertActualEvent(
        connection,
        fixture,
        unitId: raceUnitId,
        revision: 1,
        quantity: 2,
        priceMinor: 1500,
        key: 't065-race-actual-v1',
        requiresApproval: true,
      );
      final raceProposal =
          await CustomerPurchaseChangeService(
            connection: connection,
            quotes: _quoteService(connection),
          ).createProposal(
            courierAccountId: fixture.courierId,
            orderId: fixture.orderId,
            deliveryUnitId: raceUnitId,
            expectedOrderVersion: 1,
            expectedUnitVersion: 0,
            sourceLineKey: 'catalog:41',
            expectedActualRevision: 1,
            changeKind: 'quantity',
            proposedQuantity: 2,
            idempotencyKey: 't065-race-proposal',
          );
      final raceProposalId =
          ((raceProposal['proposal'] as Map)['proposalId'] as int);
      final racePath =
          '/api/customer/orders/${fixture.orderId}/units/$raceUnitId/purchase-change-proposals/$raceProposalId';
      final decisions = await Future.wait([
        _send(
          client,
          base,
          'POST',
          '$racePath/approve',
          token: 't065-customer',
          body: {
            'expectedProposalRevision': 1,
            'idempotencyKey': 't065-race-approve',
          },
        ),
        _send(
          client,
          base,
          'POST',
          '$racePath/reject',
          token: 't065-customer',
          body: {
            'expectedProposalRevision': 1,
            'idempotencyKey': 't065-race-reject',
          },
        ),
      ]);
      final decisionStatuses = decisions.map((item) => item.statusCode).toList()
        ..sort();
      expect(decisionStatuses, [
        HttpStatus.ok,
        HttpStatus.conflict,
      ], reason: '${decisions.map((item) => item.body).toList()}');
    } finally {
      client?.close(force: true);
      await server?.close(force: true);
      if (schemaCreated)
        await connection.execute('DROP SCHEMA "$schema" CASCADE');
      await connection.close();
    }
  });

  test('T065 proposals bind immutable quote and decision history to one order unit revision', () async {
    final connection = await _connect(Platform.environment);
    final schema =
        't065_schema_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;
    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );
      final fixture = await _seedFixture(connection);
      final originalOrder = await connection.execute(
        Sql.named('SELECT snapshot FROM customer_orders WHERE order_id=@id'),
        parameters: {'id': fixture.orderId},
      );

      final proposal = await connection.execute(
        Sql.named('''
            INSERT INTO customer_purchase_change_proposals
              (order_id, delivery_unit_id, proposal_revision, actor_account_id,
               event_key, request_hash, operation_reference, base_order_version,
               base_unit_version, actual_revisions, change_snapshot, quote_id)
            VALUES (@orderId, @unitId, 1, @courierId, 'fixture-proposal-v1',
                    @hash, 'fixture-proposal-ref-v1', 2, 3,
                    '{"1|catalog:41":1}'::jsonb,
                    '{"sourceLineKey":"catalog:41","changeKind":"quantity","actualQuantity":2}'::jsonb,
                    @quoteId)
            RETURNING proposal_id
          '''),
        parameters: {
          'orderId': fixture.orderId,
          'unitId': fixture.unitId,
          'courierId': fixture.courierId,
          'hash': _hash('proposal-v1'),
          'quoteId': fixture.quoteId,
        },
      );
      final proposalId = proposal.single[0] as int;
      await connection.execute(
        Sql.named('''
            INSERT INTO customer_purchase_change_decision_events
              (proposal_id, actor_account_id, expected_proposal_revision,
               decision, event_key, request_hash, operation_reference)
            VALUES (@proposalId, @customerId, 1, 'approved',
                    'fixture-decision-v1', @hash, 'fixture-decision-ref-v1')
          '''),
        parameters: {
          'proposalId': proposalId,
          'customerId': fixture.customerId,
          'hash': _hash('decision-v1'),
        },
      );

      await expectLater(
        connection.execute(
          Sql.named('''
              INSERT INTO customer_purchase_change_decision_events
                (proposal_id, actor_account_id, expected_proposal_revision,
                 decision, event_key, request_hash, operation_reference)
              VALUES (@proposalId, @customerId, 1, 'rejected',
                      'fixture-decision-v2', @hash, 'fixture-decision-ref-v2')
            '''),
          parameters: {
            'proposalId': proposalId,
            'customerId': fixture.customerId,
            'hash': _hash('decision-v2'),
          },
        ),
        throwsA(anything),
      );
      await expectLater(
        connection.execute(
          Sql.named('''
              INSERT INTO customer_purchase_change_proposals
                (order_id, delivery_unit_id, proposal_revision,
                 actor_account_id, event_key, request_hash, operation_reference,
                 base_order_version, base_unit_version, actual_revisions,
                 change_snapshot, quote_id)
              VALUES (@orderId, @unitId, 1, @courierId, 'fixture-duplicate-revision',
                      @hash, 'fixture-duplicate-revision-ref', 2, 3,
                      '{}'::jsonb, '{}'::jsonb, @quoteId)
            '''),
          parameters: {
            'orderId': fixture.orderId,
            'unitId': fixture.unitId,
            'courierId': fixture.courierId,
            'hash': _hash('duplicate-revision'),
            'quoteId': fixture.quoteId,
          },
        ),
        throwsA(anything),
      );

      await expectLater(
        connection.execute(
          Sql.named('''
              UPDATE customer_purchase_change_proposals
              SET change_snapshot='{"mutated":true}'::jsonb
              WHERE proposal_id=@proposalId
            '''),
          parameters: {'proposalId': proposalId},
        ),
        throwsA(anything),
      );
      await expectLater(
        connection.execute(
          Sql.named('''
              DELETE FROM customer_purchase_change_decision_events
              WHERE proposal_id=@proposalId
            '''),
          parameters: {'proposalId': proposalId},
        ),
        throwsA(anything),
      );

      final stored = await connection.execute(
        Sql.named('''
            SELECT proposal.proposal_revision, proposal.actor_account_id,
                   proposal.actual_revisions, proposal.quote_id,
                   decision.actor_account_id, decision.decision,
                   decision.expected_proposal_revision
            FROM customer_purchase_change_proposals proposal
            JOIN customer_purchase_change_decision_events decision
              ON decision.proposal_id=proposal.proposal_id
            WHERE proposal.proposal_id=@proposalId
          '''),
        parameters: {'proposalId': proposalId},
      );
      expect(stored.single[0], 1);
      expect(stored.single[1], fixture.courierId);
      expect(stored.single[2], {'${fixture.unitId}|catalog:41': 1});
      expect(stored.single[3], fixture.quoteId);
      expect(stored.single[4], fixture.customerId);
      expect(stored.single[5], 'approved');
      expect(stored.single[6], 1);
      final currentOrder = await connection.execute(
        Sql.named('SELECT snapshot FROM customer_orders WHERE order_id=@id'),
        parameters: {'id': fixture.orderId},
      );
      expect(currentOrder.single[0], originalOrder.single[0]);
    } finally {
      if (schemaCreated) {
        await connection.execute('DROP SCHEMA "$schema" CASCADE');
      }
      await connection.close();
    }
  });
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

Future<_ApprovalFixture> _seedFixture(
  Connection connection, {
  int quantity = 2,
  int? allocationQuantity,
  bool includeCustom = false,
}) async {
  final customer = await AccountRepository(connection)
      .createAccount(roleKey: 'customer', status: 't065-fixture-active');
  final courier = await AccountRepository(connection)
      .createAccount(roleKey: 'delivery', status: 't065-fixture-active');
  final otherCustomer = await AccountRepository(connection)
      .createAccount(roleKey: 'customer', status: 't065-fixture-active');
  final address = await CustomerAddressRepository(connection).createOwned(
    customerAccountId: customer.accountId,
    input: const CustomerAddressInput(
      label: 'Home',
      addressText: 'T065 fixture address',
      deliveryRegionKey: 'fixture-region',
      latitude: null,
      longitude: null,
      locationSource: CustomerAddressLocationSource.manual,
    ),
  );
  final quoteRequest = QuoteRequest(
    lines: [
      QuoteLineRequest(
        storeId: 701,
        branchId: 702,
        productId: 41,
        quantity: quantity,
      ),
    ],
    customLineIds: includeCustom ? const [91] : const [],
    pricingRequestId: includeCustom ? 801 : null,
    pricingRequestRevision: includeCustom ? 1 : null,
    customerAddressId: address.addressId,
    reportCurrency: FxCurrency.LBP,
    optionalCustomerFeeAccepted: false,
  );
  final pricedQuote = await _quoteService(
    connection,
    includeCustom: includeCustom,
  ).createQuote(customerAccountId: customer.accountId, request: quoteRequest);
  final order = await connection.execute(
    Sql.named('''
      INSERT INTO customer_orders
        (customer_account_id, quote_id, idempotency_key, request_hash,
         settings_revision, customer_cart_version, customer_address_id,
         snapshot, payment_method, payment_currency, delivery_mode,
         delivery_timezone, status)
      VALUES (@customerId, @quoteId, @key, @hash, 0, 0, @addressId,
              @snapshot::jsonb,
              'cash_on_delivery', 'USD', 'immediate', 'Asia/Beirut', 'confirmed')
      RETURNING order_id
    '''),
    parameters: {
      'customerId': customer.accountId,
      'quoteId': pricedQuote.quoteId,
      'key': 't065-order-${DateTime.now().microsecondsSinceEpoch}',
      'hash': _hash('order'),
      'addressId': address.addressId,
      'snapshot': jsonEncode({
        'immutableOriginal': 't065',
        'quote': pricedQuote.toJson(),
        'cart': {
          'lines': [
            {
              'cartLineId': 41,
              'storeId': 701,
              'storeNameAr': 'متجر الاختبار',
              'storeNameEn': 'Fixture store',
              'branchId': 702,
              'branchAddress': 'Fixture branch',
              'productId': 41,
              'productNameAr': 'صنف',
              'productNameEn': 'Fixture item',
              'quantity': quantity,
            },
          ],
        },
      }),
    },
  );
  final orderId = order.single[0] as int;
  final unit = await connection.execute(
    Sql.named('''
      INSERT INTO delivery_units (order_id, unit_number, status, snapshot)
      VALUES (@orderId, 1, 'available', '{}'::jsonb)
      RETURNING delivery_unit_id
    '''),
    parameters: {'orderId': orderId},
  );
  await connection.execute(
    Sql.named('''INSERT INTO delivery_unit_lines
      (delivery_unit_id,order_id,source_line_key,quantity)
      VALUES (@unitId,@orderId,'catalog:41',@quantity)'''),
    parameters: {
      'unitId': unit.single[0],
      'orderId': orderId,
      'quantity': allocationQuantity ?? quantity,
    },
  );
  return _ApprovalFixture(
    orderId: orderId,
    unitId: unit.single[0] as int,
    customerId: customer.accountId,
    courierId: courier.accountId,
    otherCustomerId: otherCustomer.accountId,
    addressId: address.addressId,
    quoteId: pricedQuote.quoteId,
  );
}

Future<void> _handleHttpRequest(
  HttpRequest request,
  String schema,
  _ApprovalFixture fixture,
) async {
  Connection? connection;
  try {
    final token = request.headers.value(HttpHeaders.authorizationHeader);
    final principal = switch (token) {
      'Bearer t065-customer' => (
        fixture.customerId,
        SessionPrincipalKind.customer,
      ),
      'Bearer t065-other-customer' => (
        fixture.otherCustomerId,
        SessionPrincipalKind.customer,
      ),
      'Bearer t065-customer-as-employee' => (
        fixture.customerId,
        SessionPrincipalKind.employee,
      ),
      'Bearer t065-courier' => (
        fixture.courierId,
        SessionPrincipalKind.employee,
      ),
      _ => null,
    };
    if (principal == null) {
      request.response.statusCode = HttpStatus.unauthorized;
      await request.response.close();
      return;
    }
    connection = await _connect(Platform.environment);
    await connection.execute('SET search_path TO "$schema"');
    final service = CustomerPurchaseChangeService(
      connection: connection,
      quotes: _quoteService(connection),
    );
    await CustomerPurchaseChangeRoutes(service).handle(
      request,
      claims: SessionClaims(
        sessionId: 1,
        accountId: principal.$1,
        deviceId: null,
        expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
        principalKind: principal.$2,
      ),
    );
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

String _hash(String value) => List.filled(64, 'a').join();

Future<void> _insertActualEvent(
  Connection connection,
  _ApprovalFixture fixture, {
  required int unitId,
  required int revision,
  required int quantity,
  required int? priceMinor,
  required String key,
  required bool requiresApproval,
}) async {
  await connection.execute(
    Sql.named(
      '''INSERT INTO delivery_unit_purchase_progress_events
      (order_id,delivery_unit_id,actor_account_id,event_kind,event_key,
       request_hash,operation_reference,branch_id,source_line_key,line_revision,
       actual_quantity,actual_unit_price_minor,currency,event_snapshot)
      VALUES (@orderId,@unitId,@courierId,'line_actual',@key,@hash,@ref,701,
        'catalog:41',@revision,@quantity,@priceMinor,
        CASE WHEN CAST(@quantity AS BIGINT)=0 THEN NULL ELSE 'USD' END,
        jsonb_build_object('requiresCustomerApproval',CAST(@requiresApproval AS BOOLEAN)))''',
    ),
    parameters: {
      'orderId': fixture.orderId,
      'unitId': unitId,
      'courierId': fixture.courierId,
      'key': key,
      'hash': _hash(key),
      'ref': '$key-ref',
      'revision': revision,
      'quantity': quantity,
      'priceMinor': priceMinor,
      'requiresApproval': requiresApproval,
    },
  );
}

QuoteService _quoteService(
  Connection connection, {
  bool includeCustom = false,
  QuoteSourceProvider? sourceProvider,
}) => QuoteService(
  repository: QuoteRepository(connection),
  contextProvider: _T065QuoteContext(),
  sourceProvider: sourceProvider ?? const _T065QuoteSource(),
  pointsBalanceProvider: _T065PointsBalance(),
  customLinePriceSource: includeCustom ? const _T065CustomLines() : null,
);

final class _T065CustomLines
    implements
        QuoteCustomLinePriceSourceProvider,
        TransactionalQuoteCustomLinePriceSourceProvider {
  const _T065CustomLines();

  QuoteCustomLinePriceBundle _bundle(QuoteRequest request) =>
      QuoteCustomLinePriceBundle(
        pricingRequestId: request.pricingRequestId!,
        pricingRequestRevision: request.pricingRequestRevision!,
        lines: [
          for (final id in request.customLineIds)
            QuotePricedCustomLine(
              customLineId: id,
              sourceStoreName: 'Fixture custom store',
              description: 'Preserved custom item',
              quantity: 1,
              unitPriceMinor: BigInt.from(700),
              currency: FxCurrency.USD,
              priceRevision: 3,
            ),
        ],
      );

  @override
  Future<QuoteCustomLinePriceBundle> load({
    required int customerAccountId,
    required QuoteRequest request,
  }) async => _bundle(request);

  @override
  Future<QuoteCustomLinePriceBundle> loadInTransaction({
    required Session session,
    required int customerAccountId,
    required QuoteRequest request,
  }) async => _bundle(request);
}

final class _T065QuoteContext
    implements QuoteContextProvider, TransactionalQuoteContextProvider {
  @override
  Future<List<String>> listAvailableRegions() async => const ['fixture-region'];

  @override
  Future<QuoteTrustedContext> resolve({
    required int customerAccountId,
    required QuoteRequest request,
  }) async => QuoteTrustedContext(
    atUtc: DateTime.utc(2026, 12, 30),
    regionKey: 'fixture-region',
    feeQuantities: const {},
    customerSegmentKeys: const {},
    firstOrderEvidenceByKey: const {},
  );

  @override
  Future<QuoteTrustedContext> resolveInTransaction({
    required Session session,
    required int customerAccountId,
    required QuoteRequest request,
  }) => resolve(customerAccountId: customerAccountId, request: request);
}

final class _T065PointsBalance
    implements
        QuotePointsBalanceProvider,
        TransactionalQuotePointsBalanceProvider {
  @override
  Future<BigInt> balanceForCustomer(int customerAccountId) async => BigInt.zero;

  @override
  Future<BigInt> balanceForCustomerInTransaction({
    required Session session,
    required int customerAccountId,
  }) => balanceForCustomer(customerAccountId);
}

final class _T065QuoteSource
    implements QuoteSourceProvider, TransactionalQuoteSourceProvider {
  const _T065QuoteSource({this.beforeLoad});

  final Future<void> Function()? beforeLoad;

  @override
  Future<QuoteSourceBundle> load({
    required QuoteRequest request,
    required QuoteTrustedContext context,
  }) async {
    await beforeLoad?.call();
    return QuoteSourceBundle(
      pricedLines: [
        for (final line in request.lines)
          QuotePricedLine(
            storeId: line.storeId,
            branchId: line.branchId,
            productId: line.productId,
            nameAr: 'صنف',
            nameEn: 'Fixture item',
            quantity: line.quantity,
            originalUnitPriceMinor: BigInt.from(1500),
            effectiveUnitPriceMinor: BigInt.from(1500),
            currency: FxCurrency.USD,
            priceFingerprint: 't065-fixture-price',
          ),
      ],
      deliveryFeePolicy: _t065FeePolicy,
      deliveryFeeFxVersion: _t065Fx,
      fxVersions: [_t065Fx],
      promotions: const [],
      bonusItemPrices: const [],
      commissionScopes: const [],
      commissionResolutions: const [],
      sourceVersions: const {'fixture': 1},
      publicVersionRefs: const {'fixturePrice': 1},
      privateSnapshot: const {},
    );
  }

  @override
  Future<QuoteSourceBundle> loadInTransaction({
    required Session session,
    required QuoteRequest request,
    required QuoteTrustedContext context,
  }) => load(request: request, context: context);
}

final class _T065QuoteSourceBarrier {
  _T065QuoteSourceBarrier(this.expectedArrivals);

  final int expectedArrivals;
  final Completer<void> _released = Completer<void>();
  var _arrivals = 0;

  Future<void> arrive() {
    _arrivals += 1;
    if (_arrivals >= expectedArrivals && !_released.isCompleted) {
      _released.complete();
    }
    return _released.future;
  }
}

final FxRateVersion _t065Fx = FxRateVersion(
  fxRateVersionId: 701,
  policy: FxMoneyPolicy(
    sourceCurrency: FxCurrency.USD,
    targetCurrency: FxCurrency.LBP,
    rateNumerator: BigInt.from(2),
    rateDenominator: BigInt.one,
    marginNumerator: BigInt.zero,
    marginDenominator: BigInt.one,
    roundingMode: FxRoundingMode.halfUp,
  ),
  effectiveFrom: DateTime.utc(2026, 1, 1),
  state: 'approved',
  approvalId: 1,
  createdByAccountId: 1,
  createdAt: DateTime.utc(2026, 1, 1),
);

final DeliveryFeePolicyVersion _t065FeePolicy = DeliveryFeePolicyVersion(
  deliveryFeeVersionId: 601,
  fxRateVersionId: 701,
  currency: FxCurrency.LBP,
  regionKey: 'fixture-region',
  effectiveFrom: DateTime.utc(2026, 1, 1),
  state: 'approved',
  approvalId: 1,
  aggregationPolicy: DeliveryFeeAggregationPolicy.additive,
  rules: [
    DeliveryFeeRule(
      ruleOrder: 1,
      component: DeliveryFeeComponent.base,
      enabled: true,
      kind: DeliveryFeeRuleKind.flat,
      amountMinorNumerator: BigInt.zero,
      amountMinorDenominator: BigInt.one,
      currency: FxCurrency.LBP,
      roundingMode: FxRoundingMode.halfUp,
      unitKey: 'order',
      priorityOrder: null,
      lowerBoundNumerator: null,
      lowerBoundDenominator: null,
      upperBoundNumerator: null,
      upperBoundDenominator: null,
      includeLowerBound: null,
      includeUpperBound: null,
      regionKey: null,
      windowStartUtc: null,
      windowEndUtc: null,
      includeWindowStart: null,
      includeWindowEnd: null,
    ),
  ],
);

final class _ApprovalFixture {
  const _ApprovalFixture({
    required this.orderId,
    required this.unitId,
    required this.customerId,
    required this.courierId,
    required this.otherCustomerId,
    required this.addressId,
    required this.quoteId,
  });

  final int orderId;
  final int unitId;
  final int customerId;
  final int courierId;
  final int otherCustomerId;
  final int addressId;
  final int quoteId;
}
