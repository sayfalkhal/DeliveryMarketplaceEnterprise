import 'dart:convert';

import 'package:delivery_marketplace_client/features/pricing_admin/pricing_admin_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

enum _PricingSection { fx, fees, agreements, subscriptions }

final class AdminPricingScreen extends StatefulWidget {
  const AdminPricingScreen({
    super.key,
    required this.service,
    this.canViewFx = false,
    this.canCreateFx = false,
    this.canRequestFxApproval = false,
    this.canViewFees = false,
    this.canCreateFees = false,
    this.canRequestFeesApproval = false,
    this.canViewAgreements = false,
    this.canCreateAgreements = false,
    this.canRequestAgreementApproval = false,
    this.canViewSubscriptions = false,
    this.canCreateSubscriptions = false,
    this.canRequestSubscriptionApproval = false,
  });

  final AdminPricingService service;
  final bool canViewFx;
  final bool canCreateFx;
  final bool canRequestFxApproval;
  final bool canViewFees;
  final bool canCreateFees;
  final bool canRequestFeesApproval;
  final bool canViewAgreements;
  final bool canCreateAgreements;
  final bool canRequestAgreementApproval;
  final bool canViewSubscriptions;
  final bool canCreateSubscriptions;
  final bool canRequestSubscriptionApproval;

  @override
  State<AdminPricingScreen> createState() => _AdminPricingScreenState();
}

final class _AdminPricingScreenState extends State<AdminPricingScreen> {
  final Map<_PricingSection, List<Map<String, dynamic>>> _versions = {};
  final Map<_PricingSection, bool> _loading = {};
  final Map<_PricingSection, bool> _failed = {};
  final TextEditingController _subscriptionStoreId = TextEditingController();
  bool _saving = false;
  String? _message;

  List<_PricingSection> get _sections => [
    if (widget.canViewFx || widget.canCreateFx) _PricingSection.fx,
    if (widget.canViewFees || widget.canCreateFees) _PricingSection.fees,
    if (widget.canViewAgreements || widget.canCreateAgreements)
      _PricingSection.agreements,
    if (widget.canViewSubscriptions || widget.canCreateSubscriptions)
      _PricingSection.subscriptions,
  ];

  @override
  void initState() {
    super.initState();
    for (final section in _sections) {
      if (_canView(section) && section != _PricingSection.subscriptions) {
        _load(section);
      }
    }
  }

