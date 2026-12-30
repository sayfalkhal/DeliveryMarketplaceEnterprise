import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:postgres/postgres.dart';

import 'delivery_order_execution_service.dart';

enum DeliveryCourierEligibilityResult { eligible, ineligible, unavailable }

/// A trusted source must supply delivery presence, service-area, and load
/// eligibility. Request fields are never accepted as proof of eligibility.
abstract interface class DeliveryCourierEligibilityProvider {
  Future<DeliveryCourierEligibilityResult> assess({
    required int orderId,
    required int deliveryUnitId,
    required int courierAccountId,
  });
}

/// Used until a vetted source for courier presence/area/load is wired.
final class UnavailableDeliveryCourierEligibilityProvider
    implements DeliveryCourierEligibilityProvider {
  const UnavailableDeliveryCourierEligibilityProvider();

  @override
  Future<DeliveryCourierEligibilityResult> assess({
    required int orderId,
    required int deliveryUnitId,
    required int courierAccountId,
  }) async => DeliveryCourierEligibilityResult.unavailable;
}

final class DeliveryAssignmentSettings {
  const DeliveryAssignmentSettings({
    required this.revision,
    required this.timeoutSeconds,
  });

  final int revision;
  final int? timeoutSeconds;

  Map<String, Object?> toJson() => {
    'revision': revision,
    'timeoutSeconds': timeoutSeconds,
  };
}

final class DeliveryAssignmentTransition {
  const DeliveryAssignmentTransition({
    required this.orderId,
    required this.deliveryUnitId,
    required this.unitStatus,
    required this.orderStatus,
    required this.unitVersion,
    required this.orderVersion,
    required this.eventId,
    required this.idempotentReplay,
  });

  factory DeliveryAssignmentTransition.fromExecution(
    DeliveryOrderExecutionTransitionResult result,
  ) => DeliveryAssignmentTransition(
    orderId: result.orderId,
    deliveryUnitId: result.deliveryUnitId,
    unitStatus: result.unitStatus,
    orderStatus: result.orderStatus,
    unitVersion: result.unitVersion,
    orderVersion: result.orderVersion,
    eventId: result.eventId,
    idempotentReplay: result.idempotentReplay,
  );

  final int orderId;
  final int deliveryUnitId;
  final String unitStatus;
  final String orderStatus;
  final int unitVersion;
  final int orderVersion;
  final int eventId;
  final bool idempotentReplay;

  Map<String, Object?> toJson() => {
    'orderId': orderId,
    'deliveryUnitId': deliveryUnitId,
    'unitStatus': unitStatus,
    'orderStatus': orderStatus,
    'unitVersion': unitVersion,
    'orderVersion': orderVersion,
    'eventId': eventId,
    'idempotentReplay': idempotentReplay,
  };
}

final class DeliveryAssignmentOffer {
  const DeliveryAssignmentOffer({
    required this.orderId,
    required this.deliveryUnitId,
    required this.unitNumber,
    required this.offerReference,
    required this.offeredAtUtc,
    required this.expiresAtUtc,
    required this.orderVersion,
    required this.unitVersion,
    required this.orderStatus,
    required this.unitStatus,
  });

  final int orderId;
  final int deliveryUnitId;
  final int unitNumber;
  final String offerReference;
  final DateTime offeredAtUtc;
  final DateTime expiresAtUtc;
  final int orderVersion;
  final int unitVersion;
  final String orderStatus;
  final String unitStatus;

  Map<String, Object?> toJson() => {
    'orderId': orderId,
    'deliveryUnitId': deliveryUnitId,
    'unitNumber': unitNumber,
    'offerReference': offerReference,
    'offeredAtUtc': offeredAtUtc.toUtc().toIso8601String(),
    'expiresAtUtc': expiresAtUtc.toUtc().toIso8601String(),
    'orderVersion': orderVersion,
    'unitVersion': unitVersion,
    'orderStatus': orderStatus,
    'unitStatus': unitStatus,
  };
}

final class DeliveryAssignmentService {
  DeliveryAssignmentService({
    required Connection connection,
    required AuthorizationService authorization,
    required DeliveryCourierEligibilityProvider eligibility,
  }) : _connection = connection,
       _authorization = authorization,
       _eligibility = eligibility,
       _execution = DeliveryOrderExecutionService(connection);

