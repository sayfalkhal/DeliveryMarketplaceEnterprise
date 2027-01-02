import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_models.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_service.dart';
import 'package:postgres/postgres.dart';

/// T065 records a server-priced customer decision without changing the
/// confirmed order snapshot or claiming that an item has been purchased.
final class CustomerPurchaseChangeService {
  static const _purchaseProgressScreen = 'delivery.orders.purchase_progress';
  CustomerPurchaseChangeService({
    required Connection connection,
    required QuoteService quotes,
  }) : _connection = connection,
       _quotes = quotes;

  final Connection _connection;
  final QuoteService _quotes;

  Future<Map<String, Object?>> createProposal({
    required int courierAccountId,
    required int orderId,
    required int deliveryUnitId,
    required int expectedOrderVersion,
    required int expectedUnitVersion,
    required String sourceLineKey,
    required int expectedActualRevision,
    required String changeKind,
    int? proposedProductId,
    int? proposedQuantity,
    required String idempotencyKey,
  }) async {
    _validateIds(courierAccountId, orderId, deliveryUnitId);
    if (expectedOrderVersion < 0 ||
        expectedUnitVersion < 0 ||
        expectedActualRevision < 1 ||
        !RegExp(r'^catalog:[1-9][0-9]*$').hasMatch(sourceLineKey) ||
        idempotencyKey.trim().isEmpty ||
        idempotencyKey.length > 200 ||
        !const {
          'quantity',
          'replacement',
          'unavailable',
        }.contains(changeKind)) {
      throw const CustomerPurchaseChangeValidationException('invalid_request');
    }
    if ((changeKind == 'replacement' &&
            ((proposedProductId ?? 0) <= 0 || (proposedQuantity ?? 0) <= 0)) ||
        (changeKind == 'quantity' && (proposedQuantity ?? 0) <= 0) ||
        (changeKind == 'unavailable' && proposedQuantity != 0) ||
        (changeKind != 'replacement' && proposedProductId != null)) {
      throw const CustomerPurchaseChangeValidationException('invalid_change');
    }
    final canonical = jsonEncode({
      'orderId': orderId,
      'deliveryUnitId': deliveryUnitId,
      'expectedOrderVersion': expectedOrderVersion,
      'expectedUnitVersion': expectedUnitVersion,
      'sourceLineKey': sourceLineKey,
      'expectedActualRevision': expectedActualRevision,
      'changeKind': changeKind,
      'proposedProductId': proposedProductId,
      'proposedQuantity': proposedQuantity,
    });
    final requestHash = sha256.convert(utf8.encode(canonical)).toString();

    final preflight = await _connection.runTx((tx) async {
      await _requireCourier(tx, courierAccountId, orderId, deliveryUnitId);
      final prior = await tx.execute(
        Sql.named('''
          SELECT proposal_id, request_hash
          FROM customer_purchase_change_proposals
          WHERE order_id=@orderId AND actor_account_id=@actorId
            AND event_key=@eventKey
        '''),
        parameters: {
          'orderId': orderId,
          'actorId': courierAccountId,
          'eventKey': idempotencyKey,
        },
      );
      if (prior.isNotEmpty) {
        if (prior.single[1] != requestHash) {
          throw const CustomerPurchaseChangeConflictException(
            'idempotency_key_conflict',
          );
        }
        return {'replayId': prior.single[0] as int};
      }
      final rows = await tx.execute(
        Sql.named('''
          SELECT o.customer_account_id, o.snapshot, o.execution_version,
                 u.state_version, u.status, u.assigned_to_account_id,
                 o.quote_id
          FROM customer_orders o JOIN delivery_units u USING(order_id)
          WHERE o.order_id=@orderId AND u.delivery_unit_id=@unitId
          FOR UPDATE OF o, u
        '''),
        parameters: {'orderId': orderId, 'unitId': deliveryUnitId},
      );
      if (rows.isEmpty)
        throw const CustomerPurchaseChangeNotFoundException(
          'order_or_unit_not_found',
        );
      final row = rows.single;
      if (row[5] != courierAccountId)
        throw const CustomerPurchaseChangeAuthorizationException();
      if (row[4] != 'purchasing')
        throw const CustomerPurchaseChangeConflictException(
          'unit_not_purchasing',
        );
      if (row[2] != expectedOrderVersion || row[3] != expectedUnitVersion) {
        throw const CustomerPurchaseChangeConflictException(
          'state_version_changed',
        );
      }
      final snapshot = _json(row[1]);
      final original = _originalLine(snapshot, sourceLineKey);
      if (original == null)
        throw const CustomerPurchaseChangeConflictException(
          'snapshot_line_unavailable',
        );
      if (sourceLineKey.startsWith('custom:')) {
        throw const CustomerPurchaseChangeConflictException(
          'custom_line_repricing_unsupported',
        );
      }
      final actual = await _latestActual(
        tx,
        orderId,
        deliveryUnitId,
        sourceLineKey,
      );
      if (actual == null ||
          actual['revision'] != expectedActualRevision ||
          actual['requiresCustomerApproval'] != true) {
        throw const CustomerPurchaseChangeConflictException(
          'actual_revision_not_approval_required',
        );
      }
      final actualQty = actual['quantity'] as int;
      if ((changeKind == 'unavailable' && actualQty != 0) ||
          (changeKind == 'quantity' && proposedQuantity != actualQty)) {
        throw const CustomerPurchaseChangeConflictException(
          'actual_quantity_mismatch',
        );
      }
      final allocation = await tx.execute(
        Sql.named(
          '''SELECT quantity FROM delivery_unit_lines
        WHERE order_id=@orderId AND delivery_unit_id=@unitId AND source_line_key=@line''',
        ),
        parameters: {
          'orderId': orderId,
          'unitId': deliveryUnitId,
          'line': sourceLineKey,
        },
      );
      if (allocation.isEmpty)
        throw const CustomerPurchaseChangeConflictException(
          'snapshot_line_unavailable',
        );
      final allocatedQuantity = allocation.single[0] as int;
      original['allocatedQuantity'] = allocatedQuantity;
      final currentChange = <String, Object?>{
        'deliveryUnitId': deliveryUnitId,
        'sourceLineKey': sourceLineKey,
        'actualRevision': expectedActualRevision,
        'actual': actual,
        'source': _sourceView(original),
        'changeKind': changeKind,
        'proposedProductId': proposedProductId,
        'proposedQuantity': proposedQuantity,
      };
      final aggregateChanges = await _currentAggregateChanges(
        tx,
        orderId: orderId,
        orderSnapshot: snapshot,
        currentChange: currentChange,
      );
      final quoteRequest = _aggregateRequest(snapshot, aggregateChanges);
      final trustedPricing = _trustedPurchasePricingForChanges(
        parentQuoteId: row[6] as int,
        changes: aggregateChanges,
      );
      final actualRevisions = <String, int>{
        for (final change in aggregateChanges)
          _actualRevisionKey(
            change['deliveryUnitId'] as int,
            change['sourceLineKey'] as String,
          ): change['actualRevision'] as int,
      };
      return {
        'customerId': row[0] as int,
        'parentQuoteId': row[6] as int,
        'snapshot': snapshot,
        'original': original,
        'actual': actual,
        'request': quoteRequest,
        'trustedPricing': trustedPricing,
        'aggregateChanges': aggregateChanges,
        'currentChange': currentChange,
        'actualRevisions': actualRevisions,
        'orderVersion': row[2] as int,
        'unitVersion': row[3] as int,
      };
    });
    if (preflight['replayId'] is int) {
      final rows = await _connection.execute(
        Sql.named(
          'SELECT proposal_id, order_id, delivery_unit_id FROM customer_purchase_change_proposals WHERE proposal_id=@id',
        ),
        parameters: {'id': preflight['replayId']},
      );
      return _readOne(
        rows.single[1] as int,
        rows.single[2] as int,
        rows.single[0] as int,
        customer: false,
      );
    }
    final customerId = preflight['customerId'] as int;
    final actual = Map<String, Object?>.from(preflight['actual'] as Map);
    final original = Map<String, Object?>.from(preflight['original'] as Map);
    final quoteRequest = preflight['request'] as QuoteRequest;
    final trustedPricing =
        preflight['trustedPricing'] as TrustedPurchasePricingInput;
    late final QuoteSnapshot quote;
    try {
      quote = await _quotes.createQuote(
        customerAccountId: customerId,
        request: quoteRequest,
        trustedPurchasePricing: trustedPricing,
      );
    } on QuotePricingException {
      throw const CustomerPurchaseChangeConflictException(
        'authoritative_quote_unavailable',
      );
    } on QuoteContextUnavailableException {
      throw const CustomerPurchaseChangeConflictException(
        'authoritative_quote_unavailable',
      );
    } on QuoteSourceUnavailableException {
      throw const CustomerPurchaseChangeConflictException(
        'authoritative_quote_unavailable',
      );
    } on QuoteConflictException {
      throw const CustomerPurchaseChangeConflictException(
        'authoritative_quote_unavailable',
      );
    } on QuoteNotFoundException {
      throw const CustomerPurchaseChangeConflictException(
        'authoritative_quote_unavailable',
      );
    } on QuoteUnsupportedIntentException {
      throw const CustomerPurchaseChangeConflictException(
        'authoritative_quote_unavailable',
      );
    } on QuoteValidationException {
      throw const CustomerPurchaseChangeConflictException(
        'authoritative_quote_unavailable',
      );
    } on FormatException {
      throw const CustomerPurchaseChangeConflictException(
        'authoritative_quote_unavailable',
      );
    } on TypeError {
      throw const CustomerPurchaseChangeConflictException(
        'authoritative_quote_unavailable',
      );
    }
    if (!_quoteMatchesActual(
      quote.publicSnapshot.itemLines,
      quoteRequest,
      changeKind,
      proposedProductId,
      proposedQuantity,
      actual,
      original,
    )) {
      throw const CustomerPurchaseChangeConflictException(
        'authoritative_quote_does_not_match_actual',
      );
    }
    final inserted = await _connection.runTx((tx) async {
      await _requireCourier(tx, courierAccountId, orderId, deliveryUnitId);
      final repeat = await tx.execute(
        Sql.named(
          '''SELECT proposal_id, request_hash FROM customer_purchase_change_proposals
          WHERE order_id=@orderId AND actor_account_id=@actorId AND event_key=@eventKey''',
        ),
        parameters: {
          'orderId': orderId,
          'actorId': courierAccountId,
          'eventKey': idempotencyKey,
        },
      );
      if (repeat.isNotEmpty) {
        if (repeat.single[1] != requestHash)
          throw const CustomerPurchaseChangeConflictException(
            'idempotency_key_conflict',
          );
        return repeat.single[0] as int;
      }
      final locked = await tx.execute(
        Sql.named(
          '''SELECT o.execution_version,u.state_version,u.assigned_to_account_id,u.status
          FROM customer_orders o JOIN delivery_units u USING(order_id)
          WHERE o.order_id=@orderId AND u.delivery_unit_id=@unitId FOR UPDATE OF o,u''',
        ),
        parameters: {'orderId': orderId, 'unitId': deliveryUnitId},
      );
      if (locked.isEmpty)
        throw const CustomerPurchaseChangeNotFoundException(
          'order_or_unit_not_found',
        );
      if (locked.single[2] != courierAccountId)
        throw const CustomerPurchaseChangeAuthorizationException();
      if (locked.single[3] != 'purchasing' ||
          locked.single[0] != expectedOrderVersion ||
          locked.single[1] != expectedUnitVersion) {
        throw const CustomerPurchaseChangeConflictException(
          'state_version_changed',
        );
      }
      final latest = await _latestActual(
        tx,
        orderId,
        deliveryUnitId,
        sourceLineKey,
      );
      if (latest == null ||
          latest['revision'] != expectedActualRevision ||
          latest['quantity'] != actual['quantity'] ||
          latest['unitPriceMinor'] != actual['unitPriceMinor'] ||
          latest['currency'] != actual['currency']) {
        throw const CustomerPurchaseChangeConflictException(
          'actual_revision_changed',
        );
      }
      final aggregateNow = await _currentAggregateChanges(
        tx,
        orderId: orderId,
        orderSnapshot: Map<String, Object?>.from(preflight['snapshot'] as Map),
        currentChange: Map<String, Object?>.from(
          preflight['currentChange'] as Map,
        ),
      );
      if (!_sameJson(aggregateNow, preflight['aggregateChanges'])) {
        throw const CustomerPurchaseChangeConflictException(
          'aggregate_quote_stale',
        );
      }
      final existing = await tx.execute(
        Sql.named('''SELECT p.proposal_id,p.change_snapshot
        FROM customer_purchase_change_proposals p
        LEFT JOIN customer_purchase_change_decision_events d USING(proposal_id)
        WHERE p.order_id=@orderId AND p.delivery_unit_id=@unitId
          AND p.actual_revisions @> jsonb_build_object(CAST(@revisionKey AS TEXT),CAST(@actualRevision AS BIGINT))
          AND d.proposal_id IS NULL
        LIMIT 1'''),
        parameters: {
          'orderId': orderId,
          'unitId': deliveryUnitId,
          'revisionKey': _actualRevisionKey(deliveryUnitId, sourceLineKey),
          'actualRevision': expectedActualRevision,
        },
      );
      if (existing.isNotEmpty)
        if (existing.any(
          (row) => _sameJson(
            _json(row[1])['aggregateChanges'],
            preflight['aggregateChanges'],
          ),
        )) {
          throw const CustomerPurchaseChangeConflictException(
            'proposal_pending',
          );
        }
      final revisionRows = await tx.execute(
        Sql.named('''SELECT COALESCE(MAX(proposal_revision),0)+1 FROM customer_purchase_change_proposals
          WHERE order_id=@orderId AND delivery_unit_id=@unitId'''),
        parameters: {'orderId': orderId, 'unitId': deliveryUnitId},
      );
      final revision = revisionRows.single[0] as int;
      final ref = 'purchase-change:$orderId:$deliveryUnitId:$revision';
      final changeSnapshot = {
        'sourceLineKey': sourceLineKey,
        'deliveryUnitId': deliveryUnitId,
        'actualRevision': expectedActualRevision,
        'actual': actual,
        'source': _sourceView(original),
        'changeKind': changeKind,
        'proposedProductId': proposedProductId,
        'proposedQuantity': proposedQuantity,
        'trustedPurchasePricing': trustedPricing.toJson(),
        'aggregateChanges': preflight['aggregateChanges'],
        'quote': quote.publicSnapshot.toJson(),
      };
      final rows = await tx.execute(
        Sql.named('''INSERT INTO customer_purchase_change_proposals
          (order_id,delivery_unit_id,proposal_revision,actor_account_id,event_key,request_hash,
           operation_reference,base_order_version,base_unit_version,actual_revisions,change_snapshot,quote_id)
          VALUES (@orderId,@unitId,@revision,@actorId,@eventKey,@hash,@ref,@orderVersion,@unitVersion,
                  @actualRevisions::jsonb,@changeSnapshot::jsonb,@quoteId)
          RETURNING proposal_id'''),
        parameters: {
          'orderId': orderId,
          'unitId': deliveryUnitId,
          'revision': revision,
          'actorId': courierAccountId,
          'eventKey': idempotencyKey,
          'hash': requestHash,
          'ref': ref,
          'orderVersion': expectedOrderVersion,
          'unitVersion': expectedUnitVersion,
          'actualRevisions': jsonEncode(
            preflight['actualRevisions'] as Map<String, int>,
          ),
          'changeSnapshot': jsonEncode(changeSnapshot),
          'quoteId': quote.quoteId,
        },
      );
      return rows.single[0] as int;
    });
    return _readOne(orderId, deliveryUnitId, inserted, customer: false);
  }

