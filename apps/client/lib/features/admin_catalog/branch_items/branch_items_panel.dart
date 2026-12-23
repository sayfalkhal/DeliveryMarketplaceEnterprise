import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/branch_items/branch_items_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

final class BranchItemBranchOption {
  const BranchItemBranchOption({required this.id, required this.name});
  final int id;
  final String name;
}

final class BranchItemsPanel extends StatefulWidget {
  const BranchItemsPanel({
    super.key,
    required this.apiClient,
    required this.productId,
    required this.branches,
    required this.canView,
    required this.canAdd,
    required this.canEdit,
    required this.canDelete,
  });

  final ApiClient apiClient;
  final int productId;
  final List<BranchItemBranchOption> branches;
  final bool canView;
  final bool canAdd;
  final bool canEdit;
  final bool canDelete;

  @override
  State<BranchItemsPanel> createState() => _BranchItemsPanelState();
}

final class _BranchItemsPanelState extends State<BranchItemsPanel> {
  late final BranchItemsService _service;
  final _substitute = TextEditingController();
  final _usdOriginal = TextEditingController();
  final _usdDiscount = TextEditingController();
  final _lbpOriginal = TextEditingController();
  final _lbpDiscount = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  int? _branchId;
  BranchItemRecord? _item;
  List<BranchItemPriceHistory> _history = const [];
  BranchItemAvailability _availability = BranchItemAvailability.available;
  bool _loading = false;
  bool _saving = false;
  String? _error;
  String? _message;

  @override
  void initState() {
    super.initState();
    _service = BranchItemsService(widget.apiClient);
    if (widget.branches.isNotEmpty) {
      _branchId = widget.branches.first.id;
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant BranchItemsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.productId != widget.productId ||
        !widget.branches.any((branch) => branch.id == _branchId)) {
      _branchId = widget.branches.isEmpty ? null : widget.branches.first.id;
      _item = null;
      _history = const [];
      _load();
    }
  }

