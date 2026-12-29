import 'dart:convert';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/customer_checkout/customer_checkout_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  test(
    'confirmation serializes only trusted context and parses snapshot',
    () async {
      final backend = _CheckoutBackend();
      final api = _api(backend);
      final service = CustomerCheckoutService(api);

      final result = await service.confirmOrder(
        quoteId: 71,
        expectedCartVersion: 4,
        customerAddressId: 22,
        settingsRevision: 8,
        paymentMethod: 'cash_on_delivery',
        paymentCurrency: 'LBP',
        deliveryTiming: const CustomerCheckoutDeliveryTiming.scheduled(
          scheduledAtLocal: '2027-01-05T10:30',
          timezone: 'Asia/Beirut',
        ),
        idempotencyKey: '123e4567-e89b-42d3-a456-426614174000',
        pricingRequestId: 91,
        pricingRequestRevision: 3,
      );

      expect(result.orderId, 501);
      expect(result.quoteId, 71);
      expect(result.deliveryUnitId, 801);
      expect(result.amountMinor, BigInt.from(2300));
      expect(result.paymentStatus, 'unpaid');
      expect(result.idempotentReplay, isFalse);
      expect(result.snapshot?['couponReservation'], {
        'couponUseId': 92,
        'promotionVersionId': 78,
        'operationReference': 'order-501',
        'status': 'reserved',
        'discountByCurrency': {'USD': '125'},
      });
      expect(backend.confirmationRequest, {
        'quoteId': 71,
        'expectedCartVersion': 4,
        'customerAddressId': 22,
        'settingsRevision': 8,
        'paymentMethod': 'cash_on_delivery',
        'paymentCurrency': 'LBP',
        'deliveryTiming': {
          'mode': 'scheduled',
          'scheduledAtLocal': '2027-01-05T10:30',
          'timezone': 'Asia/Beirut',
        },
        'idempotencyKey': '123e4567-e89b-42d3-a456-426614174000',
        'pricingRequestId': 91,
        'pricingRequestRevision': 3,
      });
      expect(backend.confirmationRequest!.keys, isNot(contains('amountMinor')));
      expect(
        backend.confirmationRequest!.keys,
        isNot(contains('discountMinor')),
      );
      expect(backend.authorization, 'Bearer fixture-customer-token');
      api.close(force: true);
    },
  );

  test('invalid confirmation inputs fail before any HTTP request', () async {
    final backend = _CheckoutBackend();
    final api = _api(backend);
    final service = CustomerCheckoutService(api);

    await expectLater(
      service.confirmOrder(
        quoteId: 71,
        expectedCartVersion: 4,
        customerAddressId: 22,
        settingsRevision: 8,
        paymentMethod: 'card',
        paymentCurrency: 'USD',
        deliveryTiming: const CustomerCheckoutDeliveryTiming.immediate(),
        idempotencyKey: 'not-a-uuid',
      ),
      throwsA(isA<ApiProtocolException>()),
    );
    await expectLater(
      service.confirmOrder(
        quoteId: 71,
        expectedCartVersion: 4,
        customerAddressId: 22,
        settingsRevision: 8,
        paymentMethod: 'cash_on_delivery',
        paymentCurrency: 'USD',
        deliveryTiming: const CustomerCheckoutDeliveryTiming.scheduled(
          scheduledAtLocal: '2027-02-29T10:30',
          timezone: 'Asia/Beirut',
        ),
        idempotencyKey: '123e4567-e89b-42d3-a456-426614174000',
      ),
      throwsA(isA<ApiProtocolException>()),
    );
    expect(backend.requestCount, 0);
    api.close(force: true);
  });

  test(
    'pricing request creation and owner read parse pending and priced states',
    () async {
      final backend = _CheckoutBackend();
      final api = _api(backend);
      final service = CustomerCheckoutService(api);

      final created = await service.requestCustomItemPricing(
        expectedCartVersion: 6,
        customerAddressId: 22,
        reportCurrency: 'USD',
        customLineIds: [901, 902],
        idempotencyKey: '123e4567-e89b-42d3-a456-426614174001',
      );
      expect(created.status, 'pending_pricing');
      expect(created.customLines.map((line) => line.customLineId), [901, 902]);
      expect(created.idempotentReplay, isFalse);
      expect(backend.pricingRequestBody, {
        'expectedCartVersion': 6,
        'customerAddressId': 22,
        'reportCurrency': 'USD',
        'customLineIds': [901, 902],
        'idempotencyKey': '123e4567-e89b-42d3-a456-426614174001',
      });

      final priced = await service.readCustomItemPricingRequest(92);
      expect(priced.status, 'priced_waiting_for_customer_quote');
      expect(priced.revision, 1);
      expect(priced.customLines.single.unitPriceMinor, BigInt.from(450));
      expect(priced.customLines.single.currency, 'LBP');
      expect(priced.customLines.single.priceRevision, 1);
      api.close(force: true);
    },
  );

  test(
    'malformed confirmed-order and pricing-request responses are rejected',
    () {
      expect(
        () => CustomerCheckoutConfirmedOrder.fromJson({
          'order': {..._order(), 'amountMinor': '-1'},
          'idempotentReplay': false,
        }),
        throwsA(isA<ApiProtocolException>()),
      );
      expect(
        () => CustomerCheckoutConfirmedOrder.fromJson({
          'order': {..._order(), 'createdAtUtc': '2027-01-05T10:30:00+02:00'},
          'idempotentReplay': false,
        }),
        throwsA(isA<ApiProtocolException>()),
      );
      expect(
        () => CustomerCheckoutPricingRequest.fromJson({
          'pricingRequest': {
            ..._pendingRequest(),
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
          },
          'idempotentReplay': false,
        }),
        throwsA(isA<ApiProtocolException>()),
      );
    },
  );
}

