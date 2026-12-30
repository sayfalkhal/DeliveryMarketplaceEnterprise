import 'package:delivery_marketplace_client/core/network/api_client.dart';

import 'customer_order_execution_timeline.dart';

final class CustomerOrderExecutionUnit {
  const CustomerOrderExecutionUnit({
    required this.deliveryUnitId,
    required this.unitNumber,
    required this.status,
    required this.createdAtUtc,
    this.isActive = true,
    this.items = const [],
  });

  final int deliveryUnitId;
  final int unitNumber;
  final String status;
  final DateTime createdAtUtc;
  final bool isActive;
  final List<CustomerOrderExecutionItem> items;

  CustomerOrderExecutionUnitView toView() => CustomerOrderExecutionUnitView(
    unitNumber: unitNumber,
    status: status,
    createdAtUtc: createdAtUtc,
    isActive: isActive,
    items: items.map((item) => item.toView()).toList(growable: false),
  );

  factory CustomerOrderExecutionUnit.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'deliveryUnitId',
          'unitNumber',
          'status',
          'createdAtUtc',
          'isActive',
          'items',
        }).isNotEmpty ||
        value['deliveryUnitId'] is! int ||
        (value['deliveryUnitId'] as int) <= 0 ||
        value['unitNumber'] is! int ||
        (value['unitNumber'] as int) <= 0 ||
        value['status'] is! String ||
        (value['status'] as String).trim().isEmpty ||
        (value['isActive'] != null && value['isActive'] is! bool) ||
        (value['items'] != null && value['items'] is! List)) {
      throw const ApiProtocolException();
    }
    return CustomerOrderExecutionUnit(
      deliveryUnitId: value['deliveryUnitId'] as int,
      unitNumber: value['unitNumber'] as int,
      status: value['status'] as String,
      createdAtUtc: _utc(value['createdAtUtc']),
      isActive: value['isActive'] as bool? ?? true,
      items: value['items'] == null
          ? const []
          : List.unmodifiable(
              (value['items'] as List).map(CustomerOrderExecutionItem.fromJson),
            ),
    );
  }
}

final class CustomerOrderExecutionItem {
  const CustomerOrderExecutionItem({
    required this.lineId,
    required this.quantity,
    required this.itemNameAr,
    required this.itemNameEn,
    required this.storeNameAr,
    required this.storeNameEn,
    required this.branchId,
  });

  final String lineId;
  final int quantity;
  final String? itemNameAr;
  final String? itemNameEn;
  final String? storeNameAr;
  final String? storeNameEn;
  final int? branchId;

  CustomerOrderExecutionItemView toView() => CustomerOrderExecutionItemView(
    itemNameAr: itemNameAr,
    itemNameEn: itemNameEn,
    storeNameAr: storeNameAr,
    storeNameEn: storeNameEn,
    branchId: branchId,
    quantity: quantity,
  );

  factory CustomerOrderExecutionItem.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'lineId',
          'quantity',
          'itemNameAr',
          'itemNameEn',
          'storeNameAr',
          'storeNameEn',
          'branchId',
        }).isNotEmpty ||
        value['lineId'] is! String ||
        !RegExp(r'^(catalog|custom):[1-9]\d*$')
            .hasMatch(value['lineId'] as String) ||
        value['quantity'] is! int ||
        (value['quantity'] as int) <= 0 ||
        (value['itemNameAr'] != null && value['itemNameAr'] is! String) ||
        (value['itemNameEn'] != null && value['itemNameEn'] is! String) ||
        (value['storeNameAr'] != null && value['storeNameAr'] is! String) ||
        (value['storeNameEn'] != null && value['storeNameEn'] is! String) ||
        (value['branchId'] != null &&
            (value['branchId'] is! int || (value['branchId'] as int) <= 0))) {
      throw const ApiProtocolException();
    }
    return CustomerOrderExecutionItem(
      lineId: value['lineId'] as String,
      quantity: value['quantity'] as int,
      itemNameAr: value['itemNameAr'] as String?,
      itemNameEn: value['itemNameEn'] as String?,
      storeNameAr: value['storeNameAr'] as String?,
      storeNameEn: value['storeNameEn'] as String?,
      branchId: value['branchId'] as int?,
    );
  }
}