  Future<List<Map<String, Object?>>> listForCourier({
    required int courierAccountId,
    required int orderId,
    required int deliveryUnitId,
  }) async {
    await _requireAssigned(courierAccountId, orderId, deliveryUnitId);
    return _list(orderId, deliveryUnitId);
  }

  Future<List<Map<String, Object?>>> listForCustomer({
    required int customerAccountId,
    required int orderId,
    required int deliveryUnitId,
  }) async {
    await _requireCustomerOwner(customerAccountId, orderId);
    return _list(orderId, deliveryUnitId);
  }

  Future<Map<String, Object?>> decide({
    required int customerAccountId,
    required int orderId,
    required int deliveryUnitId,
    required int proposalId,
    required int expectedProposalRevision,
    required String decision,
    required String idempotencyKey,
  }) async {
    if (!const {'approved', 'rejected'}.contains(decision) ||
        expectedProposalRevision <= 0 ||
        idempotencyKey.trim().isEmpty ||
        idempotencyKey.length > 200)
      throw const CustomerPurchaseChangeValidationException('invalid_request');
    final hash = sha256
        .convert(
          utf8.encode(
            jsonEncode({
              'proposalId': proposalId,
              'expectedProposalRevision': expectedProposalRevision,
              'decision': decision,
            }),
          ),
        )
        .toString();
    final result = await _connection.runTx((tx) async {
      final rows = await tx.execute(
        Sql.named('''SELECT o.customer_account_id,p.proposal_revision,p.order_id,p.delivery_unit_id,u.status,o.snapshot
        FROM customer_purchase_change_proposals p JOIN customer_orders o USING(order_id)
        JOIN delivery_units u ON u.order_id=p.order_id AND u.delivery_unit_id=p.delivery_unit_id
        WHERE p.proposal_id=@proposalId AND p.order_id=@orderId AND p.delivery_unit_id=@unitId
        FOR UPDATE OF o,p,u'''),
        parameters: {
          'proposalId': proposalId,
          'orderId': orderId,
          'unitId': deliveryUnitId,
        },
      );
      if (rows.isEmpty)
        throw const CustomerPurchaseChangeNotFoundException(
          'proposal_not_found',
        );
      final row = rows.single;
      if (row[0] != customerAccountId)
        throw const CustomerPurchaseChangeAuthorizationException();
      if (row[1] != expectedProposalRevision)
        throw const CustomerPurchaseChangeConflictException(
          'proposal_revision_changed',
        );
      final prior = await tx.execute(
        Sql.named(
          '''SELECT decision,request_hash,event_key,occurred_at FROM customer_purchase_change_decision_events WHERE proposal_id=@proposalId''',
        ),
        parameters: {'proposalId': proposalId},
      );
      if (prior.isNotEmpty) {
        if (prior.single[0] == decision &&
            prior.single[1] == hash &&
            prior.single[2] == idempotencyKey)
          return {
            'decision': decision,
            'occurredAtUtc': (prior.single[3] as DateTime)
                .toUtc()
                .toIso8601String(),
            'replay': true,
          };
        throw const CustomerPurchaseChangeConflictException(
          'proposal_already_decided',
        );
      }
      if (row[4] != 'purchasing')
        throw const CustomerPurchaseChangeConflictException(
          'unit_not_purchasing',
        );
      final proposal = await tx.execute(
        Sql.named(
          '''SELECT actual_revisions,quote_id,change_snapshot FROM customer_purchase_change_proposals WHERE proposal_id=@proposalId''',
        ),
        parameters: {'proposalId': proposalId},
      );
      final actualRevisions = _json(proposal.single[0]);
      if (decision == 'approved') {
        try {
          final storedSnapshot = _json(proposal.single[2]);
          final currentAggregate = await _currentAggregateChanges(
            tx,
            orderId: orderId,
            orderSnapshot: _json(row[5]),
          );
          final currentRevisions = <String, int>{
            for (final change in currentAggregate)
              _actualRevisionKey(
                change['deliveryUnitId'] as int,
                change['sourceLineKey'] as String,
              ): change['actualRevision'] as int,
          };
          if (!_sameJson(actualRevisions, currentRevisions) ||
              !_sameJson(
                storedSnapshot['aggregateChanges'],
                currentAggregate,
              )) {
            throw const CustomerPurchaseChangeConflictException(
              'aggregate_quote_stale',
            );
          }
          final trustedPricing = _trustedPurchasePricingFromSnapshot(
            storedSnapshot,
          );
          final validation = await _quotes.validateQuoteInTransaction(
            session: tx,
            customerAccountId: customerAccountId,
            quoteId: proposal.single[1] as int,
            trustedPurchasePricing: trustedPricing,
          );
          if (validation.status != QuoteValidationStatus.current ||
              validation.repriceRequired)
            throw const CustomerPurchaseChangeConflictException('quote_stale');
        } on QuoteNotFoundException {
          throw const CustomerPurchaseChangeConflictException(
            'quote_unavailable',
          );
        } on QuotePricingException {
          throw const CustomerPurchaseChangeConflictException(
            'quote_unavailable',
          );
        } on QuoteContextUnavailableException {
          throw const CustomerPurchaseChangeConflictException(
            'quote_unavailable',
          );
        } on QuoteSourceUnavailableException {
          throw const CustomerPurchaseChangeConflictException(
            'quote_unavailable',
          );
        } on QuoteConflictException {
          throw const CustomerPurchaseChangeConflictException(
            'quote_unavailable',
          );
        } on QuoteUnsupportedIntentException {
          throw const CustomerPurchaseChangeConflictException(
            'quote_unavailable',
          );
        } on QuoteValidationException {
          throw const CustomerPurchaseChangeConflictException(
            'quote_unavailable',
          );
        } on FormatException {
          throw const CustomerPurchaseChangeConflictException(
            'quote_unavailable',
          );
        } on TypeError {
          throw const CustomerPurchaseChangeConflictException(
            'quote_unavailable',
          );
        }
      }
      final rowsInserted = await tx.execute(
        Sql.named('''INSERT INTO customer_purchase_change_decision_events
        (proposal_id,actor_account_id,expected_proposal_revision,decision,event_key,request_hash,operation_reference)
        VALUES (@proposalId,@actorId,@revision,@decision,@eventKey,@hash,@ref)
        RETURNING occurred_at'''),
        parameters: {
          'proposalId': proposalId,
          'actorId': customerAccountId,
          'revision': expectedProposalRevision,
          'decision': decision,
          'eventKey': idempotencyKey,
          'hash': hash,
          'ref': 'purchase-decision:$proposalId:$expectedProposalRevision',
        },
      );
      return {
        'decision': decision,
        'occurredAtUtc': (rowsInserted.single[0] as DateTime)
            .toUtc()
            .toIso8601String(),
        'replay': false,
      };
    });
    return {
      'decision': {
        'proposalId': proposalId,
        'proposalRevision': expectedProposalRevision,
        'decision': result['decision'],
        'occurredAtUtc': result['occurredAtUtc'],
      },
    };
  }

