import 'package:delivery_marketplace_client/features/customer_catalog/customer_catalog_service.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_favorites_service.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_search_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

final class CustomerFavoritesOffersScreen extends StatefulWidget {
  const CustomerFavoritesOffersScreen({
    super.key,
    required this.catalogService,
    required this.favoritesService,
    required this.searchService,
  });

  final CustomerCatalogService catalogService;
  final CustomerFavoritesService favoritesService;
  final CustomerSearchService searchService;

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
  bool _loading = true;
  bool _working = false;
  String? _error;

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
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _working = false;
          _error = 'load';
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
                Text(
                  l10n.customerOffersUnavailable,
                  key: const Key('customer-offers-unavailable'),
                ),
              ],
            ),
    );
  }
}
