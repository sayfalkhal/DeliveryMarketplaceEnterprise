// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/features/customer_addresses/customer_addresses_service.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_cart_service.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/feature_copy.dart';

import 'customer_checkout_service.dart';

final class CustomerCheckoutScreen extends StatefulWidget {
  const CustomerCheckoutScreen({
    super.key,
    required this.apiClient,
    required this.addresses,
    required this.cartService,
  });

  final ApiClient apiClient;
  final CustomerAddressesGateway addresses;
  final CustomerCartService cartService;

  @override
  State<CustomerCheckoutScreen> createState() => _CustomerCheckoutScreenState();
}

final class _CustomerCheckoutScreenState extends State<CustomerCheckoutScreen> {
  late final CustomerCheckoutService _checkout = CustomerCheckoutService(
    widget.apiClient,
  );
  CustomerCheckoutOptions? _options;
  List<CustomerAddress> _addresses = const [];
  CustomerCart? _cart;
  CustomerCheckoutQuote? _quote;
  CustomerCheckoutValidation? _validation;
  int? _addressId;
  String? _currency;
  String? _paymentMethod;
  String? _paymentCurrency;
  String? _deliveryTimingMode;
  int? _scheduleWindowIndex;
  bool _loading = true;
  bool _working = false;
  bool _failed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
      _error = null;
    });
    try {
      final results = await Future.wait<Object>([
        _checkout.readOptions(),
        widget.addresses.listOwnAddresses(),
        widget.cartService.read(),
      ]);
      if (!mounted) return;
      final options = results[0] as CustomerCheckoutOptions;
      final addresses = results[1] as List<CustomerAddress>;
      final cart = results[2] as CustomerCart;
      final settingsChanged =
          _options != null &&
          _options!.settingsRevision != options.settingsRevision;
      setState(() {
        _options = options;
        _addresses = addresses;
        _cart = cart;
        if (!addresses.any((item) => item.addressId == _addressId)) {
          _addressId = null;
        }
        if (!options.reportCurrencies.contains(_currency)) {
          _currency = null;
        }
        if (settingsChanged ||
            !options.paymentMethods.contains(_paymentMethod)) {
          _paymentMethod = null;
        }
        if (settingsChanged ||
            !options.paymentCurrencies.contains(_paymentCurrency)) {
          _paymentCurrency = null;
        }
        if (settingsChanged ||
            !options.deliveryTimingModes.contains(_deliveryTimingMode)) {
          _deliveryTimingMode = null;
          _scheduleWindowIndex = null;
        } else if (_scheduleWindowIndex != null &&
            _scheduleWindowIndex! >= options.windows.length) {
          _scheduleWindowIndex = null;
        }
        _quote = null;
        _validation = null;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  Future<void> _createQuote() async {
    final cart = _cart;
    final addressId = _addressId;
    final currency = _currency;
    if (_working || cart == null || addressId == null || currency == null) {
      return;
    }
    if (cart.customLines.isNotEmpty) {
      setState(
        () => _error = featureCopy(
          context,
          'Custom item pricing is unknown. Remove custom items before requesting a quote.',
          'سعر العناصر المخصصة غير معروف. أزل العناصر المخصصة قبل طلب التسعير.',
        ),
      );
      return;
    }
    setState(() {
      _working = true;
      _error = null;
      _validation = null;
    });
    try {
      final quote = await _checkout.createQuote(
        expectedCartVersion: cart.version,
        customerAddressId: addressId,
        reportCurrency: currency,
      );
      if (!mounted) return;
      setState(() {
        _quote = quote;
        _working = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = featureCopy(
          context,
          'A trusted quote could not be created. Refresh the cart and try again.',
          'تعذر إنشاء تسعير موثوق. حدّث السلة وحاول مجدداً.',
        );
      });
    }
  }

  Future<void> _validateQuote() async {
    final quote = _quote;
    final cart = _cart;
    final addressId = _addressId;
    if (_working || quote == null || cart == null || addressId == null) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final validation = await _checkout.validateQuote(
        quoteId: quote.quoteId,
        expectedCartVersion: cart.version,
        customerAddressId: addressId,
      );
      if (!mounted) return;
      setState(() {
        _validation = validation;
        _working = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _validation = null;
        _error = featureCopy(
          context,
          'Quote freshness could not be confirmed. Request a new quote.',
          'تعذر التأكد من حداثة التسعير. اطلب تسعيراً جديداً.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = _options;
    final cart = _cart;
    final locale = Localizations.localeOf(context).languageCode;
    return Scaffold(
      appBar: AppBar(
        title: Text(featureCopy(context, 'Review order', 'مراجعة الطلب')),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _failed || options == null || cart == null
          ? _loadError()
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_addresses.isEmpty)
                  _notice(
                    'customer-checkout-no-address',
                    featureCopy(
                      context,
                      'Add a saved delivery address before requesting a quote.',
                      'أضف عنوان توصيل محفوظاً قبل طلب التسعير.',
                    ),
                  )
                else
                  DropdownButtonFormField<int>(
                    key: const Key('customer-checkout-address'),
                    initialValue: _addressId,
                    decoration: InputDecoration(
                      labelText: featureCopy(
                        context,
                        'Delivery address',
                        'عنوان التوصيل',
                      ),
                    ),
                    items: [
                      for (final address in _addresses)
                        DropdownMenuItem<int>(
                          value: address.addressId,
                          child: Text(
                            '${address.label}: ${address.addressText}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _working
                        ? null
                        : (value) => setState(() {
                            _addressId = value;
                            _quote = null;
                            _validation = null;
                          }),
                  ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const Key('customer-checkout-currency'),
                  initialValue: _currency,
                  decoration: InputDecoration(
                    labelText: featureCopy(
                      context,
                      'Quote currency',
                      'عملة التسعير',
                    ),
                  ),
                  items: [
                    for (final currency in options.reportCurrencies)
                      DropdownMenuItem(value: currency, child: Text(currency)),
                  ],
                  onChanged: _working
                      ? null
                      : (value) => setState(() {
                          _currency = value;
                          _quote = null;
                          _validation = null;
                        }),
                ),
                const SizedBox(height: 16),
                _checkoutChoices(options),
                const SizedBox(height: 16),
                Text(
                  featureCopy(context, 'Cart contents', 'محتويات السلة'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (cart.lines.isEmpty && cart.customLines.isEmpty)
                  _notice(
                    'customer-checkout-empty-cart',
                    featureCopy(context, 'The cart is empty.', 'السلة فارغة.'),
                  ),
                for (final line in cart.lines)
                  ListTile(
                    key: Key('customer-checkout-cart-line-${line.cartLineId}'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(line.productName(locale)),
                    subtitle: Text(line.storeName(locale)),
                    trailing: Text('× ${line.quantity}'),
                  ),
                if (cart.customLines.isNotEmpty)
                  _notice(
                    'customer-checkout-custom-pricing-blocked',
                    featureCopy(
                      context,
                      'Custom item pricing is unknown. A quote cannot be requested for this cart.',
                      'سعر العناصر المخصصة غير معروف. لا يمكن طلب تسعير لهذه السلة.',
                    ),
                  ),
                for (final line in cart.customLines)
                  ListTile(
                    key: Key(
                      'customer-checkout-custom-line-${line.customLineId}',
                    ),
                    contentPadding: EdgeInsets.zero,
                    title: Text(_customLineTitle(line)),
                    subtitle: Text(line.sourceStoreName),
                    trailing: Text('× ${line.quantity}'),
                  ),
                const SizedBox(height: 12),
                if (_error != null) _notice('customer-checkout-error', _error!),
                if (_quote != null) ...[
                  _quoteReview(_quote!, locale),
                  if (_validation == null)
                    OutlinedButton(
                      key: const Key('customer-checkout-validate-quote'),
                      onPressed: _working ? null : _validateQuote,
                      child: Text(
                        featureCopy(
                          context,
                          'Check quote freshness',
                          'تحقق من حداثة التسعير',
                        ),
                      ),
                    )
                  else
                    _notice(
                      'customer-checkout-quote-validation',
                      _validation!.isCurrent
                          ? featureCopy(
                              context,
                              'Quote is current as of the last check.',
                              'التسعير حديث وفق آخر تحقق.',
                            )
                          : featureCopy(
                              context,
                              'Quote is stale. Request a new quote before proceeding.',
                              'التسعير قديم. اطلب تسعيراً جديداً قبل المتابعة.',
                            ),
                    ),
                ],
                const SizedBox(height: 12),
                const SizedBox(height: 12),
                FilledButton(
                  key: const Key('customer-checkout-request-quote'),
                  onPressed:
                      _working ||
                          _addressId == null ||
                          _currency == null ||
                          cart.lines.isEmpty ||
                          cart.customLines.isNotEmpty
                      ? null
                      : _createQuote,
                  child: Text(
                    _working
                        ? featureCopy(context, 'Please wait…', 'يرجى الانتظار…')
                        : featureCopy(
                            context,
                            'Get trusted quote',
                            'اطلب تسعيراً موثوقاً',
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  key: const Key('customer-checkout-confirm-disabled'),
                  onPressed: null,
                  child: Text(
                    featureCopy(
                      context,
                      'Order confirmation unavailable',
                      'تأكيد الطلب غير متاح',
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _checkoutChoices(CustomerCheckoutOptions options) {
    final hasPayment =
        options.paymentMethods.isNotEmpty &&
        options.paymentCurrencies.isNotEmpty;
    final hasTiming = options.deliveryTimingModes.isNotEmpty;
    final showWindows = _deliveryTimingMode == 'scheduled';
    final windowChoices = options.windows;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!hasPayment)
          _notice(
            'customer-checkout-payment-unavailable',
            featureCopy(
              context,
              'No payment option is enabled for this checkout.',
              'لا توجد طريقة دفع مفعّلة لهذا الطلب.',
            ),
          )
        else ...[
          DropdownButtonFormField<String>(
            key: const Key('customer-checkout-payment-method'),
            initialValue: _paymentMethod,
            decoration: InputDecoration(
              labelText: featureCopy(context, 'Payment method', 'طريقة الدفع'),
            ),
            items: [
              for (final method in options.paymentMethods)
                DropdownMenuItem(
                  value: method,
                  child: Text(
                    method == 'cash_on_delivery'
                        ? featureCopy(
                            context,
                            'Cash on delivery',
                            'الدفع النقدي عند التسليم',
                          )
                        : method,
                  ),
                ),
            ],
            onChanged: _working
                ? null
                : (value) => setState(() {
                    _paymentMethod = value;
                    _quote = null;
                    _validation = null;
                  }),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: const Key('customer-checkout-payment-currency'),
            initialValue: _paymentCurrency,
            decoration: InputDecoration(
              labelText: featureCopy(context, 'Payment currency', 'عملة الدفع'),
            ),
            items: [
              for (final currency in options.paymentCurrencies)
                DropdownMenuItem(value: currency, child: Text(currency)),
            ],
            onChanged: _working
                ? null
                : (value) => setState(() {
                    _paymentCurrency = value;
                    _quote = null;
                    _validation = null;
                  }),
          ),
        ],
        const SizedBox(height: 12),
        if (!hasTiming)
          _notice(
            'customer-checkout-schedule-unavailable',
            featureCopy(
              context,
              'No delivery timing option is enabled for this checkout.',
              'لا يوجد خيار وقت توصيل مفعّل لهذا الطلب.',
            ),
          )
        else
          DropdownButtonFormField<String>(
            key: const Key('customer-checkout-delivery-timing'),
            initialValue: _deliveryTimingMode,
            decoration: InputDecoration(
              labelText: featureCopy(context, 'Delivery timing', 'وقت التوصيل'),
            ),
            items: [
              for (final mode in options.deliveryTimingModes)
                DropdownMenuItem(
                  value: mode,
                  child: Text(
                    mode == 'immediate'
                        ? featureCopy(context, 'Immediate', 'فوري')
                        : featureCopy(context, 'Scheduled', 'مجدول'),
                  ),
                ),
            ],
            onChanged: _working
                ? null
                : (value) => setState(() {
                    _deliveryTimingMode = value;
                    _scheduleWindowIndex = null;
                    _quote = null;
                    _validation = null;
                  }),
          ),
        if (showWindows) ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            key: const Key('customer-checkout-scheduled-window'),
            initialValue: _scheduleWindowIndex,
            decoration: InputDecoration(
              labelText: featureCopy(
                context,
                'Available delivery window',
                'نافذة التوصيل المتاحة',
              ),
              helperText: featureCopy(
                context,
                'Times use ${options.timezone}; minimum notice ${options.minimumLeadMinutes} minutes; book up to ${options.maximumBookingDays} days ahead. The server validates the selected date at confirmation.',
                'الأوقات وفق ${options.timezone}؛ أقل مهلة ${options.minimumLeadMinutes} دقيقة والحجز حتى ${options.maximumBookingDays} يوماً مسبقاً. يتحقق الخادم من التاريخ عند التأكيد.',
              ),
            ),
            items: [
              for (var index = 0; index < windowChoices.length; index++)
                DropdownMenuItem(
                  value: index,
                  child: Text(
                    '${featureCopy(context, 'Weekday', 'يوم')} ${windowChoices[index].weekday}: ${windowChoices[index].startLocal}–${windowChoices[index].endLocal}',
                  ),
                ),
            ],
            onChanged: _working
                ? null
                : (value) => setState(() {
                    _scheduleWindowIndex = value;
                    _quote = null;
                    _validation = null;
                  }),
          ),
        ],
      ],
    );
  }

  Widget _quoteReview(CustomerCheckoutQuote quote, String locale) {
    return Card(
      key: const Key('customer-checkout-quote-review'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(featureCopy(context, 'Server quote', 'تسعير الخادم')),
            for (final line in quote.itemLines)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(line.name(locale)),
                subtitle: Text('× ${line.quantity}'),
                trailing: Text(
                  _money(line.lineSubtotalMinor, quote.currency, locale),
                ),
              ),
            _totalRow(
              featureCopy(context, 'Items', 'العناصر'),
              quote.itemSubtotalMinor,
              quote.currency,
              locale,
            ),
            _totalRow(
              featureCopy(context, 'Delivery', 'التوصيل'),
              quote.deliveryFeeMinor,
              quote.currency,
              locale,
            ),
            _totalRow(
              featureCopy(context, 'Discount', 'الخصم'),
              quote.discountMinor,
              quote.currency,
              locale,
            ),
            const Divider(),
            _totalRow(
              featureCopy(context, 'Total', 'الإجمالي'),
              quote.totalMinor,
              quote.currency,
              locale,
              emphasized: true,
            ),
            Text(
              featureCopy(
                context,
                'Quote ID ${quote.quoteId}. This is a review only; it does not place an order.',
                'رقم التسعير ${quote.quoteId}. هذه مراجعة فقط ولا تنشئ طلباً.',
              ),
              key: const Key('customer-checkout-quote-id'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _totalRow(
    String label,
    BigInt amount,
    String currency,
    String locale, {
    bool emphasized = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label),
        Text(
          _money(amount, currency, locale),
          style: emphasized
              ? const TextStyle(fontWeight: FontWeight.bold)
              : null,
        ),
      ],
    ),
  );

  String _money(BigInt minor, String currency, String locale) {
    if (currency == 'USD') {
      final digits = minor.toString().padLeft(3, '0');
      final splitAt = digits.length - 2;
      return '$currency ${digits.substring(0, splitAt)}.${digits.substring(splitAt)}';
    }
    return '$currency ${minor.toString()}';
  }

  String _customLineTitle(CustomerCustomCartLine line) {
    final description = line.description?.trim();
    return description == null || description.isEmpty
        ? line.sourceStoreName
        : description;
  }

  Widget _loadError() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            featureCopy(
              context,
              'Checkout review could not be loaded.',
              'تعذر تحميل مراجعة الطلب.',
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            key: const Key('customer-checkout-retry'),
            onPressed: _load,
            child: Text(featureCopy(context, 'Retry', 'إعادة المحاولة')),
          ),
        ],
      ),
    ),
  );

  Widget _notice(String key, String text) => Container(
    key: Key(key),
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    margin: const EdgeInsets.symmetric(vertical: 4),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(text),
  );
}
