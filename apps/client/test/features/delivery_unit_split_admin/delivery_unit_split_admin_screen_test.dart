// ignore_for_file: deprecated_member_use

import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/delivery_unit_split_admin/delivery_unit_split_admin_screen.dart';
import 'package:delivery_marketplace_client/features/delivery_unit_split_admin/delivery_unit_split_admin_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets(
    'split screen is fail closed while the versioned setting is off',
    (tester) async {
      final backend = _SplitBackend(enabled: false);
      final api = _api(backend);
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: DeliveryUnitSplitAdminScreen(
              service: DeliveryUnitSplitAdminService(api),
              canViewSettings: true,
              canEditSettings: true,
              canSplitOrders: true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('delivery-unit-split-enabled')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('delivery-unit-split-disabled')),
          findsNothing,
        );
        await tester.enterText(
          find.byKey(const Key('delivery-unit-split-order-id')),
          '91',
        );
        await tester.tap(
          find.byKey(const Key('delivery-unit-split-load-preview')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('delivery-unit-split-disabled')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('delivery-unit-split-add-group')),
          findsNothing,
        );
        expect(backend.calls.where((call) => call.method == 'POST'), isEmpty);
      } finally {
        api.close(force: true);
        backend.http.close(force: true);
      }
    },
  );

  testWidgets('explicit groups preserve each source line quantity exactly', (
    tester,
  ) async {
    final backend = _SplitBackend(enabled: true);
    final api = _api(backend);
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: DeliveryUnitSplitAdminScreen(
            service: DeliveryUnitSplitAdminService(api),
            canViewSettings: true,
            canEditSettings: true,
            canSplitOrders: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('delivery-unit-split-order-id')),
        '91',
      );
      await tester.tap(
        find.byKey(const Key('delivery-unit-split-load-preview')),
      );
      await tester.pumpAndSettle();

      final addGroup = find.byKey(const Key('delivery-unit-split-add-group'));
      await _scrollTo(tester, addGroup);
      await tester.tap(addGroup);
      await _scrollTo(tester, addGroup);
      await tester.tap(addGroup);
      await tester.pumpAndSettle();
      final firstCatalog = find.byKey(
        const Key('delivery-unit-split-quantity-1-catalog:41'),
      );
      await _scrollTo(tester, firstCatalog);
      await tester.enterText(firstCatalog, '1');
      final secondCatalogSplit = find.byKey(
        const Key('delivery-unit-split-quantity-2-catalog:41'),
      );
      await _scrollTo(tester, secondCatalogSplit);
      await tester.enterText(secondCatalogSplit, '2');
      final firstCustom = find.byKey(
        const Key('delivery-unit-split-quantity-1-custom:91'),
      );
      await _scrollTo(tester, firstCustom);
      await tester.enterText(firstCustom, '4');
      final secondCatalog = find.byKey(
        const Key('delivery-unit-split-quantity-2-catalog:42'),
      );
      await _scrollTo(tester, secondCatalog);
      await tester.enterText(secondCatalog, '2');
      await tester.pumpAndSettle();
      final submit = tester.widget<FilledButton>(
        find.byKey(const Key('delivery-unit-split-submit')),
      );
      expect(submit.onPressed, isNotNull);

      final submitButton = find.byKey(const Key('delivery-unit-split-submit'));
      await _scrollTo(tester, submitButton);
      await tester.tap(submitButton);
      await tester.pumpAndSettle();
      final call = backend.calls.singleWhere((entry) => entry.method == 'POST');
      expect(call.path, '/api/admin/orders/91/split');
      final request = jsonDecode(call.body) as Map<String, dynamic>;
      expect(request['expectedOrderVersion'], 8);
      expect(request['expectedSettingsRevision'], 3);
      expect(request['sourceDeliveryUnitId'], 901);
      expect(request['expectedSourceUnitVersion'], 0);
      final groups = request['groups'] as List;
      expect(groups, [
        {
          'lines': [
            {'lineId': 'catalog:41', 'quantity': 1},
            {'lineId': 'custom:91', 'quantity': 4},
          ],
        },
        {
          'lines': [
            {'lineId': 'catalog:41', 'quantity': 2},
            {'lineId': 'catalog:42', 'quantity': 2},
          ],
        },
      ]);
      expect(request['idempotencyKey'], isA<String>());
      expect((request['idempotencyKey'] as String).trim(), isNotEmpty);
    } finally {
      api.close(force: true);
      backend.http.close(force: true);
    }
  });

  testWidgets('order split permission works without settings view permission', (
    tester,
  ) async {
    final backend = _SplitBackend(enabled: true);
    final api = _api(backend);
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: DeliveryUnitSplitAdminScreen(
            service: DeliveryUnitSplitAdminService(api),
            canViewSettings: false,
            canEditSettings: false,
            canSplitOrders: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('delivery-unit-split-enabled')),
        findsNothing,
      );
      final preview = tester.widget<OutlinedButton>(
        find.byKey(const Key('delivery-unit-split-load-preview')),
      );
      expect(preview.onPressed, isNotNull);
      await tester.enterText(
        find.byKey(const Key('delivery-unit-split-order-id')),
        '91',
      );
      await tester.tap(
        find.byKey(const Key('delivery-unit-split-load-preview')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('delivery-unit-split-add-group')),
        findsOneWidget,
      );
      expect(backend.calls.map((call) => call.path), [
        '/api/admin/orders/91/split-preview',
      ]);
    } finally {
      api.close(force: true);
      backend.http.close(force: true);
    }
  });
}