  static const dispatchScreenKey = 'admin.delivery.assignment';
  static const dispatchResourceKey = 'delivery.order.assignment';
  static const settingsScreenKey = 'admin.delivery.assignment.settings';
  static const settingsResourceKey = 'delivery.assignment.settings';
  static const settingsRecordKey = 'global';
  static const courierScreenKey = 'delivery.orders.offers';
  static const courierResourceKey = 'delivery.order.offer';

  final Connection _connection;
  final AuthorizationService _authorization;
  final DeliveryCourierEligibilityProvider _eligibility;
  final DeliveryOrderExecutionService _execution;

  Future<DeliveryAssignmentSettings> readSettings({
    required int actorAccountId,
  }) async {
    await _requireScope(
      accountId: actorAccountId,
      screenKey: settingsScreenKey,
      action: AuthorizationAction.view,
      resourceKey: settingsResourceKey,
      recordKey: settingsRecordKey,
    );
    final rows = await _connection.execute(
      Sql.named('''
        SELECT revision, offer_timeout_seconds
        FROM delivery_assignment_settings WHERE settings_id=1
      '''),
    );
    if (rows.isEmpty) {
      throw const DeliveryAssignmentPolicyNotConfiguredException();
    }
    return DeliveryAssignmentSettings(
      revision: rows.single[0] as int,
      timeoutSeconds: rows.single[1] as int?,
    );
  }

  Future<DeliveryAssignmentSettings> updateSettings({
    required int actorAccountId,
    required int expectedRevision,
    required int? timeoutSeconds,
  }) async {
    if (actorAccountId <= 0 ||
        expectedRevision < 0 ||
        (timeoutSeconds != null && timeoutSeconds <= 0)) {
      throw const DeliveryAssignmentValidationException();
    }
    await _requireScope(
      accountId: actorAccountId,
      screenKey: settingsScreenKey,
      action: AuthorizationAction.edit,
      resourceKey: settingsResourceKey,
      recordKey: settingsRecordKey,
    );
    return _connection.runTx(
      (tx) async {
        final authorized = await tx.execute(
          Sql.named('''
            SELECT actor.account_id
            FROM accounts actor
            JOIN roles role ON role.role_id=actor.role_id
            JOIN role_permission_grants grant_row
              ON grant_row.role_id=role.role_id
            JOIN permissions permission
              ON permission.permission_id=grant_row.permission_id
            JOIN account_resource_scopes scope
              ON scope.account_id=actor.account_id
            WHERE actor.account_id=@actorId
              AND permission.screen_key=@screenKey
              AND permission.action_key=@actionKey
              AND scope.resource_key=@resourceKey
              AND scope.record_key=@recordKey
            FOR SHARE OF actor, role, grant_row, permission, scope
          '''),
          parameters: {
            'actorId': actorAccountId,
            'screenKey': settingsScreenKey,
            'actionKey': AuthorizationAction.edit.name,
            'resourceKey': settingsResourceKey,
            'recordKey': settingsRecordKey,
          },
        );
        if (authorized.isEmpty) {
          throw const DeliveryAssignmentAuthorizationException();
        }
        final rows = await tx.execute(
          Sql.named('''
          UPDATE delivery_assignment_settings
          SET revision=revision+1, offer_timeout_seconds=@timeoutSeconds,
              updated_by_account_id=@actorId, updated_at=now()
          WHERE settings_id=1 AND revision=@expectedRevision
          RETURNING revision, offer_timeout_seconds
        '''),
          parameters: {
            'timeoutSeconds': timeoutSeconds,
            'actorId': actorAccountId,
            'expectedRevision': expectedRevision,
          },
        );
        if (rows.isEmpty) {
          throw const DeliveryAssignmentConflictException('settings_changed');
        }
        final settings = DeliveryAssignmentSettings(
          revision: rows.single[0] as int,
          timeoutSeconds: rows.single[1] as int?,
        );
        await tx.execute(
          Sql.named('''
          INSERT INTO delivery_assignment_setting_events
            (settings_id, revision, actor_account_id, offer_timeout_seconds)
          VALUES (1, @revision, @actorId, @timeoutSeconds)
        '''),
          parameters: {
            'revision': settings.revision,
            'actorId': actorAccountId,
            'timeoutSeconds': settings.timeoutSeconds,
          },
        );
        return settings;
      },
      settings: TransactionSettings(
        isolationLevel: IsolationLevel.readCommitted,
      ),
    );
  }

