import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/branch_items/branch_items_service.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/bulk_prices/bulk_branch_price_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

final class BulkBranchPriceOption {
  const BulkBranchPriceOption({required this.id, required this.name});
  final int id;
  final String name;
}

final class BulkBranchPriceProductOption {
  const BulkBranchPriceProductOption({
    required this.productId,
    required this.name,
  });
  final int productId;
  final String name;
}

final class BulkBranchPricePanel extends StatefulWidget {
  const BulkBranchPricePanel({
    super.key,
    required this.apiClient,
    required this.branches,
    required this.products,
    required this.canView,
    required this.canEdit,
  });

  final ApiClient apiClient;
  final List<BulkBranchPriceOption> branches;
  final List<BulkBranchPriceProductOption> products;
  final bool canView;
  final bool canEdit;

  @override
  State<BulkBranchPricePanel> createState() => _BulkBranchPricePanelState();
}

final class _BulkBranchPricePanelState extends State<BulkBranchPricePanel> {
  late final BulkBranchPriceService _service;
  final _reference = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  int? _branchId;
  List<BranchItemRecord> _items = const [];
  List<int> _visibleProductIds = const [];
  final _selected = <int>{};
  final _drafts = <int, _PriceDraft>{};
  bool _loading = false;
  bool _saving = false;
  String? _error;
  String? _message;

  @override
  void initState() {
    super.initState();
    _service = BulkBranchPriceService(widget.apiClient);
    if (widget.branches.isNotEmpty) {
      _branchId = widget.branches.first.id;
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant BulkBranchPricePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final productsChanged =
        oldWidget.products.length != widget.products.length ||
        oldWidget.products.asMap().entries.any((entry) {
          final next = widget.products[entry.key];
          return entry.value.productId != next.productId ||
              entry.value.name != next.name;
        });
    if (productsChanged ||
        oldWidget.canView != widget.canView ||
        !widget.branches.any((branch) => branch.id == _branchId)) {
      _branchId = widget.branches.isEmpty ? null : widget.branches.first.id;
      _load();
    }
  }

  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Card(
      key: const Key('admin-catalog-bulk-branch-prices'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.bulkPriceTitle,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (widget.branches.isEmpty)
                Text(l10n.bulkPriceNoSelection)
              else ...[
                DropdownButtonFormField<int>(
                  key: const Key('admin-bulk-price-branch'),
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
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_error == 'load')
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
                else if (_visibleProductIds.isEmpty)
                  Text(l10n.bulkPriceNoSelection)
                else ...[
                  if (widget.canEdit)
                    CheckboxListTile(
                      key: const Key('admin-bulk-price-select-all'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(l10n.bulkPriceSelectAll),
                      value: _selected.length == _visibleProductIds.length,
                      onChanged: _saving ? null : _selectAll,
                    ),
                  for (final productId in _visibleProductIds)
                    _PriceRow(
                      key: ValueKey('bulk-price-product-$productId'),
                      productId: productId,
                      productName: _productName(productId),
                      canEdit: widget.canEdit,
                      selected: _selected.contains(productId),
                      draft: _drafts[productId]!,
                      onSelected: (value) => _selectItem(productId, value),
                      onDraftChanged: (draft) {
                        setState(() => _drafts[productId] = draft);
                      },
                    ),
                  if (widget.canEdit) ...[
                    TextFormField(
                      key: const Key('admin-bulk-price-reference'),
                      controller: _reference,
                      maxLength: 128,
                      decoration: InputDecoration(
                        labelText: l10n.bulkPriceReference,
                      ),
                      validator: (value) =>
                          value == null ||
                              value.trim().isEmpty ||
                              value.trim().length > 128
                          ? l10n.bulkPriceReference
                          : null,
                    ),
                    if (_error == 'save')
                      Text(
                        l10n.branchItemError,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    if (_error == 'invalid')
                      Text(
                        l10n.invalidPrice,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    if (_selected.isEmpty && _error == 'selection')
                      Text(
                        l10n.bulkPriceNoSelection,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: FilledButton.icon(
                        key: const Key('admin-bulk-price-apply'),
                        onPressed: _saving ? null : _apply,
                        icon: const Icon(Icons.price_change_outlined),
                        label: Text(l10n.bulkPriceApply),
                      ),
                    ),
                  ],
                ],
              ],
              if (_saving) const LinearProgressIndicator(),
              if (_message != null) Text(_message!),
            ],
          ),
        ),
      ),
    );
  }

