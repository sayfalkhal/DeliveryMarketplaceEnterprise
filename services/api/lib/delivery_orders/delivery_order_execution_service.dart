import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:delivery_marketplace_api/checkout/customer_purchase_change_service.dart';
import 'package:postgres/postgres.dart';

enum DeliveryOrderExecutionActorKind {
  assignmentService,
  courier,
  closureService,
}

enum DeliveryUnitTransitionOperation {
  offer,
  acceptOffer,
  rejectOffer,
  expireOffer,
  reportUnavailable,
  startPurchase,
  markPurchased,
  markDelivered,
  close,
}

/// Created by a trusted backend service after authorization and resource-scope
/// checks. It is never populated from an HTTP mutation payload.
final class TrustedDeliveryOrderExecutionContext {
  const TrustedDeliveryOrderExecutionContext({
    required this.actorAccountId,
    required this.actorKind,
    required this.orderId,
    required this.deliveryUnitId,
    required this.authorizationReference,
    this.requiredScreenKey,
    this.requiredActionKey,
    this.requiredResourceKey,
    this.requiredRecordKey,
  });

  final int actorAccountId;
  final DeliveryOrderExecutionActorKind actorKind;
  final int orderId;
  final int deliveryUnitId;
  final String authorizationReference;
  final String? requiredScreenKey;
  final String? requiredActionKey;
  final String? requiredResourceKey;
  final String? requiredRecordKey;
}

final class DeliveryUnitTransitionCommand {
  const DeliveryUnitTransitionCommand({
    required this.orderId,
    required this.deliveryUnitId,
    required this.expectedOrderVersion,
    required this.expectedUnitVersion,
    required this.expectedOrderStatus,
    required this.expectedUnitStatus,
    required this.operation,
    required this.idempotencyKey,
    required this.operationReference,
    this.targetAccountId,
    this.offerExpiresAtUtc,
  });

  final int orderId;
  final int deliveryUnitId;
  final int expectedOrderVersion;
  final int expectedUnitVersion;
  final String expectedOrderStatus;
  final String expectedUnitStatus;
  final DeliveryUnitTransitionOperation operation;
  final String idempotencyKey;
  final String operationReference;
  final int? targetAccountId;

  /// Server-calculated deadline. It is output policy, not client input, so it
  /// is intentionally excluded from the idempotency request hash.
  final DateTime? offerExpiresAtUtc;
}

final class DeliveryOrderExecutionTransitionResult {
  const DeliveryOrderExecutionTransitionResult({
    required this.orderId,
    required this.deliveryUnitId,
    required this.unitStatus,
    required this.orderStatus,
    required this.unitVersion,
    required this.orderVersion,
    required this.eventId,
    required this.idempotentReplay,
  });

  final int orderId;
  final int deliveryUnitId;
  final String unitStatus;
  final String orderStatus;
  final int unitVersion;
  final int orderVersion;
  final int eventId;
  final bool idempotentReplay;
}

/// Customer-scoped read model and internal-only transition engine. T061 adds
/// no HTTP write route; later task services must perform their own authority
/// checks before constructing a trusted context.
final class DeliveryOrderExecutionService {
  const DeliveryOrderExecutionService(
    this._connection, {
    CustomerPurchaseChangeService? purchaseChangeService,
  }) : _purchaseChangeService = purchaseChangeService;

  final Connection _connection;
  final CustomerPurchaseChangeService? _purchaseChangeService;

