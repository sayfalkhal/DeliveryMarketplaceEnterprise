import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/customer_orders/customer_order_execution_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  test(
    'reads customer-owned execution status with authenticated route',
    () async {
      final backend = _ExecutionBackend();
      final api = ApiClient(
        baseUri: Uri.parse('https://fixture.invalid/'),
        tokenStore: const _TokenStore(),
        httpClient: FakeApiHttpClient(backend.handle),
      );

      final execution = await CustomerOrderExecutionService(api).read(41);

      expect(backend.request, 'GET /api/customer/orders/41/execution');
      expect(backend.auth, 'Bearer fixture-customer-token');
      expect(execution.orderId, 41);
      expect(execution.orderStatus, 'confirmed');
      expect(execution.deliveryUnits, hasLength(1));
      expect(execution.deliveryUnits.single.status, 'available');
      expect(execution.events.map((event) => event.eventKind), [
        'confirmed',
        'unit_available',
      ]);
      expect(execution.events.last.deliveryUnitId, 901);
      api.close(force: true);
    },
  );

  test('rejects cross-order projection and malformed event timestamps', () {
    expect(
      () => CustomerOrderExecution.fromJson(_execution(orderId: 41)),
      returnsNormally,
    );
    expect(
      () => CustomerOrderExecution.fromJson(_execution(orderId: 0)),
      throwsA(isA<ApiProtocolException>()),
    );
    expect(
      () => CustomerOrderExecutionEvent.fromJson({
        'eventId': 1,
        'eventKind': 'confirmed',
        'occurredAtUtc': '2026-12-30T10:00:00+02:00',
      }),
      throwsA(isA<ApiProtocolException>()),
    );
  });

  test(
    'accepts custom allocation snapshots without store or branch identity',
    () {
      final projection = _execution();
      final execution = projection['execution'] as Map<String, Object?>;
      final units = execution['deliveryUnits'] as List<Object?>;
      (units.single as Map<String, Object?>)['items'] = [
        {
          'lineId': 'custom:12',
          'quantity': 2,
          'itemNameAr': 'طلب خاص',
          'itemNameEn': null,
          'storeNameAr': null,
          'storeNameEn': null,
          'branchId': null,
        },
      ];

      final parsed = CustomerOrderExecution.fromJson(projection);
      expect(parsed.deliveryUnits.single.items.single.quantity, 2);
      expect(parsed.deliveryUnits.single.items.single.branchId, isNull);
    },
  );
}

Map<String, Object?> _execution({int orderId = 41}) => {
  'execution': {
    'orderId': orderId,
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
};

final class _ExecutionBackend {
  String? request;
  String? auth;

  Future<FakeApiResponse> handle(
    String method,
    Uri uri,
    Map<String, String> headers,
    String body,
  ) async {
    request = '$method ${uri.path}';
    auth = headers['authorization'];
    return (statusCode: 200, body: _execution());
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
