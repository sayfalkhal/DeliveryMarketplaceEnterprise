import 'dart:convert';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/delivery_assignment/delivery_assignment_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  test('manual offer sends expected state and no actor identity', () async {
    final backend = _Backend()..response = _offerResponse();
    final api = _api(backend);
    final service = DeliveryAssignmentService(api);

    final result = await service.offerUnit(
      orderId: 17,
      deliveryUnitId: 91,
      targetAccountId: 208,
      expectedOrderVersion: 2,
      expectedUnitVersion: 1,
      expectedOrderStatus: 'confirmed',
      expectedUnitStatus: 'available',
      idempotencyKey: 'fixture-offer-key',
      operationReference: 'fixture-offer-ref',
    );

    expect(result.unitStatus, 'offered');
    expect(result.offerReference, 'offer/opaque-1');
    expect(result.expiresAtUtc, DateTime.utc(2030, 1, 1, 10, 15));
    expect(backend.method, 'POST');
    expect(backend.path, '/api/admin/orders/17/delivery-units/91/offers');
    expect(backend.authorization, 'Bearer fixture-employee-token');
    expect(backend.requestBody, {
      'targetAccountId': 208,
      'expectedOrderVersion': 2,
      'expectedUnitVersion': 1,
      'expectedOrderStatus': 'confirmed',
      'expectedUnitStatus': 'available',
      'idempotencyKey': 'fixture-offer-key',
      'operationReference': 'fixture-offer-ref',
    });
    expect(backend.requestBody!.keys, isNot(contains('actorAccountId')));
    api.close(force: true);
  });

  test(
    'offer list is authenticated and scoped by the session, not query ID',
    () async {
      final backend = _Backend()
        ..response = {
          'offers': [
            {
              'orderId': 17,
              'deliveryUnitId': 91,
              'unitNumber': 2,
              'offerReference': 'offer/opaque-1',
              'orderStatus': 'confirmed',
              'unitStatus': 'offered',
              'orderVersion': 3,
              'unitVersion': 2,
              'offeredAtUtc': '2030-01-01T10:00:00Z',
              'expiresAtUtc': '2030-01-01T10:15:00Z',
            },
          ],
        };
      final api = _api(backend);
      final offers = await DeliveryAssignmentService(api).listMyOffers();

      expect(offers, hasLength(1));
      expect(offers.single.offerReference, 'offer/opaque-1');
      expect(offers.single.expiresAtUtc, DateTime.utc(2030, 1, 1, 10, 15));
      expect(backend.method, 'GET');
      expect(backend.path, '/api/delivery/offers');
      expect(backend.authorization, 'Bearer fixture-employee-token');
      expect(backend.requestBody, isNull);
      api.close(force: true);
    },
  );

  test(
    'courier action uses offer reference and cannot send actor ID',
    () async {
      final backend = _Backend()..response = _transition('accepted');
      final api = _api(backend);
      final service = DeliveryAssignmentService(api);
      final offer = DeliveryAssignmentOffer.fromJson({
        'orderId': 17,
        'deliveryUnitId': 91,
        'unitNumber': 2,
        'offerReference': 'offer/opaque-1',
        'orderStatus': 'confirmed',
        'unitStatus': 'offered',
        'orderVersion': 3,
        'unitVersion': 2,
        'offeredAtUtc': '2030-01-01T10:00:00Z',
        'expiresAtUtc': '2030-01-01T10:15:00Z',
      });

      final result = await service.acceptOffer(
        offer,
        idempotencyKey: 'fixture-accept-key',
      );

      expect(result.unitStatus, 'accepted');
      expect(
        backend.path,
        '/api/delivery/orders/17/units/91/offers/offer%2Fopaque-1/accept',
      );
      expect(backend.requestBody, {
        'expectedOrderVersion': 3,
        'expectedUnitVersion': 2,
        'expectedOrderStatus': 'confirmed',
        'expectedUnitStatus': 'offered',
        'idempotencyKey': 'fixture-accept-key',
      });
      expect(backend.requestBody!.keys, isNot(contains('actorAccountId')));
      api.close(force: true);
    },
  );

  test(
    'disabled deadline prevents courier action even if called directly',
    () async {
      final backend = _Backend()..response = _transition('offered');
      final api = _api(backend);
      final service = DeliveryAssignmentService(api);
      final offer = DeliveryAssignmentOffer.fromJson({
        'orderId': 17,
        'deliveryUnitId': 91,
        'unitNumber': 2,
        'offerReference': 'offer-1',
        'orderStatus': 'confirmed',
        'unitStatus': 'offered',
        'orderVersion': 3,
        'unitVersion': 2,
        'offeredAtUtc': '2030-01-01T10:00:00Z',
        'expiresAtUtc': null,
      });

      await expectLater(
        service.acceptOffer(offer, idempotencyKey: 'fixture-key'),
        throwsA(isA<ApiProtocolException>()),
      );
      expect(backend.requestCount, 0);
      api.close(force: true);
    },
  );

  test(
    'timeout setting remains nullable until an administrator configures it',
    () async {
      final backend = _Backend()
        ..response = {
          'settings': {'revision': 0, 'timeoutSeconds': null},
        };
      final api = _api(backend);
      final service = DeliveryAssignmentService(api);
      final initial = await service.readSettings();
      expect(initial.timeoutSeconds, isNull);
      expect(backend.path, '/api/admin/delivery-assignment/settings');

      backend.response = {
        'settings': {'revision': 1, 'timeoutSeconds': 900},
      };
      final configured = await service.saveSettings(
        expectedRevision: initial.revision,
        timeoutSeconds: 900,
      );
      expect(configured.revision, 1);
      expect(configured.timeoutSeconds, 900);
      expect(backend.method, 'PUT');
      expect(backend.requestBody, {
        'expectedRevision': 0,
        'timeoutSeconds': 900,
      });
      api.close(force: true);
    },
  );
}

ApiClient _api(_Backend backend) => ApiClient(
  baseUri: Uri.parse('https://fixture.invalid/'),
  tokenStore: const _EmployeeTokenStore(),
  httpClient: FakeApiHttpClient(backend.handle),
);

Map<String, Object?> _transition(String status) => {
  'transition': {
    'orderId': 17,
    'deliveryUnitId': 91,
    'unitStatus': status,
    'orderStatus': status == 'accepted' ? 'in_progress' : 'confirmed',
    'unitVersion': 3,
    'orderVersion': 4,
    'eventId': 502,
    'idempotentReplay': false,
  },
};

Map<String, Object?> _offerResponse() => {
  'offer': {
    'orderId': 17,
    'deliveryUnitId': 91,
    'unitNumber': 2,
    'offerReference': 'offer/opaque-1',
    'orderStatus': 'confirmed',
    'unitStatus': 'offered',
    'orderVersion': 3,
    'unitVersion': 2,
    'offeredAtUtc': '2030-01-01T10:00:00Z',
    'expiresAtUtc': '2030-01-01T10:15:00Z',
  },
};

final class _Backend {
  int requestCount = 0;
  String? method;
  String? path;
  String? authorization;
  Map<String, dynamic>? requestBody;
  Map<String, Object?> response = _transition('offered');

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
    requestBody = body.isEmpty
        ? null
        : jsonDecode(body) as Map<String, dynamic>;
    return (statusCode: 200, body: response);
  }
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
