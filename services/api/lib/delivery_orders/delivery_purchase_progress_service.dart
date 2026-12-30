import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart';

import 'delivery_order_execution_service.dart';

/// A read-only view of one catalog line in the confirmed order snapshot.
final class DeliveryPurchaseChecklistLine {
  const DeliveryPurchaseChecklistLine({
    required this.sourceLineKey,
    required this.productId,
    required this.productNameAr,
    required this.productNameEn,
    required this.customerNote,
    required this.requestedQuantity,
    required this.allocatedQuantity,
    required this.prices,
    required this.actual,
    required this.requiresCustomerApproval,
  });

  final String sourceLineKey;
  final int productId;
  final String productNameAr;
  final String productNameEn;
  final String customerNote;
  final int requestedQuantity;
  final int allocatedQuantity;
  final List<Map<String, Object?>> prices;
  final DeliveryPurchaseLineActual? actual;
  final bool requiresCustomerApproval;

  Map<String, Object?> toJson() => {
    'lineKey': sourceLineKey,
    'kind': 'catalog',
    'productId': productId,
    'productNameAr': productNameAr,
    'productNameEn': productNameEn,
    'customerNote': customerNote,
    'requestedQuantity': requestedQuantity,
    'allocatedQuantity': allocatedQuantity,
    'originalPrices': prices,
    'actual': actual?.toJson(),
    'requiresCustomerApproval': requiresCustomerApproval,
  };
}

final class DeliveryPurchaseUnresolvedLine {
  const DeliveryPurchaseUnresolvedLine({
    required this.sourceLineKey,
    required this.sourceStoreName,
    required this.description,
    required this.requestedQuantity,
    required this.allocatedQuantity,
  });

  final String sourceLineKey;
  final String sourceStoreName;
  final String description;
  final int requestedQuantity;
  final int allocatedQuantity;

  Map<String, Object?> toJson() => {
    'lineKey': sourceLineKey,
    'kind': 'custom',
    'sourceStoreName': sourceStoreName,
    'description': description,
    'requestedQuantity': requestedQuantity,
    'allocatedQuantity': allocatedQuantity,
    'reason': 'store_branch_and_price_unknown',
  };
}

final class DeliveryPurchaseChecklistStore {
  const DeliveryPurchaseChecklistStore({
    required this.storeId,
    required this.storeNameAr,
    required this.storeNameEn,
    required this.branchId,
    required this.branchAddress,
    required this.visitedAtUtc,
    required this.lines,
  });

  final int storeId;
  final String storeNameAr;
  final String storeNameEn;
  final int branchId;
  final String branchAddress;
  final DateTime? visitedAtUtc;
  final List<DeliveryPurchaseChecklistLine> lines;

  Map<String, Object?> toJson() => {
    'storeId': storeId,
    'storeNameAr': storeNameAr,
    'storeNameEn': storeNameEn,
    'branchId': branchId,
    'branchAddress': branchAddress,
    'visitedAtUtc': visitedAtUtc?.toUtc().toIso8601String(),
    'lines': [for (final line in lines) line.toJson()],
  };
}

final class DeliveryPurchaseChecklist {
  const DeliveryPurchaseChecklist({
    required this.orderId,
    required this.deliveryUnitId,
    required this.orderVersion,
    required this.unitVersion,
    required this.orderStatus,
    required this.unitStatus,
    required this.stores,
    required this.unresolvedLines,
  });

  final int orderId;
  final int deliveryUnitId;
  final int orderVersion;
  final int unitVersion;
  final String orderStatus;
  final String unitStatus;
  final List<DeliveryPurchaseChecklistStore> stores;
  final List<DeliveryPurchaseUnresolvedLine> unresolvedLines;

  Map<String, Object?> toJson() => {
    'orderId': orderId,
    'deliveryUnitId': deliveryUnitId,
    'orderVersion': orderVersion,
    'unitVersion': unitVersion,
    'orderStatus': orderStatus,
    'unitStatus': unitStatus,
    'stores': [for (final store in stores) store.toJson()],
    'unresolvedLines': [for (final line in unresolvedLines) line.toJson()],
  };
}

final class DeliveryPurchaseLineActual {
  const DeliveryPurchaseLineActual({
    required this.sourceLineKey,
    required this.revision,
    required this.quantity,
    required this.unitPriceMinor,
    required this.currency,
    required this.recordedAtUtc,
  });

  final String sourceLineKey;
  final int revision;
  final int quantity;
  final String? unitPriceMinor;
  final String? currency;
  final DateTime recordedAtUtc;

  Map<String, Object?> toJson() => {
    'revision': revision,
    'quantity': quantity,
    'unitPriceMinor': unitPriceMinor,
    'currency': currency,
    'updatedAtUtc': recordedAtUtc.toUtc().toIso8601String(),
  };
}

final class DeliveryPurchaseVisit {
  const DeliveryPurchaseVisit({
    required this.orderId,
    required this.deliveryUnitId,
    required this.branchId,
    required this.visitedAtUtc,
    required this.idempotentReplay,
  });

  final int orderId;
  final int deliveryUnitId;
  final int branchId;
  final DateTime visitedAtUtc;
  final bool idempotentReplay;

