// ignore_for_file: deprecated_member_use

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/customer_orders/customer_order_execution_screen.dart';
import 'package:delivery_marketplace_client/features/customer_orders/customer_order_execution_service.dart';
import 'package:delivery_marketplace_client/features/customer_orders/customer_order_execution_timeline.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../fake_api_http_client.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('ar');
  });

  testWidgets('shows the initial order and delivery unit timeline', (
    tester,
  ) async {
    final backend = _ExecutionBackend();
    final api = _api(backend);
    await tester.pumpWidget(
      MaterialApp(
        home: CustomerOrderExecutionScreen(
          orderId: 41,
          service: CustomerOrderExecutionService(api),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(backend.requests, ['GET /api/customer/orders/41/execution']);
    expect(find.byKey(const Key('customer-order-execution')), findsOneWidget);
    expect(find.text('Execution status'), findsOneWidget);
    expect(find.text('Confirmed'), findsOneWidget);
    expect(find.text('Execution unit 1'), findsOneWidget);
    expect(find.text('Available'), findsOneWidget);
    expect(find.text('Order confirmed'), findsOneWidget);
    expect(find.textContaining('Execution unit available'), findsOneWidget);
    api.close(force: true);
  });

  testWidgets('Arabic timeline uses RTL and Arabic labels', (tester) async {
    final backend = _ExecutionBackend();
    final api = _api(backend);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CustomerOrderExecutionScreen(
          orderId: 41,
          service: CustomerOrderExecutionService(api),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('حالة التنفيذ'), findsOneWidget);
    expect(find.text('مؤكد'), findsOneWidget);
    expect(find.text('وحدة التنفيذ 1'), findsOneWidget);
    expect(find.text('متاح'), findsOneWidget);
    expect(find.text('تم تأكيد الطلب'), findsOneWidget);
    expect(find.textContaining('وحدة التنفيذ متاحة'), findsOneWidget);
    expect(
      Directionality.of(
        tester.element(find.byKey(const Key('customer-order-execution'))),
      ),
      TextDirection.rtl,
    );
    api.close(force: true);
  });

  testWidgets(
    'shows partial delivery as server aggregate in progress and retains prior unit history',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomerOrderExecutionTimeline(
              orderStatus: 'in_progress',
              units: [
                CustomerOrderExecutionUnitView(
                  unitNumber: 1,
                  status: 'delivered',
                  createdAtUtc: DateTime.utc(2026, 12, 30, 10),
                ),
                CustomerOrderExecutionUnitView(
                  unitNumber: 2,
                  status: 'purchased',
                  createdAtUtc: DateTime.utc(2026, 12, 30, 10, 1),
                ),
                CustomerOrderExecutionUnitView(
                  unitNumber: 3,
                  status: 'superseded',
                  createdAtUtc: DateTime.utc(2026, 12, 30, 9),
                  isActive: false,
                ),
              ],
              events: [
                CustomerOrderExecutionEventView(
                  kind: 'unit_superseded',
                  occurredAtUtc: DateTime.utc(2026, 12, 30, 9, 30),
                  unitNumber: 3,
                ),
              ],
            ),
          ),
        ),
      );

      final orderStatus = find.byKey(
        const Key('customer-order-execution-order-status'),
      );
      expect(
        find.descendant(of: orderStatus, matching: find.text('In progress')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('customer-order-execution-unit-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('customer-order-execution-unit-2')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('customer-order-execution-unit-3')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('customer-order-execution-prior-unit-3')),
        findsOneWidget,
      );
      expect(find.text('Delivered'), findsOneWidget);
      expect(find.text('Purchased'), findsOneWidget);
      expect(find.textContaining('Superseded'), findsOneWidget);
      expect(find.textContaining('unit superseded · unit 3'), findsOneWidget);
    },
  );

  testWidgets('renders custom unit allocations without a fabricated branch', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomerOrderExecutionTimeline(
            orderStatus: 'confirmed',
            units: [
              CustomerOrderExecutionUnitView(
                unitNumber: 1,
                status: 'available',
                createdAtUtc: DateTime.utc(2026, 12, 30, 10),
                items: const [
                  CustomerOrderExecutionItemView(
                    itemNameAr: 'طلب خاص',
                    itemNameEn: null,
                    storeNameAr: null,
                    storeNameEn: null,
                    branchId: null,
                    quantity: 2,
                  ),
                ],
              ),
            ],
            events: const [],
          ),
        ),
      ),
    );

    expect(find.text('طلب خاص'), findsOneWidget);
    expect(find.textContaining('Quantity: 2'), findsOneWidget);
    expect(find.textContaining('Branch #'), findsNothing);
  });
}

ApiClient _api(_ExecutionBackend backend) => ApiClient(
  baseUri: Uri.parse('https://fixture.invalid/'),
  tokenStore: const _TokenStore(),
  httpClient: FakeApiHttpClient(backend.handle),
);

final class _ExecutionBackend {
  final requests = <String>[];

  Future<FakeApiResponse> handle(
    String method,
    Uri uri,
    Map<String, String> headers,
    String body,
  ) async {
    requests.add('$method ${uri.path}');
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
              'createdAtUtc': '2026-12-30T10:00:00Z',
            },
          ],
          'events': [
            {
              'eventId': 1,
              'eventKind': 'confirmed',
              'occurredAtUtc': '2026-12-30T10:00:00Z',
            },
            {
              'eventId': 2,
              'eventKind': 'unit_available',
              'deliveryUnitId': 901,
              'occurredAtUtc': '2026-12-30T10:00:00Z',
            },
          ],
        },
      },
    );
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
