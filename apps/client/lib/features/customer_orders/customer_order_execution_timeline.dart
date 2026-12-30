// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../promotions_admin/feature_copy.dart';

/// Customer-visible execution state for one unit of a confirmed order.
///
/// This presentation model deliberately does not expose assignment controls or
/// make assumptions about the assignment policy owned by later B07 tasks.
final class CustomerOrderExecutionUnitView {
  const CustomerOrderExecutionUnitView({
    required this.unitNumber,
    required this.status,
  });

  final int unitNumber;
  final String status;
}

/// An immutable order or unit event projected by the customer order API.
final class CustomerOrderExecutionEventView {
  const CustomerOrderExecutionEventView({
    required this.kind,
    required this.occurredAtUtc,
    this.unitNumber,
  });

  final String kind;
  final DateTime occurredAtUtc;
  final int? unitNumber;
}

/// Read-only status and event history shown in customer order details.
final class CustomerOrderExecutionTimeline extends StatelessWidget {
  const CustomerOrderExecutionTimeline({
    super.key,
    required this.orderStatus,
    required this.units,
    required this.events,
  });

  final String orderStatus;
  final List<CustomerOrderExecutionUnitView> units;
  final List<CustomerOrderExecutionEventView> events;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).languageCode;
    return Card(
      key: const Key('customer-order-execution'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _copy(context, 'Execution status', 'حالة التنفيذ'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            ListTile(
              key: const Key('customer-order-execution-order-status'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.receipt_long_outlined),
              title: Text(_copy(context, 'Order', 'الطلب')),
              subtitle: Text(_statusLabel(context, orderStatus)),
            ),
            for (final unit in units)
              ListTile(
                key: Key('customer-order-execution-unit-${unit.unitNumber}'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.inventory_2_outlined),
                title: Text(
                  _copy(
                    context,
                    'Execution unit ${unit.unitNumber}',
                    'وحدة التنفيذ ${unit.unitNumber}',
                  ),
                ),
                subtitle: Text(_statusLabel(context, unit.status)),
              ),
            const Divider(),
            Text(
              _copy(context, 'Order events', 'أحداث الطلب'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            if (events.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _copy(
                    context,
                    'No events recorded yet.',
                    'لا توجد أحداث مسجلة بعد.',
                  ),
                ),
              )
            else
              for (final event in events)
                ListTile(
                  key: Key(
                    'customer-order-execution-event-${event.kind}-${event.unitNumber ?? 'order'}-${event.occurredAtUtc.microsecondsSinceEpoch}',
                  ),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.circle, size: 12),
                  title: Text(_eventLabel(context, event)),
                  subtitle: Text(
                    DateFormat.yMMMd(locale)
                        .add_Hm()
                        .format(event.occurredAtUtc.toLocal()),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  static String _statusLabel(BuildContext context, String status) =>
      switch (status) {
        'confirmed' => _copy(context, 'Confirmed', 'مؤكد'),
        'available' => _copy(context, 'Available', 'متاح'),
        _ => status.replaceAll('_', ' '),
      };

  static String _eventLabel(
    BuildContext context,
    CustomerOrderExecutionEventView event,
  ) {
    final action = switch (event.kind) {
      'confirmed' => _copy(context, 'Order confirmed', 'تم تأكيد الطلب'),
      'unit_available' => _copy(
        context,
        'Execution unit available',
        'وحدة التنفيذ متاحة',
      ),
      _ => event.kind.replaceAll('_', ' '),
    };
    final unitNumber = event.unitNumber;
    if (unitNumber == null) return action;
    return _copy(
      context,
      '$action · unit $unitNumber',
      '$action · الوحدة $unitNumber',
    );
  }

  static String _copy(BuildContext context, String en, String ar) =>
      featureCopy(context, en, ar);
}