  Map<String, Object?> toJson() => {
    'orderId': orderId,
    'deliveryUnitId': deliveryUnitId,
    'branchId': branchId,
    'visitedAtUtc': visitedAtUtc.toUtc().toIso8601String(),
    'idempotentReplay': idempotentReplay,
  };
}

final class DeliveryPurchaseActualResult {
  const DeliveryPurchaseActualResult({
    required this.actual,
    required this.requiresCustomerApproval,
    required this.idempotentReplay,
  });

  final DeliveryPurchaseLineActual actual;
  final bool requiresCustomerApproval;
  final bool idempotentReplay;

  Map<String, Object?> toJson() => {
    'actual': actual.toJson(),
    'requiresCustomerApproval': requiresCustomerApproval,
  };
}

/// Courier-scoped read and append-only visit/actual observations.
///
/// All source identity and baseline values come from the confirmed order and
/// delivery-unit allocation snapshots. No live catalog data is consulted.
final class DeliveryPurchaseProgressService {
  DeliveryPurchaseProgressService({required Connection connection})
    : _connection = connection,
      _execution = DeliveryOrderExecutionService(connection);

  static const permissionScreenKey = 'delivery.orders.purchase_progress';
  static const eventTable = 'delivery_unit_purchase_progress_events';

  final Connection _connection;
  final DeliveryOrderExecutionService _execution;

  Future<DeliveryPurchaseChecklist> readChecklist({
    required int courierAccountId,
    required int orderId,
    required int deliveryUnitId,
  }) => _connection.runTx(
    (tx) async {
      final header = await _lockAssignedUnit(
        tx,
        courierAccountId: courierAccountId,
        orderId: orderId,
        deliveryUnitId: deliveryUnitId,
        expectedOrderVersion: null,
        expectedUnitVersion: null,
      );
      _requirePurchasableStatus(header.unitStatus);
      final orderSnapshot = _jsonObject(header.snapshot);
      final cart = _jsonObject(orderSnapshot['cart']);
      final catalogLines = _snapshotLines(cart['lines'], 'cartLineId');
      final customLines = _snapshotLines(cart['customLines'], 'customLineId');

      final allocationRows = await tx.execute(
        Sql.named('''
          SELECT source_line_key, quantity
          FROM delivery_unit_lines
          WHERE order_id=@orderId AND delivery_unit_id=@unitId
          ORDER BY source_line_key
        '''),
        parameters: {'orderId': orderId, 'unitId': deliveryUnitId},
      );
      if (allocationRows.isEmpty &&
          (catalogLines.isNotEmpty || customLines.isNotEmpty)) {
        throw const DeliveryPurchaseProgressConflictException(
          'unit_allocation_unavailable',
        );
      }

      final visitRows = await tx.execute(
        Sql.named('''
          SELECT DISTINCT ON (branch_id) branch_id, occurred_at
          FROM $eventTable
          WHERE order_id=@orderId AND delivery_unit_id=@unitId
            AND event_kind='branch_visit'
          ORDER BY branch_id, occurred_at DESC, event_id DESC
        '''),
        parameters: {'orderId': orderId, 'unitId': deliveryUnitId},
      );
      final visits = <int, DateTime>{
        for (final row in visitRows)
          row[0] as int: (row[1] as DateTime).toUtc(),
      };
      final actualRows = await tx.execute(
        Sql.named('''
          SELECT DISTINCT ON (source_line_key)
                 source_line_key, line_revision, actual_quantity,
                 actual_unit_price_minor, currency, occurred_at, event_snapshot
          FROM $eventTable
          WHERE order_id=@orderId AND delivery_unit_id=@unitId
            AND event_kind='line_actual'
          ORDER BY source_line_key, line_revision DESC, event_id DESC
        '''),
        parameters: {'orderId': orderId, 'unitId': deliveryUnitId},
      );
      final actuals = <String, DeliveryPurchaseLineActual>{};
      final approvalFlags = <String, bool>{};
      for (final row in actualRows) {
        final key = row[0] as String;
        actuals[key] = DeliveryPurchaseLineActual(
          sourceLineKey: key,
          revision: row[1] as int,
          quantity: row[2] as int,
          unitPriceMinor: (row[3] as int?)?.toString(),
          currency: row[4] as String?,
          recordedAtUtc: (row[5] as DateTime).toUtc(),
        );
        final snapshot = _jsonObject(row[6]);
        approvalFlags[key] = snapshot['requiresCustomerApproval'] == true;
      }

      final grouped = <(int, int), _StoreGroup>{};
      final unresolved = <DeliveryPurchaseUnresolvedLine>[];
      for (final row in allocationRows) {
        final sourceLineKey = row[0] as String;
        final allocatedQuantity = row[1] as int;
        if (sourceLineKey.startsWith('custom:')) {
          final id = int.tryParse(sourceLineKey.substring('custom:'.length));
          final line = id == null ? null : customLines[id];
          unresolved.add(
            DeliveryPurchaseUnresolvedLine(
              sourceLineKey: sourceLineKey,
              sourceStoreName: _nonblank(line?['sourceStoreName']),
              description: _nonblank(line?['description']),
              requestedQuantity: _positiveInt(line?['quantity']),
              allocatedQuantity: allocatedQuantity,
            ),
          );
          continue;
        }
        if (!sourceLineKey.startsWith('catalog:')) {
          throw const DeliveryPurchaseProgressConflictException(
            'invalid_unit_line_key',
          );
        }
        final id = int.tryParse(sourceLineKey.substring('catalog:'.length));
        final line = id == null ? null : catalogLines[id];
        if (line == null) {
          throw const DeliveryPurchaseProgressConflictException(
            'snapshot_line_unavailable',
          );
        }
        final storeId = _positiveInt(line['storeId']);
        final branchId = _positiveInt(line['branchId']);
        final productId = _positiveInt(line['productId']);
        if (storeId <= 0 || branchId <= 0 || productId <= 0) {
          throw const DeliveryPurchaseProgressConflictException(
            'snapshot_line_unavailable',
          );
        }
        final key = (storeId, branchId);
        final group = grouped.putIfAbsent(
          key,
          () => _StoreGroup(
            storeId: storeId,
            storeNameAr: _nonblank(line['storeNameAr']),
            storeNameEn: _nonblank(line['storeNameEn']),
            branchId: branchId,
            branchAddress: _nonblank(line['branchAddress']),
            visitedAtUtc: visits[branchId],
          ),
        );
        final prices = _snapshotPrices(line['prices']);
        final actual = actuals[sourceLineKey];
        group.lines.add(
          DeliveryPurchaseChecklistLine(
            sourceLineKey: sourceLineKey,
            productId: productId,
            productNameAr: _nonblank(line['productNameAr']),
            productNameEn: _nonblank(line['productNameEn']),
            customerNote: _nonblank(line['customerNote']),
            requestedQuantity: _positiveInt(line['quantity']),
            allocatedQuantity: allocatedQuantity,
            prices: prices,
            actual: actual,
            requiresCustomerApproval:
                approvalFlags[sourceLineKey] ??
                (actual != null &&
                    _requiresCustomerApproval(
                      actualQuantity: actual.quantity,
                      allocatedQuantity: allocatedQuantity,
                      actualUnitPriceMinor: actual.unitPriceMinor,
                      currency: actual.currency,
                      sourcePrices: prices,
                    )),
          ),
        );
      }
      return DeliveryPurchaseChecklist(
        orderId: orderId,
        deliveryUnitId: deliveryUnitId,
        orderVersion: header.orderVersion,
        unitVersion: header.unitVersion,
        orderStatus: header.orderStatus,
        unitStatus: header.unitStatus,
        stores: [for (final group in grouped.values) group.freeze()],
        unresolvedLines: unresolved,
      );
    },
    settings: TransactionSettings(isolationLevel: IsolationLevel.readCommitted),
  );

