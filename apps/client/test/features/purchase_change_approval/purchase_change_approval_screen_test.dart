// ignore_for_file: deprecated_member_use

import 'dart:convert';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/customer_orders/customer_order_execution_screen.dart';
import 'package:delivery_marketplace_client/features/customer_orders/customer_order_execution_service.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_catalog_service.dart';
import 'package:delivery_marketplace_client/features/purchase_change_approval/purchase_change_approval_screen.dart';
import 'package:delivery_marketplace_client/features/purchase_change_approval/purchase_change_approval_service.dart';
import 'package:delivery_marketplace_client/features/purchase_checklist/delivery_purchase_checklist_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../fake_api_http_client.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
  });

  testWidgets('customer order detail links only active purchasing units', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final backend = _Backend();
    final api = _api(backend, SessionPrincipalKind.customer);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(splashFactory: NoSplash.splashFactory),
        home: CustomerOrderExecutionScreen(
          orderId: 31,
          service: CustomerOrderExecutionService(api),
          purchaseChangeApprovalService: PurchaseChangeApprovalService(api),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('purchase-change-approval-81')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('purchase-change-approval-82')), findsNothing);
    await tester.tap(find.byKey(const Key('purchase-change-approval-81')));
    await tester.pumpAndSettle();
    expect(find.text('Purchase change approvals'), findsOneWidget);
    expect(find.textContaining('total 3450 USD'), findsOneWidget);
    api.close(force: true);
  });

  testWidgets(
    'courier sees actual and requests only a server-priced proposal',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final backend = _Backend()..proposals = [];
      final api = _api(backend, SessionPrincipalKind.employee);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(splashFactory: NoSplash.splashFactory),
          home: CourierPurchaseChangeProposalScreen(
            service: PurchaseChangeApprovalService(api),
            checklistService: DeliveryPurchaseChecklistService(api),
            orderId: 31,
            deliveryUnitId: 81,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('T064 actual: 2 × 125 minor USD.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('authenticated branch catalog is not connected'),
        findsOneWidget,
      );
      expect(find.text('Enter price'), findsNothing);
      final button = find.text('Request quantity / price approval');
      expect(button, findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(
        backend.lastPostPath,
        '/api/delivery/orders/31/units/81/purchase-change-proposals',
      );
      expect(
        backend.lastPostBody,
        containsPair('sourceLineKey', 'catalog:501'),
      );
      expect(backend.lastPostBody, containsPair('changeKind', 'quantity'));
      expect(backend.lastPostBody, containsPair('proposedQuantity', 2));
      expect(backend.lastPostBody!.keys, isNot(contains('price')));
      expect(
        find.textContaining('remains blocked until the customer decides'),
        findsOneWidget,
      );
      api.close(force: true);
    },
  );

  testWidgets('customer reviews exact quote revision and records approval', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final backend = _Backend();
    final api = _api(backend, SessionPrincipalKind.customer);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(splashFactory: NoSplash.splashFactory),
        home: CustomerPurchaseChangeApprovalScreen(
          service: PurchaseChangeApprovalService(api),
          orderId: 31,
          deliveryUnitId: 81,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('revision 7'), findsWidgets);
    expect(
      find.textContaining('T064 actual: 2 × 125 minor USD.'),
      findsOneWidget,
    );
    expect(find.textContaining('total 3450 USD'), findsOneWidget);
    expect(
      find.textContaining('Purchase of the affected item is blocked'),
      findsOneWidget,
    );
    await tester.tap(find.text('Approve quote'));
    await tester.pumpAndSettle();

    expect(
      backend.lastPostPath,
      '/api/customer/orders/31/units/81/purchase-change-proposals/91/approve',
    );
    expect(backend.lastPostBody, containsPair('expectedProposalRevision', 7));
    expect(backend.lastPostBody?['idempotencyKey'], isA<String>());
    expect(find.textContaining('Approved'), findsOneWidget);
    expect(find.text('Approve quote'), findsNothing);
    expect(find.text('Mark purchased'), findsNothing);
    api.close(force: true);
  });

  testWidgets('replacement must be selected from the original branch catalog', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final backend = _Backend()
      ..proposals = []
      ..products = [_catalogProduct(62)];
    final api = _api(backend, SessionPrincipalKind.employee);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(splashFactory: NoSplash.splashFactory),
        home: CourierPurchaseChangeProposalScreen(
          service: PurchaseChangeApprovalService(api),
          checklistService: DeliveryPurchaseChecklistService(api),
          catalogService: CustomerCatalogService(api),
          orderId: 31,
          deliveryUnitId: 81,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose replacement from original branch'));
    await tester.pumpAndSettle();
    expect(backend.lastPath, '/api/branches/9/products');
    await tester.tap(find.byKey(const Key('replacement-product-catalog:501')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Catalog replacement').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Request replacement approval'));
    await tester.pumpAndSettle();
    expect(
      backend.lastPostPath,
      '/api/delivery/orders/31/units/81/purchase-change-proposals',
    );
    expect(backend.lastPostBody, containsPair('changeKind', 'replacement'));
    expect(backend.lastPostBody, containsPair('proposedProductId', 62));
    expect(backend.lastPostBody, containsPair('proposedQuantity', 2));
    expect(backend.lastPostBody!.keys, isNot(contains('price')));
    api.close(force: true);
  });
}

