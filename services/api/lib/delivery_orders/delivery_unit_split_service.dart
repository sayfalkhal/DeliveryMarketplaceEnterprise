import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:postgres/postgres.dart';

final class DeliveryUnitSplitSettings {
  const DeliveryUnitSplitSettings({
    required this.enabled,
    required this.revision,
  });

  final bool enabled;
  final int revision;

  Map<String, Object?> toJson() => {'enabled': enabled, 'revision': revision};
}

final class DeliveryUnitSplitLineAllocation {
  const DeliveryUnitSplitLineAllocation({
    required this.lineId,
    required this.quantity,
  });

  final String lineId;
  final int quantity;

  Map<String, Object?> toJson() => {'lineId': lineId, 'quantity': quantity};
}

final class DeliveryUnitSplitGroup {
  const DeliveryUnitSplitGroup({required this.lines});

  final List<DeliveryUnitSplitLineAllocation> lines;

  Map<String, Object?> toJson() => {
    'lines': [for (final line in lines) line.toJson()],
  };
}

final class DeliveryUnitSplitRequest {
  const DeliveryUnitSplitRequest({
    required this.expectedOrderVersion,
    required this.expectedSettingsRevision,
    required this.sourceDeliveryUnitId,
    required this.expectedSourceUnitVersion,
    required this.idempotencyKey,
    required this.groups,
  });

  final int expectedOrderVersion;
  final int expectedSettingsRevision;
  final int sourceDeliveryUnitId;
  final int expectedSourceUnitVersion;
  final String idempotencyKey;
  final List<DeliveryUnitSplitGroup> groups;

  Map<String, Object?> toCanonicalJson() => {
    'expectedOrderVersion': expectedOrderVersion,
    'expectedSettingsRevision': expectedSettingsRevision,
    'sourceDeliveryUnitId': sourceDeliveryUnitId,
    'expectedSourceUnitVersion': expectedSourceUnitVersion,
    'idempotencyKey': idempotencyKey,
    'groups': [
      for (final group in groups)
        {
          'lines': [
            for (final line in [
              ...group.lines,
            ]..sort((a, b) => a.lineId.compareTo(b.lineId)))
              line.toJson(),
          ],
        },
    ],
  };
}

final class DeliveryUnitSplitService {
  DeliveryUnitSplitService({required Connection connection})
    : _connection = connection,
      _audit = AuditEventStore(connection);

  static const settingsScreenKey = 'admin.delivery_unit.split.settings';
  static const settingsResourceKey = 'delivery.unit.split.settings';
  static const settingsRecordKey = 'global';
  static const splitScreenKey = 'admin.delivery_unit.split';
  static const splitResourceKey = 'delivery.order.split';

  final Connection _connection;
  final AuditEventStore _audit;

  Future<DeliveryUnitSplitSettings> readSettings({
    required int actorAccountId,
  }) async {
    if (actorAccountId <= 0) {
      throw const DeliveryUnitSplitAuthorizationException();
    }
    try {
      final settings = await _connection.runTx(
        (tx) async {
          await _requireScope(
            tx,
            actorAccountId: actorAccountId,
            screenKey: settingsScreenKey,
            actionKey: 'view',
            resourceKey: settingsResourceKey,
            recordKey: settingsRecordKey,
          );
          final rows = await tx.execute(
            Sql.named('''
          SELECT enabled, revision FROM delivery_unit_split_settings
          WHERE settings_id=1
        '''),
          );
          if (rows.isEmpty) {
            return const DeliveryUnitSplitSettings(enabled: false, revision: 0);
          }
          return DeliveryUnitSplitSettings(
            enabled: rows.single[0] as bool,
            revision: rows.single[1] as int,
          );
        },
        settings: TransactionSettings(
          isolationLevel: IsolationLevel.readCommitted,
        ),
      );
      await _audit.append(
        actorAccountId: actorAccountId,
        operationKey: 'admin.delivery_unit.split.settings.list',
        resultKey: 'success',
      );
      return settings;
    } on DeliveryUnitSplitAuthorizationException {
      await _audit.append(
        actorAccountId: actorAccountId,
        operationKey: 'admin.delivery_unit.split.settings.list',
        resultKey: 'denied',
      );
      rethrow;
    } catch (_) {
      await _audit.append(
        actorAccountId: actorAccountId,
        operationKey: 'admin.delivery_unit.split.settings.list',
        resultKey: 'failure',
      );
      rethrow;
    }
  }