  Future<DeliveryPurchaseVisit> recordBranchVisit({
    required int courierAccountId,
    required int orderId,
    required int deliveryUnitId,
    required int storeId,
    required int branchId,
    required int expectedOrderVersion,
    required int expectedUnitVersion,
    required String idempotencyKey,
  }) async {
    _validateCommon(
      courierAccountId: courierAccountId,
      orderId: orderId,
      deliveryUnitId: deliveryUnitId,
      expectedOrderVersion: expectedOrderVersion,
      expectedUnitVersion: expectedUnitVersion,
      idempotencyKey: idempotencyKey,
    );
    if (storeId <= 0 || branchId <= 0) {
      throw const DeliveryPurchaseProgressValidationException();
    }
    await _preflightBranchVisit(
      courierAccountId: courierAccountId,
      orderId: orderId,
      deliveryUnitId: deliveryUnitId,
      storeId: storeId,
      branchId: branchId,
    );
    final postStartHeader = await _ensurePurchaseStarted(
      courierAccountId: courierAccountId,
      orderId: orderId,
      deliveryUnitId: deliveryUnitId,
      expectedOrderVersion: expectedOrderVersion,
      expectedUnitVersion: expectedUnitVersion,
      idempotencyKey: idempotencyKey,
    );
    return _connection.runTx(
      (tx) async {
        final header = await _lockAssignedUnit(
          tx,
          courierAccountId: courierAccountId,
          orderId: orderId,
          deliveryUnitId: deliveryUnitId,
          expectedOrderVersion: postStartHeader.orderVersion,
          expectedUnitVersion: postStartHeader.unitVersion,
        );
        final idempotency = _eventIdentity(
          actorAccountId: courierAccountId,
          orderId: orderId,
          deliveryUnitId: deliveryUnitId,
          kind: 'branch_visit',
          idempotencyKey: idempotencyKey,
        );
        final requestHash = _hash({
          ...idempotency.canonicalBase,
          'storeId': storeId,
          'branchId': branchId,
          'expectedOrderVersion': expectedOrderVersion,
          'expectedUnitVersion': expectedUnitVersion,
        });
        final replay = await _findReplay(
          tx,
          orderId: orderId,
          actorAccountId: courierAccountId,
          eventKey: idempotency.eventKey,
          expectedHash: requestHash,
        );
        if (replay != null) {
          if (replay[2] != branchId) {
            throw const DeliveryPurchaseProgressConflictException(
              'idempotency_key_conflict',
            );
          }
          return DeliveryPurchaseVisit(
            orderId: orderId,
            deliveryUnitId: deliveryUnitId,
            branchId: branchId,
            visitedAtUtc: (replay[1] as DateTime).toUtc(),
            idempotentReplay: true,
          );
        }
        _requireExpectedVersions(
          header,
          postStartHeader.orderVersion,
          postStartHeader.unitVersion,
        );
        _requirePurchasableStatus(header.unitStatus);
        if (!await _unitHasBranch(
          tx,
          orderId: orderId,
          deliveryUnitId: deliveryUnitId,
          snapshot: header.snapshot,
          storeId: storeId,
          branchId: branchId,
        )) {
          throw const DeliveryPurchaseProgressAuthorizationException();
        }
        final rows = await tx.execute(
          Sql.named('''
            INSERT INTO $eventTable
              (order_id, delivery_unit_id, actor_account_id, event_kind,
               event_key, request_hash, operation_reference, branch_id,
               event_snapshot)
            VALUES (@orderId, @unitId, @actorId, 'branch_visit',
                    @eventKey, @requestHash, @operationReference, @branchId,
                    @snapshot::JSONB)
            RETURNING occurred_at
          '''),
          parameters: {
            'orderId': orderId,
            'unitId': deliveryUnitId,
            'actorId': courierAccountId,
            'eventKey': idempotency.eventKey,
            'requestHash': requestHash,
            'operationReference': idempotency.operationReference,
            'branchId': branchId,
            'snapshot': jsonEncode({'storeId': storeId, 'branchId': branchId}),
          },
        );
        return DeliveryPurchaseVisit(
          orderId: orderId,
          deliveryUnitId: deliveryUnitId,
          branchId: branchId,
          visitedAtUtc: (rows.single[0] as DateTime).toUtc(),
          idempotentReplay: false,
        );
      },
      settings: TransactionSettings(
        isolationLevel: IsolationLevel.readCommitted,
      ),
    );
  }

