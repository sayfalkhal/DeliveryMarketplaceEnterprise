import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_search_screen.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_search_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets(
    'Arabic, English, and barcode searches preserve branch rows and separate currencies in comparison',
    (tester) async {
      final searchedTerms = <String>[];
      List<int>? comparedProductIds;
      final http = FakeApiHttpClient((method, uri, headers, body) {
        if (method == 'GET' && uri.path == '/api/catalog/products/search') {
          final query = uri.queryParameters['q']!;
          searchedTerms.add(query);
          return (statusCode: HttpStatus.ok, body: {'products': _rows});
        }
        if (method == 'POST' && uri.path == '/api/catalog/products/compare') {
          comparedProductIds =
              ((jsonDecode(body) as Map<String, dynamic>)['productIds'] as List)
                  .cast<int>();
          return (statusCode: HttpStatus.ok, body: {'products': _rows});
        }
        return (statusCode: HttpStatus.notFound, body: {'error': 'missing'});
      });
      final api = ApiClient(
        baseUri: Uri.parse('https://fixture.invalid/'),
        tokenStore: _FixtureTokenStore(),
        httpClient: http,
      );
      try {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CustomerSearchScreen(service: CustomerSearchService(api)),
          ),
        );
        await tester.pumpAndSettle();

        for (final query in ['طماطم', 'tomato', '001234500067']) {
          await tester.enterText(
            find.byKey(const Key('customer-search-query')),
            query,
          );
          await tester.tap(find.byKey(const Key('customer-search-submit')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('customer-search-result-5-1-10')),
            findsOneWidget,
          );
        }
        expect(searchedTerms, ['طماطم', 'tomato', '001234500067']);
        expect(
          find.byKey(const Key('customer-search-result-5-2-20')),
          findsOneWidget,
          reason: 'same product remains a separate result in another branch',
        );

        final checkboxes = find.byType(Checkbox);
        await tester.tap(checkboxes.at(0));
        await tester.pumpAndSettle();
        await tester.tap(checkboxes.at(2));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('customer-search-compare')));
        await tester.pumpAndSettle();
        expect(comparedProductIds, [5, 6]);
        expect(
          find.byKey(const Key('customer-comparison-title')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('customer-search-result-5-1-10')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('customer-search-result-5-2-20')),
          findsOneWidget,
        );
        expect(find.text('Original: USD 100.00'), findsOneWidget);
        expect(find.text('Current: USD 90.00'), findsOneWidget);
        expect(find.text('Original: LBP 10,000,000'), findsOneWidget);
        expect(find.text('Current: LBP 9,000,000'), findsOneWidget);
        expect(find.text('USD 12.50'), findsOneWidget);
        expect(find.textContaining('LBP 12.50'), findsNothing);

        await tester.enterText(
          find.byKey(const Key('customer-search-query')),
          '',
        );
        await tester.tap(find.byKey(const Key('customer-search-submit')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('customer-search-empty')), findsOneWidget);
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );
}

const _rows = [
  {
    'productId': 5,
    'nameAr': 'طماطم',
    'nameEn': 'Tomato',
    'storeId': 1,
    'storeNameAr': 'متجر الأول',
    'storeNameEn': 'First Store',
    'branchId': 10,
    'branchAddress': 'Fixture branch one',
    'isAvailable': true,
    'prices': [
      {'currency': 'USD', 'originalMinor': 10000, 'discountedMinor': 9000},
      {
        'currency': 'LBP',
        'originalMinor': 10000000,
        'discountedMinor': 9000000,
      },
    ],
  },
  {
    'productId': 5,
    'nameAr': 'طماطم',
    'nameEn': 'Tomato',
    'storeId': 2,
    'storeNameAr': 'متجر الثاني',
    'storeNameEn': 'Second Store',
    'branchId': 20,
    'branchAddress': 'Fixture branch two',
    'isAvailable': true,
    'prices': [
      {'currency': 'USD', 'originalMinor': 11000, 'discountedMinor': null},
      {'currency': 'LBP', 'originalMinor': 11000000, 'discountedMinor': null},
    ],
  },
  {
    'productId': 6,
    'nameAr': 'تفاح',
    'nameEn': 'Apple',
    'storeId': 1,
    'storeNameAr': 'متجر الأول',
    'storeNameEn': 'First Store',
    'branchId': 10,
    'branchAddress': 'Fixture branch one',
    'isAvailable': true,
    'prices': [
      {'currency': 'USD', 'originalMinor': 1250, 'discountedMinor': null},
    ],
  },
];

final class _FixtureTokenStore implements SessionTokenStore {
  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-customer-session',
    sessionId: 1,
    expiresAt: DateTime.utc(2030),
    principalKind: SessionPrincipalKind.customer,
  );

  @override
  Future<void> write(StoredSessionToken session) async {}

  @override
  Future<void> clear() async {}
}