  Future<DeliveryAssignmentOffer> offer({
    required int actorAccountId,
    required int orderId,
    required int deliveryUnitId,
    required int targetAccountId,
    required int expectedOrderVersion,
    required int expectedUnitVersion,
    required String expectedOrderStatus,
    required String expectedUnitStatus,
    required String idempotencyKey,
    required String operationReference,
  }) async {
    _validateIds(actorAccountId, orderId, deliveryUnitId);
    if (targetAccountId <= 0 ||
        expectedOrderVersion < 0 ||
        expectedUnitVersion < 0 ||
        expectedOrderStatus.trim().isEmpty ||
        expectedUnitStatus != 'available' ||
        idempotencyKey.trim().isEmpty ||
        idempotencyKey.length > 200 ||
        !RegExp(r'^[A-Za-z0-9._:-]{1,200}$').hasMatch(operationReference)) {
      throw const DeliveryAssignmentValidationException();
    }
    await _requireScope(
      accountId: actorAccountId,
      screenKey: dispatchScreenKey,
      action: AuthorizationAction.edit,
      resourceKey: dispatchResourceKey,
      recordKey: _unitRecordKey(orderId, deliveryUnitId),
    );

    final context = TrustedDeliveryOrderExecutionContext(
      actorAccountId: actorAccountId,
      actorKind: DeliveryOrderExecutionActorKind.assignmentService,
      orderId: orderId,
      deliveryUnitId: deliveryUnitId,
      authorizationReference: '$dispatchResourceKey:$orderId:$deliveryUnitId',
      requiredScreenKey: dispatchScreenKey,
      requiredActionKey: AuthorizationAction.edit.name,
      requiredResourceKey: dispatchResourceKey,
      requiredRecordKey: _unitRecordKey(orderId, deliveryUnitId),
    );
    final command = DeliveryUnitTransitionCommand(
      orderId: orderId,
      deliveryUnitId: deliveryUnitId,
      expectedOrderVersion: expectedOrderVersion,
      expectedUnitVersion: expectedUnitVersion,
      expectedOrderStatus: expectedOrderStatus,
      expectedUnitStatus: expectedUnitStatus,
      operation: DeliveryUnitTransitionOperation.offer,
      idempotencyKey: idempotencyKey,
      operationReference: operationReference,
      targetAccountId: targetAccountId,
    );

    final replay = await _findOfferReplay(context, command);
    if (replay != null) return replay;

    final configuredRows = await _connection.execute(
      Sql.named('''
        SELECT offer_timeout_seconds
        FROM delivery_assignment_settings
        WHERE settings_id=1 AND offer_timeout_seconds IS NOT NULL
      '''),
    );
    if (configuredRows.isEmpty) {
      throw const DeliveryAssignmentPolicyNotConfiguredException();
    }

    final eligibility = await _eligibility.assess(
      orderId: orderId,
      deliveryUnitId: deliveryUnitId,
      courierAccountId: targetAccountId,
    );
    if (eligibility == DeliveryCourierEligibilityResult.unavailable) {
      throw const DeliveryAssignmentEligibilityUnavailableException();
    }
    if (eligibility != DeliveryCourierEligibilityResult.eligible) {
      throw const DeliveryAssignmentIneligibleException();
    }

    // Start the configured response window after eligibility work completes;
    // a slow trusted provider must not consume the courier's offer window.
    // The transition engine rechecks this deadline against DB time while
    // holding the order and unit locks before it writes anything.
    final settingRows = await _connection.execute(
      Sql.named('''
        SELECT clock_timestamp() +
                   offer_timeout_seconds * INTERVAL '1 second'
        FROM delivery_assignment_settings
        WHERE settings_id=1 AND offer_timeout_seconds IS NOT NULL
      '''),
    );
    if (settingRows.isEmpty) {
      throw const DeliveryAssignmentPolicyNotConfiguredException();
    }
    final expiresAt = (settingRows.single[0] as DateTime).toUtc();

    final result = await _execution.transition(
      context: context,
      command: DeliveryUnitTransitionCommand(
        orderId: command.orderId,
        deliveryUnitId: command.deliveryUnitId,
        expectedOrderVersion: command.expectedOrderVersion,
        expectedUnitVersion: command.expectedUnitVersion,
        expectedOrderStatus: command.expectedOrderStatus,
        expectedUnitStatus: command.expectedUnitStatus,
        operation: command.operation,
        idempotencyKey: command.idempotencyKey,
        operationReference: command.operationReference,
        targetAccountId: command.targetAccountId,
        offerExpiresAtUtc: expiresAt,
      ),
    );
    final rows = await _connection.execute(
      Sql.named('''
        SELECT unit.unit_number, unit.offer_expires_at,
               orders.execution_version, unit.state_version,
               aggregate.order_status, event.occurred_at
        FROM delivery_units unit
        JOIN customer_orders orders ON orders.order_id=unit.order_id
        LEFT JOIN customer_order_execution_aggregate aggregate
          ON aggregate.order_id=orders.order_id
        JOIN customer_order_events event
          ON event.order_id=unit.order_id
         AND event.delivery_unit_id=unit.delivery_unit_id
         AND event.operation_key='offer'
         AND event.operation_reference=@offerReference
         AND event.order_event_id=@eventId
        WHERE unit.order_id=@orderId AND unit.delivery_unit_id=@unitId
      '''),
      parameters: {
        'offerReference': operationReference,
        'eventId': result.eventId,
        'orderId': orderId,
        'unitId': deliveryUnitId,
      },
    );
    if (rows.isEmpty) {
      throw const DeliveryAssignmentConflictException('offer_result_missing');
    }
    final row = rows.single;
    return DeliveryAssignmentOffer(
      orderId: orderId,
      deliveryUnitId: deliveryUnitId,
      unitNumber: row[0] as int,
      offerReference: operationReference,
      offeredAtUtc: (row[5] as DateTime).toUtc(),
      expiresAtUtc: (row[1] as DateTime).toUtc(),
      orderVersion: row[2] as int,
      unitVersion: row[3] as int,
      orderStatus: row[4] as String? ?? result.orderStatus,
      unitStatus: result.unitStatus,
    );
  }