  Future<DeliveryPurchaseActualResult> recordLineActual({
    required int courierAccountId,
    required int orderId,
    required int deliveryUnitId,
    required String sourceLineKey,
    required int expectedOrderVersion,
    required int expectedUnitVersion,
    required int expectedActualRevision,
    required int actualQuantity,
    required String? actualUnitPriceMinor,
    required String? currency,
    required String idempotencyKey,
  }) async {
    _validateCommon(
      courierAccountId: courierAccountId,
      orderId: orderId,
      deliveryUnitId: deliveryUnitId,
      expectedOrderVersion: expectedOrderVersion,
      expectedUnitVersion: expectedUnitVersion,
      idempotencyKey: idempotencyKey,
    );
    final priceMinor = _parseMinorPrice(actualUnitPriceMinor);
    if (sourceLineKey.trim().isEmpty ||
        sourceLineKey.length > 200 ||
        !RegExp(r'^catalog:[1-9][0-9]*$').hasMatch(sourceLineKey) ||
        expectedActualRevision < 0 ||
        actualQuantity < 0 ||
        actualQuantity > 0x7fffffffffffffff ||
        (actualQuantity == 0 && (priceMinor != null || currency != null)) ||
        (actualQuantity > 0 &&
            (priceMinor == null ||
                currency == null ||
                !const {'USD', 'LBP'}.contains(currency)))) {
      throw const DeliveryPurchaseProgressValidationException();
    }
    await _preflightLineActual(
      courierAccountId: courierAccountId,
      orderId: orderId,
      deliveryUnitId: deliveryUnitId,
      sourceLineKey: sourceLineKey,
    );
    final postStartHeader = await _ensurePurchaseStarted(
      courierAccountId: courierAccountId,
      orderId: orderId,
      deliveryUnitId: deliveryUnitId,
      expectedOrderVersion: expectedOrderVersion,
      expectedUnitVersion: expectedUnitVersion,
      idempotencyKey: idempotencyKey,
    );
    return _connection.runTx(
      (tx) async {
        final header = await _lockAssignedUnit(
          tx,
          courierAccountId: courierAccountId,
          orderId: orderId,
          deliveryUnitId: deliveryUnitId,
          expectedOrderVersion: postStartHeader.orderVersion,
          expectedUnitVersion: postStartHeader.unitVersion,
        );
        final idempotency = _eventIdentity(
          actorAccountId: courierAccountId,
          orderId: orderId,
          deliveryUnitId: deliveryUnitId,
          kind: 'line_actual',
          idempotencyKey: idempotencyKey,
        );
        final requestHash = _hash({
          ...idempotency.canonicalBase,
          'sourceLineKey': sourceLineKey,
          'expectedOrderVersion': expectedOrderVersion,
          'expectedUnitVersion': expectedUnitVersion,
          'expectedActualRevision': expectedActualRevision,
          'actualQuantity': actualQuantity,
          'actualUnitPriceMinor': priceMinor?.toString(),
          'currency': currency,
        });
        final replay = await _findReplay(
          tx,
          orderId: orderId,
          actorAccountId: courierAccountId,
          eventKey: idempotency.eventKey,
          expectedHash: requestHash,
        );
        if (replay != null) {
          if (replay[0] != sourceLineKey || replay[3] is! int) {
            throw const DeliveryPurchaseProgressConflictException(
              'idempotency_key_conflict',
            );
          }
          final row = replay;
          final actual = DeliveryPurchaseLineActual(
            sourceLineKey: sourceLineKey,
            revision: row[3] as int,
            quantity: row[4] as int,
            unitPriceMinor: (row[5] as int?)?.toString(),
            currency: row[6] as String?,
            recordedAtUtc: (row[1] as DateTime).toUtc(),
          );
          final snapshot = _jsonObject(row[7]);
          return DeliveryPurchaseActualResult(
            actual: actual,
            requiresCustomerApproval:
                snapshot['requiresCustomerApproval'] == true,
            idempotentReplay: true,
          );
        }
        _requireExpectedVersions(
          header,
          postStartHeader.orderVersion,
          postStartHeader.unitVersion,
        );
        _requirePurchasableStatus(header.unitStatus);

        final snapshot = _jsonObject(header.snapshot);
        final cart = _jsonObject(snapshot['cart']);
        final id = int.parse(sourceLineKey.substring('catalog:'.length));
        final sourceLine = _snapshotLines(cart['lines'], 'cartLineId')[id];
        final allocationRows = await tx.execute(
          Sql.named('''
            SELECT quantity FROM delivery_unit_lines
            WHERE order_id=@orderId AND delivery_unit_id=@unitId
              AND source_line_key=@lineKey
          '''),
          parameters: {
            'orderId': orderId,
            'unitId': deliveryUnitId,
            'lineKey': sourceLineKey,
          },
        );
        if (sourceLine == null || allocationRows.isEmpty) {
          throw const DeliveryPurchaseProgressAuthorizationException();
        }
        if (_positiveInt(sourceLine['storeId']) <= 0 ||
            _positiveInt(sourceLine['branchId']) <= 0) {
          throw const DeliveryPurchaseProgressConflictException(
            'snapshot_line_unavailable',
          );
        }
        final allocatedQuantity = allocationRows.single[0] as int;
        final latestRows = await tx.execute(
          Sql.named('''
            SELECT line_revision FROM $eventTable
            WHERE delivery_unit_id=@unitId AND source_line_key=@lineKey
              AND event_kind='line_actual'
            ORDER BY line_revision DESC LIMIT 1
          '''),
          parameters: {'unitId': deliveryUnitId, 'lineKey': sourceLineKey},
        );
        final currentRevision = latestRows.isEmpty
            ? 0
            : latestRows.single[0] as int;
        if (currentRevision != expectedActualRevision) {
          throw const DeliveryPurchaseProgressConflictException(
            'actual_revision_changed',
          );
        }
        final sourcePrices = _snapshotPrices(sourceLine['prices']);
        final requiresApproval = _requiresCustomerApproval(
          actualQuantity: actualQuantity,
          allocatedQuantity: allocatedQuantity,
          actualUnitPriceMinor: priceMinor?.toString(),
          currency: currency,
          sourcePrices: sourcePrices,
        );
        final revision = currentRevision + 1;
        final eventSnapshot = {
          'requiresCustomerApproval': requiresApproval,
          'expectedActualRevision': currentRevision,
        };
        final inserted = await tx.execute(
          Sql.named('''
            INSERT INTO $eventTable
              (order_id, delivery_unit_id, actor_account_id, event_kind,
               event_key, request_hash, operation_reference, branch_id,
               source_line_key, line_revision, actual_quantity,
               actual_unit_price_minor, currency, event_snapshot)
            VALUES (@orderId, @unitId, @actorId, 'line_actual', @eventKey,
                    @requestHash, @operationReference, @branchId, @lineKey,
                    @revision, @quantity, @priceMinor, @currency,
                    @snapshot::JSONB)
            RETURNING occurred_at
          '''),
          parameters: {
            'orderId': orderId,
            'unitId': deliveryUnitId,
            'actorId': courierAccountId,
            'eventKey': idempotency.eventKey,
            'requestHash': requestHash,
            'operationReference': idempotency.operationReference,
            'branchId': _positiveInt(sourceLine['branchId']),
            'lineKey': sourceLineKey,
            'revision': revision,
            'quantity': actualQuantity,
            'priceMinor': priceMinor,
            'currency': currency,
            'snapshot': jsonEncode(eventSnapshot),
          },
        );
        return DeliveryPurchaseActualResult(
          actual: DeliveryPurchaseLineActual(
            sourceLineKey: sourceLineKey,
            revision: revision,
            quantity: actualQuantity,
            unitPriceMinor: priceMinor?.toString(),
            currency: currency,
            recordedAtUtc: (inserted.single[0] as DateTime).toUtc(),
          ),
          requiresCustomerApproval: requiresApproval,
          idempotentReplay: false,
        );
      },
      settings: TransactionSettings(
        isolationLevel: IsolationLevel.readCommitted,
      ),
    );
  }