  /// T066 invokes this inside the transaction that records an actual purchase.
  /// It makes no state transition. Ordinary unchanged actuals need no proposal.
  Future<void> assertUnitPurchaseAllowedInTransaction(
    Session session, {
    required int orderId,
    required int deliveryUnitId,
  }) async {
    final ownerRows = await session.execute(
      Sql.named(
        '''SELECT customer_account_id,snapshot FROM customer_orders WHERE order_id=@orderId''',
      ),
      parameters: {'orderId': orderId},
    );
    if (ownerRows.isEmpty)
      throw const CustomerPurchaseChangeNotFoundException('order_not_found');
    final customerId = ownerRows.single[0] as int;
    final orderSnapshot = _json(ownerRows.single[1]);
    final aggregateChanges = await _currentAggregateChanges(
      session,
      orderId: orderId,
      orderSnapshot: orderSnapshot,
    );
    final aggregateRevisions = <String, int>{
      for (final change in aggregateChanges)
        _actualRevisionKey(
          change['deliveryUnitId'] as int,
          change['sourceLineKey'] as String,
        ): change['actualRevision'] as int,
    };
    final aggregateRevisionJson = jsonEncode(aggregateRevisions);
    final actualRows = await session.execute(
      Sql.named(
        '''SELECT DISTINCT ON (source_line_key) source_line_key,line_revision,
      actual_quantity,actual_unit_price_minor,currency,event_snapshot FROM delivery_unit_purchase_progress_events
      WHERE order_id=@orderId AND delivery_unit_id=@unitId AND event_kind='line_actual'
      ORDER BY source_line_key,line_revision DESC,event_id DESC''',
      ),
      parameters: {'orderId': orderId, 'unitId': deliveryUnitId},
    );
    for (final row in actualRows) {
      final event = _json(row[5]);
      if (event['requiresCustomerApproval'] != true) continue;
      final line = row[0] as String;
      final lineApproval = await session.execute(
        Sql.named('''SELECT p.proposal_id
          FROM customer_purchase_change_proposals p
          JOIN customer_purchase_change_decision_events d USING(proposal_id)
          WHERE p.order_id=@orderId AND p.delivery_unit_id=@unitId
            AND p.change_snapshot->>'sourceLineKey'=@lineKey
            AND p.change_snapshot->>'actualRevision'=@revision
            AND d.decision='approved'
          ORDER BY p.proposal_id DESC LIMIT 1'''),
        parameters: {
          'orderId': orderId,
          'unitId': deliveryUnitId,
          'lineKey': line,
          'revision': (row[1] as int).toString(),
        },
      );
      if (lineApproval.isEmpty) {
        throw const CustomerPurchaseChangeConflictException(
          'customer_approval_required',
        );
      }
      final proposals = await session.execute(
        Sql.named('''SELECT p.proposal_id,p.proposal_revision,p.change_snapshot,p.quote_id
        FROM customer_purchase_change_proposals p
        JOIN customer_purchase_change_decision_events d USING(proposal_id)
        WHERE p.order_id=@orderId AND d.decision='approved'
          AND p.actual_revisions=@actualRevisions::jsonb
        ORDER BY p.proposal_id DESC LIMIT 1'''),
        parameters: {
          'orderId': orderId,
          'actualRevisions': aggregateRevisionJson,
        },
      );
      Map<String, Object?>? candidate;
      if (proposals.isNotEmpty) {
        final p = proposals.single;
        candidate = {
          'id': p[0],
          'revision': p[1],
          'snapshot': _json(p[2]),
          'quoteId': p[3],
        };
      }
      if (candidate == null)
        throw const CustomerPurchaseChangeConflictException(
          'customer_approval_required',
        );
      final candidateSnapshot = candidate['snapshot'] as Map<String, Object?>;
      if (!_sameJson(candidateSnapshot['aggregateChanges'], aggregateChanges)) {
        throw const CustomerPurchaseChangeConflictException(
          'aggregate_quote_stale',
        );
      }
      try {
        final trustedPricing = _trustedPurchasePricingFromSnapshot(
          candidateSnapshot,
        );
        final validation = await _quotes.validateQuoteInTransaction(
          session: session,
          customerAccountId: customerId,
          quoteId: candidate['quoteId'] as int,
          trustedPurchasePricing: trustedPricing,
        );
        if (validation.status != QuoteValidationStatus.current ||
            validation.repriceRequired)
          throw const CustomerPurchaseChangeConflictException('quote_stale');
      } on QuoteNotFoundException {
        throw const CustomerPurchaseChangeConflictException(
          'quote_unavailable',
        );
      } on QuotePricingException {
        throw const CustomerPurchaseChangeConflictException(
          'quote_unavailable',
        );
      } on QuoteContextUnavailableException {
        throw const CustomerPurchaseChangeConflictException(
          'quote_unavailable',
        );
      } on QuoteSourceUnavailableException {
        throw const CustomerPurchaseChangeConflictException(
          'quote_unavailable',
        );
      } on QuoteConflictException {
        throw const CustomerPurchaseChangeConflictException(
          'quote_unavailable',
        );
      } on QuoteUnsupportedIntentException {
        throw const CustomerPurchaseChangeConflictException(
          'quote_unavailable',
        );
      } on QuoteValidationException {
        throw const CustomerPurchaseChangeConflictException(
          'quote_unavailable',
        );
      } on FormatException {
        throw const CustomerPurchaseChangeConflictException(
          'quote_unavailable',
        );
      } on TypeError {
        throw const CustomerPurchaseChangeConflictException(
          'quote_unavailable',
        );
      }
      final decisions = await session.execute(
        Sql.named(
          '''SELECT decision FROM customer_purchase_change_decision_events WHERE proposal_id=@id''',
        ),
        parameters: {'id': candidate['id']},
      );
      if (decisions.isEmpty || decisions.single[0] != 'approved')
        throw const CustomerPurchaseChangeConflictException(
          'customer_approval_required',
        );
      final snap = candidateSnapshot;
      final aggregate = snap['aggregateChanges'];
      if (aggregate is! List || aggregate.any((value) => value is! Map)) {
        throw const CustomerPurchaseChangeConflictException(
          'aggregate_quote_evidence_missing',
        );
      }
      final aggregateRequest = _aggregateRequest(
        orderSnapshot,
        aggregate
            .map((value) => Map<String, Object?>.from(value as Map))
            .toList(),
      );
      final quote = _json(snap['quote']);
      final quoteLines = quote['itemLines'];
      if (quoteLines is! List ||
          !_quoteMatchesRequest(
            quoteLines
                .whereType<Map>()
                .map((line) => Map<String, Object?>.from(line))
                .toList(),
            aggregateRequest,
          )) {
        throw const CustomerPurchaseChangeConflictException(
          'approved_quote_actual_mismatch',
        );
      }
    }
  }