  @override
  void dispose() {
    _substitute.dispose();
    _usdOriginal.dispose();
    _usdDiscount.dispose();
    _lbpOriginal.dispose();
    _lbpDiscount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (!widget.canView &&
        !widget.canAdd &&
        !widget.canEdit &&
        !widget.canDelete) {
      return const SizedBox.shrink();
    }
    return Card(
      key: Key('admin-branch-item-${widget.productId}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.branchItems,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            if (widget.branches.isEmpty)
              Text(l10n.noBranchItems)
            else ...[
              DropdownButtonFormField<int>(
                key: Key('admin-branch-item-branch-${widget.productId}'),
                initialValue: _branchId,
                decoration: InputDecoration(labelText: l10n.branch),
                items: [
                  for (final branch in widget.branches)
                    DropdownMenuItem(
                      value: branch.id,
                      child: Text(branch.name),
                    ),
                ],
                onChanged: _saving ? null : _selectBranch,
              ),
              if (!widget.canView && widget.canDelete)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: IconButton(
                    key: Key('admin-branch-item-delete-${widget.productId}'),
                    tooltip: MaterialLocalizations.of(context)
                        .deleteButtonTooltip,
                    onPressed: _saving ? null : _delete,
                    icon: const Icon(Icons.delete_outline),
                  ),
                ),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error == 'load')
                Row(
                  children: [
                    Expanded(child: Text(l10n.branchItemError)),
                    IconButton(
                      tooltip: l10n.adminRetry,
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                )
              else if ((_item == null && widget.canAdd) ||
                  (_item != null && widget.canEdit))
                _form(l10n)
              else if (_error == 'notfound')
                Text(l10n.noBranchItems)
              else if (_item == null)
                Text(l10n.noBranchItems)
              else
                _summary(l10n),
              if (_item != null && widget.canView) _historyView(l10n),
            ],
            if (_saving) const LinearProgressIndicator(),
            if (_error == 'save') Text(l10n.branchItemError),
            if (_error == 'invalid') Text(l10n.invalidPrice),
            if (_message != null) Text(_message!),
          ],
        ),
      ),
    );
  }

  Widget _form(AppLocalizations l10n) => Form(
    key: _formKey,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<BranchItemAvailability>(
          key: Key('admin-branch-item-availability-${widget.productId}'),
          initialValue: _availability,
          decoration: InputDecoration(labelText: l10n.availability),
          items: [
            DropdownMenuItem(
              value: BranchItemAvailability.available,
              child: Text(l10n.available),
            ),
            DropdownMenuItem(
              value: BranchItemAvailability.unavailable,
              child: Text(l10n.unavailable),
            ),
          ],
          onChanged: _saving
              ? null
              : (value) {
                  if (value != null) setState(() => _availability = value);
                },
        ),
        TextFormField(
          key: Key('admin-branch-item-substitute-${widget.productId}'),
          controller: _substitute,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: l10n.substituteProductId),
          validator: (value) =>
              value == null ||
                  value.trim().isEmpty ||
                  int.tryParse(value.trim()) != null
              ? null
              : l10n.substituteProductId,
        ),
        _priceFields(
          currency: 'USD',
          currencyLabel: l10n.usdCurrency,
          original: _usdOriginal,
          discounted: _usdDiscount,
          l10n: l10n,
          decimals: true,
        ),
        _priceFields(
          currency: 'LBP',
          currencyLabel: l10n.lbpCurrency,
          original: _lbpOriginal,
          discounted: _lbpDiscount,
          l10n: l10n,
          decimals: false,
        ),
        if (_error == 'save' || _error == 'invalid')
          Text(
            _error == 'invalid' ? l10n.invalidPrice : l10n.branchItemError,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              key: Key('admin-branch-item-save-${widget.productId}'),
              onPressed: _saving ? null : _save,
              child: Text(l10n.saveBranchItem),
            ),
            if (_item != null && widget.canDelete)
              TextButton(
                key: Key('admin-branch-item-delete-${widget.productId}'),
                onPressed: _saving ? null : _delete,
                child: Text(
                  MaterialLocalizations.of(context).deleteButtonTooltip,
                ),
              ),
          ],
        ),
      ],
    ),
  );

  Widget _priceFields({
    required String currency,
    required String currencyLabel,
    required TextEditingController original,
    required TextEditingController discounted,
    required AppLocalizations l10n,
    required bool decimals,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(currencyLabel, style: Theme.of(context).textTheme.titleSmall),
      Row(
        children: [
          Expanded(
            child: TextFormField(
              key: Key(
                'admin-branch-item-$currency-original-${widget.productId}',
              ),
              controller: original,
              keyboardType: TextInputType.numberWithOptions(decimal: decimals),
              decoration: InputDecoration(labelText: l10n.originalPrice),
              validator: (value) => _priceValidation(value, currency, l10n),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextFormField(
              key: Key(
                'admin-branch-item-$currency-discount-${widget.productId}',
              ),
              controller: discounted,
              keyboardType: TextInputType.numberWithOptions(decimal: decimals),
              decoration: InputDecoration(labelText: l10n.discountedPrice),
              validator: (value) =>
                  _discountValidation(value, original.text, currency, l10n),
            ),
          ),
        ],
      ),
    ],
  );

  Widget _summary(AppLocalizations l10n) {
    final item = _item!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.availability == BranchItemAvailability.available
              ? l10n.available
              : l10n.unavailable,
        ),
        for (final price in item.prices)
          Text(
            '${price.currency}: ${_displayMoney(price.originalMinor, price.currency)}'
            '${price.discountedMinor == null ? '' : ' → ${_displayMoney(price.discountedMinor!, price.currency)}'}',
          ),
        if (item.substituteProductId != null)
          Text('${l10n.substituteProductId}: ${item.substituteProductId}'),
        if (widget.canDelete)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: IconButton(
              key: Key('admin-branch-item-delete-${widget.productId}'),
              tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
              onPressed: _saving ? null : _delete,
              icon: const Icon(Icons.delete_outline),
            ),
          ),
      ],
    );
  }

  Widget _historyView(AppLocalizations l10n) => ExpansionTile(
    key: Key('admin-branch-item-history-${widget.productId}'),
    title: Text(l10n.priceHistory),
    children: [
      if (_history.isEmpty) Text(l10n.noBranchItems),
      for (final entry in _history)
        ListTile(
          dense: true,
          title: Text(
            '${entry.currency}: ${entry.oldOriginalMinor == null ? '—' : _displayMoney(entry.oldOriginalMinor!, entry.currency)} → ${_displayMoney(entry.newOriginalMinor, entry.currency)}',
          ),
          subtitle: Text(
            '${entry.oldDiscountedMinor == null ? '—' : _displayMoney(entry.oldDiscountedMinor!, entry.currency)} → ${entry.newDiscountedMinor == null ? '—' : _displayMoney(entry.newDiscountedMinor!, entry.currency)} · ${entry.changedAt.toLocal()}',
          ),
        ),
    ],
  );

  Future<void> _selectBranch(int? value) async {
    if (value == null) return;
    setState(() {
      _branchId = value;
      _item = null;
      _history = const [];
    });
    await _load();
  }

  Future<void> _load() async {
    final branchId = _branchId;
    if (branchId == null || !widget.canView) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await _service.listItems(branchId);
      final matches = items.where((item) => item.productId == widget.productId);
      final item = matches.isEmpty ? null : matches.first;
      final history = item == null
          ? <BranchItemPriceHistory>[]
          : await _service.priceHistory(branchId, widget.productId);
      if (!mounted) return;
      setState(() {
        _item = item;
        _history = history;
        _loading = false;
      });
      _fill(item);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'load';
      });
    }
  }

  void _fill(BranchItemRecord? item) {
    _availability = item?.availability ?? BranchItemAvailability.available;
    _substitute.text = item?.substituteProductId?.toString() ?? '';
    _usdOriginal.text = _priceText(item, 'USD', discounted: false);
    _usdDiscount.text = _priceText(item, 'USD', discounted: true);
    _lbpOriginal.text = _priceText(item, 'LBP', discounted: false);
    _lbpDiscount.text = _priceText(item, 'LBP', discounted: true);
  }

  String _priceText(
    BranchItemRecord? item,
    String currency, {
    required bool discounted,
  }) {
    final matches = item?.prices.where((price) => price.currency == currency);
    if (matches == null || matches.isEmpty) return '';
    final minor = discounted
        ? matches.first.discountedMinor
        : matches.first.originalMinor;
    if (minor == null) return '';
    return currency == 'USD' ? _formatUsdMinor(minor) : '$minor';
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final branchId = _branchId;
    if (branchId == null) return;
    final usdOriginal = _toMinor(_usdOriginal.text, 'USD');
    final usdDiscount = _toMinor(_usdDiscount.text, 'USD', optional: true);
    final lbpOriginal = _toMinor(_lbpOriginal.text, 'LBP');
    final lbpDiscount = _toMinor(_lbpDiscount.text, 'LBP', optional: true);
    if (usdOriginal == null ||
        lbpOriginal == null ||
        (_usdDiscount.text.trim().isNotEmpty && usdDiscount == null) ||
        (_lbpDiscount.text.trim().isNotEmpty && lbpDiscount == null)) {
      setState(() => _error = 'invalid');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _message = null;
    });
    try {
      final item = await _service.saveItem(
        branchId: branchId,
        productId: widget.productId,
        availability: _availability,
        substituteProductId: _substitute.text.trim().isEmpty
            ? null
            : int.parse(_substitute.text.trim()),
        exists: _item != null,
        prices: [
          BranchItemPrice(
            currency: 'USD',
            originalMinor: usdOriginal,
            discountedMinor: usdDiscount,
          ),
          BranchItemPrice(
            currency: 'LBP',
            originalMinor: lbpOriginal,
            discountedMinor: lbpDiscount,
          ),
        ],
      );
      if (!mounted) return;
      setState(() {
        _item = item;
        _saving = false;
        _message = AppLocalizations.of(context)!.branchItemSaved;
      });
      if (widget.canView) {
        final history = await _service.priceHistory(branchId, widget.productId);
        if (mounted) setState(() => _history = history);
      }
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = 'save';
        });
    }
  }

  Future<void> _delete() async {
    final branchId = _branchId;
    if (branchId == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _service.deleteItem(branchId, widget.productId);
      if (!mounted) return;
      setState(() {
        _item = null;
        _history = const [];
        _saving = false;
        _message = AppLocalizations.of(context)!.noBranchItems;
      });
      _fill(null);
    } on ApiClientException catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.statusCode == 404 ? 'notfound' : 'save';
        });
      }
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = 'save';
        });
    }
  }
}

