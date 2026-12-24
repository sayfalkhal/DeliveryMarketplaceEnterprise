import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/loyalty_admin/loyalty_service.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/promotion_coupons_service.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/promotion_definitions_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  test(
    'promotion definition mutations use versioned API and real approval id',
    () async {
      final calls = <({String method, String path, String body})>[];
      final http = FakeApiHttpClient((method, uri, headers, body) {
        calls.add((method: method, path: uri.path, body: body));
        if (method == 'GET')
          return (
            statusCode: HttpStatus.ok,
            body: {
              'versions': [
                {'promotionVersionId': 71, 'state': 'pending'},
              ],
            },
          );
        if (uri.path.endsWith('/approval'))
          return (
            statusCode: HttpStatus.ok,
            body: {
              'version': {
                'promotionVersionId': 71,
                'state': 'pending',
                'approvalId': 19,
              },
            },
          );
        if (uri.path.endsWith('/activate')) {
          final bodyMap = body.isEmpty
              ? <String, dynamic>{}
              : jsonDecode(body) as Map<String, dynamic>;
          if (bodyMap['approvalId'] != 19)
            return (
              statusCode: HttpStatus.forbidden,
              body: {'error': 'forbidden'},
            );
          return (
            statusCode: HttpStatus.ok,
            body: {
              'version': {'promotionVersionId': 71, 'state': 'approved'},
            },
          );
        }
        return (
          statusCode: HttpStatus.created,
          body: {
            'version': {'promotionVersionId': 71, 'state': 'draft'},
          },
        );
      });
      final api = _api(http);
      try {
        final service = PromotionDefinitionsService(api);
        expect((await service.list()).single['promotionVersionId'], 71);
        final created = await service.create(_promotionTerms());
        expect(created['state'], 'draft');
        final pending = await service.requestApproval(71);
        expect(pending['approvalId'], 19);
        expect(
          (await service.activate(71, pending['approvalId'] as int))['state'],
          'approved',
        );
        expect(calls.map((call) => '${call.method} ${call.path}'), [
          'GET /api/admin/promotions/definitions/versions',
          'POST /api/admin/promotions/definitions/versions',
          'POST /api/admin/promotions/definitions/versions/71/approval',
          'POST /api/admin/promotions/definitions/versions/71/activate',
        ]);
        expect(jsonDecode(calls[1].body), _promotionTerms());
        expect(jsonDecode(calls[3].body), {'approvalId': 19});
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );

  test(
    'coupon preview/uses read-only routes and 403 remains visible to caller',
    () async {
      final calls = <({String method, String path, String body})>[];
      final http = FakeApiHttpClient((method, uri, headers, body) {
        calls.add((
          method: method,
          path: '${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}',
          body: body,
        ));
        if (method == 'GET' && uri.path == '/api/admin/promotions/coupons')
          return (
            statusCode: HttpStatus.ok,
            body: {
              'coupons': [
                {'couponId': 4, 'usedCount': 0, 'reservedCount': 1},
              ],
            },
          );
        if (uri.path == '/api/admin/promotions/coupons/preview')
          return (
            statusCode: HttpStatus.ok,
            body: {
              'preview': {
                'status': 'valid',
                'usedCount': 0,
                'reservedCount': 1,
              },
            },
          );
        if (uri.path == '/api/admin/promotions/coupons/4/uses')
          return (
            statusCode: HttpStatus.ok,
            body: {
              'uses': [
                {
                  'operationReference': 'fixture-order-1',
                  'status': 'reserved',
                  'discountByCurrency': {'USD': '125'},
                },
              ],
            },
          );
        if (uri.path == '/api/admin/promotions/coupons/4')
          return (
            statusCode: HttpStatus.forbidden,
            body: {'error': 'forbidden'},
          );
        return (
          statusCode: HttpStatus.created,
          body: {
            'coupon': {'couponId': 4, 'code': 'FIXTURE'},
          },
        );
      });
      final api = _api(http);
      try {
        final service = PromotionCouponsService(api);
        expect((await service.list()).single['reservedCount'], 1);
        final preview = await service.preview(
          'FIXTURE CODE',
          DateTime.utc(2030, 1, 2),
        );
        expect(preview['status'], 'valid');
        expect(
          Uri.parse('https://fixture.invalid${calls[1].path}')
              .queryParameters['code'],
          'FIXTURE CODE',
        );
        final uses = await service.uses(4);
        expect(uses.single['operationReference'], 'fixture-order-1');
        expect(uses.single['discountByCurrency'], {'USD': '125'});
        await expectLater(
          service.setEnabled(4, false),
          throwsA(
            isA<ApiClientException>().having(
              (error) => error.statusCode,
              'statusCode',
              HttpStatus.forbidden,
            ),
          ),
        );
        expect(
          calls.map((call) => '${call.method} ${call.path.split('?').first}'),
          [
            'GET /api/admin/promotions/coupons',
            'GET /api/admin/promotions/coupons/preview',
            'GET /api/admin/promotions/coupons/4/uses',
            'PATCH /api/admin/promotions/coupons/4',
          ],
        );
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );

  test(
    'loyalty self balance and history are read-only; admin enable is exact',
    () async {
      final calls = <({String method, String path, String body})>[];
      final http = FakeApiHttpClient((method, uri, headers, body) {
        calls.add((method: method, path: uri.path, body: body));
        if (method == 'GET' && uri.path == '/api/admin/loyalty/programs')
          return (
            statusCode: HttpStatus.ok,
            body: {
              'programs': [
                {'programVersionId': 6, 'enabled': false},
              ],
            },
          );
        if (method == 'GET' && uri.path == '/api/loyalty/me')
          return (
            statusCode: HttpStatus.ok,
            body: {
              'balance': {'pointsBalance': '7300'},
            },
          );
        if (method == 'GET' && uri.path == '/api/loyalty/me/entries')
          return (
            statusCode: HttpStatus.ok,
            body: {
              'entries': [
                {
                  'loyaltyEntryId': 3,
                  'pointsDelta': '100',
                  'balanceAfter': '7300',
                },
              ],
            },
          );
        if (method == 'PATCH' && uri.path == '/api/admin/loyalty/programs/6')
          return (
            statusCode: HttpStatus.forbidden,
            body: {'error': 'forbidden'},
          );
        return (
          statusCode: HttpStatus.created,
          body: {
            'program': {'programVersionId': 6, 'enabled': false},
          },
        );
      });
      final api = _api(http);
      try {
        final service = LoyaltyAdminService(api);
        expect((await service.listPrograms()).single['enabled'], false);
        final program = await service.createProgram({
          'pointsPerCurrencyUnit': 'fixture-explicit-value',
        });
        expect(program['enabled'], false);
        expect((await service.ownBalance())['pointsBalance'], '7300');
        expect((await service.ownEntries()).single['balanceAfter'], '7300');
        await expectLater(
          service.setEnabled(6, true),
          throwsA(
            isA<ApiClientException>().having(
              (error) => error.statusCode,
              'statusCode',
              HttpStatus.forbidden,
            ),
          ),
        );
        expect(calls.map((call) => '${call.method} ${call.path}'), [
          'GET /api/admin/loyalty/programs',
          'POST /api/admin/loyalty/programs',
          'GET /api/loyalty/me',
          'GET /api/loyalty/me/entries',
          'PATCH /api/admin/loyalty/programs/6',
        ]);
        expect(calls[1].body, contains('fixture-explicit-value'));
        expect(calls[4].body, '{"enabled":true}');
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );
}

Map<String, Object?> _promotionTerms() => {
  'name': 'Fixture percentage promotion',
  'kind': 'discount',
  'scopeKind': 'store',
  'scopeRefId': 71,
  'valueKind': 'percentage',
  'valueNumerator': 'fixture-explicit-numerator',
  'valueDenominator': 'fixture-explicit-denominator',
  'valueCurrency': null,
  'enabled': true,
  'startsAtUtc': '2030-01-02T03:04:05Z',
  'fundingSource': 'platform',
  'combinationRule': 'nonCombinable',
};

ApiClient _api(FakeApiHttpClient http) => ApiClient(
  baseUri: Uri.parse('https://fixture.invalid/'),
  tokenStore: _FixtureTokenStore(),
  httpClient: http,
);

final class _FixtureTokenStore implements SessionTokenStore {
  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-employee-session',
    sessionId: 4,
    expiresAt: DateTime.utc(2030),
    principalKind: SessionPrincipalKind.employee,
  );

  @override
  Future<void> clear() async {}

  @override
  Future<void> write(StoredSessionToken session) async {}
}
