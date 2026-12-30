// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../promotions_admin/feature_copy.dart';
import '../purchase_change_approval/purchase_change_approval_screen.dart';
import '../purchase_change_approval/purchase_change_approval_service.dart';
import 'customer_order_execution_service.dart';
import 'customer_order_execution_timeline.dart';

final class CustomerOrderExecutionScreen extends StatefulWidget {
  const CustomerOrderExecutionScreen({
    super.key,
    required this.orderId,
    required this.service,
    this.purchaseChangeApprovalService,
  });

  final int orderId;
  final CustomerOrderExecutionService service;
  final PurchaseChangeApprovalService? purchaseChangeApprovalService;

  @override
  State<CustomerOrderExecutionScreen> createState() =>
      _CustomerOrderExecutionScreenState();
}

final class _CustomerOrderExecutionScreenState
    extends State<CustomerOrderExecutionScreen> {
  CustomerOrderExecution? _execution;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final value = await widget.service.read(widget.orderId);
      if (!mounted) return;
      setState(() {
        _execution = value;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _execution = null;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final execution = _execution;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _copy(
            context,
            'Order #${widget.orderId}',
            'الطلب #${widget.orderId}',
          ),
        ),
        actions: [
          IconButton(
            key: const Key('customer-order-execution-refresh'),
            tooltip: _copy(
              context,
              'Refresh execution status',
              'تحديث حالة التنفيذ',
            ),
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : execution == null
          ? _failure(context)
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                CustomerOrderExecutionTimeline(
                  orderStatus: execution.orderStatus,
                  units: execution.deliveryUnits
                      .map((unit) => unit.toView())
                      .toList(growable: false),
                  events: execution.events
                      .map(
                        (event) => event.toView(
                          unitNumber: event.deliveryUnitId == null
                              ? null
                              : execution.deliveryUnits
                                    .where(
                                      (unit) =>
                                          unit.deliveryUnitId ==
                                          event.deliveryUnitId,
                                    )
                                    .firstOrNull
                                    ?.unitNumber,
                        ),
                      )
                      .toList(growable: false),
                ),
                if (widget.purchaseChangeApprovalService != null)
                  for (final unit in execution.deliveryUnits)
                    if (unit.isActive && unit.status == 'purchasing')
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: OutlinedButton.icon(
                          key: Key(
                            'purchase-change-approval-${unit.deliveryUnitId}',
                          ),
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    CustomerPurchaseChangeApprovalScreen(
                                      service:
                                          widget.purchaseChangeApprovalService!,
                                      orderId: execution.orderId,
                                      deliveryUnitId: unit.deliveryUnitId,
                                    ),
                              ),
                            );
                          },
                          icon: const Icon(Icons.fact_check_outlined),
                          label: Text(
                            _copy(
                              context,
                              'Review purchase change proposals · unit ${unit.unitNumber}',
                              'مراجعة طلبات تغيير الشراء · الوحدة ${unit.unitNumber}',
                            ),
                          ),
                        ),
                      ),
              ],
            ),
    );
  }

  Widget _failure(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _copy(
            context,
            'Could not load execution status. Refresh and try again.',
            'تعذر تحميل حالة التنفيذ. حدّث الصفحة ثم أعد المحاولة.',
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _load,
          icon: const Icon(Icons.refresh),
          label: Text(_copy(context, 'Retry', 'إعادة المحاولة')),
        ),
      ],
    ),
  );

  String _copy(BuildContext context, String en, String ar) =>
      featureCopy(context, en, ar);
}