  Future<Map<String, Object?>> _readOne(
    int orderId,
    int unitId,
    int proposalId, {
    required bool customer,
  }) async {
    final rows = await _connection.execute(
      Sql.named(
        '''SELECT p.proposal_id,p.proposal_revision,p.change_snapshot,p.created_at,
      d.decision,d.occurred_at,o.snapshot FROM customer_purchase_change_proposals p
      JOIN customer_orders o USING(order_id)
      LEFT JOIN customer_purchase_change_decision_events d USING(proposal_id)
      WHERE p.proposal_id=@id AND p.order_id=@orderId AND p.delivery_unit_id=@unitId''',
      ),
      parameters: {'id': proposalId, 'orderId': orderId, 'unitId': unitId},
    );
    if (rows.isEmpty)
      throw const CustomerPurchaseChangeNotFoundException('proposal_not_found');
    final r = rows.single;
    final s = _json(r[2]);
    final decision = r[4] as String?;
    final current = await _connection.execute(
      Sql.named(
        '''SELECT line_revision FROM delivery_unit_purchase_progress_events
      WHERE order_id=@orderId AND delivery_unit_id=@unitId AND source_line_key=@lineKey AND event_kind='line_actual'
      ORDER BY line_revision DESC,event_id DESC LIMIT 1''',
      ),
      parameters: {
        'orderId': orderId,
        'unitId': unitId,
        'lineKey': s['sourceLineKey'],
      },
    );
    final lineSuperseded =
        current.isEmpty || current.single[0] != s['actualRevision'];
    final aggregateCurrent = await _connection.runTx((tx) async {
      final changes = await _currentAggregateChanges(
        tx,
        orderId: orderId,
        orderSnapshot: _json(r[6]),
      );
      return _sameJson(s['aggregateChanges'], changes);
    });
    final superseded =
        decision == null && (lineSuperseded || !aggregateCurrent);
    final status = decision ?? (superseded ? 'superseded' : 'pending');
    return {
      'proposal': {
        'proposalId': r[0],
        'proposalRevision': r[1],
        'sourceLineKey': s['sourceLineKey'],
        'actualRevision': s['actualRevision'],
        'actual': s['actual'],
        'requiresCustomerApproval': true,
        'source': s['source'],
        'changeKind': s['changeKind'],
        'proposedProductId': s['proposedProductId'],
        'proposedQuantity': s['proposedQuantity'],
        'quoteId': (await _quoteId(orderId, unitId, proposalId)),
        'quote': s['quote'],
        'status': status,
        'decision': decision == null
            ? null
            : {
                'decision': decision,
                'occurredAtUtc': (r[5] as DateTime).toUtc().toIso8601String(),
              },
        'createdAtUtc': (r[3] as DateTime).toUtc().toIso8601String(),
      },
    };
  }

