// ignore_for_file: deprecated_member_use
import 'dart:convert';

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
  final TextEditingController _couponCodeController = TextEditingController();
  CustomerCheckoutOptions? _options;
  List<CustomerAddress> _addresses = const [];
  CustomerCart? _cart;
  CustomerCheckoutQuote? _quote;
  CustomerCheckoutValidation? _validation;
  CustomerCheckoutConfirmedOrder? _confirmedOrder;
  CustomerCheckoutPricingRequest? _pricingRequest;
  int? _addressId;
  String? _currency;
  String? _paymentMethod;
  String? _paymentCurrency;
  String? _deliveryTimingMode;
  int? _scheduleWindowIndex;
  DateTime? _scheduledDate;
  TimeOfDay? _scheduledTime;
  String? _confirmIdempotencyKey;
  String? _confirmFingerprint;
  String? _pricingIdempotencyKey;
  String? _pricingFingerprint;
  bool _loading = true;
  bool _working = false;
  bool _failed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _couponCodeController.dispose();
    super.dispose();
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
          _scheduledDate = null;
          _scheduledTime = null;
        } else if (_scheduleWindowIndex != null &&
            _scheduleWindowIndex! >= options.windows.length) {
          _scheduleWindowIndex = null;
          _scheduledDate = null;
          _scheduledTime = null;
        }
        if (settingsChanged) {
          _pricingRequest = null;
          _pricingIdempotencyKey = null;
          _pricingFingerprint = null;
          _confirmIdempotencyKey = null;
          _confirmFingerprint = null;
        }
        if (_pricingRequest != null &&
            !_pricingRequestMatches(
              cart,
              addressId: _addressId,
              reportCurrency: _currency,
            )) {
          _pricingRequest = null;
          _pricingIdempotencyKey = null;
          _pricingFingerprint = null;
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
    if (cart.customLines.isNotEmpty &&
        !_pricedRequestMatches(
          cart,
          addressId: addressId,
          reportCurrency: currency,
        )) {
      setState(
        () => _error = featureCopy(
          context,
          'Custom items need an approved staff price before a trusted quote can be requested.',
          'تحتاج الأصناف المخصصة إلى سعر موثوق من موظف مخوّل قبل طلب تسعير موثوق.',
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
        couponCode: _couponCodeController.text.trim().isEmpty
            ? null
            : _couponCodeController.text.trim(),
        pricingRequestId: cart.customLines.isEmpty
            ? null
            : _pricingRequest!.requestId,
        pricingRequestRevision: cart.customLines.isEmpty
            ? null
            : _pricingRequest!.revision,
      );
      if (!mounted) return;
      setState(() {
        _quote = quote;
        _validation = null;
        _confirmIdempotencyKey = null;
        _confirmFingerprint = null;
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
      key: const Key('customer-checkout-screen'),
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
                    onChanged: _selectionLocked
                        ? null
                        : (value) => setState(() {
                            _addressId = value;
                            _quote = null;
                            _validation = null;
                            _pricingRequest = null;
                            _pricingIdempotencyKey = null;
                            _pricingFingerprint = null;
                            _resetConfirmationKey();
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
                  onChanged: _selectionLocked
                      ? null
                      : (value) => setState(() {
                          _currency = value;
                          _quote = null;
                          _validation = null;
                          _pricingRequest = null;
                          _pricingIdempotencyKey = null;
                          _pricingFingerprint = null;
                          _resetConfirmationKey();
                        }),
                ),
                const SizedBox(height: 16),
                _checkoutChoices(options),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('customer-checkout-coupon-code'),
                  controller: _couponCodeController,
                  enabled: !_selectionLocked,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: featureCopy(
                      context,
                      'Coupon code',
                      'رمز القسيمة',
                    ),
                    helperText: featureCopy(
                      context,
                      'The server checks eligibility when you request a trusted quote.',
                      'يتحقق الخادم من الأهلية عند طلب تسعير موثوق.',
                    ),
                  ),
                  onChanged: (_) => setState(() {
                    _quote = null;
                    _validation = null;
                    _resetConfirmationKey();
                  }),
                ),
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
                      options.customItemPricingPolicy == 'pending_pricing'
                          ? 'Custom items need a scoped staff price, a new trusted quote, and your explicit approval before confirmation.'
                          : 'Custom item pricing is unknown. Confirmation stays blocked until a trusted price is available.',
                      options.customItemPricingPolicy == 'pending_pricing'
                          ? 'تحتاج الأصناف المخصصة إلى سعر من موظف مخوّل وتسعير موثوق جديد وموافقتك الصريحة قبل التأكيد.'
                          : 'سعر الأصناف المخصصة غير معروف. يبقى التأكيد ممنوعاً حتى اعتماد سعر موثوق.',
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
                if (cart.customLines.isNotEmpty &&
                    options.customItemPricingPolicy == 'pending_pricing')
                  _customPricingRequestCard(cart, options),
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
                          (cart.customLines.isNotEmpty &&
                              !_pricedRequestMatches(
                                cart,
                                addressId: _addressId,
                                reportCurrency: _currency,
                              ))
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
                  onPressed: _canConfirm(options, cart) ? _confirmOrder : null,
                  child: Text(
                    _confirmedOrder != null
                        ? featureCopy(
                            context,
                            'Order confirmed',
                            'تم تأكيد الطلب',
                          )
                        : _canConfirm(options, cart)
                        ? featureCopy(context, 'Confirm order', 'تأكيد الطلب')
                        : featureCopy(
                            context,
                            'Review the current quote and complete all choices before confirmation',
                            'راجع التسعير الحالي وأكمل جميع الخيارات قبل التأكيد',
                          ),
                  ),
                ),
                if (_confirmedOrder != null)
                  _confirmedOrderCard(_confirmedOrder!, locale),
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
            onChanged: _selectionLocked
                ? null
                : (value) => setState(() {
                    _paymentMethod = value;
                    _quote = null;
                    _validation = null;
                    _resetConfirmationKey();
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
            onChanged: _selectionLocked
                ? null
                : (value) => setState(() {
                    _paymentCurrency = value;
                    _quote = null;
                    _validation = null;
                    _resetConfirmationKey();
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
            onChanged: _selectionLocked
                ? null
                : (value) => setState(() {
                    _deliveryTimingMode = value;
                    _scheduleWindowIndex = null;
                    _scheduledDate = null;
                    _scheduledTime = null;
                    _quote = null;
                    _validation = null;
                    _resetConfirmationKey();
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
            onChanged: _selectionLocked
                ? null
                : (value) => setState(() {
                    _scheduleWindowIndex = value;
                    _scheduledDate = null;
                    _scheduledTime = null;
                    _quote = null;
                    _validation = null;
                    _resetConfirmationKey();
                  }),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('customer-checkout-scheduled-date-time'),
            onPressed: _selectionLocked || _scheduleWindowIndex == null
                ? null
                : () => _chooseScheduledDateTime(options),
            icon: const Icon(Icons.event),
            label: Text(
              _scheduledLocalValue == null
                  ? featureCopy(
                      context,
                      'Choose date and time',
                      'اختر التاريخ والوقت',
                    )
                  : featureCopy(
                      context,
                      'Scheduled for $_scheduledLocalValue (Asia/Beirut)',
                      'موعد التوصيل $_scheduledLocalValue (Asia/Beirut)',
                    ),
            ),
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
            if (quote.coupon case final coupon?)
              ListTile(
                key: const Key('customer-checkout-coupon-applied'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  featureCopy(
                    context,
                    'Coupon ${coupon.code}',
                    'قسيمة ${coupon.code}',
                  ),
                ),
                subtitle: Text(
                  featureCopy(
                    context,
                    'Included in the total discount',
                    'مشمولة ضمن إجمالي الخصم',
                  ),
                ),
                trailing: Text(
                  _money(coupon.customerDiscountMinor, coupon.currency, locale),
                ),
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

  bool get _selectionLocked => _working || _confirmedOrder != null;

  String? get _scheduledLocalValue {
    final date = _scheduledDate;
    final time = _scheduledTime;
    if (date == null || time == null) return null;
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$year-$month-$day'
        'T$hour:$minute';
  }

  bool _canConfirm(CustomerCheckoutOptions options, CustomerCart cart) {
    final quote = _quote;
    final addressId = _addressId;
    if (_working ||
        _confirmedOrder != null ||
        !options.confirmationAvailable ||
        quote == null ||
        _validation?.isCurrent != true ||
        cart.version < 0 ||
        addressId == null ||
        cart.lines.isEmpty ||
        _paymentMethod == null ||
        _paymentCurrency == null ||
        _deliveryTimingMode == null) {
      return false;
    }
    if (!options.paymentMethods.contains(_paymentMethod) ||
        !options.paymentCurrencies.contains(_paymentCurrency) ||
        !options.deliveryTimingModes.contains(_deliveryTimingMode)) {
      return false;
    }
    if (_deliveryTimingMode == 'scheduled') {
      final windowIndex = _scheduleWindowIndex;
      final value = _scheduledLocalValue;
      if (windowIndex == null ||
          windowIndex < 0 ||
          windowIndex >= options.windows.length ||
          value == null) {
        return false;
      }
      final window = options.windows[windowIndex];
      if (_scheduledDate?.weekday != window.weekday ||
          !_timeWithinWindow(
            _scheduledTime!,
            window.startLocal,
            window.endLocal,
          )) {
        return false;
      }
    }
    if (cart.customLines.isNotEmpty &&
        !_pricedRequestMatches(
          cart,
          addressId: addressId,
          reportCurrency: _currency,
        )) {
      return false;
    }
    return true;
  }

  bool _pricingRequestMatches(
    CustomerCart cart, {
    required int? addressId,
    required String? reportCurrency,
  }) {
    final request = _pricingRequest;
    if (request == null ||
        addressId == null ||
        reportCurrency == null ||
        request.customerCartVersion != cart.version ||
        request.customerAddressId != addressId ||
        request.reportCurrency != reportCurrency) {
      return false;
    }
    final requested = request.customLines
        .map((line) => line.customLineId)
        .toSet();
    final current = cart.customLines.map((line) => line.customLineId).toSet();
    return requested.length == current.length && requested.containsAll(current);
  }

  bool _pricedRequestMatches(
    CustomerCart cart, {
    required int? addressId,
    required String? reportCurrency,
  }) =>
      _pricingRequest?.priced == true &&
      _pricingRequestMatches(
        cart,
        addressId: addressId,
        reportCurrency: reportCurrency,
      ) &&
      _pricingRequest!.customLines.every(
        (line) =>
            line.pricingStatus == 'priced' &&
            line.unitPriceMinor != null &&
            line.unitPriceMinor! > BigInt.zero,
      );

  bool _timeWithinWindow(TimeOfDay time, String startLocal, String endLocal) {
    final minuteOfDay = time.hour * 60 + time.minute;
    int toMinute(String value) =>
        int.parse(value.substring(0, 2)) * 60 + int.parse(value.substring(3));
    return minuteOfDay >= toMinute(startLocal) &&
        minuteOfDay < toMinute(endLocal);
  }

  Future<void> _chooseScheduledDateTime(CustomerCheckoutOptions options) async {
    final windowIndex = _scheduleWindowIndex;
    if (windowIndex == null || windowIndex >= options.windows.length) return;
    final window = options.windows[windowIndex];
    final now = DateTime.now();
    final first = DateTime(2000);
    final last = DateTime(2100, 12, 31);
    final initial = _scheduledDate ?? DateTime(now.year, now.month, now.day);
    final date = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(first)
          ? first
          : initial.isAfter(last)
          ? last
          : initial,
      firstDate: first,
      lastDate: last,
    );
    if (date == null || !mounted) return;
    if (date.weekday != window.weekday) {
      setState(() {
        _error = featureCopy(
          context,
          'Choose a date that matches the selected delivery window weekday.',
          'اختر تاريخاً يطابق يوم نافذة التوصيل المحددة.',
        );
      });
      return;
    }
    final initialMinutes = _minuteOfDay(window.startLocal);
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: initialMinutes ~/ 60,
        minute: initialMinutes % 60,
      ),
    );
    if (time == null || !mounted) return;
    if (!_timeWithinWindow(time, window.startLocal, window.endLocal)) {
      setState(() {
        _error = featureCopy(
          context,
          'Choose a time inside the selected delivery window.',
          'اختر وقتاً ضمن نافذة التوصيل المحددة.',
        );
      });
      return;
    }
    setState(() {
      _scheduledDate = DateTime(date.year, date.month, date.day);
      _scheduledTime = time;
      _quote = null;
      _validation = null;
      _error = null;
      _resetConfirmationKey();
    });
  }

  int _minuteOfDay(String value) =>
      int.parse(value.substring(0, 2)) * 60 + int.parse(value.substring(3));

  Widget _customPricingRequestCard(
    CustomerCart cart,
    CustomerCheckoutOptions options,
  ) {
    final requestMatches = _pricingRequestMatches(
      cart,
      addressId: _addressId,
      reportCurrency: _currency,
    );
    final request = requestMatches ? _pricingRequest : null;
    return Card(
      key: const Key('customer-checkout-pricing-request'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              featureCopy(
                context,
                'Request a price for custom items',
                'اطلب تسعير الأصناف المخصصة',
              ),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (request == null)
              FilledButton.tonal(
                key: const Key('customer-checkout-request-custom-pricing'),
                onPressed: _working || _addressId == null || _currency == null
                    ? null
                    : () => _requestCustomPricing(cart),
                child: Text(
                  featureCopy(
                    context,
                    'Send items for pricing review',
                    'أرسل الأصناف لمراجعة التسعير',
                  ),
                ),
              )
            else ...[
              Text(
                featureCopy(
                  context,
                  'Request #${request.requestId}: ${request.status}',
                  'طلب #${request.requestId}: ${request.status}',
                ),
                key: const Key('customer-checkout-pricing-status'),
              ),
              for (final line in request.customLines)
                ListTile(
                  key: Key(
                    'customer-checkout-pricing-line-${line.customLineId}',
                  ),
                  contentPadding: EdgeInsets.zero,
                  title: Text(_pricingLineTitle(cart, line.customLineId)),
                  subtitle: Text(_pricingLineSubtitle(line)),
                ),
              OutlinedButton(
                key: const Key('customer-checkout-refresh-custom-pricing'),
                onPressed: _working ? null : _refreshCustomPricingRequest,
                child: Text(
                  featureCopy(
                    context,
                    'Check pricing request',
                    'تحقق من طلب التسعير',
                  ),
                ),
              ),
              if (request.priced)
                FilledButton.tonal(
                  key: const Key('customer-checkout-request-priced-quote'),
                  onPressed: _working ? null : _createQuote,
                  child: Text(
                    featureCopy(
                      context,
                      'Get an updated trusted quote',
                      'اطلب تسعيراً موثوقاً محدّثاً',
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 4),
            Text(
              featureCopy(
                context,
                'A staff price is not an order. You must review a new server quote and confirm it explicitly.',
                'سعر الموظف لا ينشئ طلباً. يجب مراجعة تسعير جديد من الخادم وتأكيده صراحة.',
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _pricingLineTitle(CustomerCart cart, int customLineId) {
    final matches = cart.customLines.where(
      (line) => line.customLineId == customLineId,
    );
    if (matches.isEmpty) {
      return featureCopy(
        context,
        'Custom item $customLineId',
        'الصنف المخصص $customLineId',
      );
    }
    final matching = matches.first;
    return '${_customLineTitle(matching)} · ${matching.sourceStoreName}';
  }

  String _pricingLineSubtitle(CustomerCheckoutPricingLine line) {
    if (line.pricingStatus == 'priced') {
      return featureCopy(
        context,
        'Server-set unit price: ${_money(line.unitPriceMinor!, line.currency!, Localizations.localeOf(context).languageCode)}',
        'سعر الوحدة المعتمد من الخادم: ${_money(line.unitPriceMinor!, line.currency!, Localizations.localeOf(context).languageCode)}',
      );
    }
    return featureCopy(
      context,
      'Waiting for authorized staff pricing',
      'بانتظار تسعير موظف مخوّل',
    );
  }

  Future<void> _requestCustomPricing(CustomerCart cart) async {
    final addressId = _addressId;
    final currency = _currency;
    final options = _options;
    if (_working ||
        addressId == null ||
        currency == null ||
        options?.customItemPricingPolicy != 'pending_pricing' ||
        cart.customLines.isEmpty) {
      return;
    }
    final customIds = cart.customLines.map((line) => line.customLineId).toList()
      ..sort();
    final fingerprint = jsonEncode([
      cart.version,
      addressId,
      currency,
      customIds,
    ]);
    if (_pricingFingerprint != fingerprint || _pricingIdempotencyKey == null) {
      _pricingFingerprint = fingerprint;
      _pricingIdempotencyKey = createCheckoutIdempotencyKey();
    }
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final request = await _checkout.requestCustomItemPricing(
        expectedCartVersion: cart.version,
        customerAddressId: addressId,
        reportCurrency: currency,
        customLineIds: customIds,
        idempotencyKey: _pricingIdempotencyKey!,
      );
      if (!mounted) return;
      setState(() {
        _pricingRequest = request;
        _quote = null;
        _validation = null;
        _resetConfirmationKey();
        _working = false;
      });
    } on ApiClientException catch (error) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = _pricingError(error.code);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = featureCopy(
          context,
          'The price request could not be sent. Retry to check the same request.',
          'تعذر إرسال طلب التسعير. أعد المحاولة للتحقق من الطلب نفسه.',
        );
      });
    }
  }

  Future<void> _refreshCustomPricingRequest() async {
    final request = _pricingRequest;
    if (_working || request == null) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final latest = await _checkout.readCustomItemPricingRequest(
        request.requestId,
      );
      if (!mounted) return;
      setState(() {
        _pricingRequest = latest;
        _working = false;
        _error = null;
      });
    } on ApiClientException catch (error) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = _pricingError(error.code);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = featureCopy(
          context,
          'The pricing request status could not be loaded.',
          'تعذر تحميل حالة طلب التسعير.',
        );
      });
    }
  }

  Future<void> _confirmOrder() async {
    final quote = _quote;
    final cart = _cart;
    final options = _options;
    final addressId = _addressId;
    final paymentMethod = _paymentMethod;
    final paymentCurrency = _paymentCurrency;
    final timingMode = _deliveryTimingMode;
    if (quote == null ||
        cart == null ||
        options == null ||
        addressId == null ||
        paymentMethod == null ||
        paymentCurrency == null ||
        timingMode == null ||
        !_canConfirm(options, cart)) {
      return;
    }
    final deliveryTiming = timingMode == 'immediate'
        ? const CustomerCheckoutDeliveryTiming.immediate()
        : CustomerCheckoutDeliveryTiming.scheduled(
            scheduledAtLocal: _scheduledLocalValue!,
            timezone: options.timezone,
          );
    final requestFingerprint = jsonEncode([
      quote.quoteId,
      cart.version,
      addressId,
      options.settingsRevision,
      paymentMethod,
      paymentCurrency,
      deliveryTiming.toJson(),
      cart.customLines.isEmpty ? null : _pricingRequest?.requestId,
      cart.customLines.isEmpty ? null : _pricingRequest?.revision,
    ]);
    if (_confirmFingerprint != requestFingerprint ||
        _confirmIdempotencyKey == null) {
      _confirmFingerprint = requestFingerprint;
      _confirmIdempotencyKey = createCheckoutIdempotencyKey();
    }
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final order = await _checkout.confirmOrder(
        quoteId: quote.quoteId,
        expectedCartVersion: cart.version,
        customerAddressId: addressId,
        settingsRevision: options.settingsRevision,
        paymentMethod: paymentMethod,
        paymentCurrency: paymentCurrency,
        deliveryTiming: deliveryTiming,
        idempotencyKey: _confirmIdempotencyKey!,
        pricingRequestId: cart.customLines.isEmpty
            ? null
            : _pricingRequest!.requestId,
        pricingRequestRevision: cart.customLines.isEmpty
            ? null
            : _pricingRequest!.revision,
      );
      if (!mounted) return;
      setState(() {
        _confirmedOrder = order;
        _working = false;
        _error = null;
      });
    } on ApiClientException catch (error) {
      if (!mounted) return;
      final stale = const {
        'cart_version_conflict',
        'checkout_quote_context_changed',
        'quote_stale',
        'checkout_policy_changed',
        'quote_already_confirmed',
        'idempotency_conflict',
        'custom_item_price_unknown',
      }.contains(error.code);
      setState(() {
        _working = false;
        _error = _confirmationError(error.code);
        if (stale) {
          _quote = null;
          _validation = null;
          _resetConfirmationKey();
        }
      });
      if (error.code == 'checkout_policy_changed') _load();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = featureCopy(
          context,
          'The server did not confirm the order. Retry the same request or refresh before changing choices.',
          'لم يؤكد الخادم الطلب. أعد المحاولة بالطلب نفسه أو حدّث البيانات قبل تغيير الخيارات.',
        );
      });
    }
  }

  void _resetConfirmationKey() {
    _confirmIdempotencyKey = null;
    _confirmFingerprint = null;
  }

  String _confirmationError(String code) => switch (code) {
    'cart_version_conflict' ||
    'checkout_quote_context_changed' ||
    'quote_stale' ||
    'quote_already_confirmed' => featureCopy(
      context,
      'The quote or cart changed. Request and review a new quote before confirming.',
      'تغيّر التسعير أو السلة. اطلب تسعيراً جديداً وراجعه قبل التأكيد.',
    ),
    'checkout_policy_changed' => featureCopy(
      context,
      'Checkout settings changed. Refresh available choices and request a new quote.',
      'تغيّرت إعدادات الطلب. حدّث الخيارات واطلب تسعيراً جديداً.',
    ),
    'scheduled_time_invalid' || 'delivery_timing_unavailable' => featureCopy(
      context,
      'That delivery time is no longer available. Choose an available time and review again.',
      'لم يعد وقت التوصيل متاحاً. اختر وقتاً متاحاً وأعد المراجعة.',
    ),
    'payment_method_unavailable' => featureCopy(
      context,
      'That payment option is no longer available. Refresh the choices.',
      'لم تعد طريقة الدفع متاحة. حدّث الخيارات.',
    ),
    'custom_item_price_unknown' => featureCopy(
      context,
      'A custom item does not have a current trusted price. Request pricing and review a new quote.',
      'لا يملك أحد الأصناف المخصصة سعراً موثوقاً حالياً. اطلب تسعيره وراجع تسعيراً جديداً.',
    ),
    'unsupported_loyalty_redemption' => featureCopy(
      context,
      'The loyalty selection is no longer supported. Refresh and review the quote.',
      'لم يعد اختيار الولاء مدعوماً. حدّث البيانات وراجع التسعير.',
    ),
    'idempotency_conflict' => featureCopy(
      context,
      'This retry key was already used for different order choices. Refresh the quote before retrying.',
      'استُخدم مفتاح إعادة المحاولة لخيارات مختلفة. حدّث التسعير قبل إعادة المحاولة.',
    ),
    'forbidden' => featureCopy(
      context,
      'You are not allowed to confirm this order.',
      'ليس لديك صلاحية تأكيد هذا الطلب.',
    ),
    _ => featureCopy(
      context,
      'The server rejected the order confirmation. Review the current choices and try again.',
      'رفض الخادم تأكيد الطلب. راجع الخيارات الحالية وحاول مجدداً.',
    ),
  };

  String _pricingError(String code) => switch (code) {
    'custom_item_pricing_unavailable' => featureCopy(
      context,
      'Pricing requests are not enabled for this cart.',
      'طلبات التسعير غير مفعّلة لهذه السلة.',
    ),
    'cart_version_conflict' => featureCopy(
      context,
      'The cart changed. Refresh it before requesting a price.',
      'تغيّرت السلة. حدّثها قبل طلب التسعير.',
    ),
    'checkout_policy_changed' => featureCopy(
      context,
      'Checkout settings changed. Refresh the available choices.',
      'تغيّرت إعدادات الطلب. حدّث الخيارات المتاحة.',
    ),
    'forbidden' => featureCopy(
      context,
      'You cannot view this pricing request.',
      'ليس لديك صلاحية عرض طلب التسعير.',
    ),
    _ => featureCopy(
      context,
      'The pricing request could not be completed.',
      'تعذر إكمال طلب التسعير.',
    ),
  };

  Widget _confirmedOrderCard(
    CustomerCheckoutConfirmedOrder order,
    String locale,
  ) => Card(
    key: const Key('customer-checkout-confirmed-order'),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            featureCopy(
              context,
              'Order confirmed by the server',
              'أكد الخادم الطلب',
            ),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            '${featureCopy(context, 'Order', 'الطلب')} #${order.orderId}',
            key: const Key('customer-checkout-order-id'),
          ),
          Text(
            '${featureCopy(context, 'Delivery unit', 'وحدة التوصيل')} #${order.deliveryUnitId}',
          ),
          Text(
            '${featureCopy(context, 'Server total', 'الإجمالي من الخادم')}: ${_money(order.amountMinor, order.currency, locale)}',
          ),
          Text(
            '${featureCopy(context, 'Payment status', 'حالة الدفع')}: ${order.paymentStatus}',
          ),
          if (order.idempotentReplay)
            Text(
              featureCopy(
                context,
                'This is the same confirmed result returned for a safe retry.',
                'هذه نتيجة التأكيد نفسها التي أعادها الخادم لإعادة المحاولة الآمنة.',
              ),
            ),
        ],
      ),
    ),
  );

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