  Future<Map<String, Object?>> readForCustomer({
    required int customerAccountId,
    required int orderId,
  }) async {
    if (customerAccountId <= 0 || orderId <= 0) {
      throw const DeliveryOrderExecutionValidationException();
    }
    return _connection.runTx(
      (tx) async {
        final owner = await tx.execute(
          Sql.named('''
            SELECT order_id, snapshot FROM customer_orders
            WHERE order_id=@orderId AND customer_account_id=@customerId
          '''),
          parameters: {'orderId': orderId, 'customerId': customerAccountId},
        );
        if (owner.isEmpty)
          throw const DeliveryOrderExecutionNotFoundException();
        final snapshot = _jsonObject(owner.single[1]);
        final cart = _jsonObject(snapshot['cart']);
        final itemDetails = <String, Map<String, Object?>>{};
        final catalogLines = cart['lines'];
        if (catalogLines is List) {
          for (final raw in catalogLines) {
            final line = _jsonObject(raw);
            final lineId = line['cartLineId'];
            if (lineId is! int || lineId <= 0) continue;
            itemDetails['catalog:$lineId'] = {
              'storeNameAr': line['storeNameAr'],
              'storeNameEn': line['storeNameEn'],
              'branchId': line['branchId'],
              'itemNameAr': line['productNameAr'],
              'itemNameEn': line['productNameEn'],
            };
          }
        }
        final customLines = cart['customLines'];
        if (customLines is List) {
          for (final raw in customLines) {
            final line = _jsonObject(raw);
            final lineId = line['customLineId'];
            if (lineId is! int || lineId <= 0) continue;
            final description = line['description'] is String
                ? line['description'] as String
                : line['sourceStoreName'];
            itemDetails['custom:$lineId'] = {
              'storeNameAr': line['sourceStoreName'],
              'storeNameEn': line['sourceStoreName'],
              'itemNameAr': description,
              'itemNameEn': description,
            };
          }
        }
        final aggregate = await tx.execute(
          Sql.named('''
            SELECT order_status FROM customer_order_execution_aggregate
            WHERE order_id=@orderId
          '''),
          parameters: {'orderId': orderId},
        );
        final units = await tx.execute(
          Sql.named('''
            SELECT delivery_unit_id, unit_number, status, created_at, is_active
            FROM delivery_units WHERE order_id=@orderId
            ORDER BY unit_number, delivery_unit_id
          '''),
          parameters: {'orderId': orderId},
        );
        final allocationRows = await tx.execute(
          Sql.named('''
            SELECT delivery_unit_id, source_line_key, quantity
            FROM delivery_unit_lines
            WHERE order_id=@orderId
            ORDER BY delivery_unit_id, source_line_key
          '''),
          parameters: {'orderId': orderId},
        );
        final allocationsByUnit = <int, List<Map<String, Object?>>>{};
        for (final row in allocationRows) {
          final unitId = row[0] as int;
          final lineId = row[1] as String;
          allocationsByUnit.putIfAbsent(unitId, () => []).add({
            'lineId': lineId,
            'quantity': row[2],
            ...?itemDetails[lineId],
          });
        }
        final events = await tx.execute(
          Sql.named('''
            SELECT order_event_id, event_kind, delivery_unit_id, occurred_at,
                   from_status, to_status
            FROM customer_order_events
            WHERE order_id=@orderId
            ORDER BY occurred_at,
              CASE event_kind WHEN 'confirmed' THEN 0
                              WHEN 'unit_available' THEN 1 ELSE 2 END,
              order_event_id
          '''),
          parameters: {'orderId': orderId},
        );
        return {
          'orderId': orderId,
          'orderStatus': aggregate.isEmpty ? 'mixed' : aggregate.single[0],
          'deliveryUnits': [
            for (final row in units)
              {
                'deliveryUnitId': row[0],
                'unitNumber': row[1],
                'status': row[2],
                'createdAtUtc': (row[3] as DateTime).toUtc().toIso8601String(),
                'isActive': row[4],
                'items': allocationsByUnit[row[0] as int] ?? const [],
              },
          ],
          'events': [
            for (final row in events)
              {
                'eventId': row[0],
                'eventKind': row[1],
                if (row[2] != null) 'deliveryUnitId': row[2],
                'occurredAtUtc': (row[3] as DateTime).toUtc().toIso8601String(),
                if (row[4] != null) 'fromStatus': row[4],
                if (row[5] != null) 'toStatus': row[5],
              },
          ],
        };
      },
      settings: TransactionSettings(
        isolationLevel: IsolationLevel.repeatableRead,
        accessMode: AccessMode.readOnly,
      ),
    );
  }