  Future<int> _quoteId(int orderId, int unitId, int id) async {
    final r = await _connection.execute(
      Sql.named(
        'SELECT quote_id FROM customer_purchase_change_proposals WHERE proposal_id=@id AND order_id=@orderId AND delivery_unit_id=@unitId',
      ),
      parameters: {'id': id, 'orderId': orderId, 'unitId': unitId},
    );
    return r.single[0] as int;
  }

  Future<List<Map<String, Object?>>> _list(int orderId, int unitId) async {
    final ids = await _connection.execute(
      Sql.named(
        'SELECT proposal_id FROM customer_purchase_change_proposals WHERE order_id=@orderId AND delivery_unit_id=@unitId ORDER BY proposal_revision',
      ),
      parameters: {'orderId': orderId, 'unitId': unitId},
    );
    return [
      for (final r in ids)
        (await _readOne(
              orderId,
              unitId,
              r[0] as int,
              customer: true,
            ))['proposal']
            as Map<String, Object?>,
    ];
  }

  Future<void> _requireAssigned(int actor, int order, int unit) async {
    _validateIds(actor, order, unit);
    await _connection.runTx((tx) => _requireCourier(tx, actor, order, unit));
  }

  Future<void> _requireCourier(
    Session tx,
    int actor,
    int order,
    int unit,
  ) async {
    final permission = await tx.execute(
      Sql.named('''SELECT actor.account_id
      FROM accounts actor JOIN roles role ON role.role_id=actor.role_id
      JOIN role_permission_grants grant_row ON grant_row.role_id=role.role_id
      JOIN permissions permission ON permission.permission_id=grant_row.permission_id
      WHERE actor.account_id=@actorId AND role.role_key='delivery'
        AND permission.screen_key=@screenKey AND permission.action_key IN ('view','edit')
      FOR SHARE OF actor,role,grant_row,permission'''),
      parameters: {'actorId': actor, 'screenKey': _purchaseProgressScreen},
    );
    if (permission.isEmpty)
      throw const CustomerPurchaseChangeAuthorizationException();
    final r = await tx.execute(
      Sql.named(
        'SELECT assigned_to_account_id FROM delivery_units WHERE order_id=@orderId AND delivery_unit_id=@unitId FOR UPDATE',
      ),
      parameters: {'orderId': order, 'unitId': unit},
    );
    if (r.isEmpty)
      throw const CustomerPurchaseChangeNotFoundException(
        'order_or_unit_not_found',
      );
    if (r.single[0] != actor)
      throw const CustomerPurchaseChangeAuthorizationException();
  }

