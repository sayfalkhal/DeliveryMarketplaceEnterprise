import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

final class BranchItemPriceHistoryEntry {
  const BranchItemPriceHistoryEntry({
    required this.historyId,
    required this.branchId,
    required this.productId,
    required this.currency,
    required this.oldOriginalMinor,
    required this.oldDiscountedMinor,
    required this.newOriginalMinor,
    required this.newDiscountedMinor,
    required this.changedAt,
    required this.changedByAccountId,
    required this.changeReference,
  });

  final int historyId;
  final int branchId;
  final int productId;
  final String currency;
  final int? oldOriginalMinor;
  final int? oldDiscountedMinor;
  final int newOriginalMinor;
  final int? newDiscountedMinor;
  final DateTime changedAt;
  final int? changedByAccountId;
  final String? changeReference;

  factory BranchItemPriceHistoryEntry.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['historyId'] is! int ||
        value['branchId'] is! int ||
        value['productId'] is! int ||
        !const {'USD', 'LBP'}.contains(value['currency']) ||
        (value['oldOriginalMinor'] != null &&
            value['oldOriginalMinor'] is! int) ||
        (value['oldDiscountedMinor'] != null &&
            value['oldDiscountedMinor'] is! int) ||
        value['newOriginalMinor'] is! int ||
        (value['newDiscountedMinor'] != null &&
            value['newDiscountedMinor'] is! int) ||
        value['changedAt'] is! String ||
        (value['changedByAccountId'] != null &&
            value['changedByAccountId'] is! int) ||
        (value['changeReference'] != null &&
            value['changeReference'] is! String)) {
      throw const ApiProtocolException();
    }
    final changedAt = DateTime.tryParse(value['changedAt'] as String);
    if (changedAt == null) throw const ApiProtocolException();
    return BranchItemPriceHistoryEntry(
      historyId: value['historyId'] as int,
      branchId: value['branchId'] as int,
      productId: value['productId'] as int,
      currency: value['currency'] as String,
      oldOriginalMinor: value['oldOriginalMinor'] as int?,
      oldDiscountedMinor: value['oldDiscountedMinor'] as int?,
      newOriginalMinor: value['newOriginalMinor'] as int,
      newDiscountedMinor: value['newDiscountedMinor'] as int?,
      changedAt: changedAt,
      changedByAccountId: value['changedByAccountId'] as int?,
      changeReference: value['changeReference'] as String?,
    );
  }
}

final class BranchItemPriceHistoryService {
  const BranchItemPriceHistoryService(this._apiClient);

  final ApiClient _apiClient;

  Future<List<BranchItemPriceHistoryEntry>> list({
    required int branchId,
    required int productId,
  }) async {
    if (branchId <= 0 || productId <= 0) throw const ApiProtocolException();
    final response = await _apiClient.getJson(
      '/api/admin/catalog/branches/$branchId/items/$productId/price-history',
      authenticated: true,
    );
    final values = response['history'];
    if (values is! List) throw const ApiProtocolException();
    final history = values
        .map(BranchItemPriceHistoryEntry.fromJson)
        .toList(growable: false);
    if (history.any(
      (entry) => entry.branchId != branchId || entry.productId != productId,
    )) {
      throw const ApiProtocolException();
    }
    return history;
  }
}

final class BranchItemPriceHistoryPanel extends StatefulWidget {
  const BranchItemPriceHistoryPanel({
    super.key,
    required this.apiClient,
    required this.branchId,
    required this.productId,
  });

  final ApiClient apiClient;
  final int branchId;
  final int productId;

  @override
  State<BranchItemPriceHistoryPanel> createState() =>
      _BranchItemPriceHistoryPanelState();
}

final class _BranchItemPriceHistoryPanelState
    extends State<BranchItemPriceHistoryPanel> {
  late final BranchItemPriceHistoryService _service;
  List<BranchItemPriceHistoryEntry> _history = const [];
  bool _loading = false;
  bool _failed = false;
  bool _loaded = false;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _service = BranchItemPriceHistoryService(widget.apiClient);
  }

  @override
  void didUpdateWidget(covariant BranchItemPriceHistoryPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.branchId != widget.branchId ||
        oldWidget.productId != widget.productId) {
      _history = const [];
      _failed = false;
      _loaded = false;
      if (_expanded) _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ExpansionTile(
      key: Key('price-history-${widget.branchId}-${widget.productId}'),
      title: Text(l10n.priceHistoryTitle),
      onExpansionChanged: (expanded) {
        _expanded = expanded;
        if (expanded && !_loaded && !_loading) _load();
      },
      children: [
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_failed)
          Row(
            children: [
              Expanded(child: Text(l10n.priceHistoryLoadFailed)),
              IconButton(
                tooltip: l10n.priceHistoryRetry,
                onPressed: _load,
                icon: const Icon(Icons.refresh),
              ),
            ],
          )
        else if (_history.isEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(l10n.priceHistoryEmpty),
          )
        else
          for (final entry in _history)
            ListTile(
              key: Key('price-history-entry-${entry.historyId}'),
              title: Text(
                '${entry.currency}: ${_money(entry.oldOriginalMinor, entry.currency)} → ${_money(entry.newOriginalMinor, entry.currency)}',
              ),
              subtitle: Text(
                '${l10n.discountedPrice}: ${_money(entry.oldDiscountedMinor, entry.currency)} → ${_money(entry.newDiscountedMinor, entry.currency)}\n${entry.changedAt.toLocal()}\n${l10n.priceHistoryChangedByReference}: ${entry.changedByAccountId ?? '—'} / ${entry.changeReference ?? '—'}',
              ),
              isThreeLine: true,
            ),
      ],
    );
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final history = await _service.list(
        branchId: widget.branchId,
        productId: widget.productId,
      );
      if (!mounted) return;
      setState(() {
        _history = history;
        _loading = false;
        _loaded = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }
}

String _money(int? minor, String currency) {
  if (minor == null) return '—';
  if (currency != 'USD') return '$minor LBP';
  final whole = minor ~/ 100;
  final fractional = (minor % 100).toString().padLeft(2, '0');
  return '\$$whole.$fractional';
}