  @override
  void dispose() {
    _subscriptionStoreId.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final sections = _sections;
    if (sections.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.pricingAdminTitle)),
        body: Center(child: Text(l10n.adminPermissionsLoadFailed)),
      );
    }
    return DefaultTabController(
      key: ValueKey(sections.join(',')),
      length: sections.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.pricingAdminTitle),
          bottom: TabBar(
            isScrollable: true,
            tabs: [
              for (final section in sections)
                Tab(text: _tabLabel(section, l10n)),
            ],
          ),
          actions: [
            IconButton(
              key: const Key('pricing-refresh'),
              tooltip: l10n.adminRetry,
              onPressed: _saving ? null : _refreshVisible,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: TabBarView(
          children: [
            for (final section in sections) _sectionBody(section, l10n),
          ],
        ),
      ),
    );
  }

  Widget _sectionBody(_PricingSection section, AppLocalizations l10n) {
    final isLoading = _loading[section] ?? false;
    final failed = _failed[section] ?? false;
    return ListView(
      key: Key('pricing-${section.name}-list'),
      padding: const EdgeInsets.all(16),
      children: [
        if (_message != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(_message!, key: const Key('pricing-message')),
          ),
        if (section == _PricingSection.subscriptions && _canView(section))
          _subscriptionFilter(l10n),
        if (_canCreate(section))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.icon(
              key: Key('pricing-${section.name}-create'),
              onPressed: _saving ? null : () => _createDraft(section),
              icon: const Icon(Icons.add),
              label: Text(_createLabel(section, l10n)),
            ),
          ),
        if (_canView(section)) ...[
          if (isLoading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (failed)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Text(l10n.pricingLoadFailed),
                    TextButton(
                      onPressed: () => _load(section),
                      child: Text(l10n.adminRetry),
                    ),
                  ],
                ),
              ),
            )
          else if ((_versions[section] ?? const []).isEmpty &&
              !(section == _PricingSection.subscriptions &&
                  _subscriptionStoreId.text.trim().isEmpty))
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                l10n.pricingVersionsEmpty,
                key: Key('pricing-${section.name}-empty'),
                textAlign: TextAlign.center,
              ),
            )
          else
            for (final version in _versions[section] ?? const [])
              _versionCard(section, version, l10n),
        ],
      ],
    );
  }

  Widget _subscriptionFilter(AppLocalizations l10n) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            key: const Key('pricing-subscription-store-id'),
            controller: _subscriptionStoreId,
            keyboardType: TextInputType.number,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: l10n.pricingSubscriptionStoreId,
            ),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(
          key: const Key('pricing-subscription-load'),
          onPressed: _saving
              ? null
              : () => _load(_PricingSection.subscriptions),
          child: Text(l10n.pricingLoadVersions),
        ),
      ],
    ),
  );

  Widget _versionCard(
    _PricingSection section,
    Map<String, dynamic> version,
    AppLocalizations l10n,
  ) {
    final id = _versionId(section, version);
    final state = version['state'] as String? ?? 'unknown';
    final approvalId = version['approvalId'];
    final canRequest = _canRequestApproval(section) && state == 'draft';
    final orderedKeys = _displayKeys(section);
    return Card(
      key: Key('pricing-${section.name}-version-$id'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${l10n.pricingVersionReference}: $id',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(_stateLabel(state, l10n), key: Key('pricing-state-$id')),
            if (approvalId is int)
              Text('${l10n.adminApprovalReference}: $approvalId'),
            for (final key in orderedKeys)
              if (version.containsKey(key) && version[key] != null)
                _dataRow(key, version[key], l10n),
            if (canRequest) ...[
              const SizedBox(height: 12),
              FilledButton.tonal(
                key: Key('pricing-request-approval-$id'),
                onPressed: _saving ? null : () => _requestApproval(section, id),
                child: Text(l10n.pricingRequestApproval),
              ),
            ],
            if (state == 'pending')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(l10n.pricingApprovalRequested),
              ),
          ],
        ),
      ),
    );
  }

  Widget _dataRow(String key, Object? value, AppLocalizations l10n) {
    final display = value is Map || value is List
        ? const JsonEncoder.withIndent('  ').convert(value)
        : value.toString();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: SelectableText(
        '${_displayLabel(key, l10n)}: $display',
        textDirection: TextDirection.ltr,
      ),
    );
  }

  Future<void> _refreshVisible() async {
    for (final section in _sections) {
      if (_canView(section) &&
          (section != _PricingSection.subscriptions ||
              _subscriptionStoreId.text.trim().isNotEmpty)) {
        await _load(section);
      }
    }
  }

  Future<void> _load(_PricingSection section) async {
    if (!_canView(section)) return;
    if (section == _PricingSection.subscriptions &&
        _parsePositiveInt(_subscriptionStoreId.text) == null) {
      setState(() {
        _versions[section] = const [];
        _loading[section] = false;
        _failed[section] = false;
      });
      return;
    }
    setState(() {
      _loading[section] = true;
      _failed[section] = false;
    });
    try {
      final rows = switch (section) {
        _PricingSection.fx => await widget.service.listFxVersions(),
        _PricingSection.fees => await widget.service.listFeeVersions(),
        _PricingSection.agreements =>
          await widget.service.listAgreementVersions(),
        _PricingSection.subscriptions =>
          await widget.service.listSubscriptionVersions(
            storeId: _parsePositiveInt(_subscriptionStoreId.text) ?? 0,
          ),
      };
      if (!mounted) return;
      setState(() {
        _versions[section] = rows;
        _loading[section] = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed[section] = true;
        _loading[section] = false;
      });
    }
  }

  Future<void> _createDraft(_PricingSection section) async {
    final terms = await _showDraftForm(section);
    if (terms == null) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      switch (section) {
        case _PricingSection.fx:
          await widget.service.createFxDraft(terms);
        case _PricingSection.fees:
          await widget.service.createFeeDraft(terms);
        case _PricingSection.agreements:
          await widget.service.createAgreementDraft(terms);
        case _PricingSection.subscriptions:
          await widget.service.createSubscriptionDraft(terms);
      }
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = AppLocalizations.of(context)!.pricingSaveDraft;
      });
      if (section != _PricingSection.subscriptions ||
          _subscriptionStoreId.text.trim().isNotEmpty) {
        await _load(section);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _message = AppLocalizations.of(context)!.pricingLoadFailed;
        });
      }
    }
  }

  Future<void> _requestApproval(_PricingSection section, int versionId) async {
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      switch (section) {
        case _PricingSection.fx:
          await widget.service.requestFxApproval(versionId);
        case _PricingSection.fees:
          await widget.service.requestFeeApproval(versionId);
        case _PricingSection.agreements:
          await widget.service.requestAgreementApproval(versionId);
        case _PricingSection.subscriptions:
          await widget.service.requestSubscriptionApproval(versionId);
      }
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = AppLocalizations.of(context)!.pricingApprovalRequested;
      });
      await _load(section);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _message = AppLocalizations.of(context)!.pricingLoadFailed;
        });
      }
    }
  }

  Future<Map<String, Object?>?> _showDraftForm(_PricingSection section) async {
    final l10n = AppLocalizations.of(context)!;
    final spec = _formSpec(section, l10n);
    final controllers = {
      for (final field in spec.textFields) field.key: TextEditingController(),
    };
    final selections = <String, String?>{};
    try {
      return await showDialog<Map<String, Object?>>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(spec.title),
            content: SizedBox(
              width: MediaQuery.sizeOf(context).width > 700
                  ? 620
                  : MediaQuery.sizeOf(context).width * 0.88,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final field in spec.textFields)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: TextField(
                          key: Key('pricing-field-${field.key}'),
                          controller: controllers[field.key],
                          keyboardType: field.multiline
                              ? TextInputType.multiline
                              : TextInputType.text,
                          maxLines: field.multiline ? 6 : 1,
                          textDirection:
                              field.numeric ||
                                  field.key.contains('Utc') ||
                                  field.key == 'effectiveFrom'
                              ? TextDirection.ltr
                              : null,
                          decoration: InputDecoration(
                            labelText: field.label,
                            helperText: field.helper,
                          ),
                        ),
                      ),
                    for (final field in spec.choiceFields)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: DropdownButtonFormField<String>(
                          key: Key('pricing-field-${field.key}'),
                          initialValue: selections[field.key],
                          decoration: InputDecoration(labelText: field.label),
                          items: [
                            for (final choice in field.values)
                              DropdownMenuItem(
                                value: choice,
                                child: Text(choice),
                              ),
                          ],
                          onChanged: (value) => setDialogState(
                            () => selections[field.key] = value,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(l10n.pricingCancel),
              ),
              FilledButton(
                key: Key('pricing-${section.name}-save-draft'),
                onPressed: () {
                  final payload = _buildPayload(
                    section,
                    controllers,
                    selections,
                  );
                  if (payload == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(l10n.pricingLoadFailed)),
                    );
                    return;
                  }
                  Navigator.pop(dialogContext, payload);
                },
                child: Text(l10n.pricingSaveDraft),
              ),
            ],
          ),
        ),
      );
    } finally {
      for (final controller in controllers.values) {
        controller.dispose();
      }
    }
  }

  Map<String, Object?>? _buildPayload(
    _PricingSection section,
    Map<String, TextEditingController> controllers,
    Map<String, String?> selections,
  ) {
    String value(String key) => controllers[key]?.text.trim() ?? '';
    String? optional(String key) => value(key).isEmpty ? null : value(key);
    String? pick(String key) => selections[key];
    switch (section) {
      case _PricingSection.fx:
        final required = [
          'rateNumerator',
          'rateDenominator',
          'marginNumerator',
          'marginDenominator',
          'effectiveFrom',
        ];
        if (required.any((key) => value(key).isEmpty) ||
            !_positiveIntegerString(value('rateNumerator')) ||
            !_positiveIntegerString(value('rateDenominator')) ||
            !_signedIntegerString(value('marginNumerator')) ||
            !_positiveIntegerString(value('marginDenominator')) ||
            pick('sourceCurrency') == null ||
            pick('targetCurrency') == null ||
            pick('roundingMode') == null ||
            !_hasZone(value('effectiveFrom')))
          return null;
        return {
          'sourceCurrency': pick('sourceCurrency'),
          'targetCurrency': pick('targetCurrency'),
          'rateNumerator': value('rateNumerator'),
          'rateDenominator': value('rateDenominator'),
          'marginNumerator': value('marginNumerator'),
          'marginDenominator': value('marginDenominator'),
          'roundingMode': pick('roundingMode'),
          'effectiveFrom': value('effectiveFrom'),
        };
      case _PricingSection.fees:
        final fxId = _parsePositiveInt(value('fxRateVersionId'));
        final effectiveFrom = value('effectiveFrom');
        final rules = _decodeList(value('rules'));
        if (fxId == null ||
            pick('currency') == null ||
            value('regionKey').isEmpty ||
            !_hasZone(effectiveFrom) ||
            pick('aggregationPolicy') == null ||
            rules == null ||
            rules.isEmpty)
          return null;
        return {
          'fxRateVersionId': fxId,
          'currency': pick('currency'),
          'regionKey': value('regionKey'),
          'effectiveFrom': effectiveFrom,
          'aggregationPolicy': pick('aggregationPolicy'),
          'rules': rules,
        };
      case _PricingSection.agreements:
        final storeId = _parsePositiveInt(value('storeId'));
        final numerator = value('amountNumerator');
        final denominator = value('amountDenominator');
        final effectiveFrom = value('effectiveFromUtc');
        final branchId = optional('branchId');
        final fxId = optional('fxRateVersionId');
        final priority = optional('priority');
        final until = optional('effectiveUntilUtc');
        final invoiceBasisKey = optional('invoiceBasisKey');
        if (storeId == null ||
            pick('scope') == null ||
            pick('kind') == null ||
            !_integerString(numerator) ||
            !_positiveIntegerString(denominator) ||
            pick('currency') == null ||
            pick('roundingMode') == null ||
            pick('selectionPolicy') == null ||
            pick('includeEffectiveFrom') == null ||
            !_hasZone(effectiveFrom) ||
            (branchId != null && _parsePositiveInt(branchId) == null) ||
            (fxId != null && _parsePositiveInt(fxId) == null) ||
            (priority != null && int.tryParse(priority) == null) ||
            (until != null && !_hasZone(until)) ||
            (until != null && pick('includeEffectiveUntil') == null))
          return null;
        final isBranch = pick('scope') == 'branch';
        if (isBranch != (branchId != null)) return null;
        if (pick('kind') == 'percentageOfInvoice' && invoiceBasisKey == null) {
          return null;
        }
        if (pick('kind') == 'fixedPerOrder' && fxId != null) return null;
        return {
          'storeId': storeId,
          'branchId': branchId == null ? null : int.parse(branchId),
          'scope': pick('scope'),
          'kind': pick('kind'),
          'amountNumerator': numerator,
          'amountDenominator': denominator,
          'currency': pick('currency'),
          'roundingMode': pick('roundingMode'),
          'fxRateVersionId': fxId == null ? null : int.parse(fxId),
          'priority': priority == null ? null : int.parse(priority),
          'selectionPolicy': pick('selectionPolicy'),
          'invoiceBasisKey': invoiceBasisKey,
          'effectiveFromUtc': effectiveFrom,
          'includeEffectiveFrom': pick('includeEffectiveFrom') == 'true',
          'effectiveUntilUtc': until,
          'includeEffectiveUntil': until == null
              ? null
              : pick('includeEffectiveUntil') == 'true',
        };
      case _PricingSection.subscriptions:
        final storeId = _parsePositiveInt(value('storeId'));
        final feeMinor = optional('feeMinor');
        final effectiveFrom = value('effectiveFromUtc');
        final until = optional('effectiveUntilUtc');
        if (storeId == null ||
            pick('status') == null ||
            pick('includeEffectiveFrom') == null ||
            !_hasZone(effectiveFrom) ||
            (feeMinor != null && !_integerString(feeMinor)) ||
            (feeMinor != null && pick('feeCurrency') == null) ||
            (feeMinor == null && pick('feeCurrency') != null) ||
            (until != null && !_hasZone(until)) ||
            (until != null && pick('includeEffectiveUntil') == null))
          return null;
        return {
          'storeId': storeId,
          'feeMinor': feeMinor,
          'feeCurrency': pick('feeCurrency'),
          'status': pick('status'),
          'effectiveFromUtc': effectiveFrom,
          'includeEffectiveFrom': pick('includeEffectiveFrom') == 'true',
          'effectiveUntilUtc': until,
          'includeEffectiveUntil': until == null
              ? null
              : pick('includeEffectiveUntil') == 'true',
        };
    }
  }

  _PricingFormSpec _formSpec(_PricingSection section, AppLocalizations l10n) {
    _PricingTextField text(
      String key,
      String label, {
      bool numeric = false,
      bool multiline = false,
      String? helper,
    }) => _PricingTextField(
      key,
      label,
      numeric: numeric,
      multiline: multiline,
      helper: helper,
    );
    _PricingChoiceField choice(String key, String label, List<String> values) =>
        _PricingChoiceField(key, label, values);
    final currencies = const ['USD', 'LBP'];
    final rounding = const [
      'towardZero',
      'awayFromZero',
      'floor',
      'ceiling',
      'halfUp',
      'halfEven',
    ];
    switch (section) {
      case _PricingSection.fx:
        return _PricingFormSpec(
          title: l10n.pricingFxTab,
          textFields: [
            text('rateNumerator', l10n.pricingRateNumerator, numeric: true),
            text('rateDenominator', l10n.pricingRateDenominator, numeric: true),
            text('marginNumerator', l10n.pricingMarginNumerator, numeric: true),
            text(
              'marginDenominator',
              l10n.pricingMarginDenominator,
              numeric: true,
            ),
            text(
              'effectiveFrom',
              l10n.pricingEffectiveFrom,
              helper: l10n.pricingIsoDateHint,
            ),
          ],
          choiceFields: [
            choice('sourceCurrency', l10n.pricingSourceCurrency, currencies),
            choice('targetCurrency', l10n.pricingTargetCurrency, currencies),
            choice('roundingMode', l10n.pricingRoundingMode, rounding),
          ],
        );
      case _PricingSection.fees:
        return _PricingFormSpec(
          title: l10n.pricingFeesTab,
          textFields: [
            text('fxRateVersionId', l10n.pricingFxVersionId, numeric: true),
            text('regionKey', l10n.pricingRegionKey),
            text(
              'effectiveFrom',
              l10n.pricingEffectiveFrom,
              helper: l10n.pricingIsoDateHint,
            ),
            text(
              'rules',
              l10n.pricingRulesJson,
              multiline: true,
              helper: l10n.pricingFeeRulesHelper,
            ),
          ],
          choiceFields: [
            choice('currency', l10n.pricingCurrency, currencies),
            choice('aggregationPolicy', l10n.pricingAggregationPolicy, const [
              'additive',
              'priorityOnly',
            ]),
          ],
        );
      case _PricingSection.agreements:
        return _PricingFormSpec(
          title: l10n.pricingAgreementsTab,
          textFields: [
            text('storeId', l10n.pricingStoreId, numeric: true),
            text('branchId', l10n.pricingBranchId, numeric: true),
            text('amountNumerator', l10n.pricingAmountNumerator, numeric: true),
            text(
              'amountDenominator',
              l10n.pricingAmountDenominator,
              numeric: true,
            ),
            text('fxRateVersionId', l10n.pricingFxVersionId, numeric: true),
            text('priority', l10n.pricingPriority, numeric: true),
            text('invoiceBasisKey', l10n.pricingInvoiceBasisKey),
            text(
              'effectiveFromUtc',
              l10n.pricingEffectiveFrom,
              helper: l10n.pricingIsoDateHint,
            ),
            text(
              'effectiveUntilUtc',
              l10n.pricingEffectiveUntil,
              helper: l10n.pricingIsoDateHint,
            ),
          ],
          choiceFields: [
            choice('scope', l10n.pricingScope, const ['store', 'branch']),
            choice('kind', l10n.pricingKind, const [
              'percentageOfInvoice',
              'fixedPerOrder',
            ]),
            choice('currency', l10n.pricingCurrency, currencies),
            choice('roundingMode', l10n.pricingRoundingMode, rounding),
            choice('selectionPolicy', l10n.pricingSelectionPolicy, const [
              'lowestPriorityWins',
              'highestPriorityWins',
            ]),
            choice('includeEffectiveFrom', l10n.pricingIncludeStart, const [
              'true',
              'false',
            ]),
            choice('includeEffectiveUntil', l10n.pricingIncludeEnd, const [
              'true',
              'false',
            ]),
          ],
        );
      case _PricingSection.subscriptions:
        return _PricingFormSpec(
          title: l10n.pricingSubscriptionsTab,
          textFields: [
            text('storeId', l10n.pricingStoreId, numeric: true),
            text('feeMinor', l10n.pricingFeeMinor, numeric: true),
            text(
              'effectiveFromUtc',
              l10n.pricingEffectiveFrom,
              helper: l10n.pricingIsoDateHint,
            ),
            text(
              'effectiveUntilUtc',
              l10n.pricingEffectiveUntil,
              helper: l10n.pricingIsoDateHint,
            ),
          ],
          choiceFields: [
            choice('status', l10n.pricingSubscriptionStatus, const [
              'active',
              'inactive',
            ]),
            choice('feeCurrency', l10n.pricingFeeCurrency, currencies),
            choice('includeEffectiveFrom', l10n.pricingIncludeStart, const [
              'true',
              'false',
            ]),
            choice('includeEffectiveUntil', l10n.pricingIncludeEnd, const [
              'true',
              'false',
            ]),
          ],
        );
    }
  }

  bool _canView(_PricingSection section) => switch (section) {
    _PricingSection.fx => widget.canViewFx,
    _PricingSection.fees => widget.canViewFees,
    _PricingSection.agreements => widget.canViewAgreements,
    _PricingSection.subscriptions => widget.canViewSubscriptions,
  };

  bool _canCreate(_PricingSection section) => switch (section) {
    _PricingSection.fx => widget.canCreateFx,
    _PricingSection.fees => widget.canCreateFees,
    _PricingSection.agreements => widget.canCreateAgreements,
    _PricingSection.subscriptions => widget.canCreateSubscriptions,
  };

  bool _canRequestApproval(_PricingSection section) => switch (section) {
    _PricingSection.fx => widget.canRequestFxApproval,
    _PricingSection.fees => widget.canRequestFeesApproval,
    _PricingSection.agreements => widget.canRequestAgreementApproval,
    _PricingSection.subscriptions => widget.canRequestSubscriptionApproval,
  };

  String _tabLabel(_PricingSection section, AppLocalizations l10n) =>
      switch (section) {
        _PricingSection.fx => l10n.pricingFxTab,
        _PricingSection.fees => l10n.pricingFeesTab,
        _PricingSection.agreements => l10n.pricingAgreementsTab,
        _PricingSection.subscriptions => l10n.pricingSubscriptionsTab,
      };

  String _createLabel(_PricingSection section, AppLocalizations l10n) =>
      switch (section) {
        _PricingSection.fx => l10n.pricingCreateFxDraft,
        _PricingSection.fees => l10n.pricingCreateFeeDraft,
        _PricingSection.agreements => l10n.pricingCreateAgreement,
        _PricingSection.subscriptions => l10n.pricingCreateSubscription,
      };

  String _stateLabel(String state, AppLocalizations l10n) => switch (state) {
    'draft' => l10n.pricingDraft,
    'pending' => l10n.pricingPending,
    'approved' => l10n.pricingApproved,
    'rejected' => l10n.pricingRejected,
    _ => state,
  };

  int _versionId(_PricingSection section, Map<String, dynamic> version) {
    final key = switch (section) {
      _PricingSection.fx => 'fxRateVersionId',
      _PricingSection.fees => 'deliveryFeeVersionId',
      _PricingSection.agreements => 'agreementVersionId',
      _PricingSection.subscriptions => 'subscriptionVersionId',
    };
    final value = version[key];
    return value is int ? value : 0;
  }

  List<String> _displayKeys(_PricingSection section) => switch (section) {
    _PricingSection.fx => const [
      'sourceCurrency',
      'targetCurrency',
      'rateNumerator',
      'rateDenominator',
      'marginNumerator',
      'marginDenominator',
      'roundingMode',
      'effectiveFrom',
    ],
    _PricingSection.fees => const [
      'fxRateVersionId',
      'currency',
      'regionKey',
      'effectiveFrom',
      'aggregationPolicy',
      'rules',
    ],
    _PricingSection.agreements => const [
      'storeId',
      'branchId',
      'scope',
      'kind',
      'amountNumerator',
      'amountDenominator',
      'currency',
      'roundingMode',
      'fxRateVersionId',
      'priority',
      'selectionPolicy',
      'invoiceBasisKey',
      'effectiveFromUtc',
      'effectiveUntilUtc',
    ],
    _PricingSection.subscriptions => const [
      'storeId',
      'status',
      'feeMinor',
      'feeCurrency',
      'effectiveFromUtc',
      'effectiveUntilUtc',
    ],
  };

  bool _hasZone(String value) =>
      RegExp(r'(?:Z|[+-][0-9]{2}:[0-9]{2})$').hasMatch(value) &&
      DateTime.tryParse(value) != null;

  bool _integerString(String value) {
    if (!RegExp(r'^(?:0|[1-9][0-9]*)$').hasMatch(value)) return false;
    final parsed = BigInt.tryParse(value);
    return parsed != null && parsed <= _maxSignedBigInt;
  }

  bool _signedIntegerString(String value) {
    if (!RegExp(r'^(?:0|[1-9][0-9]*|-[1-9][0-9]*)$').hasMatch(value)) {
      return false;
    }
    final parsed = BigInt.tryParse(value);
    return parsed != null &&
        parsed >= _minSignedBigInt &&
        parsed <= _maxSignedBigInt;
  }

  bool _positiveIntegerString(String value) =>
      _integerString(value) && BigInt.parse(value) > BigInt.zero;

  static final _maxSignedBigInt = BigInt.parse('9223372036854775807');
  static final _minSignedBigInt = BigInt.parse('-9223372036854775808');

  String _displayLabel(String key, AppLocalizations l10n) => switch (key) {
    'sourceCurrency' => l10n.pricingSourceCurrency,
    'targetCurrency' => l10n.pricingTargetCurrency,
    'rateNumerator' => l10n.pricingRateNumerator,
    'rateDenominator' => l10n.pricingRateDenominator,
    'marginNumerator' => l10n.pricingMarginNumerator,
    'marginDenominator' => l10n.pricingMarginDenominator,
    'roundingMode' => l10n.pricingRoundingMode,
    'effectiveFrom' || 'effectiveFromUtc' => l10n.pricingEffectiveFrom,
    'effectiveUntilUtc' => l10n.pricingEffectiveUntil,
    'fxRateVersionId' => l10n.pricingFxVersionId,
    'currency' => l10n.pricingCurrency,
    'regionKey' => l10n.pricingRegionKey,
    'aggregationPolicy' => l10n.pricingAggregationPolicy,
    'rules' => l10n.pricingRulesJson,
    'storeId' => l10n.pricingStoreId,
    'branchId' => l10n.pricingBranchId,
    'scope' => l10n.pricingScope,
    'kind' => l10n.pricingKind,
    'amountNumerator' => l10n.pricingAmountNumerator,
    'amountDenominator' => l10n.pricingAmountDenominator,
    'priority' => l10n.pricingPriority,
    'selectionPolicy' => l10n.pricingSelectionPolicy,
    'invoiceBasisKey' => l10n.pricingInvoiceBasisKey,
    'status' => l10n.pricingSubscriptionStatus,
    'feeMinor' => l10n.pricingFeeMinor,
    'feeCurrency' => l10n.pricingFeeCurrency,
    _ => key,
  };

  List<Object?>? _decodeList(String value) {
    try {
      final decoded = jsonDecode(value);
      return decoded is List ? List<Object?>.from(decoded) : null;
    } on FormatException {
      return null;
    }
  }

  int? _parsePositiveInt(String value) {
    final id = int.tryParse(value);
    return id != null && id > 0 ? id : null;
  }
}

final class _PricingFormSpec {
  const _PricingFormSpec({
    required this.title,
    required this.textFields,
    required this.choiceFields,
  });
  final String title;
  final List<_PricingTextField> textFields;
  final List<_PricingChoiceField> choiceFields;
}

final class _PricingTextField {
  const _PricingTextField(
    this.key,
    this.label, {
    this.numeric = false,
    this.multiline = false,
    this.helper,
  });
  final String key;
  final String label;
  final bool numeric;
  final bool multiline;
  final String? helper;
}

final class _PricingChoiceField {
  const _PricingChoiceField(this.key, this.label, this.values);
  final String key;
  final String label;
  final List<String> values;
}