  String _productName(int productId) {
    final matches = widget.products.where(
      (product) => product.productId == productId,
    );
    return matches.isEmpty ? '$productId' : matches.first.name;
  }

  Future<void> _load() async {
    final branchId = _branchId;
    if (branchId == null) return;
    setState(() {
      _loading = true;
      _error = null;
      _message = null;
    });
    try {
      final items = widget.canView
          ? await _service.listBranchItems(branchId)
          : <BranchItemRecord>[];
      if (!mounted) return;
      final previousSelected = Set<int>.of(_selected);
      _items = items;
      _visibleProductIds = widget.canView
          ? items
                .where(
                  (item) =>
                      widget.products.any((p) => p.productId == item.productId),
                )
                .map((item) => item.productId)
                .toList(growable: false)
          : widget.products
                .map((product) => product.productId)
                .toList(growable: false);
      _selected
        ..clear()
        ..addAll(previousSelected.where(_visibleProductIds.contains));
      _drafts
        ..clear()
        ..addEntries(
          _visibleProductIds.map((id) {
            final matches = items.where((item) => item.productId == id);
            return MapEntry(
              id,
              matches.isEmpty
                  ? const _PriceDraft.empty()
                  : _PriceDraft.fromItem(matches.first),
            );
          }),
        );
      setState(() => _loading = false);
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = 'load';
        });
    }
  }

  Future<void> _selectBranch(int? branchId) async {
    if (branchId == null) return;
    setState(() {
      _branchId = branchId;
      _items = const [];
      _visibleProductIds = const [];
      _selected.clear();
      _drafts.clear();
    });
    await _load();
  }

  void _selectAll(bool? selected) {
    setState(() {
      _selected
        ..clear()
        ..addAll(selected == true ? _visibleProductIds : const <int>[]);
      _error = null;
    });
  }

  void _selectItem(int productId, bool? selected) {
    setState(() {
      if (selected == true) {
        _selected.add(productId);
      } else {
        _selected.remove(productId);
      }
      _error = null;
    });
  }

  Future<void> _apply() async {
    if (_selected.isEmpty) {
      setState(() => _error = 'selection');
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    final entries = <BranchItemPriceUpdate>[];
    for (final productId in _selected) {
      final draft = _drafts[productId]!;
      final usd = _parseMoney(draft.usdOriginal, draft.usdDiscount, 'USD');
      final lbp = _parseMoney(draft.lbpOriginal, draft.lbpDiscount, 'LBP');
      if (usd == null || lbp == null) {
        setState(() => _error = 'invalid');
        return;
      }
      entries.add(
        BranchItemPriceUpdate(productId: productId, prices: [usd, lbp]),
      );
    }
    final branchId = _branchId;
    if (branchId == null) return;
    setState(() {
      _saving = true;
      _error = null;
      _message = null;
    });
    try {
      final updated = await _service.updatePrices(
        branchId: branchId,
        changeReference: _reference.text,
        entries: entries,
      );
      if (!mounted) return;
      final updatedById = {for (final item in updated) item.productId: item};
      setState(() {
        _items = widget.canView
            ? [for (final item in _items) updatedById[item.productId] ?? item]
            : updated;
        _selected.clear();
        _drafts
          ..clear()
          ..addEntries(
            _visibleProductIds.map((id) {
              final item =
                  updatedById[id] ??
                  _items.where((value) => value.productId == id).firstOrNull;
              return MapEntry(
                id,
                item == null
                    ? const _PriceDraft.empty()
                    : _PriceDraft.fromItem(item),
              );
            }),
          );
        _saving = false;
        _message = AppLocalizations.of(context)!.bulkPriceApplied;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = 'save';
        });
    }
  }
}

final class _PriceDraft {
  const _PriceDraft.empty()
    : usdOriginal = '',
      usdDiscount = '',
      lbpOriginal = '',
      lbpDiscount = '';

  const _PriceDraft({
    required this.usdOriginal,
    required this.usdDiscount,
    required this.lbpOriginal,
    required this.lbpDiscount,
  });

  final String usdOriginal;
  final String usdDiscount;
  final String lbpOriginal;
  final String lbpDiscount;

