import 'dart:convert';

import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/checkout/order_confirmation_models.dart';
import 'package:postgres/postgres.dart';

/// Lists unassigned delivery units only after both the screen permission and
/// the queue resource scope have been granted.
final class DeliveryAvailableOrdersService {
  DeliveryAvailableOrdersService({
    required Connection connection,
    required AuthorizationService authorization,
  }) : _connection = connection,
       _authorization = authorization,
       _audit = AuditEventStore(connection);

  static const screenKey = 'delivery.orders.available';
  static const resourceKey = 'delivery.orders.available';
  static const recordKey = 'queue';
  static const auditKey = 'delivery.orders.available.list';

  final Connection _connection;
  final AuthorizationService _authorization;
  final AuditEventStore _audit;

  Future<List<DeliveryAvailableOrderUnit>> list(int actorAccountId) async {
    if (actorAccountId <= 0 ||
        !await _authorization.allowsRecordAction(
          accountId: actorAccountId,
          screenKey: screenKey,
          action: AuthorizationAction.view,
          resourceKey: resourceKey,
          recordKey: recordKey,
        )) {
      if (actorAccountId > 0) {
        await _audit.append(
          actorAccountId: actorAccountId,
          operationKey: auditKey,
          resultKey: 'denied',
        );
      }
      throw const CustomerOrderAuthorizationException();
    }
    try {
      final rows = await _connection.execute(
        Sql.named('''
          SELECT unit.delivery_unit_id, unit.order_id, unit.status,
                 unit.created_at, unit.snapshot
          FROM delivery_units unit
          JOIN customer_orders orders ON orders.order_id = unit.order_id
          WHERE unit.status = 'available' AND orders.status = 'confirmed'
          ORDER BY unit.created_at, unit.delivery_unit_id
        '''),
      );
      await _audit.append(
        actorAccountId: actorAccountId,
        operationKey: auditKey,
        resultKey: 'success',
      );
      return [
        for (final row in rows)
          DeliveryAvailableOrderUnit(
            deliveryUnitId: row[0] as int,
            orderId: row[1] as int,
            status: row[2] as String,
            createdAtUtc: (row[3] as DateTime).toUtc(),
            snapshot: _jsonObject(row[4]),
          ),
      ];
    } catch (_) {
      await _audit.append(
        actorAccountId: actorAccountId,
        operationKey: auditKey,
        resultKey: 'failure',
      );
      rethrow;
    }
  }

  static Map<String, Object?> _jsonObject(Object? value) {
    final decoded = value is String ? jsonDecode(value) : value;
    return decoded is Map ? Map<String, Object?>.from(decoded) : const {};
  }
}
