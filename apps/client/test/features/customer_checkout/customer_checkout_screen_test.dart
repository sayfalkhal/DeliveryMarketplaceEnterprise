import 'dart:convert';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/customer_addresses/customer_addresses_service.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_cart_service.dart';
import 'package:delivery_marketplace_client/features/customer_checkout/customer_checkout_screen.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets('checkout has no default payment, schedule, or confirmation', (
    tester,
  ) async {
    final backend = _CheckoutScreenBackend();
    final api = _api(backend);
    await _pump(tester, api, _AddressFixture());

    expect(
      find.text('No payment option is enabled for this checkout.'),
      findsOneWidget,
    );
    expect(
      find.text('No delivery timing option is enabled for this checkout.'),
      findsOneWidget,
    );
    final confirmButton = find.byKey(
      const Key('customer-checkout-confirm-disabled'),
    );
    await _scrollTo(tester, confirmButton);
    final confirm = tester.widget<FilledButton>(confirmButton);
    expect(confirm.onPressed, isNull);
    final quoteButton = tester.widget<FilledButton>(
      find.byKey(const Key('customer-checkout-request-quote')),
    );
    expect(quoteButton.onPressed, isNull);
    expect(backend.quoteRequestCount, 0);
    api.close(force: true);
  });

  testWidgets('unknown custom item is visible but cannot request a quote', (
    tester,
  ) async {
    final backend = _CheckoutScreenBackend()..includeUnknownCustomLine = true;
    final api = _api(backend);
    await _pump(tester, api, _AddressFixture());

    await _scrollTo(
      tester,
      find.byKey(const Key('customer-checkout-custom-pricing-blocked')),
    );
    expect(
      find.byKey(const Key('customer-checkout-custom-pricing-blocked')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('customer-checkout-custom-line-901')),
      findsOneWidget,
    );
    final quoteButton = tester.widget<FilledButton>(
      find.byKey(const Key('customer-checkout-request-quote')),
    );
    expect(quoteButton.onPressed, isNull);
    expect(backend.quoteRequestCount, 0);
    api.close(force: true);
  });

  testWidgets('configured choices still leave confirmation disabled', (
    tester,
  ) async {
    final backend = _CheckoutScreenBackend()..enableConfiguredOptions = true;
    final api = _api(backend);
    await _pump(tester, api, _AddressFixture());

    await _scrollTo(
      tester,
      find.byKey(const Key('customer-checkout-payment-method')),
    );
    expect(
      find.byKey(const Key('customer-checkout-payment-method')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('customer-checkout-payment-currency')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('customer-checkout-delivery-timing')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('customer-checkout-payment-method')));
    await tester.pumpAndSettle();
    expect(find.text('Cash on delivery'), findsOneWidget);
    await tester.tap(find.text('Cash on delivery'));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const Key('customer-checkout-delivery-timing')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Scheduled'), findsOneWidget);
    await tester.tap(find.text('Scheduled'));
    await tester.pumpAndSettle();
    await _scrollTo(
      tester,
      find.byKey(const Key('customer-checkout-scheduled-window')),
    );
    expect(
      find.byKey(const Key('customer-checkout-scheduled-window')),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'The server validates the selected date at confirmation.',
      ),
      findsOneWidget,
    );
    final confirmation = tester.widget<FilledButton>(
      find.byKey(const Key('customer-checkout-confirm-disabled')),
    );
    expect(confirmation.onPressed, isNull);
    expect(backend.quoteRequestCount, 0);
    api.close(force: true);
  });

  testWidgets('current quote and explicit choices enable one confirmation', (
    tester,
  ) async {
    final backend = _CheckoutScreenBackend()
      ..enableConfiguredOptions = true
      ..confirmationAvailable = true;
    final api = _api(backend);
    await _pump(tester, api, _AddressFixture());

    await tester.tap(find.byKey(const Key('customer-checkout-address')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home: Fixture address').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('customer-checkout-currency')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('USD').last);
    await tester.pumpAndSettle();

    await _scrollTo(
      tester,
      find.byKey(const Key('customer-checkout-payment-method')),
    );
    await tester.tap(find.byKey(const Key('customer-checkout-payment-method')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cash on delivery').last);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('customer-checkout-payment-currency')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('USD').last);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('customer-checkout-delivery-timing')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Immediate').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('customer-checkout-request-quote')));
    await tester.pumpAndSettle();
    await _scrollTo(
      tester,
      find.byKey(const Key('customer-checkout-validate-quote')),
    );
    await tester.tap(find.byKey(const Key('customer-checkout-validate-quote')));
    await tester.pumpAndSettle();
    final confirmation = tester.widget<FilledButton>(
      find.byKey(const Key('customer-checkout-confirm-disabled')),
    );
    expect(confirmation.onPressed, isNotNull);

    await tester.tap(
      find.byKey(const Key('customer-checkout-confirm-disabled')),
    );
    await tester.pumpAndSettle();
    expect(backend.confirmRequestCount, 1);
    expect(backend.confirmationRequest, {
      'quoteId': 501,
      'expectedCartVersion': 3,
      'customerAddressId': 44,
      'settingsRevision': 4,
      'paymentMethod': 'cash_on_delivery',
      'paymentCurrency': 'USD',
      'deliveryTiming': {'mode': 'immediate'},
      'idempotencyKey': matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
    });
    expect(find.byKey(const Key('customer-checkout-order-id')), findsOneWidget);
    final confirmed = tester.widget<FilledButton>(
      find.byKey(const Key('customer-checkout-confirm-disabled')),
    );
    expect(confirmed.onPressed, isNull);
    api.close(force: true);
  });

  testWidgets(
    'server quote shows its breakdown and stale quote requires reprice',
    (tester) async {
      final backend = _CheckoutScreenBackend()..returnStaleValidation = true;
      final api = _api(backend);
      await _pump(tester, api, _AddressFixture());

      await tester.tap(find.byKey(const Key('customer-checkout-address')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Home: Fixture address').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('customer-checkout-currency')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('USD').last);
      await tester.pumpAndSettle();
      final requestQuote = find.byKey(
        const Key('customer-checkout-request-quote'),
      );
      await _scrollTo(tester, requestQuote);
      await tester.tap(requestQuote);
      await tester.pumpAndSettle();

      expect(backend.quoteRequestCount, 1);
      expect(backend.lastQuoteRequest, {
        'expectedCartVersion': 3,
        'customerAddressId': 44,
        'reportCurrency': 'USD',
        'optionalCustomerFeeAccepted': false,
      });
      expect(
        find.byKey(const Key('customer-checkout-quote-review')),
        findsOneWidget,
      );
      expect(find.text('USD 15.00'), findsNWidgets(2));
      expect(find.text('USD 5.00'), findsOneWidget);
      expect(find.text('USD 20.00'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('customer-checkout-validate-quote')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(
        find.byKey(const Key('customer-checkout-validate-quote')),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Quote is stale. Request a new quote before proceeding.'),
        findsOneWidget,
      );
      expect(backend.validateRequest, {
        'expectedCartVersion': 3,
        'customerAddressId': 44,
      });
      api.close(force: true);
    },
  );

  testWidgets('coupon is applied only from the trusted server quote', (
    tester,
  ) async {
    final backend = _CheckoutScreenBackend();
    final api = _api(backend);
    await _pump(tester, api, _AddressFixture());

    await tester.tap(find.byKey(const Key('customer-checkout-address')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home: Fixture address').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('customer-checkout-currency')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('USD').last);
    await tester.pumpAndSettle();

    final couponField = find.byKey(const Key('customer-checkout-coupon-code'));
    await _scrollTo(tester, couponField);
    await tester.enterText(couponField, 'FIXTURE10');
    await tester.pumpAndSettle();
    final quoteButton = find.byKey(
      const Key('customer-checkout-request-quote'),
    );
    await _scrollTo(tester, quoteButton);
    await tester.tap(quoteButton);
    await tester.pumpAndSettle();

    expect(backend.lastQuoteRequest?['couponCode'], 'FIXTURE10');
    expect(
      find.byKey(const Key('customer-checkout-coupon-applied')),
      findsOneWidget,
    );
    expect(find.text('Coupon FIXTURE10'), findsOneWidget);
    expect(find.text('USD 3.00'), findsNWidgets(2));
    expect(find.text('USD 17.00'), findsOneWidget);
    api.close(force: true);
  });
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    240,
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 20,
  );
  await tester.pumpAndSettle();
}

Future<void> _pump(
  WidgetTester tester,
  ApiClient api,
  CustomerAddressesGateway addresses,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: CustomerCheckoutScreen(
        apiClient: api,
        addresses: addresses,
        cartService: CustomerCartService(api),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

ApiClient _api(_CheckoutScreenBackend backend) => ApiClient(
  baseUri: Uri.parse('https://fixture.invalid/'),
  tokenStore: const _TokenStore(),
  httpClient: FakeApiHttpClient(backend.handle),
);

final class _CheckoutScreenBackend {
  bool includeUnknownCustomLine = false;
  bool enableConfiguredOptions = false;
  bool confirmationAvailable = false;
  int quoteRequestCount = 0;
  int confirmRequestCount = 0;
  Map<String, dynamic>? lastQuoteRequest;
  Map<String, dynamic>? confirmationRequest;
  Map<String, dynamic>? validateRequest;
  bool returnStaleValidation = false;

  FakeApiResponse handle(
    String method,
    Uri uri,
    Map<String, String> headers,
    String body,
  ) {
    if (method == 'GET' && uri.path == '/api/customer/checkout/options') {
      return (
        statusCode: 200,
        body: {
          'supportedReportCurrencies': ['USD', 'LBP'],
          'paymentMethods': enableConfiguredOptions
              ? ['cash_on_delivery']
              : <String>[],
          'paymentCurrencies': enableConfiguredOptions
              ? ['USD', 'LBP']
              : <String>[],
          'deliveryTimingModes': enableConfiguredOptions
              ? ['immediate', 'scheduled']
              : <String>[],
          'confirmationAvailable': confirmationAvailable,
          'settingsRevision': enableConfiguredOptions ? 4 : 0,
          'deliverySchedule': {
            'timezone': 'Asia/Beirut',
            'windows': enableConfiguredOptions
                ? [
                    {'weekday': 1, 'startLocal': '09:00', 'endLocal': '12:00'},
                  ]
                : <Map<String, Object?>>[],
            'minimumLeadMinutes': enableConfiguredOptions ? 45 : null,
            'maximumBookingDays': enableConfiguredOptions ? 14 : null,
          },
          'customItemPricingPolicy': enableConfiguredOptions
              ? 'pending_pricing'
              : 'block_confirmation',
        },
      );
    }
    if (method == 'GET' && uri.path == '/api/customer/cart') {
      return (
        statusCode: 200,
        body: {
          'version': 3,
          'lines': [
            {
              'cartLineId': 8,
              'storeId': 5,
              'storeNameAr': 'متجر',
              'storeNameEn': 'Fixture store',
              'branchId': 4,
              'branchAddress': 'Fixture branch',
              'productId': 2,
              'productNameAr': 'صنف',
              'productNameEn': 'Fixture item',
              'quantity': 1,
              'customerNote': '',
              'available': true,
              'prices': [],
            },
          ],
          'customLines': includeUnknownCustomLine
              ? [
                  {
                    'customLineId': 901,
                    'sourceStoreName': 'Unlisted shop',
                    'description': 'Price is unknown',
                    'imageId': null,
                    'quantity': 1,
                    'customerNote': '',
                    'pricingStatus': 'unknown',
                  },
                ]
              : [],
        },
      );
    }
    if (method == 'POST' && uri.path == '/api/customer/checkout/quote') {
      quoteRequestCount++;
      lastQuoteRequest = jsonDecode(body) as Map<String, dynamic>;
      final couponCode = lastQuoteRequest?['couponCode'];
      final couponApplied = couponCode == 'FIXTURE10';
      return (
        statusCode: 201,
        body: {
          'quote': {
            'quoteId': 501,
            'createdAtUtc': '2026-12-25T10:00:00Z',
            'quote': {
              'currency': 'USD',
              'itemLines': [
                {
                  'nameAr': 'صنف',
                  'nameEn': 'Fixture item',
                  'quantity': 1,
                  'lineSubtotalMinor': '1500',
                  'currency': 'USD',
                },
              ],
              'itemSubtotalMinor': '1500',
              'deliveryFeeMinor': '500',
              'discountMinor': couponApplied ? '300' : '0',
              'totalMinor': couponApplied ? '1700' : '2000',
              'coupon': couponApplied
                  ? {
                      'code': 'FIXTURE10',
                      'couponId': 77,
                      'promotionVersionId': 78,
                      'customerDiscountMinor': '300',
                      'currency': 'USD',
                    }
                  : null,
            },
          },
        },
      );
    }
    if (method == 'POST' &&
        uri.path == '/api/customer/checkout/quote/501/validate') {
      validateRequest = jsonDecode(body) as Map<String, dynamic>;
      return (
        statusCode: 200,
        body: {
          'validation': {
            'status': returnStaleValidation ? 'stale' : 'current',
            'repriceRequired': returnStaleValidation,
            'changedPublicVersionRefs': returnStaleValidation
                ? ['quotePricing']
                : [],
          },
        },
      );
    }
    if (method == 'POST' && uri.path == '/api/customer/checkout/confirm') {
      confirmRequestCount++;
      confirmationRequest = jsonDecode(body) as Map<String, dynamic>;
      return (
        statusCode: 201,
        body: {
          'order': {
            'orderId': 600,
            'status': 'confirmed',
            'quoteId': 501,
            'deliveryUnitId': 700,
            'amountMinor': '2000',
            'currency': 'USD',
            'paymentMethod': 'cash_on_delivery',
            'paymentStatus': 'unpaid',
            'deliveryTiming': {'mode': 'immediate'},
            'createdAtUtc': '2027-01-05T08:00:00Z',
          },
          'idempotentReplay': false,
        },
      );
    }
    return (statusCode: 404, body: {'error': 'not_found'});
  }
}

final class _AddressFixture implements CustomerAddressesGateway {
  @override
  Future<List<String>> listDeliveryRegions() async => ['fixture-region'];
  @override
  Future<List<CustomerAddress>> listOwnAddresses() async => [
    CustomerAddress(
      addressId: 44,
      label: 'Home',
      addressText: 'Fixture address',
      latitude: null,
      longitude: null,
      locationSource: 'manual',
      deliveryRegionKey: 'fixture-region',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    ),
  ];
  @override
  Future<CustomerAddress> createAddress({
    required String label,
    required String addressText,
    required double? latitude,
    required double? longitude,
    required String locationSource,
    required String deliveryRegionKey,
  }) => throw UnimplementedError();
  @override
  Future<CustomerAddress> updateAddress(
    int addressId, {
    required String label,
    required String addressText,
    required double? latitude,
    required double? longitude,
    required String locationSource,
    required String deliveryRegionKey,
  }) => throw UnimplementedError();
  @override
  Future<void> deleteAddress(int addressId) => throw UnimplementedError();
}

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
