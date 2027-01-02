import 'dart:convert';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/purchase_change_approval/purchase_change_approval_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  test(
    'courier proposal request uses T064 versions and sends no price',
    () async {
      final backend = _Backend()..proposal = _proposal();
      final api = _api(backend, SessionPrincipalKind.employee);
      final service = PurchaseChangeApprovalService(api);

      final proposal = await service.requestCourierProposal(
        orderId: 31,
        deliveryUnitId: 81,
        expectedOrderVersion: 4,
        expectedUnitVersion: 3,
        sourceLineKey: 'catalog:501',
        expectedActualRevision: 2,
        changeKind: 'quantity',
        proposedQuantity: 2,
        idempotencyKey: 'fixture-proposal-key',
      );

      expect(proposal.proposalRevision, 7);
      expect(proposal.quote.totalMinor, '3450');
      expect(backend.method, 'POST');
      expect(
        backend.path,
        '/api/delivery/orders/31/units/81/purchase-change-proposals',
      );
      expect(backend.authorization, 'Bearer fixture-employee-token');
      expect(backend.requestBody, {
        'expectedOrderVersion': 4,
        'expectedUnitVersion': 3,
        'sourceLineKey': 'catalog:501',
        'expectedActualRevision': 2,
        'changeKind': 'quantity',
        'proposedQuantity': 2,
        'idempotencyKey': 'fixture-proposal-key',
      });
      expect(backend.requestBody!.containsKey('price'), isFalse);
      api.close(force: true);
    },
  );

  test(
    'customer reads own versioned proposal with actual and server quote',
    () async {
      final backend = _Backend()..proposals = [_proposal()];
      final api = _api(backend, SessionPrincipalKind.customer);
      final proposals = await PurchaseChangeApprovalService(api)
          .listForCustomer(orderId: 31, deliveryUnitId: 81);

      expect(backend.method, 'GET');
      expect(
        backend.path,
        '/api/customer/orders/31/units/81/purchase-change-proposals',
      );
      expect(proposals.single.actual.quantity, 2);
      expect(proposals.single.actual.unitPriceMinor, '125');
      expect(proposals.single.source.productNameEn, 'Original item');
      expect(proposals.single.quote.totalMinor, '3450');
      expect(proposals.single.requiresCustomerApproval, isTrue);
      api.close(force: true);
    },
  );

  test(
    'replacement request sends only selected catalog id and quantity',
    () async {
      final backend = _Backend()
        ..proposal = _proposal(
          changeKind: 'replacement',
          proposedProductId: 62,
        );
      final api = _api(backend, SessionPrincipalKind.employee);
      await PurchaseChangeApprovalService(api).requestCourierProposal(
        orderId: 31,
        deliveryUnitId: 81,
        expectedOrderVersion: 4,
        expectedUnitVersion: 3,
        sourceLineKey: 'catalog:501',
        expectedActualRevision: 2,
        changeKind: 'replacement',
        proposedQuantity: 2,
        proposedProductId: 62,
        idempotencyKey: 'fixture-replacement-key',
      );
      expect(backend.requestBody, {
        'expectedOrderVersion': 4,
        'expectedUnitVersion': 3,
        'sourceLineKey': 'catalog:501',
        'expectedActualRevision': 2,
        'changeKind': 'replacement',
        'proposedQuantity': 2,
        'proposedProductId': 62,
        'idempotencyKey': 'fixture-replacement-key',
      });
      expect(backend.requestBody!.keys, isNot(contains('price')));
      api.close(force: true);
    },
  );

  test(
    'customer decision posts exact proposal revision and no actor id',
    () async {
      final backend = _Backend()
        ..proposal = _proposal()
        ..decision = {
          'decision': {
            'proposalId': 91,
            'proposalRevision': 7,
            'decision': 'approved',
            'occurredAtUtc': '2030-01-02T03:04:05Z',
          },
        };
      final api = _api(backend, SessionPrincipalKind.customer);
      final proposal = PurchaseChangeProposal.fromJson(_proposal());
      final decision = await PurchaseChangeApprovalService(api)
          .decideForCustomer(
            orderId: 31,
            deliveryUnitId: 81,
            proposal: proposal,
            approve: true,
            idempotencyKey: 'fixture-decision-key',
          );

      expect(decision.decision, 'approved');
      expect(
        backend.path,
        '/api/customer/orders/31/units/81/purchase-change-proposals/91/approve',
      );
      expect(backend.authorization, 'Bearer fixture-employee-token');
      expect(backend.requestBody, {
        'expectedProposalRevision': 7,
        'idempotencyKey': 'fixture-decision-key',
      });
      expect(backend.requestBody!.keys, isNot(contains('actorAccountId')));
      api.close(force: true);
    },
  );

  test(
    'rejects malformed or stale client decisions and replacement input',
    () async {
      final api = _api(_Backend(), SessionPrincipalKind.customer);
      final service = PurchaseChangeApprovalService(api);
      expect(
        () => service.requestCourierProposal(
          orderId: 31,
          deliveryUnitId: 81,
          expectedOrderVersion: 4,
          expectedUnitVersion: 3,
          sourceLineKey: 'custom:9',
          expectedActualRevision: 2,
          changeKind: 'quantity',
          proposedQuantity: 2,
          idempotencyKey: 'fixture-proposal-key',
        ),
        throwsA(isA<ApiProtocolException>()),
      );
      expect(
        () => service.decideForCustomer(
          orderId: 31,
          deliveryUnitId: 81,
          proposal: PurchaseChangeProposal.fromJson(
            _proposal()..['status'] = 'approved',
          ),
          approve: true,
          idempotencyKey: 'fixture-decision-key',
        ),
        throwsA(isA<ApiProtocolException>()),
      );
      api.close(force: true);
    },
  );
}

