import 'package:delivery_marketplace_client/features/promotions_admin/feature_copy.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/promotion_coupons_service.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

final class PromotionCouponsScreen extends StatefulWidget {
  const PromotionCouponsScreen({
    super.key,
    required this.service,
    required this.canView,
    required this.canCreate,
    required this.canEdit,
  });
  final PromotionCouponsService service;
  final bool canView, canCreate, canEdit;
  @override
  State<PromotionCouponsScreen> createState() => _PromotionCouponsScreenState();
}

final class _PromotionCouponsScreenState extends State<PromotionCouponsScreen> {
  final _version = TextEditingController(),
      _code = TextEditingController(),
      _start = TextEditingController(),
      _end = TextEditingController(),
      _max = TextEditingController(),
      _previewCode = TextEditingController();
  List<Map<String, dynamic>> _coupons = const [], _uses = const [];
  Map<String, dynamic>? _previewResult;
  bool _enabled = false, _loading = true, _busy = false;
  String? _error, _message;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_version, _code, _start, _end, _max, _previewCode]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    if (!widget.canView) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.service.list();
      if (mounted)
        setState(() {
          _coupons = rows;
          _loading = false;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = featureCopy(
            context,
            'Could not load coupons.',
            'تعذر تحميل القسائم.',
          );
        });
    }
  }

  Future<void> _create() async {
    final id = int.tryParse(_version.text),
        start = DateTime.tryParse(_start.text),
        endText = _end.text.trim(),
        maxText = _max.text.trim();
    final end = endText.isEmpty ? null : DateTime.tryParse(endText);
    final max = maxText.isEmpty ? null : int.tryParse(maxText);
    if (id == null ||
        id <= 0 ||
        _code.text.trim().isEmpty ||
        start == null ||
        !start.isUtc ||
        (endText.isNotEmpty && (end == null || !end.isUtc)) ||
        (maxText.isNotEmpty && (max == null || max <= 0))) {
      setState(
        () => _error = featureCopy(
          context,
          'Enter a positive promotion version, code, valid UTC window, and optional positive cap.',
          'أدخل إصدار عرض موجباً ورمزاً وفترة UTC صحيحة وحداً موجباً اختيارياً.',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.create({
        'promotionVersionId': id,
        'code': _code.text,
        'enabled': _enabled,
        'startsAtUtc': start.toIso8601String(),
        'endsAtUtc': end?.toIso8601String(),
        'maximumUses': max,
      });
      _message = featureCopy(context, 'Coupon created.', 'تم إنشاء القسيمة.');
      await _load();
    } catch (_) {
      if (mounted)
        setState(
          () => _error = featureCopy(
            context,
            'Coupon could not be created.',
            'تعذر إنشاء القسيمة.',
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggle(Map<String, dynamic> row, bool enabled) async {
    final id = row['couponId'];
    if (id is! int) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.setEnabled(id, enabled);
      await _load();
    } catch (_) {
      if (mounted)
        setState(
          () => _error = featureCopy(
            context,
            'Coupon status update failed.',
            'تعذر تحديث حالة القسيمة.',
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runPreview() async {
    if (_previewCode.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
      _previewResult = null;
    });
    try {
      final result = await widget.service.preview(
        _previewCode.text,
        DateTime.now().toUtc(),
      );
      if (mounted) setState(() => _previewResult = result);
    } catch (_) {
      if (mounted)
        setState(
          () => _error = featureCopy(
            context,
            'Preview unavailable.',
            'المعاينة غير متاحة.',
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadUses(int id) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final rows = await widget.service.uses(id);
      if (mounted) setState(() => _uses = rows);
    } catch (_) {
      if (mounted)
        setState(
          () => _error = featureCopy(
            context,
            'Usage history unavailable.',
            'سجل الاستخدام غير متاح.',
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading)
      return const Center(
        child: CircularProgressIndicator(key: Key('promotion-coupons-loading')),
      );
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        key: const Key('promotion-coupons-list'),
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null)
            Text(
              _error!,
              key: const Key('promotion-coupons-error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (_message != null)
            Text(_message!, key: const Key('promotion-coupons-message')),
          if (widget.canCreate)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      featureCopy(
                        context,
                        'Create coupon terms',
                        'إنشاء شروط قسيمة',
                      ),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    TextField(
                      key: const Key('coupon-promotion-version'),
                      controller: _version,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: featureCopy(
                          context,
                          'Approved promotion version ID',
                          'معرّف إصدار العرض المعتمد',
                        ),
                      ),
                    ),
                    TextField(
                      key: const Key('coupon-code'),
                      controller: _code,
                      decoration: InputDecoration(
                        labelText: featureCopy(context, 'Code', 'الرمز'),
                      ),
                    ),
                    TextField(
                      key: const Key('coupon-starts-at'),
                      controller: _start,
                      decoration: InputDecoration(
                        labelText: featureCopy(
                          context,
                          'Starts at UTC (ISO 8601)',
                          'يبدأ UTC (ISO 8601)',
                        ),
                      ),
                    ),
                    TextField(
                      key: const Key('coupon-ends-at'),
                      controller: _end,
                      decoration: InputDecoration(
                        labelText: featureCopy(
                          context,
                          'Ends at UTC (optional)',
                          'ينتهي UTC (اختياري)',
                        ),
                      ),
                    ),
                    TextField(
                      key: const Key('coupon-maximum-uses'),
                      controller: _max,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: featureCopy(
                          context,
                          'Maximum uses (optional)',
                          'الحد الأقصى للاستخدام (اختياري)',
                        ),
                      ),
                    ),
                    SwitchListTile(
                      key: const Key('coupon-enabled'),
                      title: Text(featureCopy(context, 'Enabled', 'مفعلة')),
                      value: _enabled,
                      onChanged: (v) => setState(() => _enabled = v),
                    ),
                    FilledButton(
                      key: const Key('promotion-coupon-create'),
                      onPressed: _busy ? null : _create,
                      child: Text(featureCopy(context, 'Create', 'إنشاء')),
                    ),
                  ],
                ),
              ),
            ),
          if (widget.canView)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Text(
                      featureCopy(
                        context,
                        'Administrative validity preview',
                        'معاينة الصلاحية الإدارية',
                      ),
                    ),
                    TextField(
                      key: const Key('coupon-preview-code'),
                      controller: _previewCode,
                      decoration: InputDecoration(
                        labelText: featureCopy(
                          context,
                          'Coupon code',
                          'رمز القسيمة',
                        ),
                      ),
                    ),
                    OutlinedButton(
                      key: const Key('promotion-coupon-preview'),
                      onPressed: _busy ? null : _runPreview,
                      child: Text(
                        featureCopy(context, 'Preview now', 'معاينة الآن'),
                      ),
                    ),
                    if (_previewResult != null)
                      Text(
                        '${_previewResult!['status']} · ${featureCopy(context, 'used', 'مستخدم')}: ${_previewResult!['usedCount']} · ${featureCopy(context, 'remaining', 'متبقٍ')}: ${_previewResult!['remainingUses']}',
                        key: const Key('coupon-preview-result'),
                      ),
                  ],
                ),
              ),
            ),
          if (widget.canView && _coupons.isEmpty)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                featureCopy(context, 'No coupons.', 'لا توجد قسائم.'),
                key: const Key('promotion-coupons-empty'),
              ),
            ),
          if (widget.canView)
            for (final row in _coupons) _couponCard(row),
          if (_uses.isNotEmpty) ...[
            Text(
              featureCopy(context, 'Usage history', 'سجل الاستخدام'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final use in _uses)
              Card(
                child: ListTile(
                  title: Text(
                    '${use['operationReference']} · ${use['status']}',
                  ),
                  subtitle: Text(
                    '${use['discountByCurrency']} · ${use['reservedAtUtc'] ?? ''}',
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _couponCard(Map<String, dynamic> row) {
    final id = row['couponId'];
    return Card(
      key: Key('promotion-coupon-$id'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${row['code']} · #$id',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              '${featureCopy(context, 'Promotion version', 'إصدار العرض')}: ${row['promotionVersionId']}',
            ),
            Text(
              '${featureCopy(context, 'Window', 'الفترة')}: ${row['startsAtUtc']} — ${row['endsAtUtc'] ?? '∞'}',
            ),
            Text(
              '${featureCopy(context, 'Uses', 'الاستخدام')}: ${row['usedCount']}/${row['maximumUses'] ?? '∞'} · ${featureCopy(context, 'Reserved', 'محجوز')}: ${row['reservedCount']}',
            ),
            if (widget.canEdit && id is int)
              SwitchListTile(
                key: Key('coupon-enabled-$id'),
                title: Text(featureCopy(context, 'Enabled', 'مفعلة')),
                value: row['enabled'] == true,
                onChanged: _busy ? null : (v) => _toggle(row, v),
              ),
            if (id is int)
              TextButton(
                onPressed: _busy ? null : () => _loadUses(id),
                child: Text(
                  featureCopy(context, 'Usage history', 'سجل الاستخدام'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