ApiClient _api(_Backend backend, SessionPrincipalKind principalKind) =>
    ApiClient(
      baseUri: Uri.parse('https://api.example.test'),
      tokenStore: _FixtureTokenStore(principalKind),
      httpClient: FakeApiHttpClient((method, uri, headers, body) async {
        backend.lastPath = uri.path;
        backend.authorization = headers['authorization'];
        final requestBody = body.isEmpty
            ? null
            : jsonDecode(body) as Map<String, Object?>;
        if (method == 'POST') {
          backend.lastPostPath = uri.path;
          backend.lastPostBody = requestBody;
        }
        if (uri.path.endsWith('/purchase-checklist')) {
          return (statusCode: 200, body: _checklist());
        }
        if (uri.path.endsWith('/products')) {
          return (statusCode: 200, body: {'products': backend.products});
        }
        if (uri.path.endsWith('/execution')) {
          return (
            statusCode: 200,
            body: {
              'execution': {
                'orderId': 31,
                'orderStatus': 'in_progress',
                'deliveryUnits': [
                  {
                    'deliveryUnitId': 81,
                    'unitNumber': 1,
                    'status': 'purchasing',
                    'createdAtUtc': '2030-01-02T02:00:00Z',
                    'isActive': true,
                    'items': [],
                  },
                  {
                    'deliveryUnitId': 82,
                    'unitNumber': 2,
                    'status': 'closed',
                    'createdAtUtc': '2030-01-02T02:00:00Z',
                    'isActive': false,
                    'items': [],
                  },
                ],
                'events': [],
              },
            },
          );
        }
        if (method == 'GET') {
          return (statusCode: 200, body: {'proposals': backend.proposals});
        }
        if (uri.path.endsWith('/approve')) {
          backend.proposals = [
            _proposal(status: 'approved', decision: 'approved'),
          ];
          return (
            statusCode: 200,
            body: {
              'decision': {
                'proposalId': 91,
                'proposalRevision': 7,
                'decision': 'approved',
                'occurredAtUtc': '2030-01-02T03:04:05Z',
              },
            },
          );
        }
        final proposal = _proposal(
          changeKind: requestBody?['changeKind'] as String? ?? 'quantity',
          proposedProductId: requestBody?['proposedProductId'] as int?,
        );
        backend.proposals = [proposal];
        return (statusCode: 200, body: {'proposal': proposal});
      }),
    );

