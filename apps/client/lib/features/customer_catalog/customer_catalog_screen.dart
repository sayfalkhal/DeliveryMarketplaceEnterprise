import 'dart:typed_data';

import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/customer_addresses/customer_addresses_service.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_catalog_service.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_cart_service.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_cart_screen.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_favorites_offers_screen.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_favorites_service.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_search_screen.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_search_service.dart';
import 'package:delivery_marketplace_client/features/sessions/session_screen.dart';
import 'package:delivery_marketplace_client/features/loyalty_admin/loyalty_self_screen.dart';
import 'package:delivery_marketplace_client/features/loyalty_admin/loyalty_service.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/feature_copy.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

final class CustomerCatalogScreen extends StatefulWidget {
  const CustomerCatalogScreen({
    super.key,
    required this.service,
    this.addressesService,
    required this.tokenStore,
    required this.onSignedOut,
  });

  final CustomerCatalogService service;
  final CustomerAddressesGateway? addressesService;
  final SessionTokenStore tokenStore;
  final ValueChanged<StoredSessionToken> onSignedOut;

  @override
  State<CustomerCatalogScreen> createState() => _CustomerCatalogScreenState();
}

final class _CustomerCatalogScreenState extends State<CustomerCatalogScreen> {
  List<CustomerCatalogStore> _stores = const [];
  List<CustomerCatalogBranch> _branches = const [];
  List<CustomerCatalogProduct> _products = const [];
  int? _selectedStoreId;
  int? _selectedBranchId;
  bool _loadingStores = true;
  bool _loadingBranches = false;
  bool _loadingProducts = false;
  String? _storeError;
  String? _branchError;
  String? _productError;

