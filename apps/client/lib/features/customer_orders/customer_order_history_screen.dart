// ignore_for_file: deprecated_member_use

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_cart_screen.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_cart_service.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/feature_copy.dart';
import 'package:delivery_marketplace_client/features/purchase_change_approval/purchase_change_approval_service.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'customer_order_execution_screen.dart';
import 'customer_order_execution_service.dart';
import 'customer_order_history_service.dart';

final class CustomerOrderHistoryScreen extends StatefulWidget {
  const CustomerOrderHistoryScreen({
    super.key,
    required this.service,
    required this.cartService,
    this.executionService,
    this.purchaseChangeApprovalService,
  });

  final CustomerOrderHistoryService service;
  final CustomerCartService cartService;
  final CustomerOrderExecutionService? executionService;
  final PurchaseChangeApprovalService? purchaseChangeApprovalService;

  @override
  State<CustomerOrderHistoryScreen> createState() =>
      _CustomerOrderHistoryScreenState();
}

final class _CustomerOrderHistoryScreenState
    extends State<CustomerOrderHistoryScreen> {
  List<CustomerOrderSummary> _orders = const [];
  CustomerOrderDetail? _detail;
  bool _loading = true;
  bool _working = false;
  bool _failed = false;
  String? _message;
  CustomerOrderReorderResult? _reorderResult;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
      _message = null;
    });
    try {
      final orders = await widget.service.list();
      if (!mounted) return;
      setState(() {
        _orders = orders;
        _loading = false;
        _detail = null;
        _reorderResult = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _openOrder(CustomerOrderSummary order) async {
    setState(() {
      _working = true;
      _message = null;
      _reorderResult = null;
    });
    try {
      final detail = await widget.service.detail(order.orderId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _working = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _message = _copy(
          'Could not load this order. Refresh and try again.',
          'تعذر تحميل هذا الطلب. حدّث الصفحة ثم أعد المحاولة.',
        );
      });
    }
  }

  Future<void> _reorder(CustomerOrderDetail detail) async {
    if (_working) return;
    setState(() {
      _working = true;
      _message = null;
      _reorderResult = null;
    });
    try {
      final currentCart = await widget.cartService.read();
      final result = await widget.service.reorder(
        orderId: detail.summary.orderId,
        expectedCartVersion: currentCart.version,
      );
      if (!mounted) return;
      setState(() {
        _reorderResult = result;
        _working = false;
        _message = _copy(
          'A draft cart was prepared with current availability and prices. Review it before requesting a quote or confirming.',
          'تم تجهيز سلة مسودة بالتوفر والأسعار الحالية. راجعها قبل طلب التسعير أو التأكيد.',
        );
      });
    } on ApiClientException catch (error) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _message = error.statusCode == 409
            ? _copy(
                'The cart changed. Refresh it and retry reordering.',
                'تغيرت السلة. حدّثها ثم أعد محاولة تجهيز الطلب.',
              )
            : _copy(
                'Could not prepare a draft cart. Refresh and try again.',
                'تعذر تجهيز سلة مسودة. حدّث الصفحة ثم أعد المحاولة.',
              );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _message = _copy(
          'Could not prepare a draft cart. Refresh and try again.',
          'تعذر تجهيز سلة مسودة. حدّث الصفحة ثم أعد المحاولة.',
        );
      });
    }
  }

  String _copy(String en, String ar) => featureCopy(context, en, ar);

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    return Scaffold(
      appBar: AppBar(
        leading: detail == null
            ? null
            : IconButton(
                tooltip: _copy(
                  'Back to order history',
                  'العودة إلى سجل الطلبات',
                ),
                onPressed: () => setState(() {
                  _detail = null;
                  _message = null;
                  _reorderResult = null;
                }),
                icon: const Icon(Icons.arrow_back),
              ),
        title: Text(
          detail == null
              ? _copy('Order history', 'سجل الطلبات')
              : _copy(
                  'Order #${detail.summary.orderId}',
                  'الطلب #${detail.summary.orderId}',
                ),
        ),
        actions: [
          IconButton(
            key: const Key('customer-order-history-refresh'),
            tooltip: _copy('Refresh order history', 'تحديث سجل الطلبات'),
            onPressed: _loading || _working
                ? null
                : (detail == null ? _load : () => _openOrder(detail.summary)),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading && detail == null
          ? const Center(child: CircularProgressIndicator())
          : _failed && detail == null
          ? _loadFailure()
          : detail == null
          ? _history()
          : _orderDetail(detail),
    );
  }

  Widget _loadFailure() => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _copy('Could not load your order history.', 'تعذر تحميل سجل طلباتك.'),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _load,
          icon: const Icon(Icons.refresh),
          label: Text(_copy('Retry', 'إعادة المحاولة')),
        ),
      ],
    ),
  );

  Widget _history() {
    if (_orders.isEmpty) {
      return Center(
        child: Text(
          _copy('No previous orders yet.', 'لا توجد طلبات سابقة بعد.'),
        ),
      );
    }
    return ListView(
      key: const Key('customer-order-history-list'),
      padding: const EdgeInsets.all(16),
      children: [
        if (_message != null) _messageCard(_message!),
        for (final order in _orders)
          Card(
            child: ListTile(
              key: Key('customer-order-history-${order.orderId}'),
              title: Text(
                _copy('Order #${order.orderId}', 'الطلب #${order.orderId}'),
              ),
              subtitle: Text(
                '${_date(order.createdAtUtc)} · ${_status(order.status)} · ${order.itemCount} ${_copy('items', 'أصناف')}',
              ),
              trailing: Text(_money(order.amountMinor, order.currency)),
              onTap: _working ? null : () => _openOrder(order),
            ),
          ),
      ],
    );
  }

  Widget _orderDetail(CustomerOrderDetail detail) => ListView(
    key: const Key('customer-order-detail'),
    padding: const EdgeInsets.all(16),
    children: [
      Card(
        child: ListTile(
          title: Text(
            _copy(
              'Order #${detail.summary.orderId}',
              'الطلب #${detail.summary.orderId}',
            ),
          ),
          subtitle: Text(
            '${_date(detail.summary.createdAtUtc)}\n${_status(detail.summary.status)} · ${detail.paymentStatus}',
          ),
          isThreeLine: true,
          trailing: Text(
            _money(detail.summary.amountMinor, detail.summary.currency),
          ),
        ),
      ),
      if (widget.executionService != null) ...[
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const Key('customer-order-execution-open'),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => CustomerOrderExecutionScreen(
                orderId: detail.summary.orderId,
                service: widget.executionService!,
                purchaseChangeApprovalService:
                    widget.purchaseChangeApprovalService,
              ),
            ),
          ),
          icon: const Icon(Icons.timeline),
          label: Text(_copy('View execution status', 'عرض حالة التنفيذ')),
        ),
      ],
      const SizedBox(height: 8),
      Text(
        _copy('Items in original order', 'أصناف الطلب الأصلي'),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      for (final item in detail.items)
        Card(
          child: ListTile(
            title: Text(
              item.name(Localizations.localeOf(context).languageCode),
            ),
            subtitle: Text(
              '${_copy('Quantity', 'الكمية')}: ${item.quantity} · '
              '${_copy('Original subtotal', 'المجموع الأصلي')}: '
              '${_money(item.lineSubtotalMinor, item.currency)}'
              '${item.isCustom ? '\n${_copy('Custom item', 'صنف مخصص')}' : ''}',
            ),
            trailing: Text(_money(item.lineSubtotalMinor, item.currency)),
          ),
        ),
      const SizedBox(height: 12),
      FilledButton.icon(
        key: const Key('customer-order-reorder'),
        onPressed: _working ? null : () => _reorder(detail),
        icon: _working
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.replay),
        label: Text(_copy('Prepare draft cart', 'تجهيز سلة مسودة')),
      ),
      if (_message != null) ...[
        const SizedBox(height: 12),
        _messageCard(_message!),
      ],
      if (_reorderResult != null) ...[
        const SizedBox(height: 12),
        _reorderSummary(_reorderResult!),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const Key('customer-order-view-draft-cart'),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => CustomerCartScreen(service: widget.cartService),
            ),
          ),
          icon: const Icon(Icons.shopping_cart_outlined),
          label: Text(_copy('Review draft cart', 'مراجعة سلة المسودة')),
        ),
      ],
    ],
  );

  Widget _reorderSummary(CustomerOrderReorderResult result) {
    final changed = result.lines
        .where((line) => line.status == 'price_changed')
        .length;
    final unavailable = result.lines
        .where((line) => line.status == 'unavailable')
        .length;
    final customNeedsPrice = result.lines
        .where((line) => line.status == 'needs_pricing')
        .length;
    return Card(
      key: const Key('customer-order-reorder-result'),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _copy('Draft cart result', 'نتيجة سلة المسودة'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            if (changed > 0)
              Text(
                _copy(
                  '$changed item(s) now have a different price.',
                  'تغير سعر $changed صنف/أصناف.',
                ),
              ),
            if (unavailable > 0)
              Text(
                _copy(
                  '$unavailable item(s) are unavailable and were skipped.',
                  'تعذر توفر $unavailable صنف/أصناف وتم تجاوزها.',
                ),
              ),
            if (customNeedsPrice > 0)
              Text(
                _copy(
                  '$customNeedsPrice custom item(s) need fresh pricing.',
                  '$customNeedsPrice صنف/أصناف مخصصة تحتاج سعراً جديداً.',
                ),
              ),
            if (changed == 0 && unavailable == 0 && customNeedsPrice == 0)
              Text(
                _copy(
                  'All available items were added with current prices.',
                  'أُضيفت الأصناف المتاحة بالأسعار الحالية.',
                ),
              ),
            Text(
              _copy(
                'The previous order was not changed or confirmed.',
                'لم يتغير الطلب السابق ولم يتم تأكيد أي طلب.',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _messageCard(String message) => Card(
    child: Padding(padding: const EdgeInsets.all(12), child: Text(message)),
  );

  String _status(String status) => switch (status) {
    'confirmed' => _copy('Confirmed', 'مؤكد'),
    'pending' => _copy('Pending', 'قيد الانتظار'),
    _ => status.replaceAll('_', ' '),
  };

  String _date(DateTime value) =>
      DateFormat.yMMMd(Localizations.localeOf(context).languageCode)
          .add_Hm()
          .format(value.toLocal());

  String _money(BigInt minor, String currency) => NumberFormat.currency(
    locale: Localizations.localeOf(context).toLanguageTag(),
    name: currency,
    decimalDigits: currency == 'LBP' ? 0 : 2,
  ).format(minor.toDouble() / (currency == 'LBP' ? 1 : 100));
}