ApiClient _api(_CheckoutBackend backend) => ApiClient(
  baseUri: Uri.parse('https://fixture.invalid/'),
  tokenStore: const _TokenStore(),
  httpClient: FakeApiHttpClient(backend.handle),
);

final class _CheckoutBackend {
  int requestCount = 0;
  String? authorization;
  Map<String, dynamic>? confirmationRequest;
  Map<String, dynamic>? pricingRequestBody;

  Future<FakeApiResponse> handle(
    String method,
    Uri uri,
    Map<String, String> headers,
    String body,
  ) async {
    requestCount++;
    authorization = headers['authorization'];
    if (method == 'POST' && uri.path == '/api/customer/checkout/confirm') {
      confirmationRequest = jsonDecode(body) as Map<String, dynamic>;
      return (
        statusCode: 201,
        body: {'order': _order(), 'idempotentReplay': false},
      );
    }
    if (method == 'POST' &&
        uri.path == '/api/customer/checkout/pricing-requests') {
      pricingRequestBody = jsonDecode(body) as Map<String, dynamic>;
      return (
        statusCode: 202,
        body: {'pricingRequest': _pendingRequest(), 'idempotentReplay': false},
      );
    }
    if (method == 'GET' &&
        uri.path == '/api/customer/checkout/pricing-requests/92') {
      return (
        statusCode: 200,
        body: {
          'pricingRequest': {
            ..._pendingRequest(),
            'status': 'priced_waiting_for_customer_quote',
            'revision': 1,
            'customLines': [
              {
                'customLineId': 901,
                'pricingStatus': 'priced',
                'unitPriceMinor': '450',
                'currency': 'LBP',
                'priceRevision': 1,
                'pricedAtUtc': '2027-01-05T08:30:00Z',
              },
            ],
          },
        },
      );
    }
    return (statusCode: 404, body: {'error': 'not_found'});
  }
}

Map<String, Object?> _order() => {
  'orderId': 501,
  'status': 'confirmed',
  'quoteId': 71,
  'deliveryUnitId': 801,
  'amountMinor': '2300',
  'currency': 'USD',
  'paymentMethod': 'cash_on_delivery',
  'paymentStatus': 'unpaid',
  'deliveryTiming': {
    'mode': 'scheduled',
    'scheduledAtUtc': '2027-01-05T08:30:00Z',
    'scheduledAtLocal': '2027-01-05T10:30',
    'timezone': 'Asia/Beirut',
  },
  'createdAtUtc': '2027-01-05T08:00:00Z',
  'snapshot': {
    'couponReservation': {
      'couponUseId': 92,
      'promotionVersionId': 78,
      'operationReference': 'order-501',
      'status': 'reserved',
      'discountByCurrency': {'USD': '125'},
    },
  },
};

Map<String, Object?> _pendingRequest() => {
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
    {
      'customLineId': 902,
      'pricingStatus': 'awaiting_price',
      'priceRevision': 0,
    },
  ],
  'createdAtUtc': '2027-01-05T08:00:00Z',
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
