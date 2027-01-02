// ignore_for_file: deprecated_member_use

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_catalog_service.dart';
import 'package:delivery_marketplace_client/features/purchase_change_approval/purchase_change_approval_screen.dart';
import 'package:delivery_marketplace_client/features/purchase_change_approval/purchase_change_approval_service.dart';

import 'delivery_purchase_checklist_service.dart';

/// Purchase recording for the order unit selected by the trusted delivery
/// assignment flow. The API authenticates and scopes every read and write.
final class DeliveryPurchaseChecklistScreen extends StatefulWidget {
  const DeliveryPurchaseChecklistScreen({
    super.key,
    required this.service,
    required this.orderId,
    required this.deliveryUnitId,
    this.purchaseChangeService,
    this.catalogService,
  });

  final DeliveryPurchaseChecklistService service;
  final int orderId;
  final int deliveryUnitId;
  final PurchaseChangeApprovalService? purchaseChangeService;
  final CustomerCatalogService? catalogService;

  @override
  State<DeliveryPurchaseChecklistScreen> createState() =>
      _DeliveryPurchaseChecklistScreenState();
}

final class _DeliveryPurchaseChecklistScreenState
    extends State<DeliveryPurchaseChecklistScreen> {
  final _random = Random.secure();
  final Map<String, _ActualInput> _inputs = {};
  final Map<String, String> _idempotencyKeys = {};
  DeliveryPurchaseChecklist? _checklist;
  bool _loading = false;
  String? _message;
  bool _messageSuccess = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final input in _inputs.values) {
      input.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    return Scaffold(
      appBar: AppBar(
        title: Text(_copy(isArabic, 'Purchase checklist', 'قائمة المشتريات')),
        actions: [
          IconButton(
            tooltip: _copy(isArabic, 'Refresh', 'تحديث'),
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading && _checklist == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_message != null && _checklist != null) ...[
                  _Notice(
                    message: _message!,
                    success: _messageSuccess,
                    onDismiss: () => setState(() => _message = null),
                  ),
                  const SizedBox(height: 12),
                ],
                if (_checklist == null)
                  _Notice(
                    message: _copy(
                      isArabic,
                      'The assigned unit checklist could not be loaded. The API has not confirmed access to this unit.',
                      'تعذر تحميل قائمة الوحدة المسندة. الـAPI ما أكّد الوصول لهالوحدة.',
                    ),
                    success: false,
                  )
                else ...[
                  _scopeBanner(isArabic),
                  if (_checklist!.unitStatus == 'purchasing' &&
                      widget.purchaseChangeService != null) ...[
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      key: const Key('courier-purchase-change-proposals'),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => CourierPurchaseChangeProposalScreen(
                            service: widget.purchaseChangeService!,
                            checklistService: widget.service,
                            catalogService: widget.catalogService,
                            orderId: widget.orderId,
                            deliveryUnitId: widget.deliveryUnitId,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.fact_check_outlined),
                      label: Text(
                        _copy(
                          isArabic,
                          'Request customer approval for purchase changes',
                          'طلب موافقة الزبون على تغييرات الشراء',
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  for (final branch in _checklist!.branches) ...[
                    _branchCard(branch, isArabic),
                    const SizedBox(height: 12),
                  ],
                  if (_checklist!.unresolvedLines.isNotEmpty)
                    _unresolvedCard(isArabic),
                  if (_checklist!.branches.isEmpty &&
                      _checklist!.unresolvedLines.isEmpty)
                    _Notice(
                      message: _copy(
                        isArabic,
                        'This assigned unit has no checklist lines in its confirmed snapshot.',
                        'ما في أصناف بقائمة هالوحدة المسندة ضمن لقطة الطلب المؤكدة.',
                      ),
                      success: false,
                    ),
                ],
              ],
            ),
    );
  }

  Widget _scopeBanner(bool isArabic) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _copy(
              isArabic,
              'Order ${widget.orderId} · unit ${widget.deliveryUnitId}',
              'الطلب ${widget.orderId} · الوحدة ${widget.deliveryUnitId}',
            ),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            _copy(
              isArabic,
              'Only this unit is shown. Store, branch, and requested item details come from the confirmed order snapshot.',
              'المعروض هالوحدة بس. بيانات المتجر والفرع والأصناف المطلوبة مأخوذة من لقطة الطلب المؤكدة.',
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _copy(
              isArabic,
              'Recording actuals does not mark an item purchased or close accounts.',
              'تسجيل الكميات والأسعار الفعلية ما بيعني إنّ الصنف انشرى أو إنّ الحسابات تسكّرت.',
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_loading) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(),
          ],
        ],
      ),
    ),
  );

  Widget _branchCard(DeliveryPurchaseChecklistBranch branch, bool isArabic) {
    final storeName = isArabic ? branch.storeNameAr : branch.storeNameEn;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(storeName, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              _copy(
                isArabic,
                branch.branchAddress.isEmpty
                    ? 'Branch ${branch.branchId}'
                    : 'Branch ${branch.branchId} · ${branch.branchAddress}',
                branch.branchAddress.isEmpty
                    ? 'الفرع ${branch.branchId}'
                    : 'الفرع ${branch.branchId} · ${branch.branchAddress}',
              ),
            ),
            const SizedBox(height: 10),
            if (branch.visitedAtUtc == null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton.icon(
                  onPressed: _loading ? null : () => _markVisited(branch),
                  icon: const Icon(Icons.storefront_outlined),
                  label: Text(
                    _copy(isArabic, 'Record store visit', 'تسجيل زيارة المتجر'),
                  ),
                ),
              )
            else
              Text(
                _copy(
                  isArabic,
                  'Visit recorded · ${branch.visitedAtUtc!.toLocal()}',
                  'الزيارة مسجّلة · ${branch.visitedAtUtc!.toLocal()}',
                ),
              ),
            const Divider(height: 24),
            for (final line in branch.lines) ...[
              _lineCard(line, isArabic),
              const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }

  Widget _lineCard(DeliveryPurchaseChecklistLine line, bool isArabic) {
    final input = _inputs.putIfAbsent(line.lineKey, () => _ActualInput(line));
    final name = isArabic ? line.productNameAr : line.productNameEn;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(name, style: Theme.of(context).textTheme.titleSmall),
          Text(
            _copy(
              isArabic,
              'Requested ${line.requestedQuantity} · assigned to unit ${line.allocatedQuantity}',
              'المطلوب ${line.requestedQuantity} · المخصّص للوحدة ${line.allocatedQuantity}',
            ),
          ),
          if (line.customerNote.trim().isNotEmpty)
            Text(
              _copy(
                isArabic,
                'Customer note: ${line.customerNote}',
                'ملاحظة الزبون: ${line.customerNote}',
              ),
            ),
          const SizedBox(height: 4),
          Text(
            _copy(
              isArabic,
              'Confirmed source prices: ${_prices(line)}',
              'الأسعار المؤكدة بالأصل: ${_prices(line)}',
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (line.actual != null) ...[
            const SizedBox(height: 4),
            Text(
              line.actual!.quantity == 0
                  ? _copy(
                      isArabic,
                      'Last actual: unavailable (0 quantity)',
                      'آخر تسجيل فعلي: غير متوفر (كمية 0)',
                    )
                  : _copy(
                      isArabic,
                      'Last actual: ${line.actual!.quantity} × ${line.actual!.unitPriceMinor} minor ${line.actual!.currency}',
                      'آخر تسجيل فعلي: ${line.actual!.quantity} × ${line.actual!.unitPriceMinor} وحدة صغرى ${line.actual!.currency}',
                    ),
            ),
            if (line.requiresCustomerApproval)
              Text(
                _copy(
                  isArabic,
                  'Customer approval is required before purchase. Nothing is marked purchased.',
                  'موافقة الزبون مطلوبة قبل الشراء. ما تم تسجيل الصنف كمشترى.',
                ),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
          const SizedBox(height: 8),
          TextField(
            key: ValueKey('actual-quantity-${line.lineKey}'),
            controller: input.quantity,
            enabled: !_loading,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: _copy(
                isArabic,
                'Actual quantity (whole units)',
                'الكمية الفعلية (وحدات كاملة)',
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: ValueKey('actual-price-${line.lineKey}'),
                  controller: input.priceMinor,
                  enabled: !_loading && input.quantity.text.trim() != '0',
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: _copy(
                      isArabic,
                      'Unit price in minor units',
                      'سعر الوحدة بالوحدات الصغرى',
                    ),
                    helperText: _copy(
                      isArabic,
                      'USD = cents; LBP = whole LBP.',
                      'USD = سنت؛ LBP = ليرة كاملة.',
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              DropdownButton<String>(
                key: ValueKey('actual-currency-${line.lineKey}'),
                value: input.currency,
                onChanged: _loading || input.quantity.text.trim() == '0'
                    ? null
                    : (value) =>
                          setState(() => input.currency = value ?? 'USD'),
                items: const [
                  DropdownMenuItem(value: 'USD', child: Text('USD')),
                  DropdownMenuItem(value: 'LBP', child: Text('LBP')),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton(
              onPressed: _loading ? null : () => _saveActual(line, input),
              child: Text(_copy(isArabic, 'Save actuals', 'حفظ الفعلي')),
            ),
          ),
        ],
      ),
    );
  }

  Widget _unresolvedCard(bool isArabic) => Card(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _copy(
              isArabic,
              'Items needing customer approval or confirmed details',
              'أصناف بحاجة لموافقة الزبون أو تفاصيل مؤكدة',
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _copy(
              isArabic,
              'These custom requests do not have a confirmed store branch and source price. They cannot be recorded as purchases here.',
              'هالطلبات الخاصة ما إلها فرع وسعر مصدر مؤكدين. ما فينا نسجّلها كمشتريات هون.',
            ),
          ),
          for (final line in _checklist!.unresolvedLines)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                line.description?.trim().isNotEmpty == true
                    ? line.description!
                    : line.sourceStoreName,
              ),
              subtitle: Text(
                _copy(
                  isArabic,
                  '${line.sourceStoreName} · allocated ${line.allocatedQuantity}',
                  '${line.sourceStoreName} · المخصّص ${line.allocatedQuantity}',
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Future<void> _markVisited(DeliveryPurchaseChecklistBranch branch) async {
    final checklist = _checklist!;
    final fingerprint =
        'visit:${branch.storeId}:${branch.branchId}:${checklist.orderVersion}:${checklist.unitVersion}';
    final key = _keyFor(fingerprint);
    await _perform(() async {
      await widget.service.markVisited(
        orderId: checklist.orderId,
        deliveryUnitId: checklist.deliveryUnitId,
        storeId: branch.storeId,
        branchId: branch.branchId,
        expectedOrderVersion: checklist.orderVersion,
        expectedUnitVersion: checklist.unitVersion,
        idempotencyKey: key,
      );
      _idempotencyKeys.remove(fingerprint);
      _setMessage(
        true,
        _copy(
          Localizations.localeOf(context).languageCode == 'ar',
          'Visit recorded.',
          'تم تسجيل الزيارة.',
        ),
      );
    });
  }

  Future<void> _saveActual(
    DeliveryPurchaseChecklistLine line,
    _ActualInput input,
  ) async {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final checklist = _checklist!;
    final quantity = int.tryParse(input.quantity.text.trim());
    final priceText = input.priceMinor.text.trim();
    if (quantity == null ||
        quantity < 0 ||
        (quantity == 0 && priceText.isNotEmpty) ||
        (quantity > 0 && !RegExp(r'^(0|[1-9][0-9]*)$').hasMatch(priceText))) {
      _setMessage(
        false,
        _copy(
          isArabic,
          'Enter a whole nonnegative quantity; enter a minor-unit price when quantity is above zero.',
          'أدخل كمية كاملة غير سالبة؛ أدخل السعر بالوحدات الصغرى إذا الكمية أكبر من صفر.',
        ),
      );
      return;
    }
    final currency = quantity == 0 ? null : input.currency;
    final priceMinor = quantity == 0 ? null : priceText;
    final expectedRevision = line.actual?.revision ?? 0;
    final fingerprint =
        'actual:${line.lineKey}:$quantity:$priceMinor:$currency:${checklist.orderVersion}:${checklist.unitVersion}:$expectedRevision';
    final key = _keyFor(fingerprint);
    await _perform(() async {
      final result = await widget.service.recordActual(
        orderId: checklist.orderId,
        deliveryUnitId: checklist.deliveryUnitId,
        lineKey: line.lineKey,
        expectedOrderVersion: checklist.orderVersion,
        expectedUnitVersion: checklist.unitVersion,
        expectedActualRevision: expectedRevision,
        actualQuantity: quantity,
        actualUnitPriceMinor: priceMinor,
        currency: currency,
        idempotencyKey: key,
      );
      _idempotencyKeys.remove(fingerprint);
      _setMessage(
        true,
        result.requiresCustomerApproval
            ? _copy(
                isArabic,
                'Actuals saved. Customer approval is required before purchase; nothing is marked purchased.',
                'تم حفظ الفعلي. موافقة الزبون مطلوبة قبل الشراء؛ ما تم تسجيل الصنف كمشترى.',
              )
            : _copy(
                isArabic,
                'Actuals saved. No purchase or accounting close was performed.',
                'تم حفظ الفعلي. ما تم تنفيذ شراء أو إقفال حسابات.',
              ),
      );
    });
  }

  Future<void> _perform(Future<void> Function() operation) async {
    setState(() => _loading = true);
    try {
      await operation();
      await _load(keepMessage: true);
    } catch (_) {
      _setMessage(
        false,
        _copy(
          Localizations.localeOf(context).languageCode == 'ar',
          'The API did not accept this change. Refresh and review the assigned unit before retrying.',
          'الـAPI ما قبل التعديل. حدّث القائمة وراجع الوحدة المسندة قبل إعادة المحاولة.',
        ),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _load({bool keepMessage = false}) async {
    if (mounted) setState(() => _loading = true);
    try {
      final checklist = await widget.service.load(
        orderId: widget.orderId,
        deliveryUnitId: widget.deliveryUnitId,
      );
      if (!mounted) return;
      setState(() {
        _checklist = checklist;
        for (final key in _inputs.keys.toList()) {
          _inputs.remove(key)?.dispose();
        }
        for (final branch in checklist.branches) {
          for (final line in branch.lines) {
            _inputs[line.lineKey] = _ActualInput(line);
          }
        }
        if (!keepMessage) _message = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _checklist = null;
          _message = _copy(
            Localizations.localeOf(context).languageCode == 'ar',
            'Checklist unavailable for this authenticated session.',
            'قائمة المشتريات مش متاحة لهالجلسة الموثّقة.',
          );
          _messageSuccess = false;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _keyFor(String fingerprint) => _idempotencyKeys.putIfAbsent(
    fingerprint,
    () => List.generate(
      24,
      (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join(),
  );

  void _setMessage(bool success, String value) {
    if (!mounted) return;
    setState(() {
      _messageSuccess = success;
      _message = value;
    });
  }

  static String _prices(DeliveryPurchaseChecklistLine line) => line
      .originalPrices
      .map(
        (price) =>
            '${price.currency} ${price.originalUnitPriceMinor} → ${price.effectiveUnitPriceMinor} minor',
      )
      .join(' · ');

  static String _copy(bool isArabic, String en, String ar) =>
      isArabic ? ar : en;
}

final class _ActualInput {
  _ActualInput(DeliveryPurchaseChecklistLine line)
    : quantity = TextEditingController(
        text: line.actual?.quantity.toString() ?? '',
      ),
      priceMinor = TextEditingController(
        text: line.actual?.unitPriceMinor ?? '',
      ),
      currency = line.actual?.currency ?? line.originalPrices.first.currency;

  final TextEditingController quantity;
  final TextEditingController priceMinor;
  String currency;

  void dispose() {
    quantity.dispose();
    priceMinor.dispose();
  }
}

final class _Notice extends StatelessWidget {
  const _Notice({required this.message, required this.success, this.onDismiss});

  final String message;
  final bool success;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) => MaterialBanner(
    content: Text(message),
    leading: Icon(success ? Icons.check_circle_outline : Icons.info_outline),
    actions: [
      TextButton(onPressed: onDismiss ?? () {}, child: const Text('OK')),
    ],
  );
}