Map<String, Object?> _proposal({
  String changeKind = 'quantity',
  int? proposedProductId,
}) => {
  'proposalId': 91,
  'proposalRevision': 7,
  'sourceLineKey': 'catalog:501',
  'actualRevision': 2,
  'actual': {
    'quantity': 2,
    'unitPriceMinor': '125',
    'currency': 'USD',
    'updatedAtUtc': '2030-01-02T03:00:00Z',
  },
  'requiresCustomerApproval': true,
  'source': {
    'storeId': 7,
    'storeNameAr': 'متجر أ',
    'storeNameEn': 'Store A',
    'branchId': 9,
    'branchAddress': 'Street 1',
    'productId': 61,
    'productNameAr': 'الصنف الأصلي',
    'productNameEn': 'Original item',
    'requestedQuantity': 3,
    'allocatedQuantity': 2,
  },
  'changeKind': changeKind,
  'proposedProductId': proposedProductId,
  'proposedQuantity': 2,
  'quoteId': 1001,
  'quote': {
    'currency': 'USD',
    'itemLines': [
      {
        'storeId': 7,
        'branchId': 9,
        'productId': 61,
        'nameAr': 'الصنف الأصلي',
        'nameEn': 'Original item',
        'quantity': 2,
        'originalUnitPriceMinor': '150',
        'effectiveUnitPriceMinor': '125',
        'sourceCurrency': 'USD',
        'lineSubtotalMinor': '250',
        'currency': 'USD',
        'priceFingerprint': 'fixture-fingerprint',
        'fxRateVersionId': null,
      },
    ],
    'deliveryFeeLines': [],
    'promotions': [],
    'itemSubtotalMinor': '250',
    'deliveryFeeMinor': '3200',
    'discountMinor': '0',
    'totalMinor': '3450',
    'loyaltyPointsBalance': '0',
    'coupon': null,
    'sourceVersions': {},
  },
  'status': 'pending',
  'decision': null,
  'createdAtUtc': '2030-01-02T03:01:00Z',
};

ApiClient _api(_Backend backend, SessionPrincipalKind principalKind) =>
    ApiClient(
      baseUri: Uri.parse('https://api.example.test'),
      tokenStore: _FixtureTokenStore(principalKind),
      httpClient: FakeApiHttpClient((method, uri, headers, body) async {
        backend.method = method;
        backend.path = uri.path;
        backend.authorization = headers['authorization'];
        backend.requestBody = body.isEmpty
            ? null
            : jsonDecode(body) as Map<String, Object?>;
        final response = method == 'GET'
            ? {'proposals': backend.proposals}
            : backend.decision ?? {'proposal': backend.proposal};
        return (statusCode: 200, body: response);
      }),
    );

final class _Backend {
  String? method;
  String? path;
  String? authorization;
  Map<String, Object?>? requestBody;
  Map<String, Object?> proposal = _proposal();
  List<Map<String, Object?>> proposals = [_proposal()];
  Map<String, Object?>? decision;
}

final class _FixtureTokenStore implements SessionTokenStore {
  const _FixtureTokenStore(this.principalKind);

  final SessionPrincipalKind principalKind;

  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-employee-token',
    sessionId: 5,
    expiresAt: DateTime.utc(2030),
    principalKind: principalKind,
  );

  @override
  Future<void> write(StoredSessionToken session) async {}

  @override
  Future<void> clear() async {}
}
