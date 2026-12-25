import 'package:delivery_marketplace_client/features/customer_catalog/customer_catalog_service.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_favorites_service.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_search_service.dart';
import 'package:delivery_marketplace_client/features/customer_addresses/customer_addresses_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

final class CustomerFavoritesOffersScreen extends StatefulWidget {
  const CustomerFavoritesOffersScreen({
    super.key,
    required this.catalogService,
    required this.favoritesService,
    required this.searchService,
    required this.addressesService,
  });

  final CustomerCatalogService catalogService;
  final CustomerFavoritesService favoritesService;
  final CustomerSearchService searchService;
  final CustomerAddressesGateway addressesService;

  @override
  State<CustomerFavoritesOffersScreen> createState() =>
      _CustomerFavoritesOffersScreenState();
}

final class _CustomerFavoritesOffersScreenState
    extends State<CustomerFavoritesOffersScreen> {
  final _query = TextEditingController();
  List<CustomerFavorite> _favorites = const [];
  List<CustomerCatalogStore> _stores = const [];
  List<CustomerSearchResult> _products = const [];
  List<CustomerAddress> _addresses = const [];
  List<CustomerEligibleOffer> _offers = const [];
  int? _selectedAddressId;
  bool _loading = true;
  bool _offersLoading = false;
  bool _offersUnavailable = false;
  bool _working = false;
  String? _error;

  String _minorAmount(String minor, String currency) {
    final value = BigInt.parse(minor).toString();
    if (currency == 'LBP') return value;
    final padded = value.padLeft(3, '0');
    final whole = padded
        .substring(0, padded.length - 2)
        .replaceFirst(RegExp(r'^0+(?=.)'), '');
    return '$whole.${padded.substring(padded.length - 2)}';
  }

  String _percentage(String numerator, String denominator) {
    final top = BigInt.parse(numerator) * BigInt.from(10000);
    final bottom = BigInt.parse(denominator);
    final rounded = (top + (bottom ~/ BigInt.from(2))) ~/ bottom;
    final whole = rounded ~/ BigInt.from(100);
    final fraction = (rounded % BigInt.from(100)).toString().padLeft(2, '0');
    return fraction == '00' ? '$whole' : '$whole.$fraction';
  }

  String _benefitText(
    CustomerEligibleOffer offer,
    AppLocalizations l10n,
    String locale,
  ) {
    final benefit = offer.benefit;
    switch (benefit.type) {
      case 'percentage_discount':
        return l10n.customerOfferPercentageBenefit(
          _percentage(benefit.numerator!, benefit.denominator!),
        );
      case 'fixed_discount':
        return l10n.customerOfferFixedBenefit(
          _minorAmount(benefit.amountMinor!, benefit.currency!),
          benefit.currency!,
        );
      case 'buy_x_get_y':
        switch (benefit.benefitKind) {
          case 'free':
            return l10n.customerOfferBuyXGetYFreeBenefit(
              offer.buyXGetYTargets!.buyProduct.localizedName(locale),
              benefit.buyQuantity!,
              offer.buyXGetYTargets!.getProduct.localizedName(locale),
              benefit.getQuantity!,
            );
          case 'percentage':
            return l10n.customerOfferBuyXGetYPercentageBenefit(
              offer.buyXGetYTargets!.buyProduct.localizedName(locale),
              benefit.buyQuantity!,
              offer.buyXGetYTargets!.getProduct.localizedName(locale),
              benefit.getQuantity!,
              _percentage(benefit.numerator!, benefit.denominator!),
            );
          case 'fixed':
            return l10n.customerOfferBuyXGetYFixedBenefit(
              _minorAmount(benefit.amountMinor!, benefit.currency!),
              offer.buyXGetYTargets!.buyProduct.localizedName(locale),
              benefit.buyQuantity!,
              benefit.currency!,
              offer.buyXGetYTargets!.getProduct.localizedName(locale),
              benefit.getQuantity!,
            );
        }
      case 'free_delivery':
        return l10n.customerOfferFreeDeliveryBenefit;
      case 'discounted_delivery':
        if (benefit.valueKind == 'percentage') {
          return l10n.customerOfferDeliveryPercentageBenefit(
            _percentage(benefit.numerator!, benefit.denominator!),
          );
        }
        return l10n.customerOfferDeliveryFixedBenefit(
          _minorAmount(benefit.amountMinor!, benefit.currency!),
          benefit.currency!,
        );
    }
    return l10n.customerOffersUnavailable;
  }

  String _scopeTargetText(
    CustomerOfferScopeTarget target,
    AppLocalizations l10n,
    String locale,
  ) {
    final name = target.localizedName(locale);
    return switch (target.kind) {
      'product' => l10n.customerOfferTargetProduct(name),
      'store' => l10n.customerOfferTargetStore(name),
      'branch' => l10n.customerOfferTargetBranch(name),
      _ => l10n.customerOffersUnavailable,
    };
  }

  String _conditionText(
    CustomerOfferCondition condition,
    AppLocalizations l10n,
  ) {
    return switch (condition) {
      CustomerOfferMinimumOrderCondition() =>
        l10n.customerOfferMinimumOrderCondition(
          _minorAmount(condition.minimumOrderMinor, condition.currency),
          condition.currency,
        ),
      CustomerOfferBuyXGetYCondition() => l10n.customerOfferBuyXGetYCondition(
        condition.buyQuantity,
        condition.getQuantity,
      ),
      CustomerOfferDeliveryCondition(kind: 'freeDelivery') =>
        l10n.customerOfferFreeDeliveryCondition,
      CustomerOfferDeliveryCondition(kind: 'discountedDelivery') =>
        l10n.customerOfferDiscountedDeliveryCondition,
      _ => l10n.customerOffersUnavailable,
    };
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final values = await Future.wait([
        widget.favoritesService.list(),
        widget.catalogService.listStores(),
      ]);
      if (!mounted) return;
      setState(() {
        _favorites = values[0] as List<CustomerFavorite>;
        _stores = values[1] as List<CustomerCatalogStore>;
        _loading = false;
        _working = false;
      });
      try {
        final addresses = await widget.addressesService.listOwnAddresses();
        if (!mounted) return;
        setState(() {
          _addresses = addresses;
          _offersUnavailable = false;
        });
      } catch (_) {
        if (mounted) {
          setState(() {
            _addresses = const [];
            _offersUnavailable = true;
          });
        }
      }
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _working = false;
          _error = 'load';
        });
    }
  }

  Future<void> _selectAddress(int? addressId) async {
    setState(() {
      _selectedAddressId = addressId;
      _offers = const [];
      _offersLoading = addressId != null;
      _offersUnavailable = false;
    });
    if (addressId == null) return;
    try {
      final offers = await widget.favoritesService.listEligibleOffers(
        addressId,
      );
      if (!mounted || _selectedAddressId != addressId) return;
      setState(() {
        _offers = offers;
        _offersLoading = false;
      });
    } catch (_) {
      if (!mounted || _selectedAddressId != addressId) return;
      setState(() {
        _offersLoading = false;
        _offersUnavailable = true;
      });
    }
  }

  Future<void> _searchProducts() async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final products = await widget.searchService.search(_query.text);
      if (!mounted) return;
      setState(() {
        _products = products;
        _working = false;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _working = false;
          _error = 'search';
        });
    }
  }

  Future<void> _addStore(int storeId) async {
    await _mutate(() async {
      await widget.favoritesService.addStore(storeId);
    });
  }

  Future<void> _addProduct(int productId) async {
    await _mutate(() async {
      await widget.favoritesService.addProduct(productId);
    });
  }

  Future<void> _remove(CustomerFavorite favorite) async {
    await _mutate(() async {
      await widget.favoritesService.remove(favorite.favoriteId);
    });
  }

  Future<void> _mutate(Future<void> Function() action) async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await action();
      await _load();
    } catch (_) {
      if (mounted)
        setState(() {
          _working = false;
          _error = 'action';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).languageCode;
    return Scaffold(
      key: const Key('customer-favorites-offers-screen'),
      appBar: AppBar(title: Text(l10n.customerFavoritesTitle)),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(
                key: Key('customer-favorites-loading'),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null)
                  Text(
                    l10n.customerFavoritesUnavailable,
                    key: const Key('customer-favorites-error'),
                  ),
                Text(
                  l10n.customerFavoritesSection,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (_favorites.isEmpty)
                  Text(
                    l10n.customerFavoritesEmpty,
                    key: const Key('customer-favorites-empty'),
                  ),
                for (final favorite in _favorites)
                  ListTile(
                    key: Key('customer-favorite-${favorite.favoriteId}'),
                    title: Text(favorite.localizedName(locale)),
                    subtitle: Text(
                      favorite.itemType == 'store'
                          ? l10n.customerFavoriteStore
                          : l10n.customerFavoriteProduct,
                    ),
                    trailing: IconButton(
                      key: Key(
                        'customer-favorite-remove-${favorite.favoriteId}',
                      ),
                      tooltip: l10n.customerFavoriteRemove,
                      onPressed: _working ? null : () => _remove(favorite),
                      icon: const Icon(Icons.favorite),
                    ),
                  ),
                Text(
                  l10n.customerAddFavoriteStore,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                for (final store in _stores)
                  ListTile(
                    key: Key('customer-favorite-store-option-${store.storeId}'),
                    title: Text(store.localizedName(locale)),
                    trailing: IconButton(
                      key: Key('customer-favorite-store-add-${store.storeId}'),
                      tooltip: l10n.customerFavoriteAdd,
                      onPressed:
                          _working ||
                              _favorites.any((f) => f.storeId == store.storeId)
                          ? null
                          : () => _addStore(store.storeId),
                      icon: const Icon(Icons.favorite_border),
                    ),
                  ),
                Text(
                  l10n.customerAddFavoriteProduct,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('customer-favorite-product-query'),
                        controller: _query,
                        decoration: InputDecoration(
                          labelText: l10n.customerSearchHint,
                        ),
                        onSubmitted: (_) => _searchProducts(),
                      ),
                    ),
                    IconButton(
                      key: const Key('customer-favorite-product-search'),
                      tooltip: l10n.customerSearchAction,
                      onPressed: _working ? null : _searchProducts,
                      icon: const Icon(Icons.search),
                    ),
                  ],
                ),
                if (_error == 'search')
                  Text(
                    l10n.customerSearchFailed,
                    key: const Key('customer-favorite-search-error'),
                  ),
                for (final product in _products)
                  ListTile(
                    key: Key(
                      'customer-favorite-product-option-${product.productId}-${product.storeId}-${product.branchId}',
                    ),
                    title: Text(
                      '${product.productName(locale)} · ${product.storeName(locale)} · ${product.branchAddress}',
                    ),
                    trailing: IconButton(
                      key: Key(
                        'customer-favorite-product-add-${product.productId}',
                      ),
                      tooltip: l10n.customerFavoriteAdd,
                      onPressed:
                          _working ||
                              _favorites.any(
                                (f) => f.productId == product.productId,
                              )
                          ? null
                          : () => _addProduct(product.productId),
                      icon: const Icon(Icons.favorite_border),
                    ),
                  ),
                const Divider(height: 32),
                Text(
                  l10n.customerOffersTitle,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text(l10n.customerOffersSubtitle),
                if (_addresses.isNotEmpty)
                  DropdownButtonFormField<int>(
                    key: const Key('customer-offers-address-selector'),
                    initialValue: _selectedAddressId,
                    decoration: InputDecoration(
                      labelText: l10n.customerOffersAddressLabel,
                    ),
                    items: [
                      for (final address in _addresses)
                        DropdownMenuItem(
                          value: address.addressId,
                          child: Text(address.label),
                        ),
                    ],
                    onChanged: _selectAddress,
                  )
                else
                  Text(
                    _offersUnavailable
                        ? l10n.customerOffersUnavailable
                        : l10n.customerOffersNoAddress,
                    key: const Key('customer-offers-unavailable'),
                  ),
                if (_offersLoading)
                  const Center(
                    child: CircularProgressIndicator(
                      key: Key('customer-offers-loading'),
                    ),
                  ),
                if (_offersUnavailable && _addresses.isNotEmpty)
                  Text(
                    l10n.customerOffersUnavailable,
                    key: const Key('customer-offers-unavailable'),
                  ),
                if (!_offersLoading &&
                    !_offersUnavailable &&
                    _selectedAddressId != null &&
                    _offers.isEmpty)
                  Text(
                    l10n.customerOffersEmpty,
                    key: const Key('customer-offers-empty'),
                  ),
                for (final offer in _offers)
                  ListTile(
                    key: Key('customer-offer-row-${offer.promotionVersionId}'),
                    title: Text(offer.name),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _scopeTargetText(offer.scopeTarget, l10n, locale),
                          key: Key(
                            'customer-offer-target-${offer.promotionVersionId}',
                          ),
                        ),
                        if (offer.scopeTarget.address != null)
                          Text(
                            l10n.customerOfferTargetAddress(
                              offer.scopeTarget.address!,
                            ),
                          ),
                        Text(
                          _benefitText(offer, l10n, locale),
                          key: Key(
                            'customer-offer-benefit-${offer.promotionVersionId}',
                          ),
                        ),
                        if (offer.fixedDiscountMultiplicity == 'perCart')
                          Text(l10n.customerOfferFixedPerCart),
                        if (offer.fixedDiscountMultiplicity ==
                            'perEligibleUnit')
                          Text(l10n.customerOfferFixedPerEligibleUnit),
                        for (final condition in offer.conditions)
                          if (!(condition.type == 'buy_x_get_y' &&
                                  offer.benefit.type == 'buy_x_get_y') &&
                              !(condition.type == 'delivery' &&
                                  (offer.benefit.type == 'free_delivery' ||
                                      offer.benefit.type ==
                                          'discounted_delivery')))
                            Text(
                              _conditionText(condition, l10n),
                              key: Key(
                                'customer-offer-condition-${offer.promotionVersionId}-${condition.type}',
                              ),
                            ),
                        Text(
                          offer.requiresCartQuote
                              ? l10n.customerOfferCheckAtQuote
                              : l10n.customerOfferAvailable,
                          key: Key(
                            'customer-offer-applicability-${offer.promotionVersionId}',
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