  Future<DeliveryUnitSplitSettings> updateSettings({
    required int actorAccountId,
    required int expectedRevision,
    required bool enabled,
  }) async {
    if (actorAccountId <= 0 || expectedRevision < 0) {
      throw const DeliveryUnitSplitValidationException();
    }
    try {
      final settings = await _connection.runTx(
        (tx) async {
          await _requireScope(
            tx,
            actorAccountId: actorAccountId,
            screenKey: settingsScreenKey,
            actionKey: 'edit',
            resourceKey: settingsResourceKey,
            recordKey: settingsRecordKey,
          );
          final rows = await tx.execute(
            Sql.named('''
          SELECT revision FROM delivery_unit_split_settings
          WHERE settings_id=1 FOR UPDATE
        '''),
          );
          if (rows.isEmpty) {
            throw const DeliveryUnitSplitUnavailableException();
          }
          if (rows.single[0] != expectedRevision) {
            throw const DeliveryUnitSplitConflictException('settings_changed');
          }
          final updated = await tx.execute(
            Sql.named('''
          UPDATE delivery_unit_split_settings
          SET enabled=@enabled, revision=revision+1,
              updated_by_account_id=@actorId, updated_at=now()
          WHERE settings_id=1 AND revision=@expectedRevision
          RETURNING enabled, revision
        '''),
            parameters: {
              'enabled': enabled,
              'actorId': actorAccountId,
              'expectedRevision': expectedRevision,
            },
          );
          if (updated.isEmpty) {
            throw const DeliveryUnitSplitConflictException('settings_changed');
          }
          final settings = DeliveryUnitSplitSettings(
            enabled: updated.single[0] as bool,
            revision: updated.single[1] as int,
          );
          await _audit.appendInTransaction(
            tx,
            actorAccountId: actorAccountId,
            operationKey: 'admin.delivery_unit.split.settings.update',
            resultKey: 'success',
          );
          return settings;
        },
        settings: TransactionSettings(
          isolationLevel: IsolationLevel.readCommitted,
        ),
      );
      return settings;
    } on DeliveryUnitSplitAuthorizationException {
      await _audit.append(
        actorAccountId: actorAccountId,
        operationKey: 'admin.delivery_unit.split.settings.update',
        resultKey: 'denied',
      );
      rethrow;
    } catch (_) {
      await _audit.append(
        actorAccountId: actorAccountId,
        operationKey: 'admin.delivery_unit.split.settings.update',
        resultKey: 'failure',
      );
      rethrow;
    }
  }