  /// Applies a legal unit transition atomically. The trusted context is built
  /// by an authorized internal service, never directly from client data.
  Future<DeliveryOrderExecutionTransitionResult> transition({
    required TrustedDeliveryOrderExecutionContext context,
    required DeliveryUnitTransitionCommand command,
  }) async {
    _validate(context, command);
    final requestHash = sha256
        .convert(utf8.encode(jsonEncode(_canonical(context, command))))
        .toString();
    final eventKey = _eventKey(context, command);
    return _connection.runTx(
      (tx) async {
        // Uniform lock order: aggregate, target unit, then active units by ID.
        final orderRows = await tx.execute(
          Sql.named('''
            SELECT execution_version FROM customer_orders
            WHERE order_id=@orderId FOR UPDATE
          '''),
          parameters: {'orderId': command.orderId},
        );
        if (orderRows.isEmpty)
          throw const DeliveryOrderExecutionNotFoundException();
        final order = orderRows.single;
        final aggregateRows = await tx.execute(
          Sql.named('''
            SELECT order_status FROM customer_order_execution_aggregate
            WHERE order_id=@orderId
          '''),
          parameters: {'orderId': command.orderId},
        );
        final aggregateBefore = aggregateRows.isEmpty
            ? 'mixed'
            : aggregateRows.single[0] as String;
        final unitRows = await tx.execute(
          Sql.named('''
            SELECT status, state_version, is_active, offered_to_account_id,
                   offer_reference, assigned_to_account_id,
                   assignment_reference, offer_expires_at
            FROM delivery_units
            WHERE order_id=@orderId AND delivery_unit_id=@unitId
            FOR UPDATE
          '''),
          parameters: {
            'orderId': command.orderId,
            'unitId': command.deliveryUnitId,
          },
        );
        if (unitRows.isEmpty)
          throw const DeliveryOrderExecutionNotFoundException();
        final unit = unitRows.single;

        // Time-bounded T063 offers are checked against the database clock
        // while holding the same order/unit locks used for the transition.
        final clockRows = await tx.execute(
          Sql.named('SELECT clock_timestamp()'),
        );
        final dbNow = clockRows.single[0] as DateTime;
        final offerExpiry = unit[7] as DateTime?;
        if ((command.operation == DeliveryUnitTransitionOperation.acceptOffer ||
                command.operation ==
                    DeliveryUnitTransitionOperation.rejectOffer) &&
            offerExpiry != null &&
            !offerExpiry.isAfter(dbNow)) {
          throw const DeliveryOrderExecutionConflictException('offer_expired');
        }
        if (command.operation == DeliveryUnitTransitionOperation.offer &&
            (command.offerExpiresAtUtc == null ||
                !command.offerExpiresAtUtc!.isAfter(dbNow))) {
          throw const DeliveryOrderExecutionConflictException(
            'offer_deadline_invalid',
          );
        }
        if (command.operation == DeliveryUnitTransitionOperation.expireOffer &&
            offerExpiry != null &&
            offerExpiry.isAfter(dbNow)) {
          throw const DeliveryOrderExecutionConflictException(
            'offer_not_expired',
          );
        }

        final replayRows = await tx.execute(
          Sql.named('''
            SELECT request_hash, to_status, unit_version, order_version,
                   aggregate_to_status, order_event_id
            FROM customer_order_events
            WHERE order_id=@orderId AND event_key=@eventKey
          '''),
          parameters: {'orderId': command.orderId, 'eventKey': eventKey},
        );
        if (replayRows.isNotEmpty) {
          final row = replayRows.single;
          if (row[0] != requestHash) {
            throw const DeliveryOrderExecutionConflictException(
              'idempotency_key_conflict',
            );
          }
          return DeliveryOrderExecutionTransitionResult(
            orderId: command.orderId,
            deliveryUnitId: command.deliveryUnitId,
            unitStatus: row[1] as String,
            unitVersion: row[2] as int,
            orderVersion: row[3] as int,
            orderStatus: row[4] as String,
            eventId: row[5] as int,
            idempotentReplay: true,
          );
        }

        final actor = await tx.execute(
          Sql.named('''
            SELECT account.account_id
            FROM accounts AS account
            JOIN roles AS role ON role.role_id=account.role_id
            WHERE account.account_id=@id
              AND (@requireDelivery=FALSE OR role.role_key='delivery')
            FOR SHARE OF account
          '''),
          parameters: {
            'id': context.actorAccountId,
            'requireDelivery':
                context.actorKind == DeliveryOrderExecutionActorKind.courier,
          },
        );
        if (actor.isEmpty)
          throw const DeliveryOrderExecutionAuthorizationException();
        if (context.requiredScreenKey != null) {
          final permissionRows = await tx.execute(
            Sql.named('''
              SELECT actor.account_id
              FROM accounts actor
              JOIN roles role ON role.role_id=actor.role_id
              JOIN role_permission_grants grant_row
                ON grant_row.role_id=role.role_id
              JOIN permissions permission
                ON permission.permission_id=grant_row.permission_id
              WHERE actor.account_id=@actorId
                AND permission.screen_key=@screenKey
                AND permission.action_key=@actionKey
                AND (
                  @resourceKey::TEXT IS NULL
                  OR EXISTS (
                    SELECT 1 FROM account_resource_scopes scope
                    WHERE scope.account_id=actor.account_id
                      AND scope.resource_key=@resourceKey
                      AND scope.record_key=@recordKey
                  )
                )
              FOR SHARE OF actor, role, grant_row, permission
            '''),
            parameters: {
              'actorId': context.actorAccountId,
              'screenKey': context.requiredScreenKey,
              'actionKey': context.requiredActionKey,
              'resourceKey': context.requiredResourceKey,
              'recordKey': context.requiredRecordKey,
            },
          );
          if (permissionRows.isEmpty) {
            throw const DeliveryOrderExecutionAuthorizationException();
          }
          if (context.requiredResourceKey != null) {
            final scopeRows = await tx.execute(
              Sql.named('''
                SELECT account_id FROM account_resource_scopes
                WHERE account_id=@actorId
                  AND resource_key=@resourceKey AND record_key=@recordKey
                FOR SHARE
              '''),
              parameters: {
                'actorId': context.actorAccountId,
                'resourceKey': context.requiredResourceKey,
                'recordKey': context.requiredRecordKey,
              },
            );
            if (scopeRows.isEmpty) {
              throw const DeliveryOrderExecutionAuthorizationException();
            }
          }
        }
        if (command.targetAccountId != null) {
          final target = await tx.execute(
            Sql.named('''
                SELECT account.account_id FROM accounts AS account
                JOIN roles AS role ON role.role_id=account.role_id
                WHERE account.account_id=@id AND role.role_key='delivery'
                FOR SHARE OF account
              '''),
            parameters: {'id': command.targetAccountId},
          );
          if (target.isEmpty) {
            throw const DeliveryOrderExecutionAuthorizationException();
          }
        }
        if (unit[2] != true) {
          throw const DeliveryOrderExecutionConflictException('unit_inactive');
        }
        if (aggregateBefore != command.expectedOrderStatus ||
            order[0] != command.expectedOrderVersion ||
            unit[0] != command.expectedUnitStatus ||
            unit[1] != command.expectedUnitVersion) {
          throw const DeliveryOrderExecutionConflictException('state_changed');
        }

        final fromStatus = unit[0] as String;
        final toStatus = _transitionTo(context, command, unit);
        if (command.operation ==
            DeliveryUnitTransitionOperation.markPurchased) {
          final purchaseChanges = _purchaseChangeService;
          if (purchaseChanges == null) {
            // Older test or non-production constructors remain safe: they may
            // exercise ordinary purchases, but cannot bypass a required
            // customer decision when the T065 service is not wired.
            final approvalRequired = await tx.execute(
              Sql.named('''
                SELECT 1
                FROM delivery_unit_purchase_progress_events
                WHERE order_id=@orderId AND delivery_unit_id=@unitId
                  AND event_kind='line_actual'
                  AND event_snapshot @> '{"requiresCustomerApproval":true}'::JSONB
                LIMIT 1
              '''),
              parameters: {
                'orderId': command.orderId,
                'unitId': command.deliveryUnitId,
              },
            );
            if (approvalRequired.isNotEmpty) {
              throw const DeliveryOrderExecutionConflictException(
                'customer_approval_guard_unavailable',
              );
            }
          } else {
            try {
              await purchaseChanges.assertUnitPurchaseAllowedInTransaction(
                tx,
                orderId: command.orderId,
                deliveryUnitId: command.deliveryUnitId,
              );
            } on CustomerPurchaseChangeConflictException catch (error) {
              throw DeliveryOrderExecutionConflictException(error.code);
            } on CustomerPurchaseChangeNotFoundException catch (error) {
              throw DeliveryOrderExecutionConflictException(error.code);
            }
          }
        }
        final nextUnitVersion = (unit[1] as int) + 1;
        final nextOrderVersion = (order[0] as int) + 1;
        final updated = await tx.execute(
          Sql.named('''
            UPDATE delivery_units
            SET status=@toStatus, state_version=@unitVersion,
                offered_to_account_id=@offeredTo, offer_reference=@offerReference,
                assigned_to_account_id=@assignedTo,
                assignment_reference=@assignmentReference,
                offer_expires_at=@offerExpiresAt
            WHERE delivery_unit_id=@unitId AND order_id=@orderId
              AND status=@fromStatus AND state_version=@oldVersion AND is_active
            RETURNING delivery_unit_id
          '''),
          parameters: {
            'toStatus': toStatus,
            'unitVersion': nextUnitVersion,
            'offeredTo': _nextOfferedTo(command, unit, toStatus),
            'offerReference': _nextOfferReference(command, unit, toStatus),
            'assignedTo': _nextAssignedTo(context, command, unit, toStatus),
            'assignmentReference': _nextAssignmentReference(
              command,
              unit,
              toStatus,
            ),
            'offerExpiresAt':
                command.operation == DeliveryUnitTransitionOperation.offer
                ? command.offerExpiresAtUtc
                : null,
            'unitId': command.deliveryUnitId,
            'orderId': command.orderId,
            'fromStatus': fromStatus,
            'oldVersion': command.expectedUnitVersion,
          },
        );
        if (updated.isEmpty) {
          throw const DeliveryOrderExecutionConflictException('state_changed');
        }

        final activeRows = await tx.execute(
          Sql.named('''
            SELECT status FROM delivery_units
            WHERE order_id=@orderId AND is_active=TRUE
            ORDER BY delivery_unit_id FOR UPDATE
          '''),
          parameters: {'orderId': command.orderId},
        );
        final aggregate = _aggregateStatus(
          activeRows.map((row) => row[0] as String).toList(growable: false),
        );
        final orderUpdated = await tx.execute(
          Sql.named('''
            UPDATE customer_orders
            SET execution_version=@version
            WHERE order_id=@orderId AND execution_version=@oldVersion
            RETURNING order_id
          '''),
          parameters: {
            'version': nextOrderVersion,
            'orderId': command.orderId,
            'oldVersion': command.expectedOrderVersion,
          },
        );
        if (orderUpdated.isEmpty) {
          throw const DeliveryOrderExecutionConflictException('state_changed');
        }

        final event = await tx.execute(
          Sql.named('''
            INSERT INTO customer_order_events
              (order_id, event_key, event_kind, actor_account_id,
               event_snapshot, delivery_unit_id, occurred_at, actor_kind,
               authorization_reference, from_status, to_status, operation_key,
               request_hash, operation_reference, unit_version, order_version,
               aggregate_from_status, aggregate_to_status)
            VALUES
              (@orderId, @eventKey, 'unit_transition', @actorId,
               @snapshot::jsonb, @unitId, now(), @actorKind, @authRef,
               @fromStatus, @toStatus, @operation, @requestHash, @operationRef,
               @unitVersion, @orderVersion, @aggregateFrom, @aggregateTo)
            RETURNING order_event_id
          '''),
          parameters: {
            'orderId': command.orderId,
            'eventKey': eventKey,
            'actorId': context.actorAccountId,
            'snapshot': jsonEncode({
              'authorizationReference': context.authorizationReference,
              'operationReference': command.operationReference,
              if (command.offerExpiresAtUtc != null)
                'offerExpiresAtUtc': command.offerExpiresAtUtc!
                    .toUtc()
                    .toIso8601String(),
              'targetAccountId': command.targetAccountId,
              'requestHash': requestHash,
              'unitVersion': nextUnitVersion,
              'orderVersion': nextOrderVersion,
              'aggregateFromStatus': aggregateBefore,
              'aggregateToStatus': aggregate,
            }),
            'unitId': command.deliveryUnitId,
            'actorKind': _actorKey(context.actorKind),
            'authRef': context.authorizationReference,
            'fromStatus': fromStatus,
            'toStatus': toStatus,
            'operation': command.operation.name,
            'requestHash': requestHash,
            'operationRef': command.operationReference,
            'unitVersion': nextUnitVersion,
            'orderVersion': nextOrderVersion,
            'aggregateFrom': aggregateBefore,
            'aggregateTo': aggregate,
          },
        );
        return DeliveryOrderExecutionTransitionResult(
          orderId: command.orderId,
          deliveryUnitId: command.deliveryUnitId,
          unitStatus: toStatus,
          orderStatus: aggregate,
          unitVersion: nextUnitVersion,
          orderVersion: nextOrderVersion,
          eventId: event.single[0] as int,
          idempotentReplay: false,
        );
      },
      settings: TransactionSettings(
        isolationLevel: IsolationLevel.readCommitted,
      ),
    );
  }

