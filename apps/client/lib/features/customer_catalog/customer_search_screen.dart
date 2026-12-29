import 'package:delivery_marketplace_client/features/customer_catalog/customer_search_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

final class CustomerSearchScreen extends StatefulWidget {
  const CustomerSearchScreen({super.key, required this.service});

  final CustomerSearchService service;

  @override
  State<CustomerSearchScreen> createState() => _CustomerSearchScreenState();
}

final class _CustomerSearchScreenState extends State<CustomerSearchScreen> {
  final _query = TextEditingController();
  List<CustomerSearchResult> _results = const [];
  List<CustomerSearchResult>? _comparison;
  final Set<int> _selectedProductIds = {};
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() {
      _loading = true;
      _error = null;
      _comparison = null;
      _selectedProductIds.clear();
    });
    try {
      final rows = await widget.service.search(_query.text);
      if (!mounted) return;
      setState(() {
        _results = rows;
        _loading = false;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = 'load';
        });
    }
  }

  Future<void> _compare() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.service.compare(_selectedProductIds.toList());
      if (!mounted) return;
      setState(() {
        _comparison = rows;
        _loading = false;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = 'compare';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).languageCode;
    final rows = _comparison ?? _results;
    return Scaffold(
      key: const Key('customer-search-screen'),
      appBar: AppBar(title: Text(l10n.customerSearchTitle)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('customer-search-query'),
                      controller: _query,
                      textDirection: Directionality.of(context),
                      decoration: InputDecoration(
                        labelText: l10n.customerSearchHint,
                        prefixIcon: const Icon(Icons.search),
                      ),
                      onSubmitted: (_) => _search(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const Key('customer-search-submit'),
                    onPressed: _loading ? null : _search,
                    child: Text(l10n.customerSearchAction),
                  ),
                ],
              ),
              if (_results.length > 1 && _comparison == null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton.tonal(
                    key: const Key('customer-search-compare'),
                    onPressed: _loading || _selectedProductIds.length < 2
                        ? null
                        : _compare,
                    child: Text(l10n.customerCompareSelected),
                  ),
                ),
              if (_loading)
                const Center(
                  child: CircularProgressIndicator(
                    key: Key('customer-search-loading'),
                  ),
                ),
              if (_error == 'load')
                Text(
                  l10n.customerSearchFailed,
                  key: const Key('customer-search-error'),
                ),
              if (_error == 'compare')
                Text(
                  l10n.customerCompareFailed,
                  key: const Key('customer-compare-error'),
                ),
              if (!_loading &&
                  _error == null &&
                  _results.isNotEmpty &&
                  rows.isEmpty)
                Text(
                  l10n.customerSearchEmpty,
                  key: const Key('customer-search-empty'),
                ),
              if (_comparison != null)
                Text(
                  l10n.customerComparisonTitle,
                  key: const Key('customer-comparison-title'),
                ),
              for (final row in rows)
                Card(
                  key: Key(
                    'customer-search-result-${row.productId}-${row.storeId}-${row.branchId}',
                  ),
                  child: ListTile(
                    leading: _comparison == null
                        ? Checkbox(
                            value: _selectedProductIds.contains(row.productId),
                            onChanged: (selected) => setState(() {
                              if (selected == true)
                                _selectedProductIds.add(row.productId);
                              else
                                _selectedProductIds.remove(row.productId);
                            }),
                          )
                        : null,
                    title: Text(row.productName(locale)),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${row.storeName(locale)} · ${row.branchAddress}'),
                        Text(
                          row.isAvailable
                              ? l10n.customerAvailable
                              : l10n.customerUnavailable,
                        ),
                        if (row.prices.isEmpty)
                          Text(l10n.customerPriceUnavailable),
                        for (final price in row.prices)
                          _SearchPriceLine(
                            price: price,
                            locale: locale,
                            l10n: l10n,
                          ),
                      ],
                    ),
                  ),
                ),
              if (_results.isEmpty && !_loading && _error == null)
                Text(
                  l10n.customerSearchEmpty,
                  key: const Key('customer-search-empty'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

final class _SearchPriceLine extends StatelessWidget {
  const _SearchPriceLine({
    required this.price,
    required this.locale,
    required this.l10n,
  });

  final CustomerSearchPrice price;
  final String locale;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final currency = price.currency == 'USD'
        ? l10n.customerUsdCurrency
        : l10n.customerLbpCurrency;
    final original = _format(price.originalMinor);
    if (price.discountedMinor == null ||
        price.discountedMinor! >= price.originalMinor) {
      return Text('$currency $original');
    }
    return Wrap(
      spacing: 6,
      children: [
        Text('${l10n.customerOriginalPrice}: $currency $original'),
        Text(
          '${l10n.customerDiscountedPrice}: $currency ${_format(price.discountedMinor!)}',
          style: TextStyle(color: Theme.of(context).colorScheme.primary),
        ),
      ],
    );
  }

  String _format(int minor) {
    final number = NumberFormat.decimalPattern(locale);
    if (price.currency != 'USD') return number.format(minor);
    final whole = minor ~/ 100;
    final fractional = (minor % 100).toString().padLeft(2, '0');
    return '${number.format(whole)}${number.symbols.DECIMAL_SEP}$fractional';
  }
}
