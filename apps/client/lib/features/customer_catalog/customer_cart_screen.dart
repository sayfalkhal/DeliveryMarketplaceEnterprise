import 'package:delivery_marketplace_client/features/customer_catalog/customer_cart_service.dart';
import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:intl/intl.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/feature_copy.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

final class CustomerCartScreen extends StatefulWidget {
  const CustomerCartScreen({super.key, required this.service});
  final CustomerCartService service;

  @override
  State<CustomerCartScreen> createState() => _CustomerCartScreenState();
}

final class _CustomerCartScreenState extends State<CustomerCartScreen> {
  CustomerCart? _cart;
  bool _loading = true;
  bool _working = false;
  bool _failed = false;
  String? _message;
  final Map<int, String> _noteDrafts = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
      _message = null;
    });
    try {
      final cart = await widget.service.read();
      if (mounted)
        setState(() {
          _cart = cart;
          _loading = false;
          _message = null;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _failed = true;
        });
    }
  }

  Future<void> _change(
    CustomerCartLine line, {
    int? quantity,
    String? note,
    bool remove = false,
  }) async {
    final cart = _cart;
    if (cart == null) return;
    setState(() => _working = true);
    try {
      final updated = remove
          ? await widget.service.remove(version: cart.version, line: line)
          : await widget.service.update(
              version: cart.version,
              line: line,
              quantity: quantity ?? line.quantity,
              customerNote: note ?? line.customerNote,
            );
      if (mounted)
        setState(() {
          _cart = updated;
          _working = false;
          _failed = false;
          _message = null;
          if (note != null) _noteDrafts.remove(line.cartLineId);
        });
    } catch (error) {
      if (error is ApiClientException && error.statusCode == 409) {
        try {
          final latest = await widget.service.read();
          if (mounted) {
            setState(() {
              _cart = latest;
              _working = false;
              _failed = false;
              _message = featureCopy(
                context,
                'Cart changed elsewhere. Review it and retry.',
                'تغيرت السلة في مكان آخر. راجعها ثم أعد المحاولة.',
              );
            });
          }
          return;
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _working = false;
          _failed = true;
          _message = featureCopy(
            context,
            'Could not update the cart. Refresh and retry.',
            'تعذر تحديث السلة. حدّثها ثم أعد المحاولة.',
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).languageCode;
    final cart = _cart;
    return Scaffold(
      appBar: AppBar(title: Text(featureCopy(context, 'Your cart', 'سلتك'))),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(
                key: Key('customer-cart-loading'),
              ),
            )
          : _failed && cart == null
          ? Center(
              child: Text(
                featureCopy(context, 'Cart unavailable', 'السلة غير متاحة'),
              ),
            )
          : cart == null || cart.lines.isEmpty
          ? Center(
              child: Text(
                featureCopy(context, 'Your cart is empty.', 'السلة فارغة.'),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_message != null)
                  Row(
                    children: [
                      Expanded(child: Text(_message!)),
                      TextButton.icon(
                        key: const Key('customer-cart-refresh'),
                        onPressed: _working ? null : _load,
                        icon: const Icon(Icons.refresh),
                        label: Text(featureCopy(context, 'Refresh', 'تحديث')),
                      ),
                    ],
                  ),
                for (final line in cart.lines)
                  Card(
                    key: Key('customer-cart-line-${line.cartLineId}'),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${line.productName(locale)} · ${line.storeName(locale)}',
                          ),
                          Text(line.branchAddress),
                          if (!line.available)
                            Text(
                              featureCopy(
                                context,
                                'Currently unavailable; remove it or refresh.',
                                'غير متاح حالياً؛ احذف الصنف أو حدّث السلة.',
                              ),
                            )
                          else
                            for (final price in line.prices)
                              Text(_formattedPrice(price, locale)),
                          Row(
                            children: [
                              IconButton(
                                key: Key(
                                  'customer-cart-decrease-${line.cartLineId}',
                                ),
                                onPressed: _working || line.quantity <= 1
                                    ? null
                                    : () => _change(
                                        line,
                                        quantity: line.quantity - 1,
                                      ),
                                icon: const Icon(Icons.remove),
                              ),
                              Text(
                                '${line.quantity}',
                                key: Key(
                                  'customer-cart-quantity-${line.cartLineId}',
                                ),
                              ),
                              IconButton(
                                key: Key(
                                  'customer-cart-increase-${line.cartLineId}',
                                ),
                                onPressed: _working || line.quantity >= 99
                                    ? null
                                    : () => _change(
                                        line,
                                        quantity: line.quantity + 1,
                                      ),
                                icon: const Icon(Icons.add),
                              ),
                              const Spacer(),
                              IconButton(
                                key: Key(
                                  'customer-cart-remove-${line.cartLineId}',
                                ),
                                onPressed: _working
                                    ? null
                                    : () => _change(line, remove: true),
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          ),
                          TextFormField(
                            key: Key('customer-cart-note-${line.cartLineId}'),
                            initialValue:
                                _noteDrafts[line.cartLineId] ??
                                line.customerNote,
                            maxLength: 500,
                            decoration: InputDecoration(
                              labelText: featureCopy(
                                context,
                                'Item note',
                                'ملاحظة الصنف',
                              ),
                            ),
                            onChanged: (value) =>
                                _noteDrafts[line.cartLineId] = value,
                          ),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: TextButton(
                              key: Key(
                                'customer-cart-save-note-${line.cartLineId}',
                              ),
                              onPressed: _working
                                  ? null
                                  : () => _change(
                                      line,
                                      note:
                                          _noteDrafts[line.cartLineId] ??
                                          line.customerNote,
                                    ),
                              child: Text(
                                featureCopy(
                                  context,
                                  'Save note',
                                  'حفظ الملاحظة',
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                Text(
                  featureCopy(
                    context,
                    'Prices and availability are checked by the server and can change before pricing.',
                    'يتحقق الخادم من الأسعار والتوفر وقد تتغير قبل التسعير.',
                  ),
                ),
              ],
            ),
    );
  }

  String _formattedPrice(CustomerCartPrice price, String locale) {
    final formatter = NumberFormat.decimalPattern(locale);
    final amount = price.effectiveUnitPriceMinor;
    if (price.currency != 'USD') {
      return '${formatter.format(amount.toInt())} ${price.currency}';
    }
    final whole = amount ~/ BigInt.from(100);
    final fraction = (amount % BigInt.from(100)).toString().padLeft(2, '0');
    return '${formatter.format(whole.toInt())}${formatter.symbols.DECIMAL_SEP}$fraction ${price.currency}';
  }
}
