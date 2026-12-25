// ignore_for_file: deprecated_member_use
import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/features/checkout_settings/checkout_settings_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

final class CheckoutSettingsScreen extends StatefulWidget {
  const CheckoutSettingsScreen({
    super.key,
    required this.service,
    this.canViewSettings = false,
    this.canEditSettings = false,
  });

  final CheckoutSettingsService service;
  final bool canViewSettings;
  final bool canEditSettings;

  @override
  State<CheckoutSettingsScreen> createState() => _CheckoutSettingsScreenState();
}

final class _CheckoutSettingsScreenState extends State<CheckoutSettingsScreen> {
  final _minimumLead = TextEditingController();
  final _maximumDays = TextEditingController();
  CheckoutPolicySettings? _settings;
  final Set<String> _currencies = {};
  final List<_WindowDraft> _windows = [];
  bool _immediateEnabled = false;
  bool _scheduledEnabled = false;
  UnknownCustomItemPolicy _customPolicy =
      UnknownCustomItemPolicy.blockConfirmation;
  bool _loading = false;
  bool _saving = false;
  String? _message;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    if (widget.canViewSettings) _load();
  }

  @override
  void dispose() {
    _minimumLead.dispose();
    _maximumDays.dispose();
    for (final window in _windows) {
      window.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
      _message = null;
    });
    try {
      final settings = await widget.service.readSettings();
      if (!mounted) return;
      _apply(settings);
      setState(() {
        _settings = settings;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
        _message = AppLocalizations.of(context)!.checkoutSettingsLoadFailed;
      });
    }
  }

  void _apply(CheckoutPolicySettings settings) {
    _currencies
      ..clear()
      ..addAll(settings.cashOnDeliveryCurrencies);
    _immediateEnabled = settings.immediateEnabled;
    _scheduledEnabled = settings.scheduledEnabled;
    _customPolicy = settings.unknownCustomItemPolicy;
    _minimumLead.text = settings.minimumLeadMinutes?.toString() ?? '';
    _maximumDays.text = settings.maximumBookingDays?.toString() ?? '';
    for (final window in _windows) {
      window.dispose();
    }
    _windows
      ..clear()
      ..addAll(settings.windows.map(_WindowDraft.fromWindow));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (!widget.canViewSettings) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.checkoutSettingsTitle)),
        body: Center(child: Text(l10n.adminPermissionsLoadFailed)),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.checkoutSettingsTitle),
        actions: [
          IconButton(
            key: const Key('checkout-settings-refresh'),
            tooltip: l10n.adminRetry,
            onPressed: _loading || _saving ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadFailed
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_message ?? l10n.checkoutSettingsLoadFailed),
                  TextButton(onPressed: _load, child: Text(l10n.adminRetry)),
                ],
              ),
            )
          : _settings == null
          ? Center(child: Text(l10n.checkoutSettingsLoadFailed))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_message != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      _message!,
                      key: const Key('checkout-settings-message'),
                    ),
                  ),
                Text(
                  l10n.checkoutSettingsRevision(_settings!.revision),
                  key: const Key('checkout-settings-revision'),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      l10n.checkoutSettingsConfirmationUnavailable,
                      key: const Key(
                        'checkout-settings-confirmation-unavailable',
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                _paymentSection(l10n),
                const SizedBox(height: 12),
                _deliverySection(l10n),
                const SizedBox(height: 12),
                _customPriceSection(l10n),
                const SizedBox(height: 16),
                if (widget.canEditSettings)
                  FilledButton.icon(
                    key: const Key('checkout-settings-save'),
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save),
                    label: Text(l10n.checkoutSettingsSave),
                  ),
              ],
            ),
    );
  }

  Widget _paymentSection(AppLocalizations l10n) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.checkoutSettingsPayment, style: _sectionStyle),
          const SizedBox(height: 4),
          Text(l10n.checkoutSettingsPaymentHelp),
          for (final currency in const ['USD', 'LBP'])
            CheckboxListTile(
              key: Key('checkout-payment-$currency'),
              contentPadding: EdgeInsets.zero,
              title: Text(currency),
              value: _currencies.contains(currency),
              onChanged: !widget.canEditSettings
                  ? null
                  : (enabled) => setState(() {
                      if (enabled == true) {
                        _currencies.add(currency);
                      } else {
                        _currencies.remove(currency);
                      }
                    }),
            ),
        ],
      ),
    ),
  );

  Widget _deliverySection(AppLocalizations l10n) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.checkoutSettingsDelivery, style: _sectionStyle),
          const SizedBox(height: 4),
          Text(l10n.checkoutSettingsDeliveryHelp),
          SwitchListTile(
            key: const Key('checkout-immediate-enabled'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.checkoutSettingsImmediate),
            value: _immediateEnabled,
            onChanged: widget.canEditSettings
                ? (value) => setState(() => _immediateEnabled = value)
                : null,
          ),
          SwitchListTile(
            key: const Key('checkout-scheduled-enabled'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.checkoutSettingsScheduled),
            value: _scheduledEnabled,
            onChanged: widget.canEditSettings
                ? (value) => setState(() => _scheduledEnabled = value)
                : null,
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Chip(label: Text(l10n.checkoutSettingsTimezone)),
          ),
          if (_scheduledEnabled) ...[
            const SizedBox(height: 8),
            Text(l10n.checkoutSettingsWindows, style: _sectionStyle),
            Text(l10n.checkoutSettingsWindowHelp),
            for (var index = 0; index < _windows.length; index++)
              _windowRow(index, l10n),
            if (widget.canEditSettings)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const Key('checkout-window-add'),
                  onPressed: _addWindow,
                  icon: const Icon(Icons.add),
                  label: Text(l10n.checkoutSettingsAddWindow),
                ),
              ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('checkout-minimum-lead'),
              controller: _minimumLead,
              enabled: widget.canEditSettings,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: l10n.checkoutSettingsMinimumLead,
                helperText: l10n.checkoutSettingsMinutes,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('checkout-maximum-days'),
              controller: _maximumDays,
              enabled: widget.canEditSettings,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: l10n.checkoutSettingsMaximumDays,
                helperText: l10n.checkoutSettingsDays,
              ),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _windowRow(int index, AppLocalizations l10n) {
    final draft = _windows[index];
    return Padding(
      key: Key('checkout-window-row-$index'),
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        children: [
          DropdownButtonFormField<int>(
            key: Key('checkout-window-weekday-$index'),
            value: draft.weekday,
            decoration: InputDecoration(
              labelText: l10n.checkoutSettingsWeekday,
            ),
            items: [
              for (var weekday = 1; weekday <= 7; weekday++)
                DropdownMenuItem(
                  value: weekday,
                  child: Text(_weekdayLabel(weekday, l10n)),
                ),
            ],
            onChanged: !widget.canEditSettings
                ? null
                : (value) => setState(() => draft.weekday = value ?? 1),
          ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: Key('checkout-window-start-$index'),
                  controller: draft.start,
                  enabled: widget.canEditSettings,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: l10n.checkoutSettingsStart,
                    hintText: 'HH:mm',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: Key('checkout-window-end-$index'),
                  controller: draft.end,
                  enabled: widget.canEditSettings,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: l10n.checkoutSettingsEnd,
                    hintText: 'HH:mm',
                  ),
                ),
              ),
              if (widget.canEditSettings)
                IconButton(
                  key: Key('checkout-window-remove-$index'),
                  tooltip: l10n.checkoutSettingsRemoveWindow,
                  onPressed: () => setState(() {
                    _windows.removeAt(index).dispose();
                  }),
                  icon: const Icon(Icons.delete_outline),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _customPriceSection(AppLocalizations l10n) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.checkoutSettingsUnknownPrice, style: _sectionStyle),
          Text(l10n.checkoutSettingsUnknownPriceHelp),
          RadioListTile<UnknownCustomItemPolicy>(
            key: const Key('unknown-price-block'),
            contentPadding: EdgeInsets.zero,
            value: UnknownCustomItemPolicy.blockConfirmation,
            groupValue: _customPolicy,
            title: Text(l10n.checkoutSettingsBlockConfirmation),
            onChanged: widget.canEditSettings
                ? (value) => setState(() => _customPolicy = value!)
                : null,
          ),
          RadioListTile<UnknownCustomItemPolicy>(
            key: const Key('unknown-price-pending'),
            contentPadding: EdgeInsets.zero,
            value: UnknownCustomItemPolicy.pendingPricing,
            groupValue: _customPolicy,
            title: Text(l10n.checkoutSettingsPendingPricing),
            subtitle: Text(l10n.checkoutSettingsPendingPricingHelp),
            onChanged: widget.canEditSettings
                ? (value) => setState(() => _customPolicy = value!)
                : null,
          ),
        ],
      ),
    ),
  );

  TextStyle? get _sectionStyle =>
      Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.bold);

  String _weekdayLabel(int weekday, AppLocalizations l10n) => switch (weekday) {
    1 => l10n.checkoutSettingsMonday,
    2 => l10n.checkoutSettingsTuesday,
    3 => l10n.checkoutSettingsWednesday,
    4 => l10n.checkoutSettingsThursday,
    5 => l10n.checkoutSettingsFriday,
    6 => l10n.checkoutSettingsSaturday,
    7 => l10n.checkoutSettingsSunday,
    _ => '',
  };

  void _addWindow() => setState(() => _windows.add(_WindowDraft.empty()));

  Future<void> _save() async {
    final current = _settings;
    if (current == null) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final lead = _parseOptionalInteger(_minimumLead.text);
      final days = _parseOptionalInteger(_maximumDays.text);
      if (_scheduledEnabled &&
          (lead == null || days == null || _windows.isEmpty)) {
        throw const ApiProtocolException();
      }
      final windows = _scheduledEnabled
          ? _windows
                .map(
                  (window) => CheckoutDeliveryWindow(
                    weekday: window.weekday,
                    startLocal: window.start.text.trim(),
                    endLocal: window.end.text.trim(),
                  ),
                )
                .toList(growable: false)
          : current.windows;
      final saved = await widget.service.saveSettings(
        CheckoutPolicySettings(
          revision: current.revision,
          cashOnDeliveryCurrencies: Set.unmodifiable(_currencies),
          immediateEnabled: _immediateEnabled,
          scheduledEnabled: _scheduledEnabled,
          timezone: 'Asia/Beirut',
          windows: windows,
          minimumLeadMinutes: _scheduledEnabled
              ? lead
              : current.minimumLeadMinutes,
          maximumBookingDays: _scheduledEnabled
              ? days
              : current.maximumBookingDays,
          unknownCustomItemPolicy: _customPolicy,
        ),
      );
      if (!mounted) return;
      _apply(saved);
      setState(() {
        _settings = saved;
        _saving = false;
        _message = l10n.checkoutSettingsSaved;
      });
    } on ApiProtocolException {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = l10n.checkoutSettingsInvalid;
      });
    } on ApiClientException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = error.statusCode == 409
            ? l10n.checkoutSettingsChanged
            : l10n.checkoutSettingsSaveFailed;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = l10n.checkoutSettingsSaveFailed;
      });
    }
  }

  int? _parseOptionalInteger(String value) {
    if (value.trim().isEmpty) return null;
    final parsed = int.tryParse(value.trim());
    if (parsed == null || parsed < 0) throw const ApiProtocolException();
    return parsed;
  }
}

final class _WindowDraft {
  _WindowDraft({
    required this.weekday,
    required String startLocal,
    required String endLocal,
  }) : start = TextEditingController(text: startLocal),
       end = TextEditingController(text: endLocal);

  factory _WindowDraft.empty() =>
      _WindowDraft(weekday: 1, startLocal: '', endLocal: '');

  factory _WindowDraft.fromWindow(CheckoutDeliveryWindow window) =>
      _WindowDraft(
        weekday: window.weekday,
        startLocal: window.startLocal,
        endLocal: window.endLocal,
      );

  int weekday;
  final TextEditingController start;
  final TextEditingController end;

  void dispose() {
    start.dispose();
    end.dispose();
  }
}
