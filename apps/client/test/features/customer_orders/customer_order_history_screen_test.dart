import 'dart:convert';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_cart_service.dart';
import 'package:delivery_marketplace_client/features/customer_orders/customer_order_history_screen.dart';
import 'package:delivery_marketplace_client/features/customer_orders/customer_order_execution_service.dart';
import 'package:delivery_marketplace_client/features/customer_orders/customer_order_history_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
// Keep using Flutter's Material widgets until `material_ui` is a declared app
// dependency; the current SDK deprecates this package import.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../fake_api_http_client.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('ar');
  });

  testWidgets(
    'shows history, detail and changed reorder results without confirmation',
    (tester) async {
      final backend = _HistoryScreenBackend();
      final api = ApiClient(
        baseUri: Uri.parse('https://fixture.invalid/'),
        tokenStore: const _TokenStore(),
        httpClient: FakeApiHttpClient(backend.handle),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: CustomerOrderHistoryScreen(
            service: CustomerOrderHistoryService(api),
            cartService: CustomerCartService(api),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('customer-order-history-41')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('customer-order-history-41')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('customer-order-detail')), findsOneWidget);
      expect(find.text('Fixture product'), findsOneWidget);

      await tester.tap(find.byKey(const Key('customer-order-reorder')));
      await tester.pumpAndSettle();
      expect(
        find.text('1 item(s) now have a different price.'),
        findsOneWidget,
      );
      expect(
        find.text('1 item(s) are unavailable and were skipped.'),
        findsOneWidget,
      );
      expect(find.text('1 custom item(s) need fresh pricing.'), findsOneWidget);
      expect(
        find.text('The previous order was not changed or confirmed.'),
        findsOneWidget,
      );
      expect(backend.reorderBody, {'expectedCartVersion': 4});
      expect(
        backend.requests,
        isNot(contains('POST /api/customer/checkout/confirm')),
      );
      api.close(force: true);
    },
  );

  testWidgets('Arabic order history and reorder use RTL and Arabic copy', (
    tester,
  ) async {
    final backend = _HistoryScreenBackend();
    final api = ApiClient(
      baseUri: Uri.parse('https://fixture.invalid/'),
      tokenStore: const _TokenStore(),
      httpClient: FakeApiHttpClient(backend.handle),
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CustomerOrderHistoryScreen(
          service: CustomerOrderHistoryService(api),
          cartService: CustomerCartService(api),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('سجل الطلبات'), findsOneWidget);
    expect(
      Directionality.of(
        tester.element(find.byKey(const Key('customer-order-history-list'))),
      ),
      TextDirection.rtl,
    );
    await tester.tap(find.byKey(const Key('customer-order-history-41')));
    await tester.pumpAndSettle();
    expect(find.text('الطلب #41'), findsNWidgets(2));
    expect(find.text('منتج'), findsOneWidget);
    expect(find.text('تجهيز سلة مسودة'), findsOneWidget);

    await tester.tap(find.byKey(const Key('customer-order-reorder')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('تم تجهيز سلة مسودة بالتوفر والأسعار الحالية'),
      findsOneWidget,
    );
    expect(find.textContaining('تغير سعر 1 صنف/أصناف.'), findsOneWidget);
    expect(
      find.textContaining('لم يتغير الطلب السابق ولم يتم تأكيد أي طلب.'),
      findsOneWidget,
    );
    expect(
      backend.requests,
      isNot(contains('POST /api/customer/checkout/confirm')),
    );
    api.close(force: true);
  });

  testWidgets('execution timeline is reachable from customer order details', (
    tester,
  ) async {
    final backend = _HistoryScreenBackend();
    final api = ApiClient(
      baseUri: Uri.parse('https://fixture.invalid/'),
      tokenStore: const _TokenStore(),
      httpClient: FakeApiHttpClient(backend.handle),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CustomerOrderHistoryScreen(
          service: CustomerOrderHistoryService(api),
          cartService: CustomerCartService(api),
          executionService: CustomerOrderExecutionService(api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('customer-order-history-41')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('customer-order-execution-open')));
    await tester.pumpAndSettle();

    expect(backend.requests, contains('GET /api/customer/orders/41/execution'));
    expect(find.byKey(const Key('customer-order-execution')), findsOneWidget);
    expect(find.textContaining('Execution unit available'), findsOneWidget);
    api.close(force: true);
  });
}

final class _HistoryScreenBackend {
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
          'orders': [
            {
              'orderId': 41,
              'status': 'confirmed',
              'createdAtUtc': '2026-12-25T12:00:00Z',
              'amountMinor': '2400',
              'currency': 'LBP',
              'deliveryMode': 'immediate',
              'itemCount': 2,
            },
          ],
        },
      );
    }
    if (method == 'GET' && uri.path == '/api/customer/orders/41') {
      return (
        statusCode: 200,
        body: {
          'order': {
            'orderId': 41,
            'status': 'confirmed',
            'createdAtUtc': '2026-12-25T12:00:00Z',
            'amountMinor': '2400',
            'currency': 'LBP',
            'deliveryMode': 'immediate',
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
        },
      );
    }
    if (method == 'GET' && uri.path == '/api/customer/orders/41/execution') {
      return (
        statusCode: 200,
        body: {
          'execution': {
            'orderId': 41,
            'orderStatus': 'confirmed',
            'deliveryUnits': [
              {
                'deliveryUnitId': 901,
                'unitNumber': 1,
                'status': 'available',
                'createdAtUtc': '2026-12-25T12:00:00Z',
              },
            ],
            'events': [
              {
                'eventId': 1,
                'eventKind': 'confirmed',
                'occurredAtUtc': '2026-12-25T12:00:00Z',
              },
              {
                'eventId': 2,
                'eventKind': 'unit_available',
                'deliveryUnitId': 901,
                'occurredAtUtc': '2026-12-25T12:00:00Z',
              },
            ],
          },
        },
      );
    }
    if (method == 'GET' && uri.path == '/api/customer/cart') {
      return (
        statusCode: 200,
        body: {'version': 4, 'lines': [], 'customLines': []},
      );
    }
    if (method == 'POST' && uri.path == '/api/customer/orders/41/reorder') {
      reorderBody = jsonDecode(body) as Map<String, dynamic>;
      return (
        statusCode: 200,
        body: {
          'cart': {'version': 5, 'lines': [], 'customLines': []},
          'reorder': {
            'sourceOrderId': 41,
            'autoConfirmed': false,
            'items': [
              {
                'lineType': 'product',
                'sourceLineId': 71,
                'status': 'price_changed',
                'currentUnitPriceMinor': '2600',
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