  Future<_UnitHeader> _ensurePurchaseStarted({
    required int courierAccountId,
    required int orderId,
    required int deliveryUnitId,
    required int expectedOrderVersion,
    required int expectedUnitVersion,
    required String idempotencyKey,
  }) async {
    final startReference =
        't064-start-purchase:${sha256.convert(utf8.encode(idempotencyKey))}';
    final header = await _connection.runTx(
      (tx) async {
        final current = await _lockAssignedUnit(
          tx,
          courierAccountId: courierAccountId,
          orderId: orderId,
          deliveryUnitId: deliveryUnitId,
          expectedOrderVersion: null,
          expectedUnitVersion: null,
        );
        if (current.unitStatus == 'accepted') {
          _requireExpectedVersions(
            current,
            expectedOrderVersion,
            expectedUnitVersion,
          );
          return current;
        }
        if (current.unitStatus == 'purchasing') {
          final started = await tx.execute(
            Sql.named('''
              SELECT unit_version, order_version, aggregate_to_status, to_status
              FROM customer_order_events
              WHERE order_id=@orderId AND delivery_unit_id=@unitId
                AND actor_account_id=@actorId
                AND event_kind='unit_transition'
                AND operation_key='startPurchase'
                AND operation_reference=@operationReference
              ORDER BY order_event_id DESC LIMIT 1
            '''),
            parameters: {
              'orderId': orderId,
              'unitId': deliveryUnitId,
              'actorId': courierAccountId,
              'operationReference': startReference,
            },
          );
          if (started.isNotEmpty) {
            final row = started.single;
            return current.withVersions(
              orderVersion: row[1] as int,
              unitVersion: row[0] as int,
              orderStatus: row[2] as String,
              unitStatus: row[3] as String,
            );
          }
          _requireExpectedVersions(
            current,
            expectedOrderVersion,
            expectedUnitVersion,
          );
        }
        return current;
      },
      settings: TransactionSettings(
        isolationLevel: IsolationLevel.readCommitted,
      ),
    );
    if (header.unitStatus != 'accepted') return header;

    final result = await _execution.transition(
      context: TrustedDeliveryOrderExecutionContext(
        actorAccountId: courierAccountId,
        actorKind: DeliveryOrderExecutionActorKind.courier,
        orderId: orderId,
        deliveryUnitId: deliveryUnitId,
        authorizationReference:
            '${DeliveryPurchaseProgressService.permissionScreenKey}:$orderId:$deliveryUnitId',
        requiredScreenKey: permissionScreenKey,
        requiredActionKey: 'edit',
      ),
      command: DeliveryUnitTransitionCommand(
        orderId: orderId,
        deliveryUnitId: deliveryUnitId,
        expectedOrderVersion: header.orderVersion,
        expectedUnitVersion: header.unitVersion,
        expectedOrderStatus: header.orderStatus,
        expectedUnitStatus: header.unitStatus,
        operation: DeliveryUnitTransitionOperation.startPurchase,
        idempotencyKey: startReference,
        operationReference: startReference,
      ),
    );
    return header.withVersions(
      orderVersion: result.orderVersion,
      unitVersion: result.unitVersion,
      orderStatus: result.orderStatus,
      unitStatus: result.unitStatus,
    );
  }