  Future<List<DeliveryAssignmentOffer>> listOffers({
    required int courierAccountId,
  }) async {
    if (courierAccountId <= 0 ||
        !await _authorization.allowsAction(
          accountId: courierAccountId,
          screenKey: courierScreenKey,
          action: AuthorizationAction.view,
        )) {
      throw const DeliveryAssignmentAuthorizationException();
    }
    await _expireDueForRecipient(courierAccountId);
    final rows = await _connection.execute(
      Sql.named('''
        SELECT unit.order_id, unit.delivery_unit_id, unit.unit_number,
               unit.offer_reference, event.occurred_at, unit.offer_expires_at,
               orders.execution_version, unit.state_version,
               aggregate.order_status, unit.status
        FROM delivery_units unit
        JOIN customer_orders orders ON orders.order_id=unit.order_id
        JOIN customer_order_execution_aggregate aggregate
          ON aggregate.order_id=unit.order_id
        JOIN LATERAL (
          SELECT occurred_at
          FROM customer_order_events event
          WHERE event.order_id=unit.order_id
            AND event.delivery_unit_id=unit.delivery_unit_id
            AND event.operation_key='offer'
            AND event.operation_reference=unit.offer_reference
          ORDER BY event.order_event_id DESC LIMIT 1
        ) event ON TRUE
        WHERE unit.status='offered' AND unit.is_active=TRUE
          AND unit.offered_to_account_id=@courierAccountId
          AND unit.offer_expires_at IS NOT NULL
          AND unit.offer_expires_at > clock_timestamp()
        ORDER BY event.occurred_at, unit.delivery_unit_id
      '''),
      parameters: {'courierAccountId': courierAccountId},
    );
    return [
      for (final row in rows)
        DeliveryAssignmentOffer(
          orderId: row[0] as int,
          deliveryUnitId: row[1] as int,
          unitNumber: row[2] as int,
          offerReference: row[3] as String,
          offeredAtUtc: (row[4] as DateTime).toUtc(),
          expiresAtUtc: (row[5] as DateTime).toUtc(),
          orderVersion: row[6] as int,
          unitVersion: row[7] as int,
          orderStatus: row[8] as String,
          unitStatus: row[9] as String,
        ),
    ];
  }

