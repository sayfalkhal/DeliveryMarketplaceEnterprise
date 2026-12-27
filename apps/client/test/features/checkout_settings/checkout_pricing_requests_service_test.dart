import 'dart:convert';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/checkout_settings/checkout_pricing_requests_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  test('pricing queue loads pending requests from authenticated admin route',
      () async {
    final backend = _PricingQueueBackend();
    final api = _api(backend);
    final service = CheckoutPricingRequestsService(api);

    final requests = await service.listPending();

    expect(requests, hasLength(1));
    expect(requests.single.requestId, 92);
    expect(requests.single.customLines.single.pricingStatus, 'awaiting_price');
    expect(requests.single.customLines.single.priceRevision, 0);
    expect(backend.method, 'GET');
    expect(
      backend.path,
      '/api/admin/checkout/pricing-requests?status=pending_pricing',
    );
    expect(backend.authorization, 'Bearer fixture-admin-token');
    api.close(force: true);
  });

  test('saving a positive audited price sends only price and revision',
      () async {
    final backend = _PricingQueueBackend()..returnFinalItemPrice = true;
    final api = _api(backend);
    final service = CheckoutPricingRequestsService(api);

    final updated = await service.setCustomItemPrice(
      requestId: 92,
      customLineId: 901,
      expectedRevision: 0,
      unitPriceMinor: '450',
      currency: 'LBP',
    );

    expect(backend.method, 'PUT');
    expect(
      backend.path,
      '/api/admin/checkout/pricing-requests/92/items/901/price',
    );
    expect(backend.requestBody, {
      'expectedRevision': 0,
      'unitPriceMinor': '450',
      'currency': 'LBP',
    });
    expect(backend.requestBody!.keys, isNot(contains('customerAccountId')));
    expect(backend.requestBody!.keys, isNot(contains('customLineId')));
    expect(updated.status, 'priced_waiting_for_customer_quote');
    expect(updated.customLines.single.unitPriceMinor, BigInt.from(450));
    expect(updated.customLines.single.priceRevision, 1);
    api.close(force: true);
  });

  test('invalid prices and malformed queue responses fail closed', () async {
    final backend = _PricingQueueBackend();
    final api = _api(backend);
    final service = CheckoutPricingRequestsService(api);

    await expectLater(
      service.setCustomItemPrice(
        requestId: 92,
        customLineId: 901,
        expectedRevision: 0,
        unitPriceMinor: '0',
        currency: 'USD',
      ),
      throwsA(isA<ApiProtocolException>()),
    );
    expect(backend.requestCount, 0);

    expect(
      () => CheckoutPricingQueueRequest.fromJson({
        ..._queueRequest(),
        'customLines': [
          {
            'customLineId': 901,
            'pricingStatus': 'priced',
            'unitPriceMinor': '0',
            'currency': 'USD',
            'priceRevision': 1,
            'pricedAtUtc': '2027-01-05T08:30:00Z',
          },
        ],
      }),
      throwsA(isA<ApiProtocolException>()),
    );
    expect(
      () => CheckoutPricingQueueRequest.fromJson({
        ..._queueRequest(),
        'createdAtUtc': '2027-01-05T10:30:00+02:00',
      }),
      throwsA(isA<ApiProtocolException>()),
    );
    api.close(force: true);
  });
}

ApiClient _api(_PricingQueueBackend backend) => ApiClient(
  baseUri: Uri.parse('https://fixture.invalid/'),
  tokenStore: const _AdminTokenStore(),
  httpClient: FakeApiHttpClient(backend.handle),
);

final class _PricingQueueBackend {
  bool returnFinalItemPrice = false;
  int requestCount = 0;
  String? method;
  String? path;
  String? authorization;
  Map<String, dynamic>? requestBody;

  FakeApiResponse handle(
    String requestMethod,
    Uri uri,
    Map<String, String> headers,
    String body,
  ) {
    requestCount++;
    method = requestMethod;
    path = '${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}';
    authorization = headers['authorization'];
    requestBody = body.isEmpty ? null : jsonDecode(body) as Map<String, dynamic>;
    if (requestMethod == 'GET') {
      return (
        statusCode: 200,
        body: {
          'requests': [_queueRequest()],
        },
      );
    }
    return (
      statusCode: 200,
      body: {
        'pricingRequest': {
          ..._queueRequest(),
          'status': returnFinalItemPrice
              ? 'priced_waiting_for_customer_quote'
              : 'pending_pricing',
          'revision': returnFinalItemPrice ? 1 : 0,
          'customLines': [
            {
              'customLineId': 901,
              'pricingStatus': returnFinalItemPrice ? 'priced' : 'awaiting_price',
              if (returnFinalItemPrice) ...{
                'unitPriceMinor': '450',
                'currency': 'LBP',
                'priceRevision': 1,
                'pricedAtUtc': '2027-01-05T08:30:00Z',
              } else
                'priceRevision': 0,
            },
          ],
        },
      },
    );
  }
}

Map<String, Object?> _queueRequest() => {
  'requestId': 92,
  'status': 'pending_pricing',
  'revision': 0,
  'customerCartVersion': 6,
  'customerAddressId': 22,
  'reportCurrency': 'USD',
  'customLines': [
    {
      'customLineId': 901,
      'pricingStatus': 'awaiting_price',
      'priceRevision': 0,
    },
  ],
  'createdAtUtc': '2027-01-05T08:00:00Z',
  'updatedAtUtc': '2027-01-05T08:00:00Z',
};

final class _AdminTokenStore implements SessionTokenStore {
  const _AdminTokenStore();

  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-admin-token',
    sessionId: 2,
    expiresAt: DateTime.utc(2030),
    principalKind: SessionPrincipalKind.employee,
  );

  @override
  Future<void> write(StoredSessionToken session) async {}

  @override
  Future<void> clear() async {}
}