  @override
  void initState() {
    super.initState();
    _loadStores();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context);
    final languageCode = locale.languageCode;
    final selectedStore = _selectedStore;
    final selectedBranch = _selectedBranch;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.customerCatalogTitle),
        actions: [
          IconButton(
            key: const Key('customer-catalog-cart'),
            tooltip: featureCopy(context, 'Cart', 'السلة'),
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => CustomerCartScreen(
                  service: CustomerCartService(widget.service.apiClient),
                ),
              ),
            ),
            icon: const Icon(Icons.shopping_cart_outlined),
          ),
          IconButton(
            key: const Key('customer-catalog-search'),
            tooltip: l10n.customerSearchTitle,
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => CustomerSearchScreen(
                  service: CustomerSearchService(widget.service.apiClient),
                ),
              ),
            ),
            icon: const Icon(Icons.manage_search),
          ),
          IconButton(
            key: const Key('customer-catalog-favorites'),
            tooltip: l10n.customerFavoritesTitle,
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => CustomerFavoritesOffersScreen(
                  catalogService: widget.service,
                  favoritesService: CustomerFavoritesService(
                    widget.service.apiClient,
                  ),
                  addressesService:
                      widget.addressesService ??
                      CustomerAddressesService(widget.service.apiClient),
                  searchService: CustomerSearchService(
                    widget.service.apiClient,
                  ),
                ),
              ),
            ),
            icon: const Icon(Icons.favorite_border),
          ),
          IconButton(
            key: const Key('customer-catalog-loyalty'),
            tooltip: featureCopy(context, 'My loyalty', 'ولائي'),
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  appBar: AppBar(
                    title: Text(featureCopy(context, 'My loyalty', 'ولائي')),
                  ),
                  body: LoyaltySelfScreen(
                    service: LoyaltyAdminService(widget.service.apiClient),
                  ),
                ),
              ),
            ),
            icon: const Icon(Icons.stars_outlined),
          ),
          IconButton(
            key: const Key('customer-catalog-sessions'),
            tooltip: l10n.sessionTitle,
            onPressed: _openSessions,
            icon: const Icon(Icons.account_circle_outlined),
          ),
        ],
      ),
      body: _loadingStores
          ? const Center(
              child: CircularProgressIndicator(
                key: Key('customer-catalog-stores-loading'),
              ),
            )
          : _storeError != null
          ? _LoadError(
              key: const Key('customer-catalog-stores-error'),
              message: l10n.customerStoresLoadFailed,
              onRetry: _loadStores,
              retryLabel: l10n.adminRetry,
            )
          : _stores.isEmpty
          ? Center(
              child: Text(
                l10n.customerStoresEmpty,
                key: const Key('customer-catalog-stores-empty'),
              ),
            )
          : LayoutBuilder(
              builder: (context, constraints) => Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1180),
                  child: ListView(
                    key: const Key('customer-catalog-list'),
                    padding: EdgeInsets.symmetric(
                      horizontal: constraints.maxWidth < 600 ? 12 : 24,
                      vertical: 16,
                    ),
                    children: [
                      DropdownButtonFormField<int>(
                        key: const Key('customer-catalog-store'),
                        initialValue: _selectedStoreId,
                        decoration: InputDecoration(
                          labelText: l10n.customerSelectStore,
                        ),
                        items: [
                          for (final store in _stores)
                            DropdownMenuItem(
                              value: store.storeId,
                              child: Text(store.localizedName(languageCode)),
                            ),
                        ],
                        onChanged: _loadingBranches
                            ? null
                            : (storeId) {
                                if (storeId != null) _selectStore(storeId);
                              },
                      ),
                      if (selectedStore != null)
                        _StoreHeader(
                          store: selectedStore,
                          service: widget.service,
                          languageCode: languageCode,
                        ),
                      if (_branchError != null)
                        _LoadError(
                          key: const Key('customer-catalog-branches-error'),
                          message: l10n.customerBranchesLoadFailed,
                          onRetry: () => _selectStore(_selectedStoreId!),
                          retryLabel: l10n.adminRetry,
                        )
                      else if (_selectedStoreId != null && _loadingBranches)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(
                            child: CircularProgressIndicator(
                              key: Key('customer-catalog-branches-loading'),
                            ),
                          ),
                        )
                      else if (_selectedStoreId != null && _branches.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 20),
                          child: Text(
                            l10n.customerBranchesEmpty,
                            key: const Key('customer-catalog-branches-empty'),
                          ),
                        )
                      else if (_branches.isNotEmpty)
                        DropdownButtonFormField<int>(
                          key: const Key('customer-catalog-branch'),
                          initialValue: _selectedBranchId,
                          decoration: InputDecoration(
                            labelText: l10n.customerSelectBranch,
                          ),
                          items: [
                            for (final branch in _branches)
                              DropdownMenuItem(
                                value: branch.branchId,
                                child: Text(branch.address),
                              ),
                          ],
                          onChanged: (branchId) {
                            if (branchId != null) _selectBranch(branchId);
                          },
                        ),
                      if (selectedBranch != null) ...[
                        _BranchSummary(branch: selectedBranch),
                        if (_productError != null)
                          _LoadError(
                            key: const Key('customer-catalog-products-error'),
                            message: l10n.customerProductsLoadFailed,
                            onRetry: () =>
                                _selectBranch(selectedBranch.branchId),
                            retryLabel: l10n.adminRetry,
                          )
                        else if (_loadingProducts)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(
                              child: CircularProgressIndicator(
                                key: Key('customer-catalog-products-loading'),
                              ),
                            ),
                          )
                        else if (_products.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 20),
                            child: Text(
                              l10n.customerProductsEmpty,
                              key: const Key('customer-catalog-products-empty'),
                            ),
                          )
                        else
                          LayoutBuilder(
                            builder: (context, gridConstraints) {
                              final columns = gridConstraints.maxWidth >= 900
                                  ? 3
                                  : gridConstraints.maxWidth >= 560
                                  ? 2
                                  : 1;
                              return GridView.builder(
                                key: const Key('customer-catalog-products'),
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: _products.length,
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: columns,
                                      crossAxisSpacing: 12,
                                      mainAxisSpacing: 12,
                                      mainAxisExtent: 500,
                                    ),
                                itemBuilder: (context, index) => _ProductCard(
                                  key: ValueKey(
                                    'customer-product-${_products[index].productId}',
                                  ),
                                  product: _products[index],
                                  service: widget.service,
                                  cartService: CustomerCartService(
                                    widget.service.apiClient,
                                  ),
                                  storeId: _selectedStoreId!,
                                  branchId: selectedBranch.branchId,
                                  languageCode: languageCode,
                                  l10n: l10n,
                                ),
                              );
                            },
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  CustomerCatalogStore? get _selectedStore {
    final id = _selectedStoreId;
    if (id == null) return null;
    for (final store in _stores) {
      if (store.storeId == id) return store;
    }
    return null;
  }

  CustomerCatalogBranch? get _selectedBranch {
    final id = _selectedBranchId;
    if (id == null) return null;
    for (final branch in _branches) {
      if (branch.branchId == id) return branch;
    }
    return null;
  }

  Future<void> _loadStores() async {
    setState(() {
      _loadingStores = true;
      _storeError = null;
    });
    try {
      final stores = await widget.service.listStores();
      if (!mounted) return;
      setState(() {
        _stores = stores;
        _loadingStores = false;
        _selectedStoreId = null;
        _branches = const [];
        _products = const [];
        _selectedBranchId = null;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _loadingStores = false;
          _storeError = 'load';
        });
    }
  }

  Future<void> _selectStore(int storeId) async {
    setState(() {
      _selectedStoreId = storeId;
      _selectedBranchId = null;
      _branches = const [];
      _products = const [];
      _loadingBranches = true;
      _branchError = null;
      _productError = null;
    });
    try {
      final branches = await widget.service.listBranches(storeId);
      if (!mounted) return;
      setState(() {
        _branches = branches;
        _loadingBranches = false;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _loadingBranches = false;
          _branchError = 'load';
        });
    }
  }

  Future<void> _selectBranch(int branchId) async {
    setState(() {
      _selectedBranchId = branchId;
      _products = const [];
      _loadingProducts = true;
      _productError = null;
    });
    try {
      final products = await widget.service.listProducts(branchId);
      if (!mounted) return;
      setState(() {
        _products = products;
        _loadingProducts = false;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _loadingProducts = false;
          _productError = 'load';
        });
    }
  }

  Future<void> _openSessions() => Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (context) => SessionScreen(
        apiClient: widget.service.apiClient,
        tokenStore: widget.tokenStore,
        onSignedOut: widget.onSignedOut,
      ),
    ),
  );
}