  Future<void> _requireCustomerOwner(int actor, int order) async {
    final r = await _connection.execute(
      Sql.named(
        'SELECT customer_account_id FROM customer_orders WHERE order_id=@orderId',
      ),
      parameters: {'orderId': order},
    );
    if (r.isEmpty)
      throw const CustomerPurchaseChangeNotFoundException('order_not_found');
    if (r.single[0] != actor)
      throw const CustomerPurchaseChangeAuthorizationException();
  }

  Future<Map<String, Object?>?> _latestActual(
    Session tx,
    int order,
    int unit,
    String line,
  ) async {
    final r = await tx.execute(
      Sql.named(
        '''SELECT line_revision,actual_quantity,actual_unit_price_minor,currency,occurred_at,event_snapshot FROM delivery_unit_purchase_progress_events WHERE order_id=@orderId AND delivery_unit_id=@unitId AND source_line_key=@line AND event_kind='line_actual' ORDER BY line_revision DESC,event_id DESC LIMIT 1''',
      ),
      parameters: {'orderId': order, 'unitId': unit, 'line': line},
    );
    if (r.isEmpty) return null;
    final x = r.single;
    final snapshot = _json(x[5]);
    return {
      'revision': x[0],
      'quantity': x[1],
      'unitPriceMinor': (x[2] as int?)?.toString(),
      'currency': x[3],
      'updatedAtUtc': (x[4] as DateTime).toUtc().toIso8601String(),
      'requiresCustomerApproval': snapshot['requiresCustomerApproval'],
    };
  }

  Future<List<Map<String, Object?>>> _currentAggregateChanges(
    Session tx, {
    required int orderId,
    required Map<String, Object?> orderSnapshot,
    Map<String, Object?>? currentChange,
  }) async {
    final targetUnitId = currentChange?['deliveryUnitId'] as int?;
    final targetLineKey = currentChange?['sourceLineKey'] as String?;
    final changes = <Map<String, Object?>>[];
    final seen = <String>{};
    final rows = await tx.execute(
      Sql.named(
        '''SELECT DISTINCT ON (delivery_unit_id,source_line_key)
          delivery_unit_id,source_line_key,line_revision,actual_quantity,
          actual_unit_price_minor,currency,event_snapshot
        FROM delivery_unit_purchase_progress_events
        WHERE order_id=@orderId AND event_kind='line_actual'
        ORDER BY delivery_unit_id,source_line_key,line_revision DESC,event_id DESC''',
      ),
      parameters: {'orderId': orderId},
    );
    for (final row in rows) {
      final unitId = row[0] as int;
      final lineKey = row[1] as String;
      final key = _actualRevisionKey(unitId, lineKey);
      final event = _json(row[6]);
      if (event['requiresCustomerApproval'] != true) {
        continue;
      }
      if (currentChange != null &&
          unitId == targetUnitId &&
          lineKey == targetLineKey) {
        changes.add(_aggregateChangeView(currentChange, unitId));
        seen.add(key);
        continue;
      }
      final actual = <String, Object?>{
        'revision': row[2],
        'quantity': row[3],
        'unitPriceMinor': (row[4] as int?)?.toString(),
        'currency': row[5],
        'requiresCustomerApproval': true,
      };
      final priorRows = await tx.execute(
        Sql.named('''SELECT p.change_snapshot,d.decision
          FROM customer_purchase_change_proposals p
          LEFT JOIN customer_purchase_change_decision_events d USING(proposal_id)
          WHERE p.order_id=@orderId AND p.delivery_unit_id=@unitId
            AND p.change_snapshot->>'sourceLineKey'=@lineKey
          ORDER BY p.proposal_revision DESC,p.proposal_id DESC LIMIT 1'''),
        parameters: {'orderId': orderId, 'unitId': unitId, 'lineKey': lineKey},
      );
      if (priorRows.isNotEmpty && priorRows.single[1] != 'rejected') {
        final prior = _json(priorRows.single[0]);
        if (prior['actualRevision'] == row[2]) {
          changes.add(_aggregateChangeView(prior, unitId));
          seen.add(key);
          continue;
        }
      }
      final original = _originalLine(orderSnapshot, lineKey);
      if (original == null) {
        throw const CustomerPurchaseChangeConflictException(
          'custom_line_change_unsupported',
        );
      }
      final allocation = await tx.execute(
        Sql.named('''SELECT quantity FROM delivery_unit_lines
          WHERE order_id=@orderId AND delivery_unit_id=@unitId
            AND source_line_key=@lineKey'''),
        parameters: {'orderId': orderId, 'unitId': unitId, 'lineKey': lineKey},
      );
      if (allocation.isEmpty) {
        throw const CustomerPurchaseChangeConflictException(
          'unit_allocation_unavailable',
        );
      }
      original['allocatedQuantity'] = allocation.single[0] as int;
      final quantity = actual['quantity'] as int;
      changes.add({
        'deliveryUnitId': unitId,
        'sourceLineKey': lineKey,
        'actualRevision': actual['revision'],
        'actual': actual,
        'source': _sourceView(original),
        'changeKind': quantity == 0 ? 'unavailable' : 'quantity',
        'proposedProductId': null,
        'proposedQuantity': quantity,
      });
      seen.add(key);
    }
    if (currentChange != null &&
        !seen.contains(_actualRevisionKey(targetUnitId!, targetLineKey!))) {
      throw const CustomerPurchaseChangeConflictException(
        'actual_revision_not_approval_required',
      );
    }
    return changes;
  }

