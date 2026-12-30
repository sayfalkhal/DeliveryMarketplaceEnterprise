// ignore_for_file: deprecated_member_use

import 'dart:convert';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/purchase_checklist/delivery_purchase_checklist_screen.dart';
import 'package:delivery_marketplace_client/features/purchase_checklist/delivery_purchase_checklist_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets(
    'shows the assigned unit, multi-store snapshot, and approval gate',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final backend = _Backend();
      final api = _api(backend);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(splashFactory: NoSplash.splashFactory),
          home: DeliveryPurchaseChecklistScreen(
            service: DeliveryPurchaseChecklistService(api),
            orderId: 31,
            deliveryUnitId: 81,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Purchase checklist'), findsOneWidget);
      expect(find.text('Store A'), findsOneWidget);
      expect(find.text('Store B'), findsOneWidget);
      expect(find.textContaining('Street 1'), findsOneWidget);
      expect(find.text('Item'), findsOneWidget);
      expect(
        find.textContaining('cannot be recorded as purchases here.'),
        findsOneWidget,
      );
      expect(find.text('Mark purchased'), findsNothing);
      expect(backend.method, 'GET');
      expect(backend.authorization, 'Bearer fixture-employee-token');
      api.close(force: true);
    },
  );

  testWidgets('saves exact actual values with the API approval gate visible', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final backend = _Backend();
    final api = _api(backend);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(splashFactory: NoSplash.splashFactory),
        home: DeliveryPurchaseChecklistScreen(
          service: DeliveryPurchaseChecklistService(api),
          orderId: 31,
          deliveryUnitId: 81,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('actual-quantity-catalog:501')),
      '2',
    );
    await tester.enterText(
      find.byKey(const ValueKey('actual-price-catalog:501')),
      '125',
    );
    final saveButton = find.widgetWithText(FilledButton, 'Save actuals').first;
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    expect(
      backend.method,
      'GET',
    ); // the post-save refresh is the latest request
    expect(backend.lastPutBody, containsPair('actualQuantity', 2));
    expect(backend.lastPutBody, containsPair('actualUnitPriceMinor', '125'));
    expect(backend.lastPutBody, containsPair('currency', 'USD'));
    expect(find.textContaining('Actuals saved.'), findsOneWidget);
    expect(find.textContaining('nothing is marked purchased'), findsOneWidget);
    api.close(force: true);
  });
}

ApiClient _api(_Backend backend) => ApiClient(
  baseUri: Uri.parse('https://api.example.test'),
  tokenStore: const _EmployeeTokenStore(),
  httpClient: FakeApiHttpClient((method, uri, headers, body) async {
    backend.method = method;
    backend.path = uri.path;
    backend.authorization = headers['authorization'];
    final parsed = body.isEmpty
        ? null
        : jsonDecode(body) as Map<String, Object?>;
    if (method == 'PUT') backend.lastPutBody = parsed;
    final response = method == 'PUT'
        ? {
            'actual': {
              'quantity': 2,
              'unitPriceMinor': '125',
              'currency': 'USD',
              'revision': 1,
              'updatedAtUtc': '2030-01-02T03:04:05Z',
            },
            'requiresCustomerApproval': true,
          }
        : _checklist();
    return (statusCode: 200, body: response);
  }),
);

Map<String, Object?> _checklist() => {
  'orderId': 31,
  'deliveryUnitId': 81,
  'orderVersion': 4,
  'unitVersion': 2,
  'orderStatus': 'confirmed',
  'unitStatus': 'accepted',
  'stores': [
    {
      'storeId': 7,
      'storeNameAr': 'متجر أ',
      'storeNameEn': 'Store A',
      'branchId': 9,
      'branchAddress': 'Street 1',
      'visitedAtUtc': null,
      'lines': [
        {
          'lineKey': 'catalog:501',
          'kind': 'catalog',
          'productId': 61,
          'productNameAr': 'صنف',
          'productNameEn': 'Item',
          'customerNote': '',
          'requestedQuantity': 3,
          'allocatedQuantity': 2,
          'originalPrices': [
            {
              'currency': 'USD',
              'originalUnitPriceMinor': '250',
              'effectiveUnitPriceMinor': '220',
            },
          ],
          'actual': null,
          'requiresCustomerApproval': false,
        },
      ],
    },
    {
      'storeId': 8,
      'storeNameAr': 'متجر ب',
      'storeNameEn': 'Store B',
      'branchId': 10,
      'branchAddress': 'Street 2',
      'visitedAtUtc': '2030-01-01T12:00:00Z',
      'lines': [],
    },
  ],
  'unresolvedLines': [
    {
      'lineKey': 'custom:91',
      'kind': 'custom',
      'sourceStoreName': 'Unverified store',
      'description': 'Custom request',
      'requestedQuantity': 1,
      'allocatedQuantity': 1,
      'reason': 'store_branch_and_price_unknown',
    },
  ],
};

final class _Backend {
  String? method;
  String? path;
  String? authorization;
  Map<String, Object?>? lastPutBody;
}

final class _EmployeeTokenStore implements SessionTokenStore {
  const _EmployeeTokenStore();

  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-employee-token',
    sessionId: 5,
    expiresAt: DateTime.utc(2030),
    principalKind: SessionPrincipalKind.employee,
  );

  @override
  Future<void> write(StoredSessionToken session) async {}

  @override
  Future<void> clear() async {}
}
