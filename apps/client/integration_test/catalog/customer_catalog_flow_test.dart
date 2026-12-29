import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/customer_addresses/customer_addresses_service.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_catalog_screen.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_catalog_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('customer selects a visible store and branch catalog', (
    tester,
  ) async {
    late HttpServer server;
    final requestedPaths = <String>[];
    final imageBytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAFklEQVR4nGM8IafBwMDAxMDAwMDAAAANcgESOXKF8gAAAABJRU5ErkJggg==',
    );

    await tester.runAsync(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        requestedPaths.add(request.uri.path);
        if (request.uri.path == '/api/stores' && request.method == 'GET') {
          await _json(request.response, {
            'stores': [
              {
                'storeId': 101,
                'nameAr': 'متجر بيروت',
                'nameEn': 'Beirut Market',
                'status': 'open',
                'categories': [],
                'logoUrl': '/api/stores/101/media/logo',
                'coverUrl': '/api/stores/101/media/cover',
              },
            ],
          });
          return;
        }
        if (request.uri.path == '/api/stores/101/branches' &&
            request.method == 'GET') {
          await _json(request.response, {
            'branches': [
              {
                'branchId': 201,
                'storeId': 101,
                'address': 'فرع الحمرا',
                'latitude': 33.8938,
                'longitude': 35.5018,
                'phone': '+96100000001',
                'openingHours': '09:00-17:00',
                'deliveryZone': 'Beirut Central',
                'isVisible': true,
              },
              {
                'branchId': 202,
                'storeId': 101,
                'address': 'فرع طرابلس',
                'latitude': 34.4367,
                'longitude': 35.8497,
                'phone': '+96100000002',
                'openingHours': '10:00-18:00',
                'deliveryZone': 'North',
                'isVisible': true,
              },
              {
                'branchId': 203,
                'storeId': 101,
                'address': 'Hidden location',
                'latitude': 33.9,
                'longitude': 35.5,
                'phone': '+96100000003',
                'openingHours': 'closed',
                'deliveryZone': 'Hidden zone',
                'isVisible': false,
              },
            ],
          });
          return;
        }
        if (request.uri.path == '/api/branches/201/products' &&
            request.method == 'GET') {
          await _json(request.response, {
            'products': [
              _productJson(
                productId: 501,
                priceUsd: 9223372036854775807,
                discountedUsd: 9223372036854775806,
                priceLbp: 9223372036854775807,
              ),
              _productJson(
                productId: 502,
                priceUsd: 1000,
                discountedUsd: null,
                priceLbp: 1100000,
                isAvailable: false,
              ),
            ],
          });
          return;
        }
        if (request.uri.path == '/api/branches/202/products' &&
            request.method == 'GET') {
          await _json(request.response, {
            'products': [
              _productJson(
                productId: 501,
                priceUsd: 1499,
                discountedUsd: null,
                priceLbp: 1650000,
              ),
            ],
          });
          return;
        }
        if (request.uri.path.startsWith('/api/stores/101/media/') ||
            request.uri.path.startsWith('/api/catalog/products/501/media/')) {
          request.response.statusCode = HttpStatus.ok;
          request.response.headers.contentType = ContentType('image', 'png');
          request.response.add(imageBytes);
          await request.response.close();
          return;
        }
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      });
    });

    final httpClient = await tester.runAsync(() async => HttpClient());
    final apiClient = ApiClient(
      baseUri: Uri.parse('http://127.0.0.1:${server.port}/'),
      tokenStore: _MemoryTokenStore(),
      httpClient: httpClient!,
    );
    addTearDown(() async {
      apiClient.close(force: true);
      httpClient.close(force: true);
      await server.close(force: true);
    });

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CustomerCatalogScreen(
          service: CustomerCatalogService(apiClient),
          addressesService: CustomerAddressesService(apiClient),
          tokenStore: _MemoryTokenStore(),
          onSignedOut: (_) {},
        ),
      ),
    );
    await _settleNetwork(tester);

    expect(find.text('Hidden location'), findsNothing);
    expect(find.byKey(const Key('customer-catalog-store')), findsOneWidget);
    await tester.tap(find.byKey(const Key('customer-catalog-store')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('متجر بيروت').last);
    await _settleNetwork(tester);

    expect(find.byKey(const Key('customer-catalog-branch')), findsOneWidget);
    await tester.tap(find.byKey(const Key('customer-catalog-branch')));
    await tester.pumpAndSettle();
    expect(find.text('Hidden location'), findsNothing);
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('customer-catalog-branch')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('فرع الحمرا').last);
    await _settleNetwork(tester);

    expect(find.text('صنف تجريبي'), findsOneWidget);
    expect(find.text('صنف غير متوفر'), findsNothing);
    expect(find.text('متوفر'), findsOneWidget);
    expect(
      find.byKey(const Key('customer-price-original-USD')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('customer-price-discounted-USD')),
      findsOneWidget,
    );
    final firstUsdPrice = tester
        .widget<Text>(find.byKey(const Key('customer-price-original-USD')))
        .data;
    expect(
      firstUsdPrice!.replaceAll(RegExp(r'[^0-9]'), ''),
      '9223372036854775807',
    );
    final firstDiscountedUsdPrice = tester
        .widget<Text>(find.byKey(const Key('customer-price-discounted-USD')))
        .data;
    expect(
      firstDiscountedUsdPrice!.replaceAll(RegExp(r'[^0-9]'), ''),
      '9223372036854775806',
    );
    final firstLbpPrice = tester
        .widget<Text>(find.byKey(const Key('customer-price-original-LBP')))
        .data;
    expect(
      firstLbpPrice!.replaceAll(RegExp(r'[^0-9]'), ''),
      '9223372036854775807',
    );
    expect(
      find.byKey(const Key('customer-product-images-501')),
      findsOneWidget,
    );
    expect(requestedPaths, contains('/api/branches/201/products'));
    expect(requestedPaths, contains('/api/catalog/products/501/media/601'));
    await tester.tap(
      find.byKey(const Key('customer-product-image-select-501-602')),
    );
    await _settleNetwork(tester);
    expect(requestedPaths, contains('/api/catalog/products/501/media/602'));

    await tester.tap(find.byKey(const Key('customer-catalog-branch')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('فرع طرابلس').last);
    await _settleNetwork(tester);
    expect(requestedPaths, contains('/api/branches/202/products'));
    expect(find.byKey(const Key('customer-branch-202')), findsOneWidget);
    expect(find.text('متوفر'), findsOneWidget);
    expect(
      find.byKey(const Key('customer-price-discounted-USD')),
      findsNothing,
    );
    final secondUsdPrice = tester
        .widget<Text>(find.byKey(const Key('customer-price-original-USD')))
        .data;
    final secondLbpPrice = tester
        .widget<Text>(find.byKey(const Key('customer-price-original-LBP')))
        .data;
    expect(secondUsdPrice, isNot(firstUsdPrice));
    expect(secondLbpPrice, isNot(firstLbpPrice));

    tester.view.physicalSize = const Size(1200, 900);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CustomerCatalogScreen(
          service: CustomerCatalogService(apiClient),
          addressesService: CustomerAddressesService(apiClient),
          tokenStore: _MemoryTokenStore(),
          onSignedOut: (_) {},
        ),
      ),
    );
    await _settleNetwork(tester);
    final direction = tester.widget<Directionality>(
      find
          .ancestor(
            of: find.byKey(const Key('customer-catalog-list')),
            matching: find.byType(Directionality),
          )
          .first,
    );
    expect(direction.textDirection, TextDirection.ltr);
    final grid = tester.widget<GridView>(
      find.byKey(const Key('customer-catalog-products')),
    );
    expect(
      (grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
          .crossAxisCount,
      greaterThan(1),
    );
    expect(find.text('Sample item'), findsOneWidget);
  });
}