  Future<DeliveryAssignmentTransition> respond({
    required int courierAccountId,
    required int orderId,
    required int deliveryUnitId,
    required String offerReference,
    required bool accept,
    required int expectedOrderVersion,
    required int expectedUnitVersion,
    required String expectedOrderStatus,
    required String expectedUnitStatus,
    required String idempotencyKey,
  }) async {
    _validateIds(courierAccountId, orderId, deliveryUnitId);
    if (offerReference.trim().isEmpty ||
        offerReference.length > 200 ||
        expectedOrderVersion < 0 ||
        expectedUnitVersion < 0 ||
        expectedOrderStatus.trim().isEmpty ||
        expectedUnitStatus != 'offered' ||
        idempotencyKey.trim().isEmpty ||
        idempotencyKey.length > 200) {
      throw const DeliveryAssignmentValidationException();
    }
    if (!await _authorization.allowsAction(
      accountId: courierAccountId,
      screenKey: courierScreenKey,
      action: AuthorizationAction.edit,
    )) {
      throw const DeliveryAssignmentAuthorizationException();
    }
    final current = await _connection.execute(
      Sql.named('''
        SELECT offered_to_account_id, offer_reference, offer_expires_at,
               clock_timestamp()
        FROM delivery_units
        WHERE order_id=@orderId AND delivery_unit_id=@unitId
      '''),
      parameters: {'orderId': orderId, 'unitId': deliveryUnitId},
    );
    if (current.isNotEmpty &&
        current.single[0] == courierAccountId &&
        current.single[1] == offerReference) {
      final expiry = current.single[2] as DateTime?;
      final now = current.single[3] as DateTime;
      if (expiry == null || !expiry.isAfter(now)) {
        throw const DeliveryAssignmentConflictException('offer_expired');
      }
    }
    final result = await _execution.transition(
      context: TrustedDeliveryOrderExecutionContext(
        actorAccountId: courierAccountId,
        actorKind: DeliveryOrderExecutionActorKind.courier,
        orderId: orderId,
        deliveryUnitId: deliveryUnitId,
        authorizationReference: '$courierResourceKey:$orderId:$deliveryUnitId',
        requiredScreenKey: courierScreenKey,
        requiredActionKey: AuthorizationAction.edit.name,
      ),
      command: DeliveryUnitTransitionCommand(
        orderId: orderId,
        deliveryUnitId: deliveryUnitId,
        expectedOrderVersion: expectedOrderVersion,
        expectedUnitVersion: expectedUnitVersion,
        expectedOrderStatus: expectedOrderStatus,
        expectedUnitStatus: expectedUnitStatus,
        operation: accept
            ? DeliveryUnitTransitionOperation.acceptOffer
            : DeliveryUnitTransitionOperation.rejectOffer,
        idempotencyKey: idempotencyKey,
        operationReference: offerReference,
      ),
    );
    return DeliveryAssignmentTransition.fromExecution(result);
  }

