import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_catalog_service.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_favorites_offers_screen.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_favorites_service.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_search_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets(
    'favorites are isolated by customer, persist after re-login, and offers stay unavailable without B05 eligibility API',
    (tester) async {
      final backend = _FavoriteBackend();
      final firstToken = _FixtureTokenStore('customer-a-session-one');
      var api = _api(backend, firstToken);
      await tester.pumpWidget(_app(_screen(api)));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('customer-favorites-error')),
        findsNothing,
        reason:
            'fixture favorites and store responses should load successfully: ${backend.requests}',
      );
      expect(
        find.byKey(const Key('customer-favorite-store-option-1')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('customer-favorite-store-add-1')));
      await tester.pumpAndSettle();
      expect(find.text('Fixture visible store'), findsWidgets);

      await tester.enterText(
        find.byKey(const Key('customer-favorite-product-query')),
        'tomato',
      );
      await tester.tap(
        find.byKey(const Key('customer-favorite-product-search')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('customer-favorite-product-option-5-1-10')),
        findsOneWidget,
        reason: 'requests: ${backend.requests}',
      );
      expect(
        find.byKey(const Key('customer-favorite-product-option-6-1-11')),
        findsNothing,
        reason: 'hidden/unavailable products must not be offered as favorites',
      );
      await tester.tap(
        find.byKey(const Key('customer-favorite-product-add-5')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('customer-favorite-1')), findsOneWidget);
      expect(find.byKey(const Key('customer-favorite-2')), findsOneWidget);
      expect(
        find.byKey(const Key('customer-offers-unavailable')),
        findsOneWidget,
      );
      // B05 has no customer-facing eligible-offers list endpoint; its
      // promotion definitions/coupons routes are admin-only. Customer quote
      // context also has empty segment and first-order evidence sets, so it
      // cannot provide customer-scoped eligibility for this screen.
      expect(find.byKey(const Key('customer-offer-row-1')), findsNothing);

      api.close(force: true);
      final secondCustomerToken = _FixtureTokenStore('customer-b-session-one');
      api = _api(backend, secondCustomerToken);
      await tester.pumpWidget(_app(_screen(api)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('customer-favorites-empty')), findsOneWidget);
      expect(find.byKey(const Key('customer-favorite-1')), findsNothing);
      api.close(force: true);

      final reloginToken = _FixtureTokenStore('customer-a-session-two');
      api = _api(backend, reloginToken);
      await tester.pumpWidget(_app(_screen(api)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('customer-favorite-1')), findsOneWidget);
      expect(find.byKey(const Key('customer-favorite-2')), findsOneWidget);
      expect(backend.favoriteIdsFor('customer-a'), [1, 2]);
      expect(backend.favoriteIdsFor('customer-b'), isEmpty);
      api.close(force: true);
    },
  );
}

CustomerFavoritesOffersScreen _screen(ApiClient api) =>
    CustomerFavoritesOffersScreen(
      key: UniqueKey(),
      catalogService: CustomerCatalogService(api),
      favoritesService: CustomerFavoritesService(api),
      searchService: CustomerSearchService(api),
    );

ApiClient _api(_FavoriteBackend backend, SessionTokenStore tokenStore) =>
    ApiClient(
      baseUri: Uri.parse('https://fixture.invalid/'),
      tokenStore: tokenStore,
      httpClient: FakeApiHttpClient(backend.handle),
    );

Widget _app(Widget child) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

final class _FixtureTokenStore implements SessionTokenStore {
  const _FixtureTokenStore(this.token);

  final String token;

  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: token,
    sessionId: token.hashCode,
    expiresAt: DateTime.utc(2030),
    principalKind: SessionPrincipalKind.customer,
  );

  @override
  Future<void> write(StoredSessionToken session) async {}

  @override
  Future<void> clear() async {}
}

final class _FavoriteBackend {
  final List<String> requests = [];
  final Map<String, List<Map<String, Object?>>> _favorites = {
    'customer-a': [],
    'customer-b': [],
  };
  var _nextId = 1;

  List<int> favoriteIdsFor(String customer) => [
    for (final favorite in _favorites[customer]!)
      favorite['favoriteId']! as int,
  ];

  FakeApiResponse handle(
    String method,
    Uri uri,
    Map<String, String> headers,
    String body,
  ) {
    if (method == 'GET' && uri.path == '/api/customer/favorites') {
      requests.add('$method ${uri.path}');
      final favorites = _favorites[_customerFor(headers)]!;
      return (statusCode: HttpStatus.ok, body: {'favorites': favorites});
    }
    if (method == 'GET' && uri.path == '/api/stores') {
      requests.add('$method ${uri.path}');
      return (
        statusCode: HttpStatus.ok,
        body: {
          'stores': [
            {
              'storeId': 1,
              'nameAr': 'متجر ظاهر',
              'nameEn': 'Fixture visible store',
              'status': 'open',
              'logoUrl': null,
              'coverUrl': null,
            },
          ],
        },
      );
    }
    if (method == 'GET' && uri.path == '/api/catalog/products/search') {
      requests.add('$method ${uri.path}');
      return (
        statusCode: HttpStatus.ok,
        body: {
          'products': [
            {
              'productId': 5,
              'nameAr': 'طماطم',
              'nameEn': 'Tomato',
              'storeId': 1,
              'storeNameAr': 'متجر ظاهر',
              'storeNameEn': 'Fixture visible store',
              'branchId': 10,
              'branchAddress': 'Fixture visible branch',
              'isAvailable': true,
              'prices': [
                {
                  'currency': 'USD',
                  'originalMinor': 500,
                  'discountedMinor': null,
                },
              ],
            },
          ],
        },
      );
    }
    if (method == 'POST' && uri.path == '/api/customer/favorites') {
      requests.add('$method ${uri.path}');
      final customer = _customerFor(headers);
      final favorites = _favorites[customer]!;
      final data = jsonDecode(body) as Map<String, dynamic>;
      final isStore = data.containsKey('storeId');
      final storeId = isStore ? data['storeId'] as int : null;
      final productId = isStore ? null : data['productId'] as int;
      final favorite = <String, Object?>{
        'favoriteId': _nextId++,
        'itemType': isStore ? 'store' : 'product',
        'storeId': storeId,
        'productId': productId,
        'nameAr': isStore ? 'متجر ظاهر' : 'طماطم',
        'nameEn': isStore ? 'Fixture visible store' : 'Tomato',
        'createdAt': DateTime.utc(2026).toIso8601String(),
      };
      favorites.add(favorite);
      return (statusCode: HttpStatus.created, body: {'favorite': favorite});
    }
    if (method == 'DELETE' && uri.path.startsWith('/api/customer/favorites/')) {
      requests.add('$method ${uri.path}');
      final customer = _customerFor(headers);
      final favorites = _favorites[customer]!;
      final favoriteId = int.parse(uri.path.split('/').last);
      favorites.removeWhere((favorite) => favorite['favoriteId'] == favoriteId);
      return (statusCode: HttpStatus.ok, body: {'deleted': true});
    }
    requests.add('$method ${uri.path}');
    return (statusCode: HttpStatus.notFound, body: {'error': 'not_found'});
  }

  String _customerFor(Map<String, String> headers) {
    final authorization = headers[HttpHeaders.authorizationHeader];
    if (authorization == null) throw StateError('Customer auth is required.');
    final token = authorization.replaceFirst('Bearer ', '');
    return token.startsWith('customer-a') ? 'customer-a' : 'customer-b';
  }
}
