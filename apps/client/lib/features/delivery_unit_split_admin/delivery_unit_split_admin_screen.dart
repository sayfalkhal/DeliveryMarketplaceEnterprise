// ignore_for_file: deprecated_member_use

import 'dart:math';

import 'package:flutter/material.dart';

import '../promotions_admin/feature_copy.dart';
import 'delivery_unit_split_admin_service.dart';

final class DeliveryUnitSplitAdminScreen extends StatefulWidget {
  const DeliveryUnitSplitAdminScreen({
    super.key,
    required this.service,
    required this.canViewSettings,
    required this.canEditSettings,
    required this.canSplitOrders,
  });

  final DeliveryUnitSplitAdminService service;
  final bool canViewSettings;
  final bool canEditSettings;
  final bool canSplitOrders;

  @override
  State<DeliveryUnitSplitAdminScreen> createState() =>
      _DeliveryUnitSplitAdminScreenState();
}

final class _DeliveryUnitSplitAdminScreenState
    extends State<DeliveryUnitSplitAdminScreen> {
  final _orderIdController = TextEditingController();
  DeliveryUnitSplitSettings? _settings;
  DeliveryUnitSplitPreview? _preview;
  final List<Map<String, TextEditingController>> _groups = [];
  bool _settingEnabled = false;
  bool _loadingSettings = true;
  bool _loadingPreview = false;
  bool _savingSettings = false;
  bool _splitting = false;
  String? _message;
  String? _pendingIdempotencyKey;
  bool _messageSuccess = false;

  @override
  void initState() {
    super.initState();
    if (widget.canViewSettings) {
      _loadSettings();
    } else {
      _loadingSettings = false;
    }
  }

  @override
  void dispose() {
    _orderIdController.dispose();
    _disposeGroups();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    setState(() {
      _loadingSettings = true;
      _message = null;
    });
    try {
      final settings = await widget.service.readSettings();
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _settingEnabled = settings.enabled;
        _loadingSettings = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _settings = null;
        _settingEnabled = false;
        _loadingSettings = false;
        _setMessage(
          _copy(
            'Could not load split settings. Manual splitting is locked.',
            'تعذر تحميل إعدادات التقسيم. التقسيم اليدوي مقفل.',
          ),
        );
      });
    }
  }

  Future<void> _saveSettings() async {
    final current = _settings;
    if (current == null ||
        !widget.canEditSettings ||
        _savingSettings ||
        current.enabled == _settingEnabled) {
      return;
    }
    setState(() {
      _savingSettings = true;
      _message = null;
    });
    try {
      final saved = await widget.service.saveSettings(
        expectedRevision: current.revision,
        enabled: _settingEnabled,
      );
      if (!mounted) return;
      _clearPreview();
      setState(() {
        _settings = saved;
        _settingEnabled = saved.enabled;
        _savingSettings = false;
        _setMessage(
          _copy(
            'Versioned split setting saved.',
            'تم حفظ إعداد التقسيم بإصداره.',
          ),
          success: true,
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _savingSettings = false;
        _settingEnabled = _settings?.enabled ?? false;
        _setMessage(
          _copy(
            'Could not save split settings. Refresh and retry.',
            'تعذر حفظ إعدادات التقسيم. حدّث الإعدادات وأعد المحاولة.',
          ),
        );
      });
    }
  }

  Future<void> _loadPreview() async {
    if (!widget.canSplitOrders || _loadingPreview) return;
    final orderId = int.tryParse(_orderIdController.text.trim());
    if (orderId == null || orderId <= 0) {
      setState(
        () => _setMessage(
          _copy('Enter a valid order ID.', 'أدخل معرّف طلب صالحاً.'),
        ),
      );
      return;
    }
    setState(() {
      _loadingPreview = true;
      _message = null;
      _clearPreview();
    });
    try {
      final preview = await widget.service.readSplitPreview(orderId);
      if (!mounted) return;
      setState(() {
        _preview = preview;
        _loadingPreview = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingPreview = false;
        _setMessage(
          _copy(
            'Could not load this order for splitting. Check the order scope and try again.',
            'تعذر تحميل الطلب للتقسيم. تحقق من صلاحية نطاق الطلب ثم أعد المحاولة.',
          ),
        );
      });
    }
  }

  void _addGroup() {
    final preview = _preview;
    if (!_canEditPlan || preview == null) return;
    setState(() {
      _groups.add({
        for (final line in preview.lines) line.lineId: TextEditingController(),
      });
      _message = null;
    });
  }

  void _removeLastGroup() {
    if (_groups.isEmpty || _splitting) return;
    setState(() {
      final removed = _groups.removeLast();
      for (final controller in removed.values) {
        controller.dispose();
      }
      _message = null;
    });
  }

  bool get _canEditPlan {
    final settings = _settings;
    final preview = _preview;
    return widget.canSplitOrders &&
        preview != null &&
        preview.enabled &&
        (!widget.canViewSettings ||
            (settings != null &&
                settings.enabled &&
                preview.settingsRevision == settings.revision));
  }

  bool get _isPlanValid {
    final preview = _preview;
    if (!_canEditPlan || preview == null || _groups.length < 2) return false;
    final totals = <String, int>{
      for (final line in preview.lines) line.lineId: 0,
    };
    for (final group in _groups) {
      var nonempty = false;
      for (final line in preview.lines) {
        final raw = group[line.lineId]?.text.trim() ?? '';
        if (raw.isEmpty) continue;
        final quantity = int.tryParse(raw);
        if (quantity == null || quantity < 0) return false;
        if (quantity > 0) {
          nonempty = true;
          totals[line.lineId] = (totals[line.lineId] ?? 0) + quantity;
        }
      }
      if (!nonempty) return false;
    }
    return preview.lines.every((line) => totals[line.lineId] == line.quantity);
  }

  List<DeliveryUnitSplitGroup>? _buildGroups() {
    final preview = _preview;
    if (!_isPlanValid || preview == null) return null;
    return [
      for (final group in _groups)
        DeliveryUnitSplitGroup(
          lines: [
            for (final line in preview.lines)
              if ((int.tryParse(group[line.lineId]!.text.trim()) ?? 0) > 0)
                DeliveryUnitSplitAllocation(
                  lineId: line.lineId,
                  quantity: int.parse(group[line.lineId]!.text.trim()),
                ),
          ],
        ),
    ];
  }

  Future<void> _submitSplit() async {
    final preview = _preview;
    final groups = _buildGroups();
    if (preview == null || groups == null || _splitting) return;
    setState(() {
      _splitting = true;
      _message = null;
    });
    try {
      await widget.service.splitOrder(
        orderId: preview.orderId,
        expectedOrderVersion: preview.orderVersion,
        expectedSettingsRevision: preview.settingsRevision,
        sourceDeliveryUnitId: preview.sourceDeliveryUnitId,
        expectedSourceUnitVersion: preview.sourceUnitVersion,
        idempotencyKey: _pendingIdempotencyKey ??= _idempotencyKey(
          preview.orderId,
        ),
        groups: groups,
      );
      if (!mounted) return;
      setState(() {
        _splitting = false;
        _clearPreview();
        _setMessage(
          _copy(
            'The manual split was saved. Reload the order to review its units.',
            'تم حفظ التقسيم اليدوي. أعد تحميل الطلب لمراجعة وحداته.',
          ),
          success: true,
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _splitting = false;
        _setMessage(
          _copy(
            'The split was not saved. Refresh the order and settings before retrying.',
            'لم يُحفظ التقسيم. حدّث الطلب والإعدادات قبل إعادة المحاولة.',
          ),
        );
      });
    }
  }

  void _clearPreview() {
    _preview = null;
    _pendingIdempotencyKey = null;
    _disposeGroups();
  }

  void _disposeGroups() {
    for (final group in _groups) {
      for (final controller in group.values) {
        controller.dispose();
      }
    }
    _groups.clear();
  }

  void _setMessage(String message, {bool success = false}) {
    _message = message;
    _messageSuccess = success;
  }

  String _idempotencyKey(int orderId) =>
      'manual-split-$orderId-${DateTime.now().toUtc().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}';

  String _copy(String en, String ar) => featureCopy(context, en, ar);

  String _textFor(DeliveryUnitSplitLine line, {required bool store}) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    if (store) {
      return (isArabic ? line.storeNameAr : line.storeNameEn) ??
          _copy(
            'No store name in source order',
            'لا يوجد اسم متجر في الطلب الأصلي',
          );
    }
    return (isArabic ? line.itemNameAr : line.itemNameEn) ??
        _copy('Custom order line', 'بند مخصص في الطلب');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_copy('Manual order split', 'تقسيم الطلب يدوياً')),
    ),
    body: _loadingSettings
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _settingsCard(),
              const SizedBox(height: 12),
              _splitCard(),
              if (_message != null) ...[
                const SizedBox(height: 12),
                Card(
                  color: _messageSuccess
                      ? Theme.of(context).colorScheme.secondaryContainer
                      : Theme.of(context).colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(_message!),
                  ),
                ),
              ],
            ],
          ),
  );

  Widget _settingsCard() {
    final settings = _settings;
    final dirty = settings != null && settings.enabled != _settingEnabled;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _copy('Versioned split setting', 'إعداد التقسيم بإصدار'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (!widget.canViewSettings)
              Text(
                _copy(
                  'Setting details require separate settings view permission. Order splitting still uses the server preview setting.',
                  'تتطلب تفاصيل الإعداد إذن عرض منفصلاً. ويعتمد تقسيم الطلب على إعداد معاينة الخادم.',
                ),
              )
            else if (settings == null)
              Text(
                _copy(
                  'The setting is unavailable; splitting stays disabled.',
                  'الإعداد غير متاح؛ يبقى التقسيم معطلاً.',
                ),
              )
            else ...[
              SwitchListTile(
                key: const Key('delivery-unit-split-enabled'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  _copy('Allow manual splitting', 'السماح بالتقسيم اليدوي'),
                ),
                subtitle: Text(
                  _copy(
                    'Disabled by default. It does not split any order by itself.',
                    'معطل افتراضياً ولا يقسم أي طلب تلقائياً.',
                  ),
                ),
                value: _settingEnabled,
                onChanged: widget.canEditSettings && !_savingSettings
                    ? (value) => setState(() {
                        _settingEnabled = value;
                        _message = null;
                      })
                    : null,
              ),
              Text(
                _copy(
                  'Revision ${settings.revision}',
                  'الإصدار ${settings.revision}',
                ),
                key: const Key('delivery-unit-split-revision'),
              ),
              if (dirty && widget.canEditSettings)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: FilledButton.icon(
                    key: const Key('delivery-unit-split-save-settings'),
                    onPressed: _savingSettings ? null : _saveSettings,
                    icon: _savingSettings
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save),
                    label: Text(_copy('Save setting', 'حفظ الإعداد')),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _splitCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _copy('Manual split plan', 'خطة التقسيم اليدوي'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            _copy(
              'Choose the order and allocate each original quantity explicitly. Store labels are shown for reference only; no grouping is inferred.',
              'اختر الطلب ووزّع كل كمية أصلية صراحةً. أسماء المحلات للمرجعية فقط ولا يُستنتج التقسيم منها.',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('delivery-unit-split-order-id'),
            controller: _orderIdController,
            keyboardType: TextInputType.number,
            enabled: widget.canSplitOrders && !_loadingPreview,
            decoration: InputDecoration(
              labelText: _copy('Order ID', 'معرّف الطلب'),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('delivery-unit-split-load-preview'),
            onPressed: !widget.canSplitOrders || _loadingPreview
                ? null
                : _loadPreview,
            icon: _loadingPreview
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.search),
            label: Text(_copy('Load order', 'تحميل الطلب')),
          ),
          if (!widget.canSplitOrders)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _copy(
                  'Order-scoped split permission is required.',
                  'يلزم إذن تقسيم ضمن نطاق الطلب.',
                ),
              ),
            ),
          if (_preview != null) ...[
            const Divider(height: 24),
            _previewPanel(_preview!),
          ],
        ],
      ),
    ),
  );

  Widget _previewPanel(DeliveryUnitSplitPreview preview) {
    final canEdit = _canEditPlan;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _copy(
            'Order #${preview.orderId} · version ${preview.orderVersion}',
            'الطلب #${preview.orderId} · الإصدار ${preview.orderVersion}',
          ),
          key: const Key('delivery-unit-split-preview-order'),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        if (!preview.enabled || (widget.canViewSettings && !_settingEnabled))
          Text(
            _copy(
              'Manual splitting is disabled. Enable the versioned setting first.',
              'التقسيم اليدوي معطل. فعّل الإعداد بإصداره أولاً.',
            ),
            key: const Key('delivery-unit-split-disabled'),
          )
        else if (widget.canViewSettings &&
            _settings?.revision != preview.settingsRevision)
          Text(
            _copy(
              'Settings changed. Reload this order before splitting.',
              'تغيرت الإعدادات. أعد تحميل الطلب قبل التقسيم.',
            ),
            key: const Key('delivery-unit-split-stale-settings'),
          )
        else ...[
          for (final line in preview.lines)
            ListTile(
              key: Key('delivery-unit-split-line-${line.lineId}'),
              contentPadding: EdgeInsets.zero,
              title: Text(_textFor(line, store: false)),
              subtitle: Text(
                [
                  _textFor(line, store: true),
                  if (line.branchId != null)
                    '${_copy('Branch', 'الفرع')} #${line.branchId}',
                  '${_copy('Required quantity', 'الكمية المطلوبة')}: ${line.quantity}',
                ].join(' · '),
              ),
            ),
          if (canEdit) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('delivery-unit-split-add-group'),
              onPressed: _addGroup,
              icon: const Icon(Icons.add),
              label: Text(_copy('Add execution unit', 'إضافة وحدة تنفيذ')),
            ),
            for (var groupIndex = 0; groupIndex < _groups.length; groupIndex++)
              _groupPanel(preview, groupIndex),
            if (_groups.isNotEmpty)
              TextButton.icon(
                key: const Key('delivery-unit-split-remove-group'),
                onPressed: _splitting ? null : _removeLastGroup,
                icon: const Icon(Icons.remove_circle_outline),
                label: Text(_copy('Remove last unit', 'إزالة الوحدة الأخيرة')),
              ),
            FilledButton.icon(
              key: const Key('delivery-unit-split-submit'),
              onPressed: _isPlanValid && !_splitting ? _submitSplit : null,
              icon: _splitting
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.call_split),
              label: Text(_copy('Apply manual split', 'تطبيق التقسيم اليدوي')),
            ),
            if (_groups.length < 2)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _copy(
                    'Add at least two execution units and allocate all quantities exactly.',
                    'أضف وحدتي تنفيذ على الأقل ووزّع كل الكميات بدقة.',
                  ),
                ),
              ),
          ],
        ],
      ],
    );
  }

  Widget _groupPanel(DeliveryUnitSplitPreview preview, int groupIndex) => Card(
    key: Key('delivery-unit-split-group-${groupIndex + 1}'),
    margin: const EdgeInsets.only(top: 10),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _copy(
              'Execution unit ${groupIndex + 1}',
              'وحدة التنفيذ ${groupIndex + 1}',
            ),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          for (final line in preview.lines)
            TextField(
              key: Key(
                'delivery-unit-split-quantity-${groupIndex + 1}-${line.lineId}',
              ),
              controller: _groups[groupIndex][line.lineId],
              keyboardType: TextInputType.number,
              enabled: !_splitting,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText:
                    '${_textFor(line, store: false)} · ${_copy('quantity', 'الكمية')}',
                helperText: _copy(
                  'Required total across units: ${line.quantity}',
                  'المجموع المطلوب عبر الوحدات: ${line.quantity}',
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
