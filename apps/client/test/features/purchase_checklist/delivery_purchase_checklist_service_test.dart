import 'dart:convert';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/purchase_checklist/delivery_purchase_checklist_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  test('loads only the requested authenticated delivery unit', () async {
    final backend = _Backend()..response = _checklist();
    final api = _api(backend);

    final result = await DeliveryPurchaseChecklistService(api)
        .load(orderId: 31, deliveryUnitId: 81);

    expect(result.orderId, 31);
    expect(result.deliveryUnitId, 81);
    expect(result.branches, hasLength(2));
    expect(result.branches.first.branchAddress, 'Street 1');
    expect(result.branches.first.lines.single.lineKey, 'catalog:501');
    expect(
      result
          .branches
          .first
          .lines
          .single
          .originalPrices
          .single
          .effectiveUnitPriceMinor,
      '220',
    );
    expect(result.unresolvedLines.single.lineKey, 'custom:91');
    expect(backend.method, 'GET');
    expect(backend.path, '/api/delivery/orders/31/units/81/purchase-checklist');
    expect(backend.authorization, 'Bearer fixture-employee-token');
    api.close(force: true);
  });

  test(
    'visit mutation includes exact versions and no actor identity',
    () async {
      final backend = _Backend()..response = {'recorded': true};
      final api = _api(backend);
      await DeliveryPurchaseChecklistService(api).markVisited(
        orderId: 31,
        deliveryUnitId: 81,
        storeId: 7,
        branchId: 9,
        expectedOrderVersion: 4,
        expectedUnitVersion: 2,
        idempotencyKey: 'fixture-visit-key',
      );

      expect(backend.method, 'PUT');
      expect(
        backend.path,
        '/api/delivery/orders/31/units/81/purchase-checklist/stores/7/branches/9/visit',
      );
      expect(backend.requestBody, {
        'visited': true,
        'expectedOrderVersion': 4,
        'expectedUnitVersion': 2,
        'idempotencyKey': 'fixture-visit-key',
      });
      expect(backend.requestBody!.keys, isNot(contains('actorAccountId')));
      api.close(force: true);
    },
  );

  test('records actuals in exact minor units and returns approval gate', () async {
    final backend = _Backend()
      ..response = {
        'actual': {
          'quantity': 2,
          'unitPriceMinor': '125',
          'currency': 'USD',
          'revision': 1,
          'updatedAtUtc': '2030-01-02T03:04:05Z',
        },
        'requiresCustomerApproval': true,
      };
    final api = _api(backend);
    final result = await DeliveryPurchaseChecklistService(api).recordActual(
      orderId: 31,
      deliveryUnitId: 81,
      lineKey: 'catalog:501',
      expectedOrderVersion: 4,
      expectedUnitVersion: 2,
      expectedActualRevision: 0,
      actualQuantity: 2,
      actualUnitPriceMinor: '125',
      currency: 'USD',
      idempotencyKey: 'fixture-actual-key',
    );

    expect(result.actual.unitPriceMinor, '125');
    expect(result.requiresCustomerApproval, isTrue);
    expect(
      backend.path,
      '/api/delivery/orders/31/units/81/purchase-checklist/lines/catalog%3A501',
    );
    expect(backend.requestBody, {
      'expectedOrderVersion': 4,
      'expectedUnitVersion': 2,
      'expectedActualRevision': 0,
      'actualQuantity': 2,
      'actualUnitPriceMinor': '125',
      'currency': 'USD',
      'idempotencyKey': 'fixture-actual-key',
    });
    api.close(force: true);
  });

  test('zero actual quantity sends no price or currency', () async {
    final backend = _Backend()
      ..response = {
        'actual': {
          'quantity': 0,
          'unitPriceMinor': null,
          'currency': null,
          'revision': 2,
          'updatedAtUtc': '2030-01-02T03:04:05Z',
        },
        'requiresCustomerApproval': true,
      };
    final api = _api(backend);
    final result = await DeliveryPurchaseChecklistService(api).recordActual(
      orderId: 31,
      deliveryUnitId: 81,
      lineKey: 'catalog:501',
      expectedOrderVersion: 4,
      expectedUnitVersion: 2,
      expectedActualRevision: 1,
      actualQuantity: 0,
      actualUnitPriceMinor: null,
      currency: null,
      idempotencyKey: 'fixture-unavailable-key',
    );

    expect(result.actual.quantity, 0);
    expect(result.actual.currency, isNull);
    expect(backend.requestBody!['actualUnitPriceMinor'], isNull);
    expect(backend.requestBody!['currency'], isNull);
    api.close(force: true);
  });

  test('rejects malformed assignment and unknown source data', () {
    final bad = _checklist()..['orderId'] = 'invalid';
    expect(
      () => DeliveryPurchaseChecklist.fromResponse(bad),
      throwsA(isA<ApiProtocolException>()),
    );
    final snapshot = _checklist();
    (snapshot['stores'] as List).first['lines'] = [
      {'lineKey': 'custom:1', 'kind': 'custom', 'productId': 0},
    ];
    expect(
      () => DeliveryPurchaseChecklist.fromResponse(snapshot),
      throwsA(isA<ApiProtocolException>()),
    );
  });
}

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

ApiClient _api(_Backend backend) => ApiClient(
  baseUri: Uri.parse('https://api.example.test'),
  tokenStore: const _EmployeeTokenStore(),
  httpClient: FakeApiHttpClient((method, uri, headers, body) async {
    backend.method = method;
    backend.path = uri.path;
    backend.authorization = headers['authorization'];
    backend.requestBody = body.isEmpty
        ? null
        : jsonDecode(body) as Map<String, Object?>;
    return (statusCode: 200, body: backend.response);
  }),
);

final class _Backend {
  Map<String, Object?> response = const {};
  String? method;
  String? path;
  String? authorization;
  Map<String, Object?>? requestBody;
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