  Future<void> _preflightBranchVisit({
    required int courierAccountId,
    required int orderId,
    required int deliveryUnitId,
    required int storeId,
    required int branchId,
  }) async {
    await _connection.runTx(
      (tx) async {
        final header = await _lockAssignedUnit(
          tx,
          courierAccountId: courierAccountId,
          orderId: orderId,
          deliveryUnitId: deliveryUnitId,
          expectedOrderVersion: null,
          expectedUnitVersion: null,
        );
        _requirePurchasableStatus(header.unitStatus);
        if (!await _unitHasBranch(
          tx,
          orderId: orderId,
          deliveryUnitId: deliveryUnitId,
          snapshot: header.snapshot,
          storeId: storeId,
          branchId: branchId,
        )) {
          throw const DeliveryPurchaseProgressAuthorizationException();
        }
      },
      settings: TransactionSettings(
        isolationLevel: IsolationLevel.readCommitted,
      ),
    );
  }

  Future<void> _preflightLineActual({
    required int courierAccountId,
    required int orderId,
    required int deliveryUnitId,
    required String sourceLineKey,
  }) async {
    await _connection.runTx(
      (tx) async {
        final header = await _lockAssignedUnit(
          tx,
          courierAccountId: courierAccountId,
          orderId: orderId,
          deliveryUnitId: deliveryUnitId,
          expectedOrderVersion: null,
          expectedUnitVersion: null,
        );
        _requirePurchasableStatus(header.unitStatus);
        final snapshot = _jsonObject(header.snapshot);
        final cart = _jsonObject(snapshot['cart']);
        final lineId = int.tryParse(sourceLineKey.substring('catalog:'.length));
        final sourceLine = lineId == null
            ? null
            : _snapshotLines(cart['lines'], 'cartLineId')[lineId];
        final assignedRows = await tx.execute(
          Sql.named('''
            SELECT 1 FROM delivery_unit_lines
            WHERE order_id=@orderId AND delivery_unit_id=@unitId
              AND source_line_key=@lineKey
          '''),
          parameters: {
            'orderId': orderId,
            'unitId': deliveryUnitId,
            'lineKey': sourceLineKey,
          },
        );
        if (sourceLine == null || assignedRows.isEmpty) {
          throw const DeliveryPurchaseProgressAuthorizationException();
        }
        if (_positiveInt(sourceLine['storeId']) <= 0 ||
            _positiveInt(sourceLine['branchId']) <= 0) {
          throw const DeliveryPurchaseProgressConflictException(
            'snapshot_line_unavailable',
          );
        }
      },
      settings: TransactionSettings(
        isolationLevel: IsolationLevel.readCommitted,
      ),
    );
  }

