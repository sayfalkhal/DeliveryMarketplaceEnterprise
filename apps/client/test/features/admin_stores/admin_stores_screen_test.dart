import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/admin_stores/admin_stores_screen.dart';
import 'package:delivery_marketplace_client/features/admin_stores/admin_stores_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets('renders each independent store name in the selected language', (
    tester,
  ) async {
    final http = FakeApiHttpClient((method, uri, headers, body) {
      if (method == 'GET' && uri.path == '/api/admin/stores') {
        return (
          statusCode: HttpStatus.ok,
          body: {
            'stores': [
              {
                'storeId': 91,
                'nameAr': 'متجر الاختبار',
                'nameEn': 'Fixture Store',
                'status': 'open',
                'isVisible': true,
                'categories': [
                  {'categoryId': 4, 'nameAr': 'مخبوزات', 'nameEn': 'Bakery'},
                ],
              },
            ],
          },
        );
      }
      if (method == 'GET' && uri.path == '/api/admin/store-categories') {
        return (statusCode: HttpStatus.ok, body: {'categories': []});
      }
      return (statusCode: HttpStatus.forbidden, body: {'error': 'forbidden'});
    });
    final api = _api(http);
    try {
      await tester.pumpWidget(_app(api, const Locale('en')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('admin-store-localized-name-91')),
            )
            .data,
        'Fixture Store',
      );
      expect(find.text('Bakery'), findsOneWidget);
      expect(find.byKey(const Key('admin-store-status-91')), findsOneWidget);

      await tester.pumpWidget(_app(api, const Locale('ar')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('admin-store-localized-name-91')),
            )
            .data,
        'متجر الاختبار',
      );
      expect(find.text('مخبوزات'), findsOneWidget);
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });

  testWidgets(
    'creates a store with both names, category, status and visibility',
    (tester) async {
      final calls = <({String method, String path, String body})>[];
      var stores = <Map<String, Object?>>[];
      final categories = [
        {'categoryId': 8, 'nameAr': 'مخبوزات', 'nameEn': 'Bakery'},
      ];
      final http = FakeApiHttpClient((method, uri, headers, body) {
        calls.add((method: method, path: uri.path, body: body));
        if (method == 'GET' && uri.path == '/api/admin/stores') {
          return (statusCode: HttpStatus.ok, body: {'stores': stores});
        }
        if (method == 'GET' && uri.path == '/api/admin/store-categories') {
          return (statusCode: HttpStatus.ok, body: {'categories': categories});
        }
        if (method == 'POST' && uri.path == '/api/admin/stores') {
          final request = jsonDecode(body) as Map<String, dynamic>;
          final store = <String, Object?>{
            'storeId': 92,
            'nameAr': request['nameAr'],
            'nameEn': request['nameEn'],
            'status': request['status'],
            'isVisible': request['isVisible'],
            'categories': [categories.single],
          };
          stores = [store];
          return (statusCode: HttpStatus.created, body: {'store': store});
        }
        return (statusCode: HttpStatus.forbidden, body: {'error': 'forbidden'});
      });
      final api = _api(http);
      try {
        await tester.pumpWidget(_app(api, const Locale('en')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('admin-store-create')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('admin-store-name-ar')),
          'متجر جديد',
        );
        await tester.enterText(
          find.byKey(const Key('admin-store-name-en')),
          'New Store',
        );
        await tester.tap(find.byKey(const Key('admin-store-status')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open').last);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('admin-store-visibility')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Visible to customers').last);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('admin-store-category-8')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('admin-store-save')));
        await tester.pumpAndSettle();

        final create = calls.singleWhere((call) => call.method == 'POST');
        expect(create.path, '/api/admin/stores');
        expect(jsonDecode(create.body), {
          'nameAr': 'متجر جديد',
          'nameEn': 'New Store',
          'categoryIds': [8],
          'status': 'open',
          'isVisible': true,
        });
        expect(find.text('New Store'), findsOneWidget);
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );

  testWidgets('creates, updates and rejects a referenced category deletion', (
    tester,
  ) async {
    final calls = <({String method, String path, String body})>[];
    var categories = <Map<String, Object?>>[
      {'categoryId': 11, 'nameAr': 'قديم', 'nameEn': 'Old'},
    ];
    final http = FakeApiHttpClient((method, uri, headers, body) {
      calls.add((method: method, path: uri.path, body: body));
      if (method == 'GET' && uri.path == '/api/admin/store-categories') {
        return (statusCode: HttpStatus.ok, body: {'categories': categories});
      }
      if (method == 'POST' && uri.path == '/api/admin/store-categories') {
        final input = jsonDecode(body) as Map<String, dynamic>;
        final category = <String, Object?>{
          'categoryId': 12,
          'nameAr': input['nameAr'],
          'nameEn': input['nameEn'],
        };
        categories = [...categories, category];
        return (statusCode: HttpStatus.created, body: {'category': category});
      }
      if (method == 'PUT' && uri.path == '/api/admin/store-categories/11') {
        final input = jsonDecode(body) as Map<String, dynamic>;
        final category = <String, Object?>{
          'categoryId': 11,
          'nameAr': input['nameAr'],
          'nameEn': input['nameEn'],
        };
        categories = [category, categories.last];
        return (statusCode: HttpStatus.ok, body: {'category': category});
      }
      if (method == 'DELETE' && uri.path == '/api/admin/store-categories/12') {
        return (statusCode: HttpStatus.conflict, body: {'error': 'conflict'});
      }
      return (statusCode: HttpStatus.forbidden, body: {'error': 'forbidden'});
    });
    final api = _api(http);
    try {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AdminStoreCategoriesScreen(
            service: AdminStoresService(api),
            canView: true,
            canCreate: true,
            canEdit: true,
            canDelete: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('admin-store-category-create')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('admin-category-name-ar')),
        'جديد',
      );
      await tester.enterText(
        find.byKey(const Key('admin-category-name-en')),
        'New category',
      );
      await tester.tap(find.byKey(const Key('admin-category-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('admin-store-category-12')), findsOneWidget);

      await tester.tap(find.byKey(const Key('admin-store-category-edit-11')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('admin-category-name-en')),
        'Updated old',
      );
      await tester.tap(find.byKey(const Key('admin-category-save')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Updated old'), findsNWidgets(2));

      await tester.tap(find.byKey(const Key('admin-store-category-delete-12')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('admin-store-category-message')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('admin-store-category-12')), findsOneWidget);
      expect(
        calls.where((call) => call.method == 'POST').single.path,
        '/api/admin/store-categories',
      );
      expect(
        calls.where((call) => call.method == 'PUT').single.path,
        '/api/admin/store-categories/11',
      );
      expect(
        calls.where((call) => call.method == 'DELETE').single.path,
        '/api/admin/store-categories/12',
      );
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });
}

ApiClient _api(HttpClient http) => ApiClient(
  baseUri: Uri.parse('http://fixture.test/'),
  tokenStore: _MemoryTokenStore(),
  httpClient: http,
);

Widget _app(ApiClient api, Locale locale) => MaterialApp(
  locale: locale,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: AdminStoresScreen(
    service: AdminStoresService(api),
    canViewStores: true,
    canCreate: true,
    canEdit: true,
    canDelete: true,
    canViewCategories: true,
    canCreateCategory: true,
    canEditCategory: true,
    canDeleteCategory: true,
  ),
);

final class _MemoryTokenStore implements SessionTokenStore {
  static final _session = StoredSessionToken(
    token: 'fixture-admin-token',
    sessionId: 77,
    expiresAt: DateTime.utc(2099),
    principalKind: SessionPrincipalKind.employee,
  );

  @override
  Future<void> clear() async {}
  @override
  Future<StoredSessionToken?> read() async => _session;
  @override
  Future<void> write(StoredSessionToken token) async {}
}