  Future<Map<String, Object?>> preview({
    required int actorAccountId,
    required int orderId,
  }) async {
    _validateIds(actorAccountId, orderId);
    try {
      final preview = await _connection.runTx(
        (tx) async {
          await _requireOrderSplitScope(tx, actorAccountId, orderId);
          final orderRows = await tx.execute(
            Sql.named('''
          SELECT orders.execution_version, orders.snapshot,
                 aggregate.order_status
          FROM customer_orders AS orders
          JOIN customer_order_execution_aggregate AS aggregate
            ON aggregate.order_id=orders.order_id
          WHERE orders.order_id=@orderId
        '''),
            parameters: {'orderId': orderId},
          );
          if (orderRows.isEmpty) {
            throw const DeliveryUnitSplitNotFoundException();
          }
          final settings = await _readCurrentSettings(tx);
          final order = orderRows.single;
          final source = await _findSplittableSource(tx, orderId);
          final lines = _orderLines(order[1]);
          await _assertPersistedSourceLines(tx, orderId, source.id, lines);
          return {
            'orderId': orderId,
            'orderVersion': order[0],
            'settingsRevision': settings.revision,
            'enabled': settings.enabled,
            'sourceDeliveryUnitId': source.id,
            'sourceUnitVersion': source.version,
            'lines': [for (final line in lines.values) line.toPreviewJson()],
          };
        },
        settings: TransactionSettings(
          isolationLevel: IsolationLevel.repeatableRead,
        ),
      );
      await _audit.append(
        actorAccountId: actorAccountId,
        operationKey: 'admin.delivery_unit.split.preview',
        resultKey: 'success',
      );
      return preview;
    } on DeliveryUnitSplitAuthorizationException {
      await _audit.append(
        actorAccountId: actorAccountId,
        operationKey: 'admin.delivery_unit.split.preview',
        resultKey: 'denied',
      );
      rethrow;
    } catch (_) {
      await _audit.append(
        actorAccountId: actorAccountId,
        operationKey: 'admin.delivery_unit.split.preview',
        resultKey: 'failure',
      );
      rethrow;
    }
  }