  Future<_UnitHeader> _lockAssignedUnit(
    Session tx, {
    required int courierAccountId,
    required int orderId,
    required int deliveryUnitId,
    required int? expectedOrderVersion,
    required int? expectedUnitVersion,
  }) async {
    if (courierAccountId <= 0 || orderId <= 0 || deliveryUnitId <= 0) {
      throw const DeliveryPurchaseProgressValidationException();
    }
    final permissionRows = await tx.execute(
      Sql.named('''
        SELECT actor.account_id
        FROM accounts actor
        JOIN roles role ON role.role_id=actor.role_id
        JOIN role_permission_grants grant_row ON grant_row.role_id=role.role_id
        JOIN permissions permission
          ON permission.permission_id=grant_row.permission_id
        WHERE actor.account_id=@actorId AND role.role_key='delivery'
          AND permission.screen_key=@screenKey
          AND permission.action_key IN ('view','edit')
        FOR SHARE OF actor, role, grant_row, permission
      '''),
      parameters: {
        'actorId': courierAccountId,
        'screenKey': permissionScreenKey,
      },
    );
    if (permissionRows.isEmpty) {
      throw const DeliveryPurchaseProgressAuthorizationException();
    }
    final rows = await tx.execute(
      Sql.named('''
        SELECT orders.execution_version, unit.state_version,
               aggregate.order_status, unit.status,
               unit.assigned_to_account_id, orders.snapshot,
               orders.status
        FROM customer_orders orders
        JOIN delivery_units unit ON unit.order_id=orders.order_id
        JOIN customer_order_execution_aggregate aggregate
          ON aggregate.order_id=orders.order_id
        WHERE orders.order_id=@orderId AND unit.delivery_unit_id=@unitId
        FOR UPDATE OF orders, unit
      '''),
      parameters: {'orderId': orderId, 'unitId': deliveryUnitId},
    );
    if (rows.isEmpty) {
      throw const DeliveryPurchaseProgressNotFoundException();
    }
    final row = rows.single;
    if (row[4] != courierAccountId) {
      throw const DeliveryPurchaseProgressAuthorizationException();
    }
    return _UnitHeader(
      orderVersion: row[0] as int,
      unitVersion: row[1] as int,
      orderStatus: row[2] as String,
      unitStatus: row[3] as String,
      snapshot: row[5],
      checkoutStatus: row[6] as String,
    );
  }

  static void _requireExpectedVersions(
    _UnitHeader header,
    int expectedOrderVersion,
    int expectedUnitVersion,
  ) {
    if (header.orderVersion != expectedOrderVersion ||
        header.unitVersion != expectedUnitVersion) {
      throw const DeliveryPurchaseProgressConflictException('state_changed');
    }
  }

  static void _requirePurchasableStatus(String unitStatus) {
    if (unitStatus != 'accepted' && unitStatus != 'purchasing') {
      throw const DeliveryPurchaseProgressConflictException(
        'unit_not_accepted',
      );
    }
  }