  factory _PriceDraft.fromItem(BranchItemRecord item) {
    BranchItemPrice price(String currency) =>
        item.prices.firstWhere((value) => value.currency == currency);
    String format(BranchItemPrice value, {required bool discount}) {
      final minor = discount ? value.discountedMinor : value.originalMinor;
      if (minor == null) return '';
      return value.currency == 'USD' ? _formatUsdMinor(minor) : '$minor';
    }

    return _PriceDraft(
      usdOriginal: format(price('USD'), discount: false),
      usdDiscount: format(price('USD'), discount: true),
      lbpOriginal: format(price('LBP'), discount: false),
      lbpDiscount: format(price('LBP'), discount: true),
    );
  }
}

final class _PriceRow extends StatelessWidget {
  const _PriceRow({
    super.key,
    required this.productId,
    required this.productName,
    required this.canEdit,
    required this.selected,
    required this.draft,
    required this.onSelected,
    required this.onDraftChanged,
  });

  final int productId;
  final String productName;
  final bool canEdit;
  final bool selected;
  final _PriceDraft draft;
  final ValueChanged<bool?> onSelected;
  final ValueChanged<_PriceDraft> onDraftChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            CheckboxListTile(
              key: Key('bulk-price-select-$productId'),
              contentPadding: EdgeInsets.zero,
              title: Text(productName),
              value: selected,
              onChanged: canEdit ? onSelected : null,
            ),
            if (selected) ...[
              _moneyPair(
                'USD',
                draft.usdOriginal,
                draft.usdDiscount,
                l10n,
                (original, discount) => onDraftChanged(
                  _PriceDraft(
                    usdOriginal: original,
                    usdDiscount: discount,
                    lbpOriginal: draft.lbpOriginal,
                    lbpDiscount: draft.lbpDiscount,
                  ),
                ),
              ),
              _moneyPair(
                'LBP',
                draft.lbpOriginal,
                draft.lbpDiscount,
                l10n,
                (original, discount) => onDraftChanged(
                  _PriceDraft(
                    usdOriginal: draft.usdOriginal,
                    usdDiscount: draft.usdDiscount,
                    lbpOriginal: original,
                    lbpDiscount: discount,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _moneyPair(
    String currency,
    String original,
    String discount,
    AppLocalizations l10n,
    void Function(String, String) onChanged,
  ) => Row(
    children: [
      Expanded(
        child: TextFormField(
          key: Key('bulk-price-$currency-original-$productId'),
          initialValue: original,
          keyboardType: TextInputType.numberWithOptions(
            decimal: currency == 'USD',
          ),
          decoration: InputDecoration(
            labelText: '$currency ${l10n.originalPrice}',
          ),
          onChanged: (value) => onChanged(value, discount),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: TextFormField(
          key: Key('bulk-price-$currency-discount-$productId'),
          initialValue: discount,
          keyboardType: TextInputType.numberWithOptions(
            decimal: currency == 'USD',
          ),
          decoration: InputDecoration(
            labelText: '$currency ${l10n.discountedPrice}',
          ),
          onChanged: (value) => onChanged(original, value),
        ),
      ),
    ],
  );
}

BranchItemPrice? _parseMoney(
  String original,
  String discount,
  String currency,
) {
  int? minor(String value) {
    final text = value.trim();
    final maxMinor = BigInt.parse('9223372036854775807');
    if (currency == 'LBP') {
      if (!RegExp(r'^\d+$').hasMatch(text)) return null;
      final amount = BigInt.tryParse(text);
      return amount == null || amount > maxMinor ? null : amount.toInt();
    }
    if (!RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(text)) return null;
    final parts = text.split('.');
    final whole = BigInt.tryParse(parts.first);
    final fraction = BigInt.tryParse(
      parts.length == 1 ? '0' : parts.last.padRight(2, '0'),
    );
    if (whole == null || fraction == null) return null;
    final amount = whole * BigInt.from(100) + fraction;
    return amount > maxMinor ? null : amount.toInt();
  }

  final originalMinor = minor(original);
  final discountedMinor = discount.trim().isEmpty ? null : minor(discount);
  if (originalMinor == null ||
      originalMinor <= 0 ||
      (discount.trim().isNotEmpty &&
          (discountedMinor == null ||
              discountedMinor < 0 ||
              discountedMinor > originalMinor))) {
    return null;
  }
  return BranchItemPrice(
    currency: currency,
    originalMinor: originalMinor,
    discountedMinor: discountedMinor,
  );
}

String _formatUsdMinor(int minor) {
  final amount = BigInt.from(minor).abs();
  final whole = amount ~/ BigInt.from(100);
  final fraction = (amount % BigInt.from(100)).toString().padLeft(2, '0');
  return '${minor < 0 ? '-' : ''}$whole.$fraction';
}