Map<String, Object?> _productJson({
  required int productId,
  required int priceUsd,
  required int? discountedUsd,
  required int priceLbp,
  bool isAvailable = true,
}) => {
  'productId': productId,
  'nameAr': productId == 502 ? 'صنف غير متوفر' : 'صنف تجريبي',
  'nameEn': 'Sample item',
  'description': 'Description',
  'categoryId': 1,
  'subcategoryId': null,
  'isAvailable': isAvailable,
  'prices': [
    {
      'currency': 'USD',
      'originalMinor': priceUsd,
      'discountedMinor': discountedUsd,
    },
    {'currency': 'LBP', 'originalMinor': priceLbp, 'discountedMinor': null},
  ],
  'media': [
    {
      'mediaId': 601,
      'contentType': 'image/png',
      'position': 0,
      'isPrimary': true,
      'sizeBytes': 68,
      'url': '/api/catalog/products/$productId/media/601',
    },
    {
      'mediaId': 602,
      'contentType': 'image/png',
      'position': 1,
      'isPrimary': false,
      'sizeBytes': 68,
      'url': '/api/catalog/products/$productId/media/602',
    },
  ],
};

Future<void> _json(HttpResponse response, Object value) async {
  response.statusCode = HttpStatus.ok;
  response.headers.contentType = ContentType.json;
  response.write(jsonEncode(value));
  await response.close();
}

Future<void> _settleNetwork(WidgetTester tester) async {
  for (var index = 0; index < 8; index++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

final class _MemoryTokenStore implements SessionTokenStore {
  static final _session = StoredSessionToken(
    token: 'fixture-customer-token',
    sessionId: 42,
    expiresAt: DateTime.utc(2099),
    principalKind: SessionPrincipalKind.customer,
  );

  @override
  Future<void> clear() async {}

  @override
  Future<StoredSessionToken?> read() async => _session;

  @override
  Future<void> write(StoredSessionToken token) async {}
}