  Future<List<Object?>?> _findReplay(
    Session tx, {
    required int orderId,
    required int actorAccountId,
    required String eventKey,
    required String expectedHash,
  }) async {
    final rows = await tx.execute(
      Sql.named('''
        SELECT source_line_key, occurred_at, branch_id, line_revision,
               actual_quantity, actual_unit_price_minor, currency,
               event_snapshot, request_hash
        FROM $eventTable
        WHERE order_id=@orderId AND actor_account_id=@actorId
          AND event_key=@eventKey
      '''),
      parameters: {
        'orderId': orderId,
        'actorId': actorAccountId,
        'eventKey': eventKey,
      },
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    if (row[8] != expectedHash) {
      throw const DeliveryPurchaseProgressConflictException(
        'idempotency_key_conflict',
      );
    }
    return row.toList();
  }

  static ({
    String eventKey,
    String operationReference,
    Map<String, Object?> canonicalBase,
  })
  _eventIdentity({
    required int actorAccountId,
    required int orderId,
    required int deliveryUnitId,
    required String kind,
    required String idempotencyKey,
  }) {
    final digest = sha256.convert(utf8.encode(idempotencyKey)).toString();
    return (
      eventKey: 't064:$actorAccountId:$kind:$deliveryUnitId:$digest',
      operationReference: 't064:$kind:$digest',
      canonicalBase: {
        'actorAccountId': actorAccountId,
        'orderId': orderId,
        'deliveryUnitId': deliveryUnitId,
        'kind': kind,
        'idempotencyKey': idempotencyKey,
      },
    );
  }

  Future<bool> _unitHasBranch(
    Session tx, {
    required int orderId,
    required int deliveryUnitId,
    required Object? snapshot,
    required int storeId,
    required int branchId,
  }) async {
    final allocations = await tx.execute(
      Sql.named('''
        SELECT source_line_key FROM delivery_unit_lines
        WHERE order_id=@orderId AND delivery_unit_id=@unitId
          AND source_line_key LIKE 'catalog:%'
      '''),
      parameters: {'orderId': orderId, 'unitId': deliveryUnitId},
    );
    final cart = _jsonObject(_jsonObject(snapshot)['cart']);
    final catalogLines = _snapshotLines(cart['lines'], 'cartLineId');
    for (final allocation in allocations) {
      final key = allocation[0] as String;
      final id = int.tryParse(key.substring('catalog:'.length));
      final line = id == null ? null : catalogLines[id];
      if (line != null &&
          line['storeId'] == storeId &&
          line['branchId'] == branchId) {
        return true;
      }
    }
    return false;
  }

  static bool _requiresCustomerApproval({
    required int actualQuantity,
    required int allocatedQuantity,
    required String? actualUnitPriceMinor,
    required String? currency,
    required List<Map<String, Object?>> sourcePrices,
  }) {
    if (actualQuantity == 0 || actualQuantity != allocatedQuantity) return true;
    final source = sourcePrices.where((price) => price['currency'] == currency);
    if (source.isEmpty) return true;
    return source.first['effectiveUnitPriceMinor'] != actualUnitPriceMinor;
  }

  static List<Map<String, Object?>> _snapshotPrices(Object? raw) {
    if (raw is! List) return const [];
    final output = <Map<String, Object?>>[];
    for (final value in raw) {
      if (value is! Map) continue;
      final price = Map<String, Object?>.from(value);
      final currency = price['currency'];
      final original = price['originalUnitPriceMinor'];
      final effective = price['effectiveUnitPriceMinor'];
      if ((currency == 'USD' || currency == 'LBP') &&
          original is String &&
          effective is String) {
        output.add({
          'currency': currency,
          'originalUnitPriceMinor': original,
          'effectiveUnitPriceMinor': effective,
        });
      }
    }
    return output;
  }

  static Map<int, Map<String, Object?>> _snapshotLines(
    Object? raw,
    String idKey,
  ) {
    if (raw is! List) return const {};
    final output = <int, Map<String, Object?>>{};
    for (final value in raw) {
      if (value is! Map) continue;
      final row = Map<String, Object?>.from(value);
      final id = row[idKey];
      if (id is int && id > 0) output[id] = row;
    }
    return output;
  }

  static Map<String, Object?> _jsonObject(Object? value) {
    final decoded = value is String ? jsonDecode(value) : value;
    return decoded is Map ? Map<String, Object?>.from(decoded) : const {};
  }

  static String _nonblank(Object? value) => value is String ? value.trim() : '';

  static int _positiveInt(Object? value) =>
      value is int && value > 0 ? value : 0;

  static int? _parseMinorPrice(String? value) {
    if (value == null || !RegExp(r'^(0|[1-9][0-9]*)$').hasMatch(value)) {
      if (value == null) return null;
      throw const DeliveryPurchaseProgressValidationException();
    }
    final parsed = BigInt.parse(value);
    if (parsed > BigInt.from(0x7fffffffffffffff)) {
      throw const DeliveryPurchaseProgressValidationException();
    }
    return parsed.toInt();
  }

  static String _hash(Map<String, Object?> value) =>
      sha256.convert(utf8.encode(jsonEncode(value))).toString();

  static void _validateCommon({
    required int courierAccountId,
    required int orderId,
    required int deliveryUnitId,
    required int expectedOrderVersion,
    required int expectedUnitVersion,
    required String idempotencyKey,
  }) {
    if (courierAccountId <= 0 ||
        orderId <= 0 ||
        deliveryUnitId <= 0 ||
        expectedOrderVersion < 0 ||
        expectedUnitVersion < 0 ||
        idempotencyKey.trim().isEmpty ||
        idempotencyKey.length > 200) {
      throw const DeliveryPurchaseProgressValidationException();
    }
  }
}

final class _UnitHeader {
  const _UnitHeader({
    required this.orderVersion,
    required this.unitVersion,
    required this.orderStatus,
    required this.unitStatus,
    required this.snapshot,
    required this.checkoutStatus,
  });

  final int orderVersion;
  final int unitVersion;
  final String orderStatus;
  final String unitStatus;
  final Object? snapshot;
  final String checkoutStatus;

  _UnitHeader withVersions({
    required int orderVersion,
    required int unitVersion,
    required String orderStatus,
    required String unitStatus,
  }) => _UnitHeader(
    orderVersion: orderVersion,
    unitVersion: unitVersion,
    orderStatus: orderStatus,
    unitStatus: unitStatus,
    snapshot: snapshot,
    checkoutStatus: checkoutStatus,
  );
}

final class _StoreGroup {
  _StoreGroup({
    required this.storeId,
    required this.storeNameAr,
    required this.storeNameEn,
    required this.branchId,
    required this.branchAddress,
    required this.visitedAtUtc,
  });

  final int storeId;
  final String storeNameAr;
  final String storeNameEn;
  final int branchId;
  final String branchAddress;
  final DateTime? visitedAtUtc;
  final List<DeliveryPurchaseChecklistLine> lines = [];

  DeliveryPurchaseChecklistStore freeze() => DeliveryPurchaseChecklistStore(
    storeId: storeId,
    storeNameAr: storeNameAr,
    storeNameEn: storeNameEn,
    branchId: branchId,
    branchAddress: branchAddress,
    visitedAtUtc: visitedAtUtc,
    lines: List.unmodifiable(lines),
  );
}

final class DeliveryPurchaseProgressValidationException implements Exception {
  const DeliveryPurchaseProgressValidationException();
}

final class DeliveryPurchaseProgressAuthorizationException
    implements Exception {
  const DeliveryPurchaseProgressAuthorizationException();
}

final class DeliveryPurchaseProgressNotFoundException implements Exception {
  const DeliveryPurchaseProgressNotFoundException();
}

final class DeliveryPurchaseProgressConflictException implements Exception {
  const DeliveryPurchaseProgressConflictException(this.code);
  final String code;
}
