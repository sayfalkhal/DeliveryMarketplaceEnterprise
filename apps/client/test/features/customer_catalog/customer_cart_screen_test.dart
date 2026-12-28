import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_cart_screen.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_cart_service.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_catalog_screen.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_catalog_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets('cart keeps store/branch, item notes, server price and version', (
    tester,
  ) async {
    final backend = _CartBackend();
    final api = ApiClient(
      baseUri: Uri.parse('https://fixture.invalid/'),
      tokenStore: const _TokenStore(),
      httpClient: FakeApiHttpClient(backend.handle),
    );
    await tester.pumpWidget(
      MaterialApp(home: CustomerCartScreen(service: CustomerCartService(api))),
    );
    await tester.pumpAndSettle();

    expect(find.text('Fixture product · Fixture store'), findsOneWidget);
    expect(find.text('Fixture branch address'), findsOneWidget);
    expect(find.text('12.50 USD'), findsOneWidget);
    expect(find.text('No onions'), findsOneWidget);
    expect(find.byKey(const Key('customer-cart-increase-8')), findsOneWidget);

    await tester.tap(find.byKey(const Key('customer-cart-increase-8')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('customer-cart-quantity-8')), findsOneWidget);
    expect(backend.version, 5);
    expect(backend.quantity, 3);

    await tester.enterText(
      find.byKey(const Key('customer-cart-note-8')),
      'fixture note updated',
    );
    await tester.tap(find.byKey(const Key('customer-cart-save-note-8')));
    await tester.pumpAndSettle();
    expect(backend.note, 'fixture note updated');
    expect(backend.version, 6);

    await tester.tap(find.byKey(const Key('customer-cart-remove-8')));
    await tester.pumpAndSettle();
    expect(find.text('Your cart is empty.'), findsOneWidget);
    expect(backend.version, 7);
  });

  testWidgets('nonempty cart opens checkout in English LTR and Arabic RTL', (
    tester,
  ) async {
    final backend = _CartBackend();
    final checkoutBackend = _CheckoutEntryBackend(backend);
    final api = ApiClient(
      baseUri: Uri.parse('https://fixture.invalid/'),
      tokenStore: const _TokenStore(),
      httpClient: FakeApiHttpClient(checkoutBackend.handle),
    );
    for (final locale in [const Locale('en'), const Locale('ar')]) {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey('checkout-entry-${locale.languageCode}'),
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CustomerCartScreen(service: CustomerCartService(api)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('customer-cart-line-8')), findsOneWidget);
      expect(find.byKey(const Key('customer-cart-checkout')), findsOneWidget);
      expect(
        Directionality.of(tester.element(find.byKey(const Key('customer-cart-checkout')))),
        locale.languageCode == 'ar' ? TextDirection.rtl : TextDirection.ltr,
      );
      await tester.tap(find.byKey(const Key('customer-cart-checkout')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('customer-checkout-screen')), findsOneWidget);
      expect(find.byKey(const Key('customer-checkout-address')), findsOneWidget);
    }
    api.close(force: true);
  });

  testWidgets('a stale write reloads and exposes an explicit refresh action', (
    tester,
  ) async {
    final backend = _CartBackend()..conflictNextPatch = true;
    final api = ApiClient(
      baseUri: Uri.parse('https://fixture.invalid/'),
      tokenStore: const _TokenStore(),
      httpClient: FakeApiHttpClient(backend.handle),
    );
    await tester.pumpWidget(
      MaterialApp(home: CustomerCartScreen(service: CustomerCartService(api))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('customer-cart-increase-8')));
    await tester.pumpAndSettle();
    expect(
      find.text('Cart changed elsewhere. Review it and retry.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('customer-cart-refresh')), findsOneWidget);
    expect(backend.version, 5);
    expect(backend.quantity, 2);
    api.close(force: true);
  });

  testWidgets(
    'catalog add sends selected store and branch without a client price',
    (tester) async {
      final backend = _CatalogCartBackend();
      final api = ApiClient(
        baseUri: Uri.parse('https://fixture.invalid/'),
        tokenStore: const _TokenStore(),
        httpClient: FakeApiHttpClient(backend.handle),
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CustomerCatalogScreen(
            service: CustomerCatalogService(api),
            tokenStore: const _TokenStore(),
            onSignedOut: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('customer-catalog-store')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fixture store').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('customer-catalog-branch')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fixture branch').first);
      await tester.pumpAndSettle();
      final addButton = find.byKey(const Key('customer-cart-add-5'));
      await tester.ensureVisible(addButton);
      await tester.pumpAndSettle();
      await tester.tap(addButton);
      await tester.pumpAndSettle();
      expect(backend.addRequest, {
        'expectedVersion': 0,
        'storeId': 3,
        'branchId': 4,
        'productId': 5,
        'quantity': 1,
        'customerNote': '',
      });
      expect(backend.addRequest!.containsKey('price'), isFalse);
      api.close(force: true);
    },
  );
}

final class _CheckoutEntryBackend {
  _CheckoutEntryBackend(this.cartBackend);
  final _CartBackend cartBackend;

  FakeApiResponse handle(
    String method,
    Uri uri,
    Map<String, String> headers,
    String body,
  ) {
    if (method == 'GET' && uri.path == '/api/customer/checkout/options') {
      return (
        statusCode: HttpStatus.ok,
        body: {
          'supportedReportCurrencies': ['USD'],
          'paymentMethods': ['cash_on_delivery'],
          'paymentCurrencies': ['USD'],
          'deliveryTimingModes': ['immediate'],
          'deliverySchedule': {
            'timezone': 'Asia/Beirut',
            'windows': [],
            'minimumLeadMinutes': null,
            'maximumBookingDays': null,
          },
          'confirmationAvailable': true,
          'settingsRevision': 1,
          'customItemPricingPolicy': 'block_confirmation',
        },
      );
    }
    if (method == 'GET' && uri.path == '/api/customer/addresses') {
      return (
        statusCode: HttpStatus.ok,
        body: {
          'addresses': [
            {
              'addressId': 3,
              'label': 'Home',
              'addressText': 'Fixture address',
              'latitude': null,
              'longitude': null,
              'locationSource': 'manual',
              'deliveryRegionKey': 'fixture-region',
              'createdAt': '2026-01-01T00:00:00Z',
              'updatedAt': '2026-01-01T00:00:00Z',
            },
          ],
        },
      );
    }
    return cartBackend.handle(method, uri, headers, body);
  }
}

final class _CatalogCartBackend {
  Map<String, dynamic>? addRequest;

  FakeApiResponse handle(
    String method,
    Uri uri,
    Map<String, String> headers,
    String body,
  ) {
    if (method == 'GET' && uri.path == '/api/stores') {
      return (
        statusCode: HttpStatus.ok,
        body: {
          'stores': [
            {
              'storeId': 3,
              'nameAr': 'متجر تجريبي',
              'nameEn': 'Fixture store',
              'status': 'open',
              'logoUrl': null,
              'coverUrl': null,
            },
          ],
        },
      );
    }
    if (method == 'GET' && uri.path == '/api/stores/3/branches') {
      return (
        statusCode: HttpStatus.ok,
        body: {
          'branches': [
            {
              'branchId': 4,
              'storeId': 3,
              'address': 'Fixture branch',
              'latitude': 33.9,
              'longitude': 35.5,
              'phone': '+15550000000',
              'openingHours': 'always',
              'deliveryZone': 'fixture-zone',
              'isVisible': true,
            },
          ],
        },
      );
    }
    if (method == 'GET' && uri.path == '/api/branches/4/products') {
      return (
        statusCode: HttpStatus.ok,
        body: {
          'products': [
            {
              'productId': 5,
              'nameAr': 'صنف تجريبي',
              'nameEn': 'Fixture product',
              'description': null,
              'categoryId': 1,
              'subcategoryId': null,
              'isAvailable': true,
              'prices': [
                {
                  'currency': 'USD',
                  'originalMinor': 1250,
                  'discountedMinor': null,
                },
              ],
              'media': [],
            },
          ],
        },
      );
    }
    if (method == 'GET' && uri.path == '/api/customer/cart') {
      return (statusCode: HttpStatus.ok, body: {'version': 0, 'lines': []});
    }
    if (method == 'POST' && uri.path == '/api/customer/cart') {
      addRequest = jsonDecode(body) as Map<String, dynamic>;
      return (statusCode: HttpStatus.ok, body: {'version': 1, 'lines': []});
    }
    return (statusCode: HttpStatus.notFound, body: {'error': 'not_found'});
  }
}

final class _CartBackend {
  var version = 4;
  var quantity = 2;
  var note = 'No onions';
  var hasLine = true;
  var conflictNextPatch = false;

  FakeApiResponse handle(
    String method,
    Uri uri,
    Map<String, String> headers,
    String body,
  ) {
    if (headers[HttpHeaders.authorizationHeader] !=
        'Bearer fixture-cart-token') {
      return (
        statusCode: HttpStatus.unauthorized,
        body: {'error': 'unauthorized'},
      );
    }
    if (method == 'GET' && uri.path == '/api/customer/cart') return _response();
    if (method == 'PATCH' && uri.path == '/api/customer/cart/lines/8') {
      final request = jsonDecode(body) as Map<String, dynamic>;
      if (conflictNextPatch) {
        conflictNextPatch = false;
        version++;
        return (
          statusCode: HttpStatus.conflict,
          body: {'error': 'cart_version_conflict'},
        );
      }
      if (request['expectedVersion'] != version) {
        return (
          statusCode: HttpStatus.conflict,
          body: {'error': 'cart_version_conflict'},
        );
      }
      quantity = request['quantity'] as int;
      note = request['customerNote'] as String;
      version++;
      return _response();
    }
    if (method == 'DELETE' && uri.path == '/api/customer/cart/lines/8') {
      if (int.tryParse(uri.queryParameters['expectedVersion'] ?? '') !=
          version) {
        return (
          statusCode: HttpStatus.conflict,
          body: {'error': 'cart_version_conflict'},
        );
      }
      hasLine = false;
      version++;
      return _response();
    }
    return (statusCode: HttpStatus.notFound, body: {'error': 'not_found'});
  }

  FakeApiResponse _response() => (
    statusCode: HttpStatus.ok,
    body: {
      'version': version,
      'lines': hasLine
          ? [
              {
                'cartLineId': 8,
                'storeId': 3,
                'storeNameAr': 'متجر تجريبي',
                'storeNameEn': 'Fixture store',
                'branchId': 4,
                'branchAddress': 'Fixture branch address',
                'productId': 5,
                'productNameAr': 'صنف تجريبي',
                'productNameEn': 'Fixture product',
                'quantity': quantity,
                'customerNote': note,
                'available': true,
                'prices': [
                  {
                    'currency': 'USD',
                    'originalUnitPriceMinor': '1250',
                    'effectiveUnitPriceMinor': '1250',
                    'updatedAt': '2026-12-25T00:00:00Z',
                  },
                  {
                    'currency': 'LBP',
                    'originalUnitPriceMinor': '1000000',
                    'effectiveUnitPriceMinor': '990000',
                    'updatedAt': '2026-12-25T00:00:00Z',
                  },
                ],
              },
            ]
          : [],
    },
  );
}

final class _TokenStore implements SessionTokenStore {
  const _TokenStore();
  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-cart-token',
    sessionId: 8,
    expiresAt: DateTime.utc(2030),
    principalKind: SessionPrincipalKind.customer,
  );
  @override
  Future<void> write(StoredSessionToken session) async {}
  @override
  Future<void> clear() async {}
}