Map<String, Object?> _checklist() => {
  'orderId': 31,
  'deliveryUnitId': 81,
  'orderVersion': 4,
  'unitVersion': 3,
  'orderStatus': 'in_progress',
  'unitStatus': 'purchasing',
  'stores': [
    {
      'storeId': 7,
      'storeNameAr': 'متجر أ',
      'storeNameEn': 'Store A',
      'branchId': 9,
      'branchAddress': 'Street 1',
      'visitedAtUtc': '2030-01-02T02:55:00Z',
      'lines': [
        {
          'lineKey': 'catalog:501',
          'kind': 'catalog',
          'productId': 61,
          'productNameAr': 'الصنف الأصلي',
          'productNameEn': 'Original item',
          'customerNote': '',
          'requestedQuantity': 3,
          'allocatedQuantity': 2,
          'originalPrices': [
            {
              'currency': 'USD',
              'originalUnitPriceMinor': '150',
              'effectiveUnitPriceMinor': '125',
            },
          ],
          'actual': {
            'quantity': 2,
            'unitPriceMinor': '125',
            'currency': 'USD',
            'revision': 2,
            'updatedAtUtc': '2030-01-02T03:00:00Z',
          },
          'requiresCustomerApproval': true,
        },
      ],
    },
  ],
  'unresolvedLines': [],
};

Map<String, Object?> _proposal({
  String status = 'pending',
  String? decision,
  String changeKind = 'quantity',
  int? proposedProductId,
}) => {
  'proposalId': 91,
  'proposalRevision': 7,
  'sourceLineKey': 'catalog:501',
  'actualRevision': 2,
  'actual': {
    'quantity': 2,
    'unitPriceMinor': '125',
    'currency': 'USD',
    'updatedAtUtc': '2030-01-02T03:00:00Z',
  },
  'requiresCustomerApproval': true,
  'source': {
    'storeId': 7,
    'storeNameAr': 'متجر أ',
    'storeNameEn': 'Store A',
    'branchId': 9,
    'branchAddress': 'Street 1',
    'productId': 61,
    'productNameAr': 'الصنف الأصلي',
    'productNameEn': 'Original item',
    'requestedQuantity': 3,
    'allocatedQuantity': 2,
  },
  'changeKind': changeKind,
  'proposedProductId': proposedProductId,
  'proposedQuantity': 2,
  'quoteId': 1001,
  'quote': {
    'currency': 'USD',
    'itemLines': [
      {
        'storeId': 7,
        'branchId': 9,
        'productId': 61,
        'nameAr': 'الصنف الأصلي',
        'nameEn': 'Original item',
        'quantity': 2,
        'originalUnitPriceMinor': '150',
        'effectiveUnitPriceMinor': '125',
        'sourceCurrency': 'USD',
        'lineSubtotalMinor': '250',
        'currency': 'USD',
        'priceFingerprint': 'fixture-fingerprint',
        'fxRateVersionId': null,
      },
    ],
    'deliveryFeeLines': [],
    'promotions': [],
    'itemSubtotalMinor': '250',
    'deliveryFeeMinor': '3200',
    'discountMinor': '0',
    'totalMinor': '3450',
    'loyaltyPointsBalance': '0',
    'coupon': null,
    'sourceVersions': {},
  },
  'status': status,
  'decision': decision == null
      ? null
      : {'decision': decision, 'occurredAtUtc': '2030-01-02T03:04:05Z'},
  'createdAtUtc': '2030-01-02T03:01:00Z',
};

final class _Backend {
  String? lastPath;
  String? lastPostPath;
  String? authorization;
  Map<String, Object?>? lastPostBody;
  List<Map<String, Object?>> proposals = [_proposal()];
  List<Map<String, Object?>> products = [];
}

Map<String, Object?> _catalogProduct(int productId) => {
  'productId': productId,
  'nameAr': 'بديل الكتالوج',
  'nameEn': 'Catalog replacement',
  'description': null,
  'categoryId': 1,
  'subcategoryId': null,
  'isAvailable': true,
  'prices': [
    {'currency': 'USD', 'originalMinor': 200, 'discountedMinor': null},
  ],
  'media': [],
};

final class _FixtureTokenStore implements SessionTokenStore {
  const _FixtureTokenStore(this.principalKind);

  final SessionPrincipalKind principalKind;

  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-session-token',
    sessionId: 5,
    expiresAt: DateTime.utc(2030),
    principalKind: principalKind,
  );

  @override
  Future<void> write(StoredSessionToken session) async {}

  @override
  Future<void> clear() async {}
}