ApiClient _api(_SplitBackend backend) => ApiClient(
  baseUri: Uri.parse('https://fixture.invalid/'),
  tokenStore: const _TokenStore(),
  httpClient: backend.http,
);

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    140,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

final class _SplitBackend {
  _SplitBackend({required this.enabled}) {
    http = FakeApiHttpClient(_handle);
  }

  final bool enabled;
  final calls = <({String method, String path, String body})>[];
  late final FakeApiHttpClient http;

  Future<FakeApiResponse> _handle(
    String method,
    Uri uri,
    Map<String, String> headers,
    String body,
  ) async {
    calls.add((method: method, path: uri.path, body: body));
    if (method == 'GET' &&
        uri.path == '/api/admin/delivery-unit-split/settings') {
      return (
        statusCode: HttpStatus.ok,
        body: {
          'settings': {'enabled': enabled, 'revision': 3},
        },
      );
    }
    if (method == 'GET' && uri.path == '/api/admin/orders/91/split-preview') {
      return (
        statusCode: HttpStatus.ok,
        body: {
          'preview': {
            'orderId': 91,
            'orderVersion': 8,
            'settingsRevision': 3,
            'enabled': enabled,
            'sourceDeliveryUnitId': 901,
            'sourceUnitVersion': 0,
            'lines': [
              {
                'lineId': 'catalog:41',
                'quantity': 3,
                'storeId': 700,
                'storeNameAr': 'المتجر أ',
                'storeNameEn': 'Store A',
                'branchId': 701,
                'itemNameAr': 'صنف أ',
                'itemNameEn': 'Item A',
              },
              {
                'lineId': 'catalog:42',
                'quantity': 2,
                'storeId': 702,
                'storeNameAr': 'المتجر ب',
                'storeNameEn': 'Store B',
                'branchId': 703,
                'itemNameAr': 'صنف ب',
                'itemNameEn': 'Item B',
              },
              {
                'lineId': 'custom:91',
                'quantity': 4,
                'storeId': null,
                'storeNameAr': null,
                'storeNameEn': null,
                'branchId': null,
                'itemNameAr': 'طلب مخصص',
                'itemNameEn': null,
              },
            ],
          },
        },
      );
    }
    return (statusCode: HttpStatus.ok, body: {'splitReference': 'fixture'});
  }
}

final class _TokenStore implements SessionTokenStore {
  const _TokenStore();

  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-admin-token',
    sessionId: 1,
    expiresAt: DateTime.utc(2030),
    principalKind: SessionPrincipalKind.employee,
  );

  @override
  Future<void> write(StoredSessionToken session) async {}

  @override
  Future<void> clear() async {}
}