  Map<String, Object?> _aggregateChangeView(
    Map<String, Object?> snapshot,
    int deliveryUnitId,
  ) {
    final actual = _json(snapshot['actual']);
    return {
      'deliveryUnitId': deliveryUnitId,
      'sourceLineKey': snapshot['sourceLineKey'],
      'actualRevision': snapshot['actualRevision'],
      'actual': {
        'revision': actual['revision'],
        'quantity': actual['quantity'],
        'unitPriceMinor': actual['unitPriceMinor'],
        'currency': actual['currency'],
        'requiresCustomerApproval': actual['requiresCustomerApproval'],
      },
      'source': snapshot['source'],
      'changeKind': snapshot['changeKind'],
      'proposedProductId': snapshot['proposedProductId'],
      'proposedQuantity': snapshot['proposedQuantity'],
    };
  }

  QuoteRequest _aggregateRequest(
    Map<String, Object?> orderSnapshot,
    List<Map<String, Object?>> changes,
  ) {
    final quote = _json(orderSnapshot['quote']);
    final request = QuoteRequest.fromJson(_json(quote['request']));
    final quantities = <(int, int, int), int>{
      for (final line in request.lines)
        (line.storeId, line.branchId, line.productId): line.quantity,
    };
    final bySource = <String, List<Map<String, Object?>>>{};
    for (final change in changes) {
      final line = change['sourceLineKey'];
      if (line is! String || !RegExp(r'^catalog:[1-9][0-9]*$').hasMatch(line)) {
        throw const CustomerPurchaseChangeConflictException(
          'custom_line_change_unsupported',
        );
      }
      bySource.putIfAbsent(line, () => <Map<String, Object?>>[]).add(change);
    }
    for (final sourceChanges in bySource.values) {
      final source = _json(sourceChanges.first['source']);
      final storeId = source['storeId'];
      final branchId = source['branchId'];
      final productId = source['productId'];
      final requestedQuantity = source['requestedQuantity'];
      if (storeId is! int ||
          branchId is! int ||
          productId is! int ||
          requestedQuantity is! int) {
        throw const CustomerPurchaseChangeConflictException(
          'snapshot_line_unavailable',
        );
      }
      final sourceKey = (storeId, branchId, productId);
      final matchingRequest = request.lines
          .where(
            (line) =>
                line.storeId == storeId &&
                line.branchId == branchId &&
                line.productId == productId,
          )
          .toList();
      if (matchingRequest.length != 1 ||
          matchingRequest.single.quantity != requestedQuantity) {
        throw const CustomerPurchaseChangeConflictException(
          'quote_line_mapping_ambiguous',
        );
      }
      final units = <int>{};
      var allocated = 0;
      for (final change in sourceChanges) {
        final unitId = change['deliveryUnitId'];
        final allocatedQuantity = _json(change['source'])['allocatedQuantity'];
        if (unitId is! int ||
            allocatedQuantity is! int ||
            allocatedQuantity <= 0 ||
            !units.add(unitId)) {
          throw const CustomerPurchaseChangeConflictException(
            'unit_allocation_unavailable',
          );
        }
        allocated += allocatedQuantity;
      }
      if (allocated > requestedQuantity) {
        throw const CustomerPurchaseChangeConflictException(
          'unit_allocation_exceeds_order_quantity',
        );
      }
      quantities[sourceKey] = requestedQuantity - allocated;
      for (final change in sourceChanges) {
        final kind = change['changeKind'];
        final proposedQuantity = change['proposedQuantity'];
        if (kind == 'quantity') {
          if (proposedQuantity is! int || proposedQuantity <= 0) {
            throw const CustomerPurchaseChangeConflictException(
              'invalid_change_snapshot',
            );
          }
          quantities[sourceKey] = quantities[sourceKey]! + proposedQuantity;
        } else if (kind == 'replacement') {
          final proposedProduct = change['proposedProductId'];
          if (proposedProduct is! int ||
              proposedProduct <= 0 ||
              proposedQuantity is! int ||
              proposedQuantity <= 0) {
            throw const CustomerPurchaseChangeConflictException(
              'invalid_change_snapshot',
            );
          }
          final replacementKey = (storeId, branchId, proposedProduct);
          quantities[replacementKey] =
              (quantities[replacementKey] ?? 0) + proposedQuantity;
        } else if (kind != 'unavailable') {
          throw const CustomerPurchaseChangeConflictException(
            'invalid_change_snapshot',
          );
        }
      }
    }
    final updated = <QuoteLineRequest>[
      for (final entry in quantities.entries)
        if (entry.value > 0)
          QuoteLineRequest(
            storeId: entry.key.$1,
            branchId: entry.key.$2,
            productId: entry.key.$3,
            quantity: entry.value,
          ),
    ];
    if (updated.isEmpty && request.customLineIds.isEmpty)
      throw const CustomerPurchaseChangeConflictException(
        'empty_repriced_order_unsupported',
      );
    return QuoteRequest(
      lines: updated,
      customLineIds: request.customLineIds,
      pricingRequestId: request.pricingRequestId,
      pricingRequestRevision: request.pricingRequestRevision,
      customerAddressId: request.customerAddressId,
      reportCurrency: request.reportCurrency,
      optionalCustomerFeeAccepted: request.optionalCustomerFeeAccepted,
      couponCode: request.couponCode,
      loyaltyRedemptionRequested: request.loyaltyRedemptionRequested,
    );
  }