final class CustomerOrderExecutionEvent {
  const CustomerOrderExecutionEvent({
    required this.eventId,
    required this.eventKind,
    required this.occurredAtUtc,
    this.deliveryUnitId,
  });

  final int eventId;
  final String eventKind;
  final DateTime occurredAtUtc;
  final int? deliveryUnitId;

  CustomerOrderExecutionEventView toView({int? unitNumber}) =>
      CustomerOrderExecutionEventView(
        kind: eventKind,
        occurredAtUtc: occurredAtUtc,
        unitNumber: unitNumber,
      );

  factory CustomerOrderExecutionEvent.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'eventId',
          'eventKind',
          'occurredAtUtc',
          'deliveryUnitId',
        }).isNotEmpty ||
        value['eventId'] is! int ||
        (value['eventId'] as int) <= 0 ||
        value['eventKind'] is! String ||
        (value['eventKind'] as String).trim().isEmpty ||
        (value['deliveryUnitId'] != null &&
            (value['deliveryUnitId'] is! int ||
                (value['deliveryUnitId'] as int) <= 0))) {
      throw const ApiProtocolException();
    }
    return CustomerOrderExecutionEvent(
      eventId: value['eventId'] as int,
      eventKind: value['eventKind'] as String,
      occurredAtUtc: _utc(value['occurredAtUtc']),
      deliveryUnitId: value['deliveryUnitId'] as int?,
    );
  }
}

final class CustomerOrderExecution {
  const CustomerOrderExecution({
    required this.orderId,
    required this.orderStatus,
    required this.deliveryUnits,
    required this.events,
  });

  final int orderId;
  final String orderStatus;
  final List<CustomerOrderExecutionUnit> deliveryUnits;
  final List<CustomerOrderExecutionEvent> events;

  factory CustomerOrderExecution.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {'execution'}).isNotEmpty ||
        value['execution'] is! Map<String, dynamic>) {
      throw const ApiProtocolException();
    }
    final execution = value['execution'] as Map<String, dynamic>;
    if (execution.keys.toSet().difference(const {
          'orderId',
          'orderStatus',
          'deliveryUnits',
          'events',
        }).isNotEmpty ||
        execution['orderId'] is! int ||
        (execution['orderId'] as int) <= 0 ||
        execution['orderStatus'] is! String ||
        (execution['orderStatus'] as String).trim().isEmpty ||
        execution['deliveryUnits'] is! List ||
        execution['events'] is! List) {
      throw const ApiProtocolException();
    }
    final deliveryUnits = (execution['deliveryUnits'] as List)
        .map(CustomerOrderExecutionUnit.fromJson)
        .toList(growable: false);
    final events = (execution['events'] as List)
        .map(CustomerOrderExecutionEvent.fromJson)
        .toList(growable: false);
    if (deliveryUnits.isEmpty ||
        deliveryUnits.map((unit) => unit.unitNumber).toSet().length !=
            deliveryUnits.length) {
      throw const ApiProtocolException();
    }
    return CustomerOrderExecution(
      orderId: execution['orderId'] as int,
      orderStatus: execution['orderStatus'] as String,
      deliveryUnits: List.unmodifiable(deliveryUnits),
      events: List.unmodifiable(events),
    );
  }
}

final class CustomerOrderExecutionService {
  const CustomerOrderExecutionService(this._api);
  final ApiClient _api;

  Future<CustomerOrderExecution> read(int orderId) async {
    if (orderId <= 0) throw ArgumentError.value(orderId, 'orderId');
    final execution = CustomerOrderExecution.fromJson(
      await _api.getJson(
        '/api/customer/orders/$orderId/execution',
        authenticated: true,
      ),
    );
    if (execution.orderId != orderId) throw const ApiProtocolException();
    return execution;
  }
}

DateTime _utc(Object? value) {
  if (value is! String) throw const ApiProtocolException();
  final result = DateTime.tryParse(value);
  if (result == null || !result.isUtc || !value.endsWith('Z')) {
    throw const ApiProtocolException();
  }
  return result;
}