  Future<Map<String, Object?>> split({
    required int actorAccountId,
    required int orderId,
    required DeliveryUnitSplitRequest request,
  }) async {
    _validateIds(actorAccountId, orderId);
    _validateRequest(request);
    final canonical = {
      'actorAccountId': actorAccountId,
      'orderId': orderId,
      ...request.toCanonicalJson(),
    };
    final requestHash = sha256
        .convert(utf8.encode(jsonEncode(canonical)))
        .toString();
    try {
      final result = await _connection.runTx(
        (tx) async {
          await _requireOrderSplitScope(tx, actorAccountId, orderId);
          final orderRows = await tx.execute(
            Sql.named('''
          SELECT execution_version, snapshot
          FROM customer_orders
          WHERE order_id=@orderId FOR UPDATE
        '''),
            parameters: {'orderId': orderId},
          );
          if (orderRows.isEmpty) {
            throw const DeliveryUnitSplitNotFoundException();
          }
          final replayRows = await tx.execute(
            Sql.named('''
          SELECT request_hash, result_snapshot
          FROM delivery_unit_split_operations
          WHERE order_id=@orderId AND actor_account_id=@actorId
            AND idempotency_key=@idempotencyKey
        '''),
            parameters: {
              'orderId': orderId,
              'actorId': actorAccountId,
              'idempotencyKey': request.idempotencyKey,
            },
          );
          if (replayRows.isNotEmpty) {
            if (replayRows.single[0] != requestHash) {
              throw const DeliveryUnitSplitConflictException(
                'idempotency_key_conflict',
              );
            }
            final saved = _jsonObject(replayRows.single[1]);
            await _audit.appendInTransaction(
              tx,
              actorAccountId: actorAccountId,
              operationKey: 'admin.delivery_unit.split.execute',
              resultKey: 'success',
            );
            return {...saved, 'idempotentReplay': true};
          }

          final order = orderRows.single;
          final aggregateRows = await tx.execute(
            Sql.named('''
          SELECT order_status FROM customer_order_execution_aggregate
          WHERE order_id=@orderId
        '''),
            parameters: {'orderId': orderId},
          );
          final aggregateStatus = aggregateRows.isEmpty
              ? 'mixed'
              : aggregateRows.single[0] as String;
          if (order[0] != request.expectedOrderVersion) {
            throw const DeliveryUnitSplitConflictException(
              'order_version_changed',
            );
          }
          if (aggregateStatus != 'confirmed') {
            throw const DeliveryUnitSplitConflictException(
              'order_not_splittable',
            );
          }
          final source = await _findSplittableSource(
            tx,
            orderId,
            lockForUpdate: true,
          );
          if (source.id != request.sourceDeliveryUnitId ||
              source.version != request.expectedSourceUnitVersion) {
            throw const DeliveryUnitSplitConflictException(
              'unit_version_changed',
            );
          }
          final currentSettings = await tx.execute(
            Sql.named('''
          SELECT enabled, revision FROM delivery_unit_split_settings
          WHERE settings_id=1 FOR SHARE
        '''),
          );
          if (currentSettings.isEmpty || currentSettings.single[0] != true) {
            throw const DeliveryUnitSplitConflictException(
              'splitting_disabled',
            );
          }
          final settingsRevision = currentSettings.single[1] as int;
          if (settingsRevision != request.expectedSettingsRevision) {
            throw const DeliveryUnitSplitConflictException('settings_changed');
          }
          final lines = _orderLines(order[1]);
          await _assertPersistedSourceLines(tx, orderId, source.id, lines);
          _assertConservedPlan(request.groups, lines);

          final nextOrderVersion = request.expectedOrderVersion + 1;
          final updatedOrder = await tx.execute(
            Sql.named('''
          UPDATE customer_orders
          SET execution_version=@nextVersion
          WHERE order_id=@orderId AND execution_version=@oldVersion
          RETURNING order_id
        '''),
            parameters: {
              'nextVersion': nextOrderVersion,
              'orderId': orderId,
              'oldVersion': request.expectedOrderVersion,
            },
          );
          if (updatedOrder.isEmpty) {
            throw const DeliveryUnitSplitConflictException(
              'order_version_changed',
            );
          }

          final splitReference =
              'manual-split:$orderId:${requestHash.substring(0, 24)}';
          await tx.execute(
            Sql.named('''
          SELECT set_config('app.delivery_unit_actor_account_id', @actorId, TRUE),
                 set_config('app.delivery_unit_actor_kind', 'authorized_admin', TRUE),
                 set_config('app.delivery_unit_operation_key',
                            'manual-split-create-unit', TRUE)
        '''),
            parameters: {'actorId': actorAccountId.toString()},
          );
          final superseded = await tx.execute(
            Sql.named('''
          UPDATE delivery_units
          SET status='superseded', is_active=FALSE,
              state_version=state_version+1,
              offered_to_account_id=NULL, offer_reference=NULL,
              assigned_to_account_id=NULL, assignment_reference=NULL
          WHERE delivery_unit_id=@unitId AND order_id=@orderId
            AND is_active=TRUE AND status='available'
            AND state_version=@unitVersion
          RETURNING state_version, unit_number
        '''),
            parameters: {
              'unitId': source.id,
              'orderId': orderId,
              'unitVersion': request.expectedSourceUnitVersion,
            },
          );
          if (superseded.isEmpty) {
            throw const DeliveryUnitSplitConflictException(
              'unit_version_changed',
            );
          }

          final children = <Map<String, Object?>>[];
          for (var index = 0; index < request.groups.length; index++) {
            final group = request.groups[index];
            final unitSnapshot = {
              'splitReference': splitReference,
              'supersedesDeliveryUnitId': source.id,
              'unitNumber': source.unitNumber + index + 1,
              'lines': [for (final line in group.lines) line.toJson()],
            };
            final inserted = await tx.execute(
              Sql.named('''
            INSERT INTO delivery_units
              (order_id, unit_number, status, snapshot,
               supersedes_delivery_unit_id)
            VALUES (@orderId, @unitNumber, 'available', @snapshot::jsonb,
                    @sourceUnitId)
            RETURNING delivery_unit_id, unit_number, status, state_version,
                      is_active
          '''),
              parameters: {
                'orderId': orderId,
                'unitNumber': source.unitNumber + index + 1,
                'snapshot': jsonEncode(unitSnapshot),
                'sourceUnitId': source.id,
              },
            );
            final insertedUnit = inserted.single;
            final unitId = insertedUnit[0] as int;
            for (final line in group.lines) {
              await tx.execute(
                Sql.named('''
              INSERT INTO delivery_unit_lines
                (delivery_unit_id, order_id, source_line_key, quantity)
              VALUES (@unitId, @orderId, @lineId, @quantity)
            '''),
                parameters: {
                  'unitId': unitId,
                  'orderId': orderId,
                  'lineId': line.lineId,
                  'quantity': line.quantity,
                },
              );
            }
            children.add({
              'deliveryUnitId': unitId,
              'unitNumber': insertedUnit[1],
              'status': insertedUnit[2],
              'stateVersion': insertedUnit[3],
              'isActive': insertedUnit[4],
              'lines': [for (final line in group.lines) line.toJson()],
            });
          }
          final resultSnapshot = <String, Object?>{
            'orderId': orderId,
            'orderVersion': nextOrderVersion,
            'splitReference': splitReference,
            'supersededDeliveryUnitId': source.id,
            'deliveryUnits': children,
            'idempotentReplay': false,
          };
          await tx.execute(
            Sql.named('''
          INSERT INTO customer_order_events
            (order_id, event_key, event_kind, actor_account_id,
             event_snapshot, delivery_unit_id, occurred_at, actor_kind,
             authorization_reference, from_status, to_status,
             operation_key, request_hash,
             operation_reference, unit_version, order_version,
             aggregate_from_status, aggregate_to_status)
          VALUES (@orderId, @eventKey, 'unit_superseded', @actorId,
                  @snapshot::jsonb, @unitId, now(), 'authorized_admin',
                  @authorizationReference,
                  'available', 'superseded', 'manualSplit', @requestHash,
                  @splitReference, @unitVersion, @orderVersion,
                  'confirmed', 'confirmed')
        '''),
            parameters: {
              'orderId': orderId,
              'eventKey': 'unit-split:$splitReference',
              'actorId': actorAccountId,
              'snapshot': jsonEncode({
                ...resultSnapshot,
                'authorizationReference': 'delivery.order.split:$orderId',
                'sourceUnitVersion': superseded.single[0],
                'sourceUnitNumber': superseded.single[1],
                'groups': [for (final group in request.groups) group.toJson()],
              }),
              'unitId': source.id,
              'authorizationReference': 'delivery.order.split:$orderId',
              'requestHash': requestHash,
              'splitReference': splitReference,
              'unitVersion': superseded.single[0],
              'orderVersion': nextOrderVersion,
            },
          );
          await tx.execute(
            Sql.named('''
          INSERT INTO delivery_unit_split_operations
            (order_id, source_delivery_unit_id, actor_account_id,
             idempotency_key, request_hash, split_reference, result_snapshot)
          VALUES (@orderId, @sourceUnitId, @actorId, @idempotencyKey,
                  @requestHash, @splitReference, @resultSnapshot::jsonb)
        '''),
            parameters: {
              'orderId': orderId,
              'sourceUnitId': source.id,
              'actorId': actorAccountId,
              'idempotencyKey': request.idempotencyKey,
              'requestHash': requestHash,
              'splitReference': splitReference,
              'resultSnapshot': jsonEncode(resultSnapshot),
            },
          );
          await _audit.appendInTransaction(
            tx,
            actorAccountId: actorAccountId,
            operationKey: 'admin.delivery_unit.split.execute',
            resultKey: 'success',
          );
          return resultSnapshot;
        },
        settings: TransactionSettings(
          isolationLevel: IsolationLevel.readCommitted,
        ),
      );
      return result;
    } on DeliveryUnitSplitAuthorizationException {
      await _audit.append(
        actorAccountId: actorAccountId,
        operationKey: 'admin.delivery_unit.split.execute',
        resultKey: 'denied',
      );
      rethrow;
    } catch (_) {
      await _audit.append(
        actorAccountId: actorAccountId,
        operationKey: 'admin.delivery_unit.split.execute',
        resultKey: 'failure',
      );
      rethrow;
    }
  }

