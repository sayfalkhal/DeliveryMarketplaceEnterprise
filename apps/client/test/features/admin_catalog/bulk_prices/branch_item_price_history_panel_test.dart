import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/price_history/branch_item_price_history_panel.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fake_api_http_client.dart';

void main() {
  testWidgets(
    'retries history load and renders actor/reference with legacy nulls',
    (tester) async {
      var calls = 0;
      final requests = <(String, String)>[];
      final http = FakeApiHttpClient((method, uri, _, _) {
        requests.add((method, uri.path));
        calls++;
        if (calls == 1) {
          return (
            statusCode: 503,
            body: <String, Object?>{'error': 'unavailable'},
          );
        }
        return (
          statusCode: 200,
          body: <String, Object?>{
            'history': [
              {
                'historyId': 1,
                'branchId': 8,
                'productId': 42,
                'currency': 'USD',
                'oldOriginalMinor': 1299,
                'oldDiscountedMinor': 1099,
                'newOriginalMinor': 1399,
                'newDiscountedMinor': 1199,
                'changedAt': '2026-12-23T12:00:00Z',
                'changedByAccountId': 701,
                'changeReference': 'PO-038-2026',
              },
              {
                'historyId': 2,
                'branchId': 8,
                'productId': 42,
                'currency': 'LBP',
                'oldOriginalMinor': null,
                'oldDiscountedMinor': null,
                'newOriginalMinor': 11000000,
                'newDiscountedMinor': null,
                'changedAt': '2026-12-22T12:00:00Z',
                'changedByAccountId': null,
                'changeReference': null,
              },
              {
                'historyId': 3,
                'branchId': 8,
                'productId': 42,
                'currency': 'USD',
                'oldOriginalMinor': 9223372036854775807,
                'oldDiscountedMinor': null,
                'newOriginalMinor': 9223372036854775806,
                'newDiscountedMinor': null,
                'changedAt': '2026-12-21T12:00:00Z',
                'changedByAccountId': 701,
                'changeReference': 'MAX-MINOR',
              },
            ],
          },
        );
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
              body: BranchItemPriceHistoryPanel(
                apiClient: api,
                branchId: 8,
                productId: 42,
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('price-history-8-42')));
        await tester.pumpAndSettle();
        expect(find.text(l10n.priceHistoryLoadFailed), findsOneWidget);
        await tester.tap(find.byTooltip(l10n.priceHistoryRetry));
        await tester.pumpAndSettle();
        expect(calls, 2);
        expect(
          requests.every(
            (request) =>
                request.$2 ==
                '/api/admin/catalog/branches/8/items/42/price-history',
          ),
          isTrue,
        );
        expect(find.textContaining('USD: \$12.99 → \$13.99'), findsOneWidget);
        expect(find.textContaining('701 / PO-038-2026'), findsOneWidget);
        expect(find.textContaining('LBP: — → 11000000 LBP'), findsOneWidget);
        expect(
          find.textContaining(
            'USD: \$92233720368547758.07 → \$92233720368547758.06',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('— / —'), findsOneWidget);
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );
}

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