  static void _validate(
    TrustedDeliveryOrderExecutionContext context,
    DeliveryUnitTransitionCommand command,
  ) {
    if (context.actorAccountId <= 0 ||
        context.orderId != command.orderId ||
        context.deliveryUnitId != command.deliveryUnitId ||
        command.orderId <= 0 ||
        command.deliveryUnitId <= 0 ||
        command.expectedOrderVersion < 0 ||
        command.expectedUnitVersion < 0 ||
        command.expectedOrderStatus.trim().isEmpty ||
        command.expectedUnitStatus.trim().isEmpty ||
        command.idempotencyKey.trim().isEmpty ||
        command.idempotencyKey.length > 200 ||
        command.operationReference.trim().isEmpty ||
        context.authorizationReference.trim().isEmpty) {
      throw const DeliveryOrderExecutionValidationException();
    }
    final requiredFields = [
      context.requiredScreenKey,
      context.requiredActionKey,
      context.requiredResourceKey,
      context.requiredRecordKey,
    ];
    if (requiredFields.any((field) => field != null) &&
        (context.requiredScreenKey == null ||
            context.requiredActionKey == null ||
            ((context.requiredResourceKey == null) !=
                (context.requiredRecordKey == null)))) {
      throw const DeliveryOrderExecutionValidationException();
    }
    if ((command.operation == DeliveryUnitTransitionOperation.offer) !=
            (command.targetAccountId != null) ||
        (command.targetAccountId != null && command.targetAccountId! <= 0)) {
      throw const DeliveryOrderExecutionValidationException();
    }
  }

