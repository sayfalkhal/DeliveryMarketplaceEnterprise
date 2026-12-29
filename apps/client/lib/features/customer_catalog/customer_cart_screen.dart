import 'dart:typed_data';

import 'package:delivery_marketplace_client/features/customer_catalog/customer_cart_service.dart';
import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/features/customer_addresses/customer_addresses_service.dart';
import 'package:delivery_marketplace_client/features/customer_checkout/customer_checkout_screen.dart';
import 'package:intl/intl.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/feature_copy.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

final class CustomerCartScreen extends StatefulWidget {
  const CustomerCartScreen({
    super.key,
    required this.service,
    this.imagePicker = const FilePickerCustomerCustomImagePicker(),
  });
  final CustomerCartService service;
  final CustomerCustomImagePicker imagePicker;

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
  final Map<int, String> _customStoreNameDrafts = {};
  final Map<int, String> _customDescriptionDrafts = {};
  final Map<int, String> _customNoteDrafts = {};
  final _customStoreName = TextEditingController();
  final _customDescription = TextEditingController();
  final _customNote = TextEditingController();
  final Map<String, Future<Uint8List>> _customImageBytes = {};
  CustomerCustomImageSelection? _selectedCustomImage;
  String? _selectedCustomImageId;
  int _customQuantity = 1;
  String? _customItemMessage;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _customStoreName.dispose();
    _customDescription.dispose();
    _customNote.dispose();
    super.dispose();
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

