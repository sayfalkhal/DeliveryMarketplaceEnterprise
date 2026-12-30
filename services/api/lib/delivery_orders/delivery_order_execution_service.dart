import 'package:postgres/postgres.dart';

/// Customer-scoped read model for the immutable execution facts established by
/// checkout. T061 deliberately exposes no delivery mutation until later work
/// defines lawful assignment and transition rules.
final class DeliveryOrderExecutionService {
  const DeliveryOrderExecutionService(this._connection);

  final Connection _connection;

  Future<Map<String, Object?>> readForCustomer({
    required int customerAccountId,
    required int orderId,
  }) async {
    if (customerAccountId <= 0 || orderId <= 0) {
      throw const DeliveryOrderExecutionValidationException();
    }

    return _connection.runTx(
      (transaction) async {
        final orders = await transaction.execute(
          Sql.named('''
            SELECT order_id, status
            FROM customer_orders
            WHERE order_id=@orderId
              AND customer_account_id=@customerAccountId
          '''),
          parameters: {
            'orderId': orderId,
            'customerAccountId': customerAccountId,
          },
        );
        if (orders.isEmpty) {
          throw const DeliveryOrderExecutionNotFoundException();
        }

        final units = await transaction.execute(
          Sql.named('''
            SELECT delivery_unit_id, unit_number, status, created_at
            FROM delivery_units
            WHERE order_id=@orderId
            ORDER BY unit_number, delivery_unit_id
          '''),
          parameters: {'orderId': orderId},
        );
        final events = await transaction.execute(
          Sql.named('''
            SELECT order_event_id, event_kind, delivery_unit_id, occurred_at
            FROM customer_order_events
            WHERE order_id=@orderId
            ORDER BY occurred_at,
                     CASE event_kind WHEN 'confirmed' THEN 0 ELSE 1 END,
                     order_event_id
          '''),
          parameters: {'orderId': orderId},
        );

        return {
          'orderId': orders.single[0],
          'orderStatus': orders.single[1],
          'deliveryUnits': [
            for (final row in units)
              {
                'deliveryUnitId': row[0],
                'unitNumber': row[1],
                'status': row[2],
                'createdAtUtc': (row[3] as DateTime).toUtc().toIso8601String(),
              },
          ],
          'events': [
            for (final row in events)
              {
                'eventId': row[0],
                'eventKind': row[1],
                if (row[2] != null) 'deliveryUnitId': row[2],
                'occurredAtUtc': (row[3] as DateTime).toUtc().toIso8601String(),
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
}

final class DeliveryOrderExecutionValidationException implements Exception {
  const DeliveryOrderExecutionValidationException();
}

final class DeliveryOrderExecutionNotFoundException implements Exception {
  const DeliveryOrderExecutionNotFoundException();
}