  static String _transitionTo(
    TrustedDeliveryOrderExecutionContext context,
    DeliveryUnitTransitionCommand command,
    ResultRow unit,
  ) {
    final status = unit[0] as String;
    final offeredTo = unit[3] as int?;
    final offerRef = unit[4] as String?;
    final assignedTo = unit[5] as int?;
    bool isCourierOnOffer() =>
        context.actorKind == DeliveryOrderExecutionActorKind.courier &&
        offeredTo == context.actorAccountId &&
        offerRef == command.operationReference;
    bool isAssignedCourier() =>
        context.actorKind == DeliveryOrderExecutionActorKind.courier &&
        assignedTo == context.actorAccountId;

    switch (command.operation) {
      case DeliveryUnitTransitionOperation.offer:
        if (context.actorKind !=
                DeliveryOrderExecutionActorKind.assignmentService ||
            status != 'available') {
          throw const DeliveryOrderExecutionAuthorizationException();
        }
        return 'offered';
      case DeliveryUnitTransitionOperation.acceptOffer:
      case DeliveryUnitTransitionOperation.rejectOffer:
        if (status != 'offered' || !isCourierOnOffer()) {
          throw const DeliveryOrderExecutionAuthorizationException();
        }
        return command.operation == DeliveryUnitTransitionOperation.acceptOffer
            ? 'accepted'
            : 'available';
      case DeliveryUnitTransitionOperation.expireOffer:
        if (context.actorKind !=
                DeliveryOrderExecutionActorKind.assignmentService ||
            status != 'offered' ||
            offeredTo == null ||
            offerRef != command.operationReference) {
          throw const DeliveryOrderExecutionAuthorizationException();
        }
        return 'available';
      case DeliveryUnitTransitionOperation.reportUnavailable:
        final assignmentService =
            context.actorKind ==
            DeliveryOrderExecutionActorKind.assignmentService;
        if (status != 'offered' ||
            (!assignmentService && !isCourierOnOffer()) ||
            offeredTo == null ||
            offerRef != command.operationReference) {
          throw const DeliveryOrderExecutionAuthorizationException();
        }
        return 'available';
      case DeliveryUnitTransitionOperation.startPurchase:
        if (status != 'accepted' || !isAssignedCourier()) {
          throw const DeliveryOrderExecutionAuthorizationException();
        }
        return 'purchasing';
      case DeliveryUnitTransitionOperation.markPurchased:
        if (status != 'purchasing' || !isAssignedCourier()) {
          throw const DeliveryOrderExecutionAuthorizationException();
        }
        return 'purchased';
      case DeliveryUnitTransitionOperation.markDelivered:
        if (status != 'purchased' || !isAssignedCourier()) {
          throw const DeliveryOrderExecutionAuthorizationException();
        }
        return 'delivered';
      case DeliveryUnitTransitionOperation.close:
        if (context.actorKind !=
                DeliveryOrderExecutionActorKind.closureService ||
            status != 'delivered' ||
            assignedTo == null) {
          throw const DeliveryOrderExecutionAuthorizationException();
        }
        return 'closed';
    }
  }