  Future<void> _pickCustomImage() async {
    try {
      final selected = await widget.imagePicker.pickImage();
      if (!mounted || selected == null) return;
      setState(() {
        _selectedCustomImage = selected;
        _selectedCustomImageId = null;
        _customItemMessage = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _customItemMessage = featureCopy(
            context,
            'Choose a valid PNG, JPEG, or WebP image.',
            'اختر صورة PNG أو JPEG أو WebP صالحة.',
          );
        });
      }
    }
  }

  Future<void> _addCustomLine() async {
    final cart = _cart;
    if (cart == null || _working) return;
    final storeName = _customStoreName.text.trim();
    final description = _customDescription.text.trim();
    if (storeName.isEmpty ||
        (description.isEmpty && _selectedCustomImage == null)) {
      setState(() {
        _customItemMessage = featureCopy(
          context,
          'Enter a store name and a description or image.',
          'أدخل اسم المتجر ووصف الصنف أو أرفق صورة.',
        );
      });
      return;
    }
    setState(() {
      _working = true;
      _customItemMessage = null;
    });
    try {
      var imageId = _selectedCustomImageId;
      final selected = _selectedCustomImage;
      if (imageId == null && selected != null) {
        imageId = await widget.service.uploadCustomItemImage(
          selected.bytes,
          selected.contentType,
        );
        _selectedCustomImageId = imageId;
      }
      final updated = await widget.service.addCustomLine(
        expectedVersion: cart.version,
        sourceStoreName: storeName,
        description: description.isEmpty ? null : description,
        imageId: imageId,
        quantity: _customQuantity,
        customerNote: _customNote.text,
      );
      if (!mounted) return;
      setState(() {
        _cart = updated;
        _working = false;
        _customItemMessage = null;
        _customStoreName.clear();
        _customDescription.clear();
        _customNote.clear();
        _selectedCustomImage = null;
        _selectedCustomImageId = null;
        _customQuantity = 1;
      });
    } catch (error) {
      if (error is ApiClientException && error.statusCode == 409) {
        try {
          final latest = await widget.service.read();
          if (mounted) {
            setState(() {
              _cart = latest;
              _working = false;
              _customItemMessage = featureCopy(
                context,
                'Cart changed elsewhere. Review it and retry adding this request.',
                'تغيرت السلة في مكان آخر. راجعها ثم أعد إضافة الطلب.',
              );
            });
          }
          return;
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _working = false;
          _customItemMessage = featureCopy(
            context,
            'Could not add this custom item. Refresh and retry.',
            'تعذرت إضافة هذا الصنف. حدّث السلة ثم أعد المحاولة.',
          );
        });
      }
    }
  }

  Future<void> _changeCustomLine(
    CustomerCustomCartLine line, {
    int? quantity,
    String? note,
    bool remove = false,
  }) async {
    final cart = _cart;
    if (cart == null || _working) return;
    final sourceStoreName =
        _customStoreNameDrafts[line.customLineId] ?? line.sourceStoreName;
    final description =
        _customDescriptionDrafts[line.customLineId] ?? line.description;
    final customerNote =
        note ?? _customNoteDrafts[line.customLineId] ?? line.customerNote;
    setState(() {
      _working = true;
      _customItemMessage = null;
    });
    try {
      final updated = remove
          ? await widget.service.removeCustomLine(
              version: cart.version,
              line: line,
            )
          : await widget.service.updateCustomLine(
              version: cart.version,
              line: line,
              sourceStoreName: sourceStoreName,
              description: description,
              imageId: line.imageId,
              quantity: quantity ?? line.quantity,
              customerNote: customerNote,
            );
      if (!mounted) return;
      setState(() {
        _cart = updated;
        _working = false;
        _customItemMessage = null;
        _customStoreNameDrafts.remove(line.customLineId);
        _customDescriptionDrafts.remove(line.customLineId);
        _customNoteDrafts.remove(line.customLineId);
      });
    } catch (error) {
      if (error is ApiClientException && error.statusCode == 409) {
        try {
          final latest = await widget.service.read();
          if (mounted) {
            setState(() {
              _cart = latest;
              _working = false;
              _customItemMessage = featureCopy(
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
          _customItemMessage = featureCopy(
            context,
            'Could not update the custom request. Refresh and retry.',
            'تعذر تحديث الطلب المخصص. حدّث السلة ثم أعد المحاولة.',
          );
        });
      }
    }
  }

  Widget _customLineImage(String imageId) => FutureBuilder<Uint8List>(
    future: _customImageBytes.putIfAbsent(
      imageId,
      () => widget.service.customItemImage(imageId),
    ),
    builder: (context, snapshot) {
      if (snapshot.hasData) {
        return Image.memory(
          snapshot.data!,
          key: Key('customer-cart-custom-image-$imageId'),
          width: 96,
          height: 96,
          fit: BoxFit.cover,
        );
      }
      if (snapshot.hasError) {
        return Text(
          featureCopy(context, 'Image unavailable', 'الصورة غير متاحة'),
        );
      }
      return const SizedBox(
        width: 96,
        height: 96,
        child: Center(child: CircularProgressIndicator()),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).languageCode;
    final cart = _cart;
    return Scaffold(
      appBar: AppBar(
        title: Text(featureCopy(context, 'Your cart', 'سلتك')),
        actions: [
          if (cart != null &&
              (cart.lines.isNotEmpty || cart.customLines.isNotEmpty))
            IconButton(
              key: const Key('customer-cart-checkout'),
              tooltip: featureCopy(context, 'Review order', 'مراجعة الطلب'),
              onPressed: _working
                  ? null
                  : () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => CustomerCheckoutScreen(
                          apiClient: widget.service.apiClient,
                          addresses: CustomerAddressesService(
                            widget.service.apiClient,
                          ),
                          cartService: widget.service,
                        ),
                      ),
                    ),
              icon: const Icon(Icons.shopping_bag_outlined),
            ),
        ],
      ),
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
          : cart == null
          ? Center(
              child: Text(
                featureCopy(context, 'Your cart is empty.', 'السلة فارغة.'),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (cart.lines.isEmpty && cart.customLines.isEmpty)
                  Text(
                    featureCopy(context, 'Your cart is empty.', 'السلة فارغة.'),
                    key: const Key('customer-cart-empty'),
                  ),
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
                    'Unlisted item requests',
                    'طلبات الأصناف غير المدرجة',
                  ),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                for (final line in cart.customLines)
                  Card(
                    key: Key('customer-cart-custom-line-${line.customLineId}'),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextFormField(
                            key: Key(
                              'customer-cart-custom-store-${line.customLineId}',
                            ),
                            initialValue:
                                _customStoreNameDrafts[line.customLineId] ??
                                line.sourceStoreName,
                            maxLength: 160,
                            decoration: InputDecoration(
                              labelText: featureCopy(
                                context,
                                'Store name',
                                'اسم المتجر',
                              ),
                            ),
                            onChanged: (value) =>
                                _customStoreNameDrafts[line.customLineId] =
                                    value,
                          ),
                          TextFormField(
                            key: Key(
                              'customer-cart-custom-description-${line.customLineId}',
                            ),
                            initialValue:
                                _customDescriptionDrafts[line.customLineId] ??
                                line.description ??
                                '',
                            maxLength: 1000,
                            minLines: 2,
                            maxLines: 5,
                            decoration: InputDecoration(
                              labelText: featureCopy(
                                context,
                                'Item description',
                                'وصف الصنف',
                              ),
                            ),
                            onChanged: (value) =>
                                _customDescriptionDrafts[line.customLineId] =
                                    value,
                          ),
                          if (line.imageId != null)
                            _customLineImage(line.imageId!),
                          Row(
                            children: [
                              IconButton(
                                key: Key(
                                  'customer-cart-custom-quantity-decrease-${line.customLineId}',
                                ),
                                onPressed: _working || line.quantity <= 1
                                    ? null
                                    : () => _changeCustomLine(
                                        line,
                                        quantity: line.quantity - 1,
                                      ),
                                icon: const Icon(Icons.remove),
                              ),
                              Text(
                                '${line.quantity}',
                                key: Key(
                                  'customer-cart-custom-quantity-${line.customLineId}',
                                ),
                              ),
                              IconButton(
                                key: Key(
                                  'customer-cart-custom-quantity-increase-${line.customLineId}',
                                ),
                                onPressed: _working || line.quantity >= 99
                                    ? null
                                    : () => _changeCustomLine(
                                        line,
                                        quantity: line.quantity + 1,
                                      ),
                                icon: const Icon(Icons.add),
                              ),
                              const Spacer(),
                              IconButton(
                                key: Key(
                                  'customer-cart-custom-remove-${line.customLineId}',
                                ),
                                onPressed: _working
                                    ? null
                                    : () =>
                                          _changeCustomLine(line, remove: true),
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          ),
                          TextFormField(
                            key: Key(
                              'customer-cart-custom-note-${line.customLineId}',
                            ),
                            initialValue:
                                _customNoteDrafts[line.customLineId] ??
                                line.customerNote,
                            maxLength: 500,
                            decoration: InputDecoration(
                              labelText: featureCopy(
                                context,
                                'Request note',
                                'ملاحظة الطلب',
                              ),
                            ),
                            onChanged: (value) =>
                                _customNoteDrafts[line.customLineId] = value,
                          ),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: TextButton(
                              key: Key(
                                'customer-cart-custom-save-${line.customLineId}',
                              ),
                              onPressed: _working
                                  ? null
                                  : () => _changeCustomLine(
                                      line,
                                      note:
                                          _customNoteDrafts[line
                                              .customLineId] ??
                                          line.customerNote,
                                    ),
                              child: Text(
                                featureCopy(
                                  context,
                                  'Save request',
                                  'حفظ الطلب',
                                ),
                              ),
                            ),
                          ),
                          Text(
                            featureCopy(
                              context,
                              'Price unknown. No amount is available for this request.',
                              'السعر غير معروف. لا يوجد مبلغ متاح لهذا الطلب.',
                            ),
                            key: Key(
                              'customer-cart-custom-price-status-${line.customLineId}',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                _customItemEditor(context),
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

  Widget _customItemEditor(BuildContext context) => Card(
    key: const Key('customer-cart-custom-item-editor'),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const Key('customer-cart-custom-store-name'),
            controller: _customStoreName,
            maxLength: 160,
            decoration: InputDecoration(
              labelText: featureCopy(context, 'Store name', 'اسم المتجر'),
            ),
          ),
          TextField(
            key: const Key('customer-cart-custom-description'),
            controller: _customDescription,
            maxLength: 1000,
            minLines: 2,
            maxLines: 5,
            decoration: InputDecoration(
              labelText: featureCopy(
                context,
                'Describe the item (optional with an image)',
                'صف الصنف (اختياري عند إرفاق صورة)',
              ),
            ),
          ),
          TextField(
            key: const Key('customer-cart-custom-note'),
            controller: _customNote,
            maxLength: 500,
            decoration: InputDecoration(
              labelText: featureCopy(
                context,
                'Request note (optional)',
                'ملاحظة الطلب (اختياري)',
              ),
            ),
          ),
          Row(
            children: [
              IconButton(
                key: const Key('customer-cart-custom-quantity-decrease'),
                onPressed: _working || _customQuantity <= 1
                    ? null
                    : () => setState(() => _customQuantity--),
                icon: const Icon(Icons.remove),
              ),
              Text(
                '$_customQuantity',
                key: const Key('customer-cart-custom-quantity'),
              ),
              IconButton(
                key: const Key('customer-cart-custom-quantity-increase'),
                onPressed: _working || _customQuantity >= 99
                    ? null
                    : () => setState(() => _customQuantity++),
                icon: const Icon(Icons.add),
              ),
              TextButton.icon(
                key: const Key('customer-cart-custom-image-pick'),
                onPressed: _working ? null : _pickCustomImage,
                icon: const Icon(Icons.image_outlined),
                label: Text(featureCopy(context, 'Choose image', 'اختر صورة')),
              ),
            ],
          ),
          if (_selectedCustomImage != null) ...[
            Image.memory(
              _selectedCustomImage!.bytes,
              key: const Key('customer-cart-custom-image-preview'),
              width: 120,
              height: 120,
              fit: BoxFit.cover,
            ),
            TextButton(
              key: const Key('customer-cart-custom-image-remove'),
              onPressed: _working
                  ? null
                  : () => setState(() {
                      _selectedCustomImage = null;
                      _selectedCustomImageId = null;
                    }),
              child: Text(featureCopy(context, 'Remove image', 'إزالة الصورة')),
            ),
          ],
          if (_customItemMessage != null)
            Text(
              _customItemMessage!,
              key: const Key('customer-cart-custom-error'),
            ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton.icon(
              key: const Key('customer-cart-custom-add'),
              onPressed: _working ? null : _addCustomLine,
              icon: const Icon(Icons.add_shopping_cart),
              label: Text(
                featureCopy(
                  context,
                  'Add request to cart',
                  'أضف الطلب إلى السلة',
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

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
