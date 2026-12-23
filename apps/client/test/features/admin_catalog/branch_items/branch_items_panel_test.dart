import 'dart:convert';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/branch_items/branch_items_panel.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fake_api_http_client.dart';

void main() {
  testWidgets(
    'loads with retry, switches branches, validates minor units, and saves',
    (tester) async {
      var branchOneLoads = 0;
      final requests = <(String, String, Map<String, dynamic>?)>[];
      final http = FakeApiHttpClient((method, uri, _, bodyText) {
        final body = bodyText.isEmpty
            ? null
            : jsonDecode(bodyText) as Map<String, dynamic>;
        requests.add((method, uri.path, body));
        final path = uri.path;
        if (method == 'GET' && path == '/api/admin/catalog/branches/1/items') {
          branchOneLoads++;
          return branchOneLoads == 1
              ? (
                  statusCode: 503,
                  body: <String, Object?>{'error': 'unavailable'},
                )
              : (
                  statusCode: 200,
                  body: <String, Object?>{
                    'items': [_item(1, 42, 1299, 11000000)],
                  },
                );
        }
        if (method == 'GET' &&
            path == '/api/admin/catalog/branches/1/items/42/price-history') {
          return (statusCode: 200, body: <String, Object?>{'history': []});
        }
        if (method == 'GET' && path == '/api/admin/catalog/branches/2/items') {
          return (statusCode: 200, body: <String, Object?>{'items': []});
        }
        if (method == 'POST' && path == '/api/admin/catalog/branches/2/items') {
          return (statusCode: 201, body: <String, Object?>{'item': body!});
        }
        if (method == 'GET' &&
            path == '/api/admin/catalog/branches/2/items/42/price-history') {
          return (statusCode: 200, body: <String, Object?>{'history': []});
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
              body: BranchItemsPanel(
                apiClient: api,
                productId: 42,
                branches: const [
                  BranchItemBranchOption(id: 1, name: 'North'),
                  BranchItemBranchOption(id: 2, name: 'South'),
                ],
                canView: true,
                canAdd: true,
                canEdit: true,
                canDelete: true,
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pumpAndSettle();
        expect(find.text(l10n.branchItemError), findsOneWidget);
        await tester.tap(find.byTooltip(l10n.adminRetry));
        await tester.pumpAndSettle();
        expect(branchOneLoads, 2);
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const Key('admin-branch-item-USD-original-42')),
              )
              .controller
              ?.text,
          '12.99',
        );

        await tester.tap(find.byKey(const Key('admin-branch-item-branch-42')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('South').last);
        await tester.pumpAndSettle();

        final usdOriginal = find.byKey(
          const Key('admin-branch-item-USD-original-42'),
        );
        final usdDiscount = find.byKey(
          const Key('admin-branch-item-USD-discount-42'),
        );
        final lbpOriginal = find.byKey(
          const Key('admin-branch-item-LBP-original-42'),
        );
        final lbpDiscount = find.byKey(
          const Key('admin-branch-item-LBP-discount-42'),
        );
        await tester.enterText(usdOriginal, '1.005');
        await tester.enterText(usdDiscount, '');
        await tester.enterText(lbpOriginal, '21000000.5');
        await tester.enterText(lbpDiscount, '');
        await tester.tap(find.byKey(const Key('admin-branch-item-save-42')));
        await tester.pumpAndSettle();
        expect(find.text(l10n.invalidPrice), findsWidgets);
        expect(requests.where((request) => request.$1 == 'POST'), isEmpty);

        await tester.enterText(usdOriginal, '1.15');
        await tester.enterText(usdDiscount, '1.05');
        await tester.enterText(lbpOriginal, '21000000');
        await tester.enterText(lbpDiscount, '20000000');
        await tester.tap(find.byKey(const Key('admin-branch-item-save-42')));
        await tester.pumpAndSettle();
        final post = requests.lastWhere((request) => request.$1 == 'POST');
        expect(post.$2, '/api/admin/catalog/branches/2/items');
        expect(post.$3?['availability'], 'available');
        expect(post.$3?['prices'], [
          {'currency': 'USD', 'originalMinor': 115, 'discountedMinor': 105},
          {
            'currency': 'LBP',
            'originalMinor': 21000000,
            'discountedMinor': 20000000,
          },
        ]);
        expect(find.text(l10n.branchItemSaved), findsOneWidget);
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );

  testWidgets(
    'add-only permission can create without view and does not require history',
    (tester) async {
      final requests = <(String, String)>[];
      final http = FakeApiHttpClient((method, uri, _, bodyText) {
        requests.add((method, uri.path));
        if (method == 'POST') {
          return (
            statusCode: 201,
            body: <String, Object?>{
              'item': jsonDecode(bodyText) as Map<String, Object?>,
            },
          );
        }
        return (statusCode: 403, body: <String, Object?>{'error': 'forbidden'});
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
              body: BranchItemsPanel(
                apiClient: api,
                productId: 42,
                branches: const [BranchItemBranchOption(id: 1, name: 'North')],
                canView: false,
                canAdd: true,
                canEdit: false,
                canDelete: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('admin-branch-item-USD-original-42')),
          '1.15',
        );
        await tester.enterText(
          find.byKey(const Key('admin-branch-item-USD-discount-42')),
          '1.05',
        );
        await tester.enterText(
          find.byKey(const Key('admin-branch-item-LBP-original-42')),
          '20000000',
        );
        await tester.tap(find.byKey(const Key('admin-branch-item-save-42')));
        await tester.pumpAndSettle();
        expect(requests.map((request) => request.$1), ['POST']);
        expect(find.text(l10n.branchItemSaved), findsOneWidget);
        expect(find.text(l10n.branchItemError), findsNothing);
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );

  testWidgets(
    'without add permission an unlinked branch item cannot be created',
    (tester) async {
      final http = FakeApiHttpClient(
        (_, _, _, _) =>
            (statusCode: 403, body: <String, Object?>{'error': 'forbidden'}),
      );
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
              body: BranchItemsPanel(
                apiClient: api,
                productId: 42,
                branches: const [BranchItemBranchOption(id: 1, name: 'North')],
                canView: false,
                canAdd: false,
                canEdit: true,
                canDelete: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('admin-branch-item-save-42')),
          findsNothing,
        );
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );

  testWidgets('edit-only updates a viewed item but never creates', (
    tester,
  ) async {
    final methods = <String>[];
    final http = FakeApiHttpClient((method, uri, _, bodyText) {
      methods.add(method);
      if (method == 'GET' && uri.path.endsWith('/items')) {
        return (
          statusCode: 200,
          body: <String, Object?>{
            'items': [_item(1, 42, 115, 20000000)],
          },
        );
      }
      if (method == 'GET' && uri.path.endsWith('/price-history')) {
        return (statusCode: 200, body: <String, Object?>{'history': []});
      }
      if (method == 'PUT') {
        return (
          statusCode: 200,
          body: <String, Object?>{
            'item': jsonDecode(bodyText) as Map<String, Object?>,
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
    try {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: BranchItemsPanel(
              apiClient: api,
              productId: 42,
              branches: const [BranchItemBranchOption(id: 1, name: 'North')],
              canView: true,
              canAdd: false,
              canEdit: true,
              canDelete: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('admin-branch-item-save-42')));
      await tester.pumpAndSettle();
      expect(methods.where((method) => method == 'PUT'), hasLength(1));
      expect(methods.where((method) => method == 'POST'), isEmpty);
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });

  testWidgets('view-only displays branch item without edit controls', (
    tester,
  ) async {
    final http = FakeApiHttpClient((method, uri, _, __) {
      if (method == 'GET' && uri.path.endsWith('/items')) {
        return (
          statusCode: 200,
          body: <String, Object?>{
            'items': [_item(1, 42, 115, 20000000)],
          },
        );
      }
      if (method == 'GET' && uri.path.endsWith('/price-history')) {
        return (statusCode: 200, body: <String, Object?>{'history': []});
      }
      return (statusCode: 404, body: <String, Object?>{'error': 'not_found'});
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
            body: BranchItemsPanel(
              apiClient: api,
              productId: 42,
              branches: const [BranchItemBranchOption(id: 1, name: 'North')],
              canView: true,
              canAdd: false,
              canEdit: false,
              canDelete: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('admin-branch-item-save-42')), findsNothing);
      expect(find.text('USD: \$1.15 → \$1.05'), findsOneWidget);
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });

  testWidgets(
    'edit permission without delete hides the branch-item delete action',
    (tester) async {
      final http = FakeApiHttpClient((method, uri, _, _) {
        if (method == 'GET' && uri.path.endsWith('/items')) {
          return (
            statusCode: 200,
            body: <String, Object?>{
              'items': [_item(1, 42, 1299, 11000000)],
            },
          );
        }
        return (statusCode: 200, body: <String, Object?>{'history': []});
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
              body: BranchItemsPanel(
                apiClient: api,
                productId: 42,
                branches: const [BranchItemBranchOption(id: 1, name: 'North')],
                canView: true,
                canAdd: false,
                canEdit: true,
                canDelete: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('admin-branch-item-save-42')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('admin-branch-item-delete-42')),
          findsNothing,
        );
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );

  testWidgets('delete-only can remove an item without view permission', (
    tester,
  ) async {
    final requests = <(String, String)>[];
    final http = FakeApiHttpClient((method, uri, _, __) {
      requests.add((method, uri.path));
      return (statusCode: 404, body: <String, Object?>{'error': 'not_found'});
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
            body: BranchItemsPanel(
              apiClient: api,
              productId: 42,
              branches: const [BranchItemBranchOption(id: 1, name: 'North')],
              canView: false,
              canAdd: false,
              canEdit: false,
              canDelete: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('admin-branch-item-delete-42')));
      await tester.pumpAndSettle();
      expect(requests, [('DELETE', '/api/admin/catalog/branches/1/items/42')]);
      expect(
        find.text('No branch products or branches are available.'),
        findsWidgets,
      );
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });
  testWidgets(
    'parses signed BIGINT price boundary exactly and rejects overflow',
    (tester) async {
      final posts = <Map<String, dynamic>>[];
      final http = FakeApiHttpClient((method, uri, _, bodyText) {
        if (method == 'GET' &&
            uri.path == '/api/admin/catalog/branches/1/items') {
          return (
            statusCode: 200,
            body: <String, Object?>{
              'items': [_item(1, 42, 9223372036854775807, 9223372036854775807)],
            },
          );
        }
        if (method == 'POST' || method == 'PUT') {
          final body = jsonDecode(bodyText) as Map<String, dynamic>;
          posts.add(body);
          return (statusCode: 201, body: <String, Object?>{'item': body});
        }
        return (statusCode: 200, body: <String, Object?>{'history': []});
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
              body: BranchItemsPanel(
                apiClient: api,
                productId: 42,
                branches: const [BranchItemBranchOption(id: 1, name: 'North')],
                canView: true,
                canAdd: true,
                canEdit: true,
                canDelete: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final usd = find.byKey(const Key('admin-branch-item-USD-original-42'));
        final usdDiscount = find.byKey(
          const Key('admin-branch-item-USD-discount-42'),
        );
        final lbp = find.byKey(const Key('admin-branch-item-LBP-original-42'));
        const maxMinorUsd = '92233720368547758.07';
        expect(tester.widget<TextFormField>(usd).controller?.text, maxMinorUsd);
        await tester.enterText(usd, maxMinorUsd);
        await tester.enterText(usdDiscount, maxMinorUsd);
        await tester.enterText(lbp, '9223372036854775807');
        expect(
          tester.widget<TextFormField>(usd).validator!.call(maxMinorUsd),
          isNull,
        );
        expect(
          tester
              .widget<TextFormField>(usdDiscount)
              .validator!
              .call(maxMinorUsd),
          isNull,
        );
        expect(
          tester
              .widget<TextFormField>(lbp)
              .validator!
              .call('9223372036854775807'),
          isNull,
        );
        await tester.tap(find.byKey(const Key('admin-branch-item-save-42')));
        await tester.pumpAndSettle();
        expect(posts, hasLength(1));
        expect(posts.single['prices'], [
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

        await tester.enterText(usd, '184467440737095517');
        await tester.tap(find.byKey(const Key('admin-branch-item-save-42')));
        await tester.pumpAndSettle();
        expect(posts, hasLength(1));
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );
}

Map<String, Object?> _item(int branchId, int productId, int usd, int lbp) => {
  'branchId': branchId,
  'productId': productId,
  'availability': 'available',
  'substituteProductId': null,
  'prices': [
    {'currency': 'USD', 'originalMinor': usd, 'discountedMinor': usd - 10},
    {'currency': 'LBP', 'originalMinor': lbp, 'discountedMinor': null},
  ],
};

final class _TokenStore implements SessionTokenStore {
  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-test-only-token',
    sessionId: 1,
    expiresAt: DateTime.now().add(const Duration(hours: 1)),
    principalKind: SessionPrincipalKind.employee,
  );

  @override
  Future<void> clear() async {}

  @override
  Future<void> write(StoredSessionToken session) async {}
}