  Future<DeliveryAssignmentTransition> expire({
    required int actorAccountId,
    required int orderId,
    required int deliveryUnitId,
    required String offerReference,
    required int expectedOrderVersion,
    required int expectedUnitVersion,
    required String expectedOrderStatus,
    required String expectedUnitStatus,
    required String idempotencyKey,
  }) async {
    _validateIds(actorAccountId, orderId, deliveryUnitId);
    if (offerReference.trim().isEmpty ||
        expectedOrderVersion < 0 ||
        expectedUnitVersion < 0 ||
        expectedOrderStatus.trim().isEmpty ||
        expectedUnitStatus != 'offered' ||
        idempotencyKey.trim().isEmpty ||
        idempotencyKey.length > 200) {
      throw const DeliveryAssignmentValidationException();
    }
    await _requireScope(
      accountId: actorAccountId,
      screenKey: dispatchScreenKey,
      action: AuthorizationAction.edit,
      resourceKey: dispatchResourceKey,
      recordKey: _unitRecordKey(orderId, deliveryUnitId),
    );
    final current = await _connection.execute(
      Sql.named('''
        SELECT offer_reference, offer_expires_at, clock_timestamp()
        FROM delivery_units
        WHERE order_id=@orderId AND delivery_unit_id=@unitId
          AND status='offered' AND offered_to_account_id IS NOT NULL
      '''),
      parameters: {'orderId': orderId, 'unitId': deliveryUnitId},
    );
    if (current.isEmpty || current.single[0] != offerReference) {
      throw const DeliveryAssignmentConflictException('offer_changed');
    }
    final expiresAt = current.single[1] as DateTime?;
    final now = current.single[2] as DateTime;
    if (expiresAt == null || expiresAt.isAfter(now)) {
      throw const DeliveryAssignmentConflictException('offer_not_expired');
    }
    final result = await _execution.transition(
      context: TrustedDeliveryOrderExecutionContext(
        actorAccountId: actorAccountId,
        actorKind: DeliveryOrderExecutionActorKind.assignmentService,
        orderId: orderId,
        deliveryUnitId: deliveryUnitId,
        authorizationReference: '$dispatchResourceKey:$orderId:$deliveryUnitId',
        requiredScreenKey: dispatchScreenKey,
        requiredActionKey: AuthorizationAction.edit.name,
        requiredResourceKey: dispatchResourceKey,
        requiredRecordKey: _unitRecordKey(orderId, deliveryUnitId),
      ),
      command: DeliveryUnitTransitionCommand(
        orderId: orderId,
        deliveryUnitId: deliveryUnitId,
        expectedOrderVersion: expectedOrderVersion,
        expectedUnitVersion: expectedUnitVersion,
        expectedOrderStatus: expectedOrderStatus,
        expectedUnitStatus: expectedUnitStatus,
        operation: DeliveryUnitTransitionOperation.expireOffer,
        idempotencyKey: idempotencyKey,
        operationReference: offerReference,
      ),
    );
    return DeliveryAssignmentTransition.fromExecution(result);
  }