  Future<void> _requireOrderSplitScope(
    dynamic tx,
    int actorAccountId,
    int orderId,
  ) => _requireScope(
    tx,
    actorAccountId: actorAccountId,
    screenKey: splitScreenKey,
    actionKey: 'edit',
    resourceKey: splitResourceKey,
    recordKey: orderId.toString(),
  );

  Future<void> _requireScope(
    dynamic tx, {
    required int actorAccountId,
    required String screenKey,
    required String actionKey,
    required String resourceKey,
    required String recordKey,
  }) async {
    final rows = await tx.execute(
      Sql.named('''
        SELECT account.account_id
        FROM accounts AS account
        JOIN roles AS role_row ON role_row.role_id=account.role_id
        JOIN role_permission_grants AS grant_row
          ON grant_row.role_id=role_row.role_id
        JOIN permissions AS permission
          ON permission.permission_id=grant_row.permission_id
        JOIN account_resource_scopes AS scope
          ON scope.account_id=account.account_id
        WHERE account.account_id=@actorId
          AND permission.screen_key=@screenKey
          AND permission.action_key=@actionKey
          AND scope.resource_key=@resourceKey
          AND scope.record_key=@recordKey
        FOR SHARE OF account, role_row, grant_row, permission, scope
      '''),
      parameters: {
        'actorId': actorAccountId,
        'screenKey': screenKey,
        'actionKey': actionKey,
        'resourceKey': resourceKey,
        'recordKey': recordKey,
      },
    );
    if (rows.isEmpty) {
      throw const DeliveryUnitSplitAuthorizationException();
    }
  }

