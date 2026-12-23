import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/pricing_admin/pricing_admin_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  test(
    'lists, creates and requests approval through exact pricing APIs',
    () async {
      final calls =
          <
            ({
              String method,
              String path,
              Map<String, String> headers,
              String body,
            })
          >[];
      final http = FakeApiHttpClient((method, uri, headers, body) {
        calls.add((
          method: method,
          path: '${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}',
          headers: headers,
          body: body,
        ));
        if (method == 'GET' && uri.path == '/api/admin/pricing/fx/versions') {
          return (
            statusCode: HttpStatus.ok,
            body: {
              'versions': [
                {'fxRateVersionId': 41, 'state': 'pending'},
              ],
            },
          );
        }
        if (method == 'POST' &&
            uri.path == '/api/admin/pricing/fees/versions') {
          return (
            statusCode: HttpStatus.created,
            body: {
              'version': {'deliveryFeeVersionId': 42, 'state': 'draft'},
            },
          );
        }
        if (method == 'POST' &&
            uri.path == '/api/admin/pricing/fees/versions/42/approval') {
          return (
            statusCode: HttpStatus.ok,
            body: {
              'version': {
                'deliveryFeeVersionId': 42,
                'state': 'pending',
                'approvalId': 9,
              },
            },
          );
        }
        if (uri.path == '/api/admin/pricing/merchant-agreements/versions') {
          return (
            statusCode: HttpStatus.forbidden,
            body: {'error': 'forbidden'},
          );
        }
        return (statusCode: HttpStatus.notFound, body: {'error': 'not_found'});
      });
      final api = _api(http);
      try {
        final service = AdminPricingService(api);
        final listed = await service.listFxVersions();
        expect(listed.single['fxRateVersionId'], 41);

        const feeTerms = <String, Object?>{
          'fxRateVersionId': 5,
          'currency': 'LBP',
          'regionKey': 'fixture-zone',
          'effectiveFrom': '2030-01-02T03:04:05Z',
          'aggregationPolicy': 'additive',
          'rules': [
            {
              'ruleOrder': 1,
              'component': 'base',
              'kind': 'flat',
              'enabled': true,
            },
          ],
        };
        final draft = await service.createFeeDraft(feeTerms);
        expect(draft['state'], 'draft');
        final pending = await service.requestFeeApproval(42);
        expect(pending['approvalId'], 9);
        expect(calls.map((call) => '${call.method} ${call.path}'), [
          'GET /api/admin/pricing/fx/versions',
          'POST /api/admin/pricing/fees/versions',
          'POST /api/admin/pricing/fees/versions/42/approval',
        ]);
        expect(
          calls.first.headers[HttpHeaders.authorizationHeader.toLowerCase()],
          'Bearer fixture-employee-session',
        );
        expect(calls[1].body, contains('"regionKey":"fixture-zone"'));
        expect(calls[2].body, '{}');

        await expectLater(
          service.listAgreementVersions(),
          throwsA(
            isA<ApiClientException>().having(
              (error) => error.statusCode,
              'statusCode',
              HttpStatus.forbidden,
            ),
          ),
        );
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );

  test('refuses an empty draft locally and preserves explicit terms', () async {
    final http = FakeApiHttpClient(
      (method, uri, headers, body) => (
        statusCode: HttpStatus.created,
        body: {
          'version': {'state': 'draft'},
        },
      ),
    );
    final api = _api(http);
    try {
      final service = AdminPricingService(api);
      await expectLater(
        service.createFxDraft(const {}),
        throwsA(isA<ApiProtocolException>()),
      );
      final terms = <String, Object?>{
        'sourceCurrency': 'USD',
        'targetCurrency': 'LBP',
        'rateNumerator': '150000',
        'rateDenominator': '100',
        'marginNumerator': '0',
        'marginDenominator': '1',
        'roundingMode': 'halfUp',
        'effectiveFrom': '2030-01-02T03:04:05Z',
      };
      expect((await service.createFxDraft(terms))['state'], 'draft');
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });
}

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