  Future<DeliveryAssignmentOffer?> _findOfferReplay(
    TrustedDeliveryOrderExecutionContext context,
    DeliveryUnitTransitionCommand command,
  ) async {
    final idempotencyHash = sha256
        .convert(utf8.encode(command.idempotencyKey))
        .toString();
    final eventKey =
        't061:${context.actorAccountId}:offer:${command.deliveryUnitId}:'
        '$idempotencyHash';
    final requestHash = sha256
        .convert(
          utf8.encode(
            jsonEncode({
              'actorAccountId': context.actorAccountId,
              'actorKind': 'assignment_service',
              'authorizationReference': context.authorizationReference,
              'orderId': command.orderId,
              'deliveryUnitId': command.deliveryUnitId,
              'expectedOrderVersion': command.expectedOrderVersion,
              'expectedUnitVersion': command.expectedUnitVersion,
              'expectedOrderStatus': command.expectedOrderStatus,
              'expectedUnitStatus': command.expectedUnitStatus,
              'operation': 'offer',
              'idempotencyKey': command.idempotencyKey,
              'operationReference': command.operationReference,
              'targetAccountId': command.targetAccountId,
            }),
          ),
        )
        .toString();
    final rows = await _connection.execute(
      Sql.named('''
        SELECT request_hash, to_status, unit_version, order_version,
               aggregate_to_status, order_event_id, occurred_at, event_snapshot
        FROM customer_order_events
        WHERE order_id=@orderId AND event_key=@eventKey
      '''),
      parameters: {'orderId': command.orderId, 'eventKey': eventKey},
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    if (row[0] != requestHash) {
      throw const DeliveryAssignmentConflictException(
        'idempotency_key_conflict',
      );
    }
    final snapshot = _jsonObject(row[7]);
    final expiryRaw = snapshot['offerExpiresAtUtc'];
    final expiry = expiryRaw is String ? DateTime.tryParse(expiryRaw) : null;
    final unitRows = await _connection.execute(
      Sql.named('''
        SELECT unit_number FROM delivery_units
        WHERE order_id=@orderId AND delivery_unit_id=@unitId
      '''),
      parameters: {
        'orderId': command.orderId,
        'unitId': command.deliveryUnitId,
      },
    );
    if (unitRows.isEmpty || expiry == null) {
      throw const DeliveryAssignmentConflictException('offer_result_missing');
    }
    return DeliveryAssignmentOffer(
      orderId: command.orderId,
      deliveryUnitId: command.deliveryUnitId,
      unitNumber: unitRows.single[0] as int,
      offerReference: command.operationReference,
      offeredAtUtc: (row[6] as DateTime).toUtc(),
      expiresAtUtc: expiry.toUtc(),
      orderVersion: row[3] as int,
      unitVersion: row[2] as int,
      orderStatus: row[4] as String,
      unitStatus: row[1] as String,
    );
  }

  /// A courier inbox read processes deadlines for that courier before
  /// returning actionable offers. This makes expiry a committed transition,
  /// not merely a hidden row. The authenticated courier account is the
  /// initiating principal; the assignment service performs the state change.
  Future<void> _expireDueForRecipient(int courierAccountId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT unit.order_id, unit.delivery_unit_id,
               orders.execution_version, unit.state_version,
               aggregate.order_status, unit.status, unit.offer_reference
        FROM delivery_units unit
        JOIN customer_orders orders ON orders.order_id=unit.order_id
        JOIN customer_order_execution_aggregate aggregate
          ON aggregate.order_id=unit.order_id
        WHERE unit.status='offered' AND unit.is_active=TRUE
          AND unit.offered_to_account_id=@courierAccountId
          AND unit.offer_expires_at IS NOT NULL
          AND unit.offer_expires_at <= clock_timestamp()
        ORDER BY unit.delivery_unit_id
      '''),
      parameters: {'courierAccountId': courierAccountId},
    );
    for (final row in rows) {
      final orderId = row[0] as int;
      final unitId = row[1] as int;
      final offerReference = row[6] as String?;
      if (offerReference == null || offerReference.isEmpty) continue;
      final timeoutKey =
          't063-expire:${sha256.convert(utf8.encode(offerReference))}';
      try {
        await _execution.transition(
          context: TrustedDeliveryOrderExecutionContext(
            actorAccountId: courierAccountId,
            actorKind: DeliveryOrderExecutionActorKind.assignmentService,
            orderId: orderId,
            deliveryUnitId: unitId,
            authorizationReference:
                'delivery.order.offer.expiry:$orderId:$unitId',
            requiredScreenKey: courierScreenKey,
            requiredActionKey: AuthorizationAction.view.name,
          ),
          command: DeliveryUnitTransitionCommand(
            orderId: orderId,
            deliveryUnitId: unitId,
            expectedOrderVersion: row[2] as int,
            expectedUnitVersion: row[3] as int,
            expectedOrderStatus: row[4] as String,
            expectedUnitStatus: row[5] as String,
            operation: DeliveryUnitTransitionOperation.expireOffer,
            idempotencyKey: timeoutKey,
            operationReference: offerReference,
          ),
        );
      } on DeliveryOrderExecutionConflictException {
        // Another accept/reject/expiry won while the inbox was being read.
        // The subsequent query sees the committed state.
      }
    }
  }

  Future<void> _requireScope({
    required int accountId,
    required String screenKey,
    required AuthorizationAction action,
    required String resourceKey,
    required String recordKey,
  }) async {
    if (accountId <= 0 ||
        !await _authorization.allowsRecordAction(
          accountId: accountId,
          screenKey: screenKey,
          action: action,
          resourceKey: resourceKey,
          recordKey: recordKey,
        )) {
      throw const DeliveryAssignmentAuthorizationException();
    }
  }

  static String _unitRecordKey(int orderId, int unitId) => '$orderId:$unitId';

  static void _validateIds(int actorAccountId, int orderId, int unitId) {
    if (actorAccountId <= 0 || orderId <= 0 || unitId <= 0) {
      throw const DeliveryAssignmentValidationException();
    }
  }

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

final class DeliveryAssignmentValidationException implements Exception {
  const DeliveryAssignmentValidationException();
}

final class DeliveryAssignmentAuthorizationException implements Exception {
  const DeliveryAssignmentAuthorizationException();
}

final class DeliveryAssignmentConflictException implements Exception {
  const DeliveryAssignmentConflictException(this.code);
  final String code;
}

final class DeliveryAssignmentPolicyNotConfiguredException
    implements Exception {
  const DeliveryAssignmentPolicyNotConfiguredException();
}

final class DeliveryAssignmentEligibilityUnavailableException
    implements Exception {
  const DeliveryAssignmentEligibilityUnavailableException();
}

final class DeliveryAssignmentIneligibleException implements Exception {
  const DeliveryAssignmentIneligibleException();
}
