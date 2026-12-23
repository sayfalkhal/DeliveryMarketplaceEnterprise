import 'dart:convert';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/bulk_prices/bulk_branch_price_panel.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fake_api_http_client.dart';

void main() {
  testWidgets(
    'retries load and bulk update, preserving two-branch currency entries',
    (tester) async {
      var getCalls = 0;
      var postCalls = 0;
      final requests = <(String, String, Map<String, dynamic>?)>[];
      final http = FakeApiHttpClient((method, uri, _, bodyText) {
        final body = bodyText.isEmpty
            ? null
            : jsonDecode(bodyText) as Map<String, dynamic>;
        requests.add((method, uri.path, body));
        if (method == 'GET' &&
            uri.path == '/api/admin/catalog/branches/8/items') {
          getCalls++;
          return getCalls == 1
              ? (
                  statusCode: 503,
                  body: <String, Object?>{'error': 'unavailable'},
                )
              : (
                  statusCode: 200,
                  body: <String, Object?>{
                    'items': [
                      _item(8, 42, 1299, 11000000),
                      _item(8, 43, 2499, 22000000),
                    ],
                  },
                );
        }
        if (method == 'GET' &&
            uri.path == '/api/admin/catalog/branches/9/items') {
          return (
            statusCode: 200,
            body: <String, Object?>{
              'items': [_item(9, 42, 1599, 13000000)],
            },
          );
        }
        if (method == 'POST' && uri.path.endsWith('/bulk-prices')) {
          postCalls++;
          if (postCalls == 1) {
            return (
              statusCode: 503,
              body: <String, Object?>{'error': 'unavailable'},
            );
          }
          final entries = body!['entries'] as List;
          return (
            statusCode: 200,
            body: <String, Object?>{
              'count': entries.length,
              'updated': [
                for (final entry in entries)
                  {
                    'branchId': 8,
                    'productId': (entry as Map)['productId'],
                    'availability': 'available',
                    'substituteProductId': null,
                    'prices': entry['prices'],
                  },
              ],
            },
          );
        }
        return (statusCode: 404, body: <String, Object?>{'error': 'not_found'});
      });
      final api = ApiClient(
        baseUri: Uri.parse('http://fixture.test/'),
        tokenStore: _TokenStore(),
        httpClient: http,
      );
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      try {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ListView(
                children: [
                  BulkBranchPricePanel(
                    apiClient: api,
                    branches: const [
                      BulkBranchPriceOption(id: 8, name: 'North'),
                      BulkBranchPriceOption(id: 9, name: 'South'),
                    ],
                    products: const [
                      BulkBranchPriceProductOption(productId: 42, name: 'Tea'),
                      BulkBranchPriceProductOption(
                        productId: 43,
                        name: 'Coffee',
                      ),
                    ],
                    canView: true,
                    canEdit: true,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(l10n.priceHistoryLoadFailed), findsOneWidget);
        await tester.tap(find.byTooltip(l10n.priceHistoryRetry));
        await tester.pumpAndSettle();
        expect(getCalls, 2);

        await tester.tap(find.byKey(const Key('admin-bulk-price-select-all')));
        await tester.pumpAndSettle();
        for (final productId in [42, 43]) {
          for (final (currency, field, value) in [
            ('USD', 'original', productId == 42 ? '14.99' : '25.99'),
            ('USD', 'discount', ''),
            ('LBP', 'original', productId == 42 ? '12000000' : '23000000'),
            ('LBP', 'discount', ''),
          ]) {
            final finder = find.byKey(
              Key('bulk-price-$currency-$field-$productId'),
            );
            await tester.ensureVisible(finder);
            await tester.pumpAndSettle();
            await tester.enterText(finder, value);
          }
        }
        await tester.enterText(
          find.byKey(const Key('admin-bulk-price-reference')),
          ' PO-38-2026 ',
        );
        final apply = find.byKey(const Key('admin-bulk-price-apply'));
        await tester.ensureVisible(apply);
        await tester.pumpAndSettle();
        await tester.tap(apply);
        await tester.pumpAndSettle();
        expect(find.text(l10n.branchItemError), findsOneWidget);
        expect(postCalls, 1);

        await tester.ensureVisible(apply);
        await tester.pumpAndSettle();
        await tester.tap(apply);
        await tester.pumpAndSettle();
        expect(postCalls, 2);
        final submitted = requests.last.$3!;
        expect(submitted['changeReference'], 'PO-38-2026');
        final entries = submitted['entries'] as List;
        expect(entries.map((entry) => (entry as Map)['productId']).toSet(), {
          42,
          43,
        });
        final firstPrices = (entries.first as Map)['prices'] as List;
        expect(firstPrices, [
          {'currency': 'USD', 'originalMinor': 1499, 'discountedMinor': null},
          {
            'currency': 'LBP',
            'originalMinor': 12000000,
            'discountedMinor': null,
          },
        ]);
        expect(find.text(l10n.bulkPriceApplied), findsOneWidget);

        await tester.tap(find.byKey(const Key('admin-bulk-price-branch')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('South').last);
        await tester.pumpAndSettle();
        expect(
          requests.any(
            (request) =>
                request.$1 == 'GET' &&
                request.$2 == '/api/admin/catalog/branches/9/items',
          ),
          isTrue,
        );
        await tester.tap(find.byKey(const Key('bulk-price-select-42')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const Key('bulk-price-USD-original-42')),
              )
              .initialValue,
          '15.99',
        );
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );
  testWidgets('uses exact BIGINT money bounds and rejects wrapped USD input', (
    tester,
  ) async {
    final submitted = <Map<String, dynamic>>[];
    final http = FakeApiHttpClient((method, uri, _, bodyText) {
      if (method == 'GET' &&
          uri.path == '/api/admin/catalog/branches/8/items') {
        return (
          statusCode: 200,
          body: <String, Object?>{
            'items': [_item(8, 42, 9223372036854775807, 9223372036854775807)],
          },
        );
      }
      if (method == 'POST' && uri.path.endsWith('/bulk-prices')) {
        submitted.add(jsonDecode(bodyText) as Map<String, dynamic>);
        return (
          statusCode: 200,
          body: <String, Object?>{'count': 1, 'updated': []},
        );
      }
      return (statusCode: 200, body: <String, Object?>{'items': []});
    });
    final api = ApiClient(
      baseUri: Uri.parse('http://fixture.test/'),
      tokenStore: _TokenStore(),
      httpClient: http,
    );
    try {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ListView(
              children: [
                BulkBranchPricePanel(
                  apiClient: api,
                  branches: const [BulkBranchPriceOption(id: 8, name: 'North')],
                  products: const [
                    BulkBranchPriceProductOption(productId: 42, name: 'Tea'),
                  ],
                  canView: true,
                  canEdit: true,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('bulk-price-select-42')));
      await tester.pumpAndSettle();
      final usd = find.byKey(const Key('bulk-price-USD-original-42'));
      final discount = find.byKey(const Key('bulk-price-USD-discount-42'));
      final lbp = find.byKey(const Key('bulk-price-LBP-original-42'));
      expect(
        tester.widget<TextFormField>(usd).initialValue,
        '92233720368547758.07',
      );
      await tester.enterText(usd, '184467440737095517');
      await tester.enterText(discount, '');
      await tester.enterText(lbp, '9223372036854775808');
      final apply = find.byKey(const Key('admin-bulk-price-apply'));
      await tester.ensureVisible(apply);
      await tester.tap(apply);
      await tester.pumpAndSettle();
      expect(submitted, isEmpty);

      await tester.enterText(usd, '92233720368547758.07');
      await tester.enterText(discount, '92233720368547758.07');
      await tester.enterText(lbp, '9223372036854775807');
      await tester.enterText(
        find.byKey(const Key('admin-bulk-price-reference')),
        'BIGINT-boundary',
      );
      await tester.ensureVisible(apply);
      await tester.tap(apply);
      await tester.pumpAndSettle();
      expect(submitted, hasLength(1));
      final prices =
          ((submitted.single['entries'] as List).single
                  as Map<String, dynamic>)['prices']
              as List;
      expect(prices, [
        {
          'currency': 'USD',
          'originalMinor': 9223372036854775807,
          'discountedMinor': 9223372036854775807,
        },
        {
          'currency': 'LBP',
          'originalMinor': 9223372036854775807,
          'discountedMinor': null,
        },
      ]);
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });
}

Map<String, Object?> _item(int branchId, int productId, int usd, int lbp) => {
  'branchId': branchId,
  'productId': productId,
  'availability': 'available',
  'substituteProductId': null,
  'prices': [
    {'currency': 'USD', 'originalMinor': usd, 'discountedMinor': null},
    {'currency': 'LBP', 'originalMinor': lbp, 'discountedMinor': null},
  ],
};

final class _TokenStore implements SessionTokenStore {
  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-test-only-token',
    sessionId: 38,
    expiresAt: DateTime.now().add(const Duration(hours: 1)),
    principalKind: SessionPrincipalKind.employee,
  );

  @override
  Future<void> clear() async {}

  @override
  Future<void> write(StoredSessionToken session) async {}
}