  Future<DeliveryUnitSplitSettings> _readCurrentSettings(dynamic tx) async {
    final rows = await tx.execute(
      Sql.named('''
        SELECT enabled, revision FROM delivery_unit_split_settings
        WHERE settings_id=1
      '''),
    );
    if (rows.isEmpty) {
      return const DeliveryUnitSplitSettings(enabled: false, revision: 0);
    }
    return DeliveryUnitSplitSettings(
      enabled: rows.single[0] as bool,
      revision: rows.single[1] as int,
    );
  }

  Future<_SplittableSource> _findSplittableSource(
    dynamic tx,
    int orderId, {
    bool lockForUpdate = false,
  }) async {
    final rows = await tx.execute(
      Sql.named('''
        SELECT delivery_unit_id, status, state_version, is_active,
               offered_to_account_id, offer_reference,
               assigned_to_account_id, assignment_reference, unit_number
        FROM delivery_units
        WHERE order_id=@orderId
        ORDER BY delivery_unit_id
        ${lockForUpdate ? 'FOR UPDATE' : ''}
      '''),
      parameters: {'orderId': orderId},
    );
    final active = rows.where((row) => row[3] == true).toList();
    if (rows.length != 1 || active.length != 1) {
      throw const DeliveryUnitSplitConflictException('order_already_split');
    }
    final source = active.single;
    if (source[1] != 'available' ||
        source[4] != null ||
        source[5] != null ||
        source[6] != null ||
        source[7] != null) {
      throw const DeliveryUnitSplitConflictException('order_not_splittable');
    }
    final priorTransitions = await tx.execute(
      Sql.named('''
        SELECT 1 FROM customer_order_events
        WHERE order_id=@orderId AND delivery_unit_id=@unitId
          AND event_kind='unit_transition'
        LIMIT 1
      '''),
      parameters: {'orderId': orderId, 'unitId': source[0]},
    );
    if (priorTransitions.isNotEmpty) {
      throw const DeliveryUnitSplitConflictException('order_not_splittable');
    }
    return _SplittableSource(
      source[0] as int,
      source[2] as int,
      source[8] as int,
    );
  }

