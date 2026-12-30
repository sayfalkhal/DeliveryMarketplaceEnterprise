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
    required this.createdAtUtc,
    this.isActive = true,
    this.items = const [],
  });

  final int unitNumber;
  final String status;
  final DateTime createdAtUtc;
  final bool isActive;
  final List<CustomerOrderExecutionItemView> items;
}

/// Customer-safe snapshot of a line explicitly assigned to an execution unit.
final class CustomerOrderExecutionItemView {
  const CustomerOrderExecutionItemView({
    required this.itemNameAr,
    required this.itemNameEn,
    required this.storeNameAr,
    required this.storeNameEn,
    required this.branchId,
    required this.quantity,
  });

  final String? itemNameAr;
  final String? itemNameEn;
  final String? storeNameAr;
  final String? storeNameEn;
  final int? branchId;
  final int quantity;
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
    final activeUnits = units.where((unit) => unit.isActive).toList();
    final priorUnits = units.where((unit) => !unit.isActive).toList();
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
            if (activeUnits.isNotEmpty)
              Text(
                _copy(context, 'Execution units', 'وحدات التنفيذ'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            for (final unit in activeUnits)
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
            for (final unit in activeUnits) ..._unitItems(context, unit),
            if (priorUnits.isNotEmpty) ...[
              const Divider(),
              Text(
                _copy(context, 'Previous execution units', 'وحدات تنفيذ سابقة'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              for (final unit in priorUnits)
                ListTile(
                  key: Key(
                    'customer-order-execution-prior-unit-${unit.unitNumber}',
                  ),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.history),
                  title: Text(
                    _copy(
                      context,
                      'Execution unit ${unit.unitNumber}',
                      'وحدة التنفيذ ${unit.unitNumber}',
                    ),
                  ),
                  subtitle: Text(
                    '${_statusLabel(context, unit.status)} · '
                    '${DateFormat.yMMMd(locale).add_Hm().format(unit.createdAtUtc.toLocal())}',
                  ),
                ),
              for (final unit in priorUnits) ..._unitItems(context, unit),
            ],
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

  List<Widget> _unitItems(
    BuildContext context,
    CustomerOrderExecutionUnitView unit,
  ) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    if (unit.items.isEmpty) return const [];
    return [
      ...unit.items.asMap().entries.map((entry) {
        final index = entry.key;
        final item = entry.value;
        final itemName = isArabic
            ? item.itemNameAr ?? item.itemNameEn
            : item.itemNameEn ?? item.itemNameAr;
        final storeName = isArabic
            ? item.storeNameAr ?? item.storeNameEn
            : item.storeNameEn ?? item.storeNameAr;
        return ListTile(
          key: Key(
            'customer-order-execution-unit-${unit.unitNumber}-item-$index',
          ),
          contentPadding: const EdgeInsetsDirectional.only(start: 28),
          dense: true,
          leading: const Icon(Icons.shopping_bag_outlined, size: 20),
          title: Text(
            itemName ??
                _copy(context, 'Custom order line', 'بند مخصص في الطلب'),
          ),
          subtitle: Text(
            [
              if (storeName != null) storeName,
              if (item.branchId != null)
                '${_copy(context, 'Branch', 'الفرع')} #${item.branchId}',
              '${_copy(context, 'Quantity', 'الكمية')}: ${item.quantity}',
            ].join(' · '),
          ),
        );
      }),
    ];
  }

  static String _statusLabel(BuildContext context, String status) =>
      switch (status) {
        'confirmed' => _copy(context, 'Confirmed', 'مؤكد'),
        'available' => _copy(context, 'Available', 'متاح'),
        'offered' || 'assigned_pending' || 'offered_assigned_pending' => _copy(
          context,
          'Courier offer pending',
          'بانتظار رد الدلفري',
        ),
        'accepted' => _copy(
          context,
          'Accepted by delivery',
          'مقبول من الدلفري',
        ),
        'purchasing' => _copy(context, 'Shopping in progress', 'جارٍ الشراء'),
        'purchased' => _copy(context, 'Purchased', 'تم الشراء'),
        'delivered' => _copy(context, 'Delivered', 'تم التوصيل'),
        'closed' => _copy(context, 'Closed', 'مغلق'),
        'cancelled' => _copy(context, 'Cancelled', 'ملغى'),
        'superseded' => _copy(context, 'Superseded', 'مستبدلة'),
        'in_progress' => _copy(context, 'In progress', 'قيد التنفيذ'),
        'mixed' => _copy(context, 'Mixed result', 'نتيجة مختلطة'),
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