String? _priceValidation(
  String? value,
  String currency,
  AppLocalizations l10n,
) {
  if (value == null || value.trim().isEmpty) return l10n.invalidPrice;
  final minor = _toMinor(value, currency);
  return minor == null || minor <= 0 ? l10n.invalidPrice : null;
}

String? _discountValidation(
  String? value,
  String originalText,
  String currency,
  AppLocalizations l10n,
) {
  if (value == null || value.trim().isEmpty) return null;
  final discount = _toMinor(value, currency);
  final original = _toMinor(originalText, currency);
  return discount == null ||
          discount < 0 ||
          original == null ||
          discount > original
      ? l10n.invalidPrice
      : null;
}

int? _toMinor(String value, String currency, {bool optional = false}) {
  if (value.trim().isEmpty) return optional ? null : null;
  final text = value.trim();
  final maxMinor = BigInt.parse('9223372036854775807');
  if (currency == 'LBP') {
    if (!RegExp(r'^\d+$').hasMatch(text)) return null;
    final value = BigInt.tryParse(text);
    return value == null || value > maxMinor ? null : value.toInt();
  }
  if (currency != 'USD' || !RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(text)) {
    return null;
  }
  final parts = text.split('.');
  final whole = BigInt.tryParse(parts.first);
  final fraction = BigInt.tryParse(
    parts.length == 1 ? '0' : parts.last.padRight(2, '0'),
  );
  if (whole == null || fraction == null) return null;
  final minor = whole * BigInt.from(100) + fraction;
  return minor > maxMinor ? null : minor.toInt();
}

String _displayMoney(int minor, String currency) =>
    currency == 'USD' ? '\$${_formatUsdMinor(minor)}' : '$minor LBP';

String _formatUsdMinor(int minor) {
  final amount = BigInt.from(minor).abs();
  final whole = amount ~/ BigInt.from(100);
  final fraction = (amount % BigInt.from(100)).toString().padLeft(2, '0');
  return '${minor < 0 ? '-' : ''}$whole.$fraction';
}
