import 'dart:convert';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/checkout_settings/checkout_pricing_requests_screen.dart';
import 'package:delivery_marketplace_client/features/checkout_settings/checkout_pricing_requests_service.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets('pricing queue hides details without view permission', (
    tester,
  ) async {
    final backend = _PricingScreenBackend();
    final api = _api(backend);
    await tester.pumpWidget(
      MaterialApp(
        home: CheckoutPricingRequestsScreen(
          service: CheckoutPricingRequestsService(api),
          canViewQueue: false,
          canEditPrices: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('You do not have permission to view this queue.'),
        findsOneWidget);
    expect(find.byKey(const Key('checkout-pricing-amount-92:901')), findsNothing);
    expect(backend.requestCount, 0);
    api.close(force: true);
  });

  testWidgets('view-only queue cannot edit; authorized price saves and closes row', (
    tester,
  ) async {
    final viewBackend = _PricingScreenBackend();
    final viewApi = _api(viewBackend);
    await tester.pumpWidget(
      MaterialApp(
        home: CheckoutPricingRequestsScreen(
          service: CheckoutPricingRequestsService(viewApi),
          canViewQueue: true,
          canEditPrices: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('checkout-pricing-request-92')), findsOneWidget);
    expect(find.byKey(const Key('checkout-pricing-amount-92:901')), findsNothing);
    expect(find.text('Awaiting an authorized price.'), findsOneWidget);
    viewApi.close(force: true);

    final editBackend = _PricingScreenBackend()..returnPriced = true;
    final editApi = _api(editBackend);
    await tester.pumpWidget(
      MaterialApp(
        home: CheckoutPricingRequestsScreen(
          service: CheckoutPricingRequestsService(editApi),
          canViewQueue: true,
          canEditPrices: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('checkout-pricing-amount-92:901')),
      '450',
    );
    await tester.tap(
      find.byKey(const Key('checkout-pricing-currency-92:901')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('LBP').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('checkout-pricing-save-92:901')));
    await tester.pumpAndSettle();

    expect(editBackend.requestBody, {
      'expectedRevision': 0,
      'unitPriceMinor': '450',
      'currency': 'LBP',
    });
    expect(find.byKey(const Key('checkout-pricing-request-92')), findsNothing);
    expect(
      find.text(
        'The price was saved by the server. The customer must request and approve a new quote.',
      ),
      findsOneWidget,
    );
    editApi.close(force: true);
  });
}

ApiClient _api(_PricingScreenBackend backend) => ApiClient(
  baseUri: Uri.parse('https://fixture.invalid/'),
  tokenStore: const _AdminTokenStore(),
  httpClient: FakeApiHttpClient(backend.handle),
);

final class _PricingScreenBackend {
  bool returnPriced = false;
  int requestCount = 0;
  Map<String, dynamic>? requestBody;

  FakeApiResponse handle(
    String method,
    Uri uri,
    Map<String, String> headers,
    String body,
  ) {
    requestCount++;
    if (method == 'GET') {
      return (statusCode: 200, body: {'requests': [_queueRequest()]});
    }
    requestBody = jsonDecode(body) as Map<String, dynamic>;
    return (
      statusCode: 200,
      body: {
        'pricingRequest': {
          ..._queueRequest(),
          'status': returnPriced
              ? 'priced_waiting_for_customer_quote'
              : 'pending_pricing',
          'revision': returnPriced ? 1 : 0,
          'customLines': [
            {
              'customLineId': 901,
              'pricingStatus': returnPriced ? 'priced' : 'awaiting_price',
              if (returnPriced) ...{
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