  Future<void> _assertPersistedSourceLines(
    dynamic tx,
    int orderId,
    int sourceUnitId,
    Map<String, _OrderLine> expected,
  ) async {
    final rows = await tx.execute(
      Sql.named('''
        SELECT source_line_key, quantity FROM delivery_unit_lines
        WHERE order_id=@orderId AND delivery_unit_id=@unitId
        ORDER BY source_line_key
      '''),
      parameters: {'orderId': orderId, 'unitId': sourceUnitId},
    );
    final actual = <String, int>{};
    for (final row in rows) {
      final key = row[0] as String;
      if (actual.containsKey(key)) {
        throw const DeliveryUnitSplitConflictException('order_lines_corrupt');
      }
      actual[key] = row[1] as int;
    }
    if (actual.length != expected.length ||
        expected.entries.any(
          (entry) => actual[entry.key] != entry.value.quantity,
        )) {
      throw const DeliveryUnitSplitConflictException('order_lines_corrupt');
    }
  }

  static Map<String, _OrderLine> _orderLines(Object? rawSnapshot) {
    final snapshot = _jsonObject(rawSnapshot);
    final cart = _jsonObject(snapshot['cart']);
    final lines = <String, _OrderLine>{};
    final rawCatalog = cart['lines'];
    final rawCustom = cart['customLines'];
    if (rawCatalog is! List || rawCustom is! List) {
      throw const DeliveryUnitSplitConflictException('order_lines_corrupt');
    }
    for (final raw in rawCatalog) {
      final line = _jsonObject(raw);
      final id = line['cartLineId'];
      final quantity = line['quantity'];
      if (id is! int || id <= 0 || quantity is! int || quantity <= 0) {
        throw const DeliveryUnitSplitConflictException('order_lines_corrupt');
      }
      final lineId = 'catalog:$id';
      if (lines.containsKey(lineId)) {
        throw const DeliveryUnitSplitConflictException('order_lines_corrupt');
      }
      lines[lineId] = _OrderLine(
        lineId: lineId,
        quantity: quantity,
        storeId: _nullablePositiveInt(line['storeId']),
        storeNameAr: _nullableText(line['storeNameAr']),
        storeNameEn: _nullableText(line['storeNameEn']),
        branchId: _nullablePositiveInt(line['branchId']),
        itemNameAr: _nullableText(line['productNameAr']),
        itemNameEn: _nullableText(line['productNameEn']),
      );
    }
    for (final raw in rawCustom) {
      final line = _jsonObject(raw);
      final id = line['customLineId'];
      final quantity = line['quantity'];
      if (id is! int || id <= 0 || quantity is! int || quantity <= 0) {
        throw const DeliveryUnitSplitConflictException('order_lines_corrupt');
      }
      final lineId = 'custom:$id';
      if (lines.containsKey(lineId)) {
        throw const DeliveryUnitSplitConflictException('order_lines_corrupt');
      }
      final name =
          _nullableText(line['description']) ??
          _nullableText(line['sourceStoreName']);
      lines[lineId] = _OrderLine(
        lineId: lineId,
        quantity: quantity,
        storeId: null,
        storeNameAr: _nullableText(line['sourceStoreName']),
        storeNameEn: null,
        branchId: null,
        itemNameAr: name,
        itemNameEn: null,
      );
    }
    if (lines.isEmpty) {
      throw const DeliveryUnitSplitConflictException('order_lines_corrupt');
    }
    return lines;
  }