  TrustedPurchasePricingInput _trustedPurchasePricingForChanges({
    required int parentQuoteId,
    required List<Map<String, Object?>> changes,
  }) {
    final segments = <TrustedPurchasePriceSegment>[];
    for (final change in changes) {
      if (change['changeKind'] != 'quantity') continue;
      final actual = _json(change['actual']);
      final source = _json(change['source']);
      final priceRaw = actual['unitPriceMinor'];
      final currencyRaw = actual['currency'];
      final price = priceRaw is String ? BigInt.tryParse(priceRaw) : null;
      final currency = currencyRaw is String
          ? FxCurrency.values.where((value) => value.name == currencyRaw)
          : const <FxCurrency>[];
      final proposedQuantity = change['proposedQuantity'];
      if (proposedQuantity is! int ||
          proposedQuantity <= 0 ||
          price == null ||
          price <= BigInt.zero ||
          currency.length != 1) {
        throw const CustomerPurchaseChangeConflictException(
          'actual_price_unavailable',
        );
      }
      segments.add(
        TrustedPurchasePriceSegment(
          sourceLineKey: change['sourceLineKey'] as String,
          actualRevision: change['actualRevision'] as int,
          deliveryUnitId: change['deliveryUnitId'] as int,
          storeId: source['storeId'] as int,
          branchId: source['branchId'] as int,
          productId: source['productId'] as int,
          quantity: proposedQuantity,
          unitPriceMinor: price,
          currency: currency.single,
        ),
      );
    }
    return TrustedPurchasePricingInput(
      parentQuoteId: parentQuoteId,
      segments: segments,
    );
  }

  String _actualRevisionKey(int unitId, String lineKey) => '$unitId|$lineKey';

  bool _quoteMatchesRequest(
    List<Map<String, Object?>> itemLines,
    QuoteRequest request,
  ) {
    for (final requested in request.lines) {
      final actualQuantity = itemLines
          .where(
            (line) =>
                line['storeId'] == requested.storeId &&
                line['branchId'] == requested.branchId &&
                line['productId'] == requested.productId,
          )
          .fold<int>(
            0,
            (total, line) => total + (line['quantity'] as int? ?? 0),
          );
      if (actualQuantity != requested.quantity) return false;
    }
    final customIds = itemLines
        .where((line) => line['lineType'] == 'custom')
        .map((line) => line['customLineId'])
        .whereType<int>()
        .toSet();
    return customIds.length == request.customLineIds.length &&
        customIds.containsAll(request.customLineIds);
  }

  TrustedPurchasePricingInput _trustedPurchasePricingFromSnapshot(
    Map<String, Object?> snapshot,
  ) {
    final raw = snapshot['trustedPurchasePricing'];
    if (raw is! Map) {
      throw const CustomerPurchaseChangeConflictException(
        'trusted_pricing_evidence_missing',
      );
    }
    try {
      return TrustedPurchasePricingInput.fromJson(
        Map<String, Object?>.from(raw),
      );
    } on Object {
      throw const CustomerPurchaseChangeConflictException(
        'trusted_pricing_evidence_invalid',
      );
    }
  }

  Map<String, Object?>? _originalLine(
    Map<String, Object?> snapshot,
    String key,
  ) {
    final id = int.tryParse(key.substring('catalog:'.length));
    final cart = _json(snapshot['cart']);
    final lines = cart['lines'];
    if (lines is! List) return null;
    for (final raw in lines) {
      if (raw is! Map) continue;
      final m = Map<String, Object?>.from(raw);
      if (m['cartLineId'] == id) return m;
    }
    return null;
  }

  Map<String, Object?> _sourceView(Map<String, Object?> line) => {
    'storeId': line['storeId'],
    'storeNameAr': line['storeNameAr'],
    'storeNameEn': line['storeNameEn'],
    'branchId': line['branchId'],
    'branchAddress': line['branchAddress'],
    'productId': line['productId'],
    'productNameAr': line['productNameAr'],
    'productNameEn': line['productNameEn'],
    'requestedQuantity': line['quantity'],
    'allocatedQuantity': line['allocatedQuantity'],
  };
  bool _quoteMatchesActual(
    List<Map<String, Object?>> lines,
    QuoteRequest request,
    String kind,
    int? proposedProduct,
    int? proposedQuantity,
    Map<String, Object?> actual,
    Map<String, Object?> original,
  ) {
    for (final requested in request.lines) {
      final quotedQuantity = lines
          .where(
            (line) =>
                line['storeId'] == requested.storeId &&
                line['branchId'] == requested.branchId &&
                line['productId'] == requested.productId,
          )
          .fold<int>(
            0,
            (total, line) => total + (line['quantity'] as int? ?? 0),
          );
      if (quotedQuantity != requested.quantity) return false;
    }
    if (kind == 'unavailable') {
      return actual['quantity'] == 0;
    }
    if (kind == 'replacement') {
      final proposedTotal = request.lines
          .where(
            (line) =>
                line.storeId == original['storeId'] &&
                line.branchId == original['branchId'] &&
                line.productId == proposedProduct,
          )
          .fold<int>(0, (total, line) => total + line.quantity);
      return proposedTotal >= (proposedQuantity ?? 0);
    }
    final product = _sourceId(original);
    final trustedPrice = actual['unitPriceMinor'];
    final trustedCurrency = actual['currency'];
    return lines.any(
      (line) =>
          line['storeId'] == original['storeId'] &&
          line['branchId'] == original['branchId'] &&
          line['productId'] == product &&
          line['quantity'] == actual['quantity'] &&
          line['effectiveUnitPriceMinor'] == trustedPrice &&
          line['sourceCurrency'] == trustedCurrency,
    );
  }

  int? _sourceId(Object? raw) {
    if (raw is Map) return raw['productId'] as int?;
    return null;
  }

  Map<String, Object?> _json(Object? raw) {
    final value = raw is String ? jsonDecode(raw) : raw;
    if (value is! Map) return <String, Object?>{};
    return Map<String, Object?>.from(value);
  }

  bool _sameJson(Object? left, Object? right) =>
      jsonEncode(_canonicalJson(left)) == jsonEncode(_canonicalJson(right));

  Object? _canonicalJson(Object? value) {
    if (value is Map) {
      final entries = value.entries.toList()
        ..sort((a, b) => a.key.toString().compareTo(b.key.toString()));
      return {
        for (final entry in entries)
          entry.key.toString(): _canonicalJson(entry.value),
      };
    }
    if (value is Iterable) return value.map(_canonicalJson).toList();
    return value;
  }

  void _validateIds(int a, int o, int u) {
    if (a <= 0 || o <= 0 || u <= 0)
      throw const CustomerPurchaseChangeValidationException('invalid_request');
  }
}

final class CustomerPurchaseChangeAuthorizationException implements Exception {
  const CustomerPurchaseChangeAuthorizationException();
}

final class CustomerPurchaseChangeNotFoundException implements Exception {
  const CustomerPurchaseChangeNotFoundException(this.code);
  final String code;
}

final class CustomerPurchaseChangeConflictException implements Exception {
  const CustomerPurchaseChangeConflictException(this.code);
  final String code;
}

final class CustomerPurchaseChangeValidationException implements Exception {
  const CustomerPurchaseChangeValidationException(this.code);
  final String code;
}
