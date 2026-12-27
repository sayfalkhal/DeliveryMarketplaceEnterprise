import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/features/checkout_settings/checkout_pricing_requests_service.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/feature_copy.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

final class CheckoutPricingRequestsScreen extends StatefulWidget {
  const CheckoutPricingRequestsScreen({
    super.key,
    required this.service,
    this.canViewQueue = false,
    this.canEditPrices = false,
  });

  final CheckoutPricingRequestsService service;
  final bool canViewQueue;
  final bool canEditPrices;

  @override
  State<CheckoutPricingRequestsScreen> createState() =>
      _CheckoutPricingRequestsScreenState();
}

final class _CheckoutPricingRequestsScreenState
    extends State<CheckoutPricingRequestsScreen> {
  List<CheckoutPricingQueueRequest> _requests = const [];
  final Map<String, TextEditingController> _prices = {};
  final Map<String, String?> _currencies = {};
  bool _loading = false;
  String? _message;
  String? _error;
  String? _savingKey;

  @override
  void initState() {
    super.initState();
    if (widget.canViewQueue) _load();
  }

  @override
  void dispose() {
    for (final controller in _prices.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _message = null;
    });
    try {
      final requests = await widget.service.listPending();
      if (!mounted) return;
      setState(() {
        _requests = requests;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = featureCopy(
          context,
          'The pricing request queue could not be loaded.',
          'تعذر تحميل قائمة طلبات التسعير.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.canViewQueue) {
      return Scaffold(
        appBar: AppBar(
          title: Text(
            featureCopy(
              context,
              'Custom item pricing requests',
              'طلبات تسعير الأصناف المخصصة',
            ),
          ),
        ),
        body: Center(
          child: Text(
            featureCopy(
              context,
              'You do not have permission to view this queue.',
              'ليس لديك صلاحية عرض هذه القائمة.',
            ),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(
          featureCopy(
            context,
            'Custom item pricing requests',
            'طلبات تسعير الأصناف المخصصة',
          ),
        ),
        actions: [
          IconButton(
            key: const Key('checkout-pricing-queue-refresh'),
            tooltip: featureCopy(context, 'Refresh', 'تحديث'),
            onPressed: _loading || _savingKey != null ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_message != null)
                  Text(
                    _message!,
                    key: const Key('checkout-pricing-queue-message'),
                  ),
                if (_error != null)
                  Text(_error!, key: const Key('checkout-pricing-queue-error')),
                if (_requests.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      featureCopy(
                        context,
                        'There are no pending pricing requests.',
                        'لا توجد طلبات تسعير معلّقة.',
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                for (final request in _requests) _requestCard(request),
              ],
            ),
    );
  }

  Widget _requestCard(CheckoutPricingQueueRequest request) => Card(
    key: Key('checkout-pricing-request-${request.requestId}'),
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            featureCopy(
              context,
              'Request #${request.requestId}',
              'طلب رقم ${request.requestId}',
            ),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            featureCopy(
              context,
              'Status: ${request.status} · cart ${request.customerCartVersion} · address ${request.customerAddressId} · ${request.reportCurrency} · revision ${request.revision}',
              'الحالة: ${request.status} · السلة ${request.customerCartVersion} · العنوان ${request.customerAddressId} · ${request.reportCurrency} · الإصدار ${request.revision}',
            ),
          ),
          for (final line in request.customLines) _lineEditor(request, line),
        ],
      ),
    ),
  );

  Widget _lineEditor(
    CheckoutPricingQueueRequest request,
    CheckoutPricingQueueLine line,
  ) {
    final key = '${request.requestId}:${line.customLineId}';
    final isPriced = line.pricingStatus == 'priced';
    final controller = _prices.putIfAbsent(key, () => TextEditingController());
    return Card(
      key: Key('checkout-pricing-line-$key'),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              featureCopy(
                context,
                'Custom item ${line.customLineId}',
                'الصنف المخصص ${line.customLineId}',
              ),
            ),
            if (isPriced)
              Text(
                featureCopy(
                  context,
                  'Trusted price: ${line.unitPriceMinor} ${line.currency} · price revision ${line.priceRevision}',
                  'السعر الموثوق: ${line.unitPriceMinor} ${line.currency} · إصدار السعر ${line.priceRevision}',
                ),
              )
            else if (!widget.canEditPrices)
              Text(
                featureCopy(
                  context,
                  'Awaiting an authorized price.',
                  'بانتظار سعر من موظف مخوّل.',
                ),
              )
            else ...[
              TextField(
                key: Key('checkout-pricing-amount-$key'),
                controller: controller,
                keyboardType: TextInputType.number,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  labelText: featureCopy(
                    context,
                    'Positive unit price in minor units',
                    'سعر وحدة موجب بأصغر وحدة للعملة',
                  ),
                ),
              ),
              DropdownButtonFormField<String>(
                key: Key('checkout-pricing-currency-$key'),
                initialValue: _currencies[key],
                decoration: InputDecoration(
                  labelText: featureCopy(context, 'Currency', 'العملة'),
                ),
                items: const [
                  DropdownMenuItem(value: 'USD', child: Text('USD')),
                  DropdownMenuItem(value: 'LBP', child: Text('LBP')),
                ],
                onChanged: _savingKey != null
                    ? null
                    : (value) => setState(() => _currencies[key] = value),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.tonal(
                  key: Key('checkout-pricing-save-$key'),
                  onPressed: _savingKey != null
                      ? null
                      : () => _savePrice(request, line, controller),
                  child: Text(
                    _savingKey == key
                        ? featureCopy(context, 'Saving…', 'جارٍ الحفظ…')
                        : featureCopy(
                            context,
                            'Save audited price',
                            'حفظ السعر المدقق',
                          ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _savePrice(
    CheckoutPricingQueueRequest request,
    CheckoutPricingQueueLine line,
    TextEditingController controller,
  ) async {
    final key = '${request.requestId}:${line.customLineId}';
    final amount = controller.text.trim();
    final currency = _currencies[key];
    if (!RegExp(r'^[1-9][0-9]*$').hasMatch(amount) || currency == null) {
      setState(() {
        _error = featureCopy(
          context,
          'Enter a positive price and choose its currency.',
          'أدخل سعراً موجباً واختر عملته.',
        );
      });
      return;
    }
    setState(() {
      _savingKey = key;
      _error = null;
      _message = null;
    });
    try {
      final updated = await widget.service.setCustomItemPrice(
        requestId: request.requestId,
        customLineId: line.customLineId,
        expectedRevision: request.revision,
        unitPriceMinor: amount,
        currency: currency,
      );
      if (!mounted) return;
      setState(() {
        _savingKey = null;
        if (updated.status == 'pending_pricing') {
          _requests = [
            for (final current in _requests)
              if (current.requestId == updated.requestId) updated else current,
          ];
        } else {
          _requests = _requests
              .where((current) => current.requestId != updated.requestId)
              .toList(growable: false);
        }
        _message = featureCopy(
          context,
          'The price was saved by the server. The customer must request and approve a new quote.',
          'حفظ الخادم السعر. يجب على الزبون طلب تسعير جديد والموافقة عليه.',
        );
      });
    } on ApiClientException catch (error) {
      if (!mounted) return;
      setState(() {
        _savingKey = null;
        _error = switch (error.code) {
          'pricing_request_revision_conflict' => featureCopy(
            context,
            'This request changed elsewhere. Refresh the queue before editing.',
            'تغيّر الطلب من مكان آخر. حدّث القائمة قبل التعديل.',
          ),
          'forbidden' => featureCopy(
            context,
            'You do not have scope to price this request.',
            'ليس لديك صلاحية تسعير هذا الطلب.',
          ),
          _ => featureCopy(
            context,
            'The server rejected this price. Check the queue and try again.',
            'رفض الخادم هذا السعر. راجع القائمة وحاول مجدداً.',
          ),
        };
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _savingKey = null;
        _error = featureCopy(
          context,
          'The price was not confirmed by the server.',
          'لم يؤكد الخادم حفظ السعر.',
        );
      });
    }
  }
}
