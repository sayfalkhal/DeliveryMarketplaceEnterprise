import 'dart:convert';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/customer_orders/customer_order_history_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  test(
    'history detail and reorder use owner routes and never confirm an order',
    () async {
      final backend = _HistoryBackend();
      final api = ApiClient(
        baseUri: Uri.parse('https://fixture.invalid/'),
        tokenStore: const _TokenStore(),
        httpClient: FakeApiHttpClient(backend.handle),
      );
      final service = CustomerOrderHistoryService(api);

      final orders = await service.list(limit: 7);
      expect(orders.single.orderId, 41);
      expect(backend.requests.single, 'GET /api/customer/orders?limit=7');
      final detail = await service.detail(41);
      expect(detail.items, hasLength(2));
      expect(detail.items.first.productId, 902);
      expect(detail.items.last.isCustom, isTrue);
      expect(backend.requests.last, 'GET /api/customer/orders/41');

      final reorder = await service.reorder(
        orderId: 41,
        expectedCartVersion: 8,
      );
      expect(reorder.sourceOrderId, 41);
      expect(reorder.cart.version, 9);
      expect(reorder.lines.map((line) => line.status), [
        'price_changed',
        'unavailable',
        'needs_pricing',
      ]);
      expect(backend.reorderBody, {'expectedCartVersion': 8});
      expect(backend.requests.last, 'POST /api/customer/orders/41/reorder');
      expect(
        backend.requests,
        isNot(contains('POST /api/customer/checkout/confirm')),
      );
      api.close(force: true);
    },
  );

  test('malformed history and reorder snapshots fail closed', () {
    expect(
      () => CustomerOrderSummary.fromJson({
        'orderId': 0,
        'status': 'confirmed',
        'createdAtUtc': '2026-12-25T12:00:00Z',
        'amountMinor': '10',
        'currency': 'LBP',
        'deliveryMode': 'immediate',
        'itemCount': 1,
      }),
      throwsA(isA<ApiProtocolException>()),
    );
    expect(
      () => CustomerOrderReorderResult.fromJson({
        'cart': {'version': 9, 'lines': [], 'customLines': []},
        'reorder': {'sourceOrderId': 41, 'autoConfirmed': true, 'items': []},
      }),
      throwsA(isA<ApiProtocolException>()),
    );
  });
}

final class _HistoryBackend {
  final requests = <String>[];
  Map<String, dynamic>? reorderBody;

  Future<FakeApiResponse> handle(
    String method,
    Uri uri,
    Map<String, String> headers,
    String body,
  ) async {
    requests.add('$method ${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}');
    if (method == 'GET' && uri.path == '/api/customer/orders') {
      return (
        statusCode: 200,
        body: {
          'orders': [_summary()],
        },
      );
    }
    if (method == 'GET' && uri.path == '/api/customer/orders/41') {
      return (statusCode: 200, body: _detail());
    }
    if (method == 'POST' && uri.path == '/api/customer/orders/41/reorder') {
      reorderBody = jsonDecode(body) as Map<String, dynamic>;
      return (
        statusCode: 200,
        body: {
          'cart': {'version': 9, 'lines': [], 'customLines': []},
          'reorder': {
            'sourceOrderId': 41,
            'autoConfirmed': false,
            'items': [
              {
                'lineType': 'product',
                'sourceLineId': 71,
                'status': 'price_changed',
                'currentUnitPriceMinor': '2400',
                'currency': 'LBP',
              },
              {
                'lineType': 'product',
                'sourceLineId': 72,
                'status': 'unavailable',
              },
              {
                'lineType': 'custom',
                'sourceLineId': 81,
                'status': 'needs_pricing',
              },
            ],
          },
        },
      );
    }
    throw StateError('Unexpected request: $method ${uri.path}');
  }
}

Map<String, Object?> _summary() => {
  'orderId': 41,
  'status': 'confirmed',
  'createdAtUtc': '2026-12-25T12:00:00Z',
  'amountMinor': '2400',
  'currency': 'LBP',
  'deliveryMode': 'immediate',
  'itemCount': 2,
};

Map<String, Object?> _detail() => {
  'order': {
    ..._summary(),
    'paymentMethod': 'cash_on_delivery',
    'paymentStatus': 'unpaid',
    'deliveryTimezone': 'Asia/Beirut',
    'snapshot': {
      'quote': {
        'quote': {
          'itemLines': [
            {
              'lineType': 'product',
              'productId': 902,
              'nameAr': 'منتج',
              'nameEn': 'Fixture product',
              'quantity': 1,
              'originalUnitPriceMinor': '2400',
              'effectiveUnitPriceMinor': '2400',
              'lineSubtotalMinor': '2400',
              'currency': 'LBP',
            },
            {
              'lineType': 'custom',
              'storeName': 'Fixture shop',
              'description': 'Special item',
              'quantity': 1,
              'lineSubtotalMinor': '0',
              'currency': 'LBP',
            },
          ],
        },
      },
    },
  },
};

final class _TokenStore implements SessionTokenStore {
  const _TokenStore();
  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-customer-token',
    sessionId: 1,
    expiresAt: DateTime.utc(2030),
    principalKind: SessionPrincipalKind.customer,
  );
  @override
  Future<void> write(StoredSessionToken session) async {}
  @override
  Future<void> clear() async {}
}