final class _StoreHeader extends StatelessWidget {
  const _StoreHeader({
    required this.store,
    required this.service,
    required this.languageCode,
  });

  final CustomerCatalogStore store;
  final CustomerCatalogService service;
  final String languageCode;

  @override
  Widget build(BuildContext context) => Card(
    key: Key('customer-store-${store.storeId}'),
    margin: const EdgeInsets.symmetric(vertical: 16),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (store.coverUrl != null)
          _CatalogImage(
            key: Key('customer-store-cover-${store.storeId}'),
            load: () =>
                service.getStoreMedia(storeId: store.storeId, kind: 'cover'),
            height: 150,
          ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (store.logoUrl == null)
                const CircleAvatar(child: Icon(Icons.storefront_outlined))
              else
                ClipOval(
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: _CatalogImage(
                      key: Key('customer-store-logo-${store.storeId}'),
                      load: () => service.getStoreMedia(
                        storeId: store.storeId,
                        kind: 'logo',
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                store.localizedName(languageCode),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

final class _BranchSummary extends StatelessWidget {
  const _BranchSummary({required this.branch});

  final CustomerCatalogBranch branch;

  @override
  Widget build(BuildContext context) => Card(
    key: Key('customer-branch-${branch.branchId}'),
    child: ListTile(
      leading: const Icon(Icons.location_on_outlined),
      title: Text(branch.address),
      subtitle: Text('${branch.phone} • ${branch.openingHours}'),
    ),
  );
}

final class _ProductCard extends StatelessWidget {
  const _ProductCard({
    super.key,
    required this.product,
    required this.service,
    required this.cartService,
    required this.storeId,
    required this.branchId,
    required this.languageCode,
    required this.l10n,
  });

  final CustomerCatalogProduct product;
  final CustomerCatalogService service;
  final CustomerCartService cartService;
  final int storeId;
  final int branchId;
  final String languageCode;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final image = product.primaryImage;
    return Card(
      key: Key('customer-product-card-${product.productId}'),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 218,
            child: image == null
                ? Center(child: Text(l10n.customerNoImage))
                : _ProductImageGallery(product: product, service: service),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.localizedName(languageCode),
                    key: Key('customer-product-name-${product.productId}'),
                    style: Theme.of(context).textTheme.titleMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (product.description?.trim().isNotEmpty == true)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        product.description!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    l10n.customerAvailable,
                    key: Key(
                      'customer-product-availability-${product.productId}',
                    ),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const Spacer(),
                  for (final price in product.prices)
                    _PriceLine(
                      price: price,
                      l10n: l10n,
                      languageCode: languageCode,
                    ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      key: Key('customer-cart-add-${product.productId}'),
                      onPressed: product.isAvailable
                          ? () async {
                              try {
                                await cartService.add(
                                  storeId: storeId,
                                  branchId: branchId,
                                  productId: product.productId,
                                );
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        featureCopy(
                                          context,
                                          'Added to cart',
                                          'أضيف إلى السلة',
                                        ),
                                      ),
                                    ),
                                  );
                                }
                              } catch (_) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        featureCopy(
                                          context,
                                          'Could not update cart',
                                          'تعذر تحديث السلة',
                                        ),
                                      ),
                                    ),
                                  );
                                }
                              }
                            }
                          : null,
                      icon: const Icon(Icons.add_shopping_cart),
                      label: Text(
                        featureCopy(context, 'Add to cart', 'أضف إلى السلة'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

final class _ProductImageGallery extends StatefulWidget {
  const _ProductImageGallery({required this.product, required this.service});

  final CustomerCatalogProduct product;
  final CustomerCatalogService service;

  @override
  State<_ProductImageGallery> createState() => _ProductImageGalleryState();
}

final class _ProductImageGalleryState extends State<_ProductImageGallery> {
  late int _selectedMediaId;

  @override
  void initState() {
    super.initState();
    _selectedMediaId = widget.product.primaryImage!.mediaId;
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.product.media.firstWhere(
      (image) => image.mediaId == _selectedMediaId,
      orElse: () => widget.product.primaryImage!,
    );
    return Column(
      children: [
        SizedBox(
          height: 166,
          width: double.infinity,
          child: _CatalogImage(
            key: ValueKey(
              'customer-product-image-${widget.product.productId}-${active.mediaId}',
            ),
            load: () => widget.service.getProductMedia(
              productId: widget.product.productId,
              mediaId: active.mediaId,
            ),
          ),
        ),
        if (widget.product.media.length > 1)
          SizedBox(
            height: 48,
            child: ListView.separated(
              key: Key('customer-product-images-${widget.product.productId}'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              itemCount: widget.product.media.length,
              separatorBuilder: (context, index) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final image = widget.product.media[index];
                return InkWell(
                  key: Key(
                    'customer-product-image-select-${widget.product.productId}-${image.mediaId}',
                  ),
                  onTap: () => setState(() => _selectedMediaId = image.mediaId),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      border: Border.all(
                        width: image.mediaId == active.mediaId ? 2 : 1,
                        color: image.mediaId == active.mediaId
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).dividerColor,
                      ),
                    ),
                    child: _CatalogImage(
                      key: Key(
                        'customer-product-image-thumb-${widget.product.productId}-${image.mediaId}',
                      ),
                      load: () => widget.service.getProductMedia(
                        productId: widget.product.productId,
                        mediaId: image.mediaId,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

final class _PriceLine extends StatelessWidget {
  const _PriceLine({
    required this.price,
    required this.l10n,
    required this.languageCode,
  });

  final CustomerCatalogPrice price;
  final AppLocalizations l10n;
  final String languageCode;

  @override
  Widget build(BuildContext context) {
    final currencyLabel = price.currency == 'USD'
        ? l10n.customerUsdCurrency
        : l10n.customerLbpCurrency;
    final original = _amount(price.originalMinor);
    if (!price.hasDiscount) {
      return Text(
        '$currencyLabel $original',
        key: Key('customer-price-original-${price.currency}'),
      );
    }
    final discounted = _amount(price.discountedMinor!);
    return Wrap(
      spacing: 8,
      children: [
        Text(
          '$currencyLabel $original',
          key: Key('customer-price-original-${price.currency}'),
          style: const TextStyle(decoration: TextDecoration.lineThrough),
        ),
        Text(
          '$currencyLabel $discounted',
          key: Key('customer-price-discounted-${price.currency}'),
        ),
      ],
    );
  }

  String _amount(int minor) {
    final formatter = NumberFormat.decimalPattern(languageCode);
    if (price.currency != 'USD') return formatter.format(minor);

    final whole = minor ~/ 100;
    final fractional = (minor % 100).toString().padLeft(2, '0');
    return '${formatter.format(whole)}${formatter.symbols.DECIMAL_SEP}$fractional';
  }
}

final class _CatalogImage extends StatefulWidget {
  const _CatalogImage({super.key, required this.load, this.height});

  final Future<Uint8List> Function() load;
  final double? height;

  @override
  State<_CatalogImage> createState() => _CatalogImageState();
}

final class _CatalogImageState extends State<_CatalogImage> {
  late Future<Uint8List> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.load();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return SizedBox(
          height: widget.height,
          child: const Center(child: CircularProgressIndicator()),
        );
      }
      final bytes = snapshot.data;
      if (snapshot.hasError || bytes == null || bytes.isEmpty) {
        return SizedBox(
          height: widget.height,
          child: const Center(child: Icon(Icons.image_not_supported_outlined)),
        );
      }
      return Image.memory(bytes, height: widget.height, fit: BoxFit.cover);
    },
  );
}

final class _LoadError extends StatelessWidget {
  const _LoadError({
    super.key,
    required this.message,
    required this.onRetry,
    required this.retryLabel,
  });

  final String message;
  final VoidCallback onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(message, textAlign: TextAlign.center),
      const SizedBox(height: 8),
      TextButton(onPressed: onRetry, child: Text(retryLabel)),
    ],
  );
}