  static void _assertConservedPlan(
    List<DeliveryUnitSplitGroup> groups,
    Map<String, _OrderLine> source,
  ) {
    if (groups.length < 2 || groups.any((group) => group.lines.isEmpty)) {
      throw const DeliveryUnitSplitValidationException();
    }
    final allocated = <String, int>{};
    for (final group in groups) {
      final groupLineIds = <String>{};
      for (final line in group.lines) {
        if (line.lineId.trim().isEmpty ||
            line.quantity <= 0 ||
            !source.containsKey(line.lineId) ||
            !groupLineIds.add(line.lineId)) {
          throw const DeliveryUnitSplitValidationException();
        }
        allocated.update(
          line.lineId,
          (quantity) => quantity + line.quantity,
          ifAbsent: () => line.quantity,
        );
      }
    }
    if (allocated.length != source.length ||
        source.entries.any(
          (entry) => allocated[entry.key] != entry.value.quantity,
        )) {
      throw const DeliveryUnitSplitValidationException();
    }
  }

  static void _validateRequest(DeliveryUnitSplitRequest request) {
    if (request.expectedOrderVersion < 0 ||
        request.expectedSettingsRevision < 0 ||
        request.sourceDeliveryUnitId <= 0 ||
        request.expectedSourceUnitVersion < 0 ||
        request.idempotencyKey.trim().isEmpty ||
        request.idempotencyKey.length > 200 ||
        request.groups.length < 2) {
      throw const DeliveryUnitSplitValidationException();
    }
    for (final group in request.groups) {
      if (group.lines.isEmpty) {
        throw const DeliveryUnitSplitValidationException();
      }
      for (final line in group.lines) {
        if (!RegExp(r'^(catalog|custom):[1-9][0-9]*$').hasMatch(line.lineId) ||
            line.quantity <= 0) {
          throw const DeliveryUnitSplitValidationException();
        }
      }
    }
  }

  static void _validateIds(int actorAccountId, int orderId) {
    if (actorAccountId <= 0 || orderId <= 0) {
      throw const DeliveryUnitSplitValidationException();
    }
  }

  static Map<String, dynamic> _jsonObject(Object? value) {
    final decoded = value is String ? jsonDecode(value) : value;
    if (decoded is! Map) {
      throw const DeliveryUnitSplitConflictException('order_lines_corrupt');
    }
    return Map<String, dynamic>.from(decoded);
  }

  static int? _nullablePositiveInt(Object? value) =>
      value is int && value > 0 ? value : null;

  static String? _nullableText(Object? value) =>
      value is String && value.trim().isNotEmpty ? value : null;
}

final class _SplittableSource {
  const _SplittableSource(this.id, this.version, this.unitNumber);
  final int id;
  final int version;
  final int unitNumber;
}

final class _OrderLine {
  const _OrderLine({
    required this.lineId,
    required this.quantity,
    required this.storeId,
    required this.storeNameAr,
    required this.storeNameEn,
    required this.branchId,
    required this.itemNameAr,
    required this.itemNameEn,
  });

  final String lineId;
  final int quantity;
  final int? storeId;
  final String? storeNameAr;
  final String? storeNameEn;
  final int? branchId;
  final String? itemNameAr;
  final String? itemNameEn;

  Map<String, Object?> toPreviewJson() => {
    'lineId': lineId,
    'quantity': quantity,
    'storeId': storeId,
    'storeNameAr': storeNameAr,
    'storeNameEn': storeNameEn,
    'branchId': branchId,
    'itemNameAr': itemNameAr,
    'itemNameEn': itemNameEn,
  };
}

final class DeliveryUnitSplitValidationException implements Exception {
  const DeliveryUnitSplitValidationException();
}

final class DeliveryUnitSplitAuthorizationException implements Exception {
  const DeliveryUnitSplitAuthorizationException();
}

final class DeliveryUnitSplitNotFoundException implements Exception {
  const DeliveryUnitSplitNotFoundException();
}

final class DeliveryUnitSplitConflictException implements Exception {
  const DeliveryUnitSplitConflictException(this.code);
  final String code;
}

final class DeliveryUnitSplitUnavailableException implements Exception {
  const DeliveryUnitSplitUnavailableException();
}