  static int? _nextOfferedTo(
    DeliveryUnitTransitionCommand command,
    ResultRow unit,
    String to,
  ) => command.operation == DeliveryUnitTransitionOperation.offer
      ? command.targetAccountId
      : to == 'offered'
      ? unit[3] as int?
      : null;

  static String? _nextOfferReference(
    DeliveryUnitTransitionCommand command,
    ResultRow unit,
    String to,
  ) => command.operation == DeliveryUnitTransitionOperation.offer
      ? command.operationReference
      : to == 'offered'
      ? unit[4] as String?
      : null;

  static int? _nextAssignedTo(
    TrustedDeliveryOrderExecutionContext context,
    DeliveryUnitTransitionCommand command,
    ResultRow unit,
    String to,
  ) => command.operation == DeliveryUnitTransitionOperation.acceptOffer
      ? context.actorAccountId
      : (to == 'available' || to == 'offered')
      ? null
      : unit[5] as int?;

  static String? _nextAssignmentReference(
    DeliveryUnitTransitionCommand command,
    ResultRow unit,
    String to,
  ) => command.operation == DeliveryUnitTransitionOperation.acceptOffer
      ? command.operationReference
      : (to == 'available' || to == 'offered')
      ? null
      : unit[6] as String?;

  static String _aggregateStatus(List<String> statuses) {
    if (statuses.isEmpty) return 'mixed';
    if (statuses.every((value) => value == 'closed')) return 'closed';
    if (statuses.every((value) => value == 'cancelled')) return 'cancelled';
    if (statuses.any((value) => value == 'cancelled')) return 'mixed';
    if (statuses.every((value) => value == 'delivered')) return 'delivered';
    if (statuses.any(
      (value) => const {
        'accepted',
        'purchasing',
        'purchased',
        'delivered',
        'closed',
      }.contains(value),
    )) {
      return 'in_progress';
    }
    return 'confirmed';
  }

  static String _eventKey(
    TrustedDeliveryOrderExecutionContext context,
    DeliveryUnitTransitionCommand command,
  ) {
    final keyHash = sha256
        .convert(utf8.encode(command.idempotencyKey))
        .toString();
    return 't061:${context.actorAccountId}:${command.operation.name}:'
        '${command.deliveryUnitId}:$keyHash';
  }

  static Map<String, Object?> _canonical(
    TrustedDeliveryOrderExecutionContext context,
    DeliveryUnitTransitionCommand command,
  ) => {
    'actorAccountId': context.actorAccountId,
    'actorKind': _actorKey(context.actorKind),
    'authorizationReference': context.authorizationReference,
    'orderId': command.orderId,
    'deliveryUnitId': command.deliveryUnitId,
    'expectedOrderVersion': command.expectedOrderVersion,
    'expectedUnitVersion': command.expectedUnitVersion,
    'expectedOrderStatus': command.expectedOrderStatus,
    'expectedUnitStatus': command.expectedUnitStatus,
    'operation': command.operation.name,
    'idempotencyKey': command.idempotencyKey,
    'operationReference': command.operationReference,
    'targetAccountId': command.targetAccountId,
  };

  static String _actorKey(DeliveryOrderExecutionActorKind kind) =>
      switch (kind) {
        DeliveryOrderExecutionActorKind.assignmentService =>
          'assignment_service',
        DeliveryOrderExecutionActorKind.courier => 'courier',
        DeliveryOrderExecutionActorKind.closureService => 'closure_service',
      };

  static Map<String, Object?> _jsonObject(Object? value) {
    if (value is Map<String, Object?>) return value;
    if (value is Map) return Map<String, Object?>.from(value);
    if (value is String) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is Map) return Map<String, Object?>.from(decoded);
      } on FormatException {
        return const {};
      }
    }
    return const {};
  }
}

final class DeliveryOrderExecutionValidationException implements Exception {
  const DeliveryOrderExecutionValidationException();
}

final class DeliveryOrderExecutionNotFoundException implements Exception {
  const DeliveryOrderExecutionNotFoundException();
}

final class DeliveryOrderExecutionAuthorizationException implements Exception {
  const DeliveryOrderExecutionAuthorizationException();
}

final class DeliveryOrderExecutionConflictException implements Exception {
  const DeliveryOrderExecutionConflictException(this.code);
  final String code;
}
