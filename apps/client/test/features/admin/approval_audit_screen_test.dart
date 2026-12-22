import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/approvals/approvals_screen.dart';
import 'package:delivery_marketplace_client/features/audit/suspicious_events_screen.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets('shows pending approval and records a review decision', (
    tester,
  ) async {
    final calls = <({String method, String path, String body})>[];
    final http = FakeApiHttpClient((method, uri, headers, body) {
      calls.add((method: method, path: uri.path, body: body));
      if (uri.path == '/api/admin/approvals' && method == 'GET') {
        return (
          statusCode: HttpStatus.ok,
          body: {
            'requests': [
              {
                'approvalId': 17,
                'operationKey': 'admin.account.credentials.set',
                'targetResourceKey': 'accounts',
                'targetRecordKey': '44',
                'requesterAccountId': 12,
              },
            ],
          },
        );
      }
      return (statusCode: HttpStatus.ok, body: <String, Object?>{});
    });
    final api = _api(http);
    try {
      await tester.pumpWidget(
        _app(ApprovalsScreen(apiClient: api, canReview: true)),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('approvals-list')), findsOneWidget);
      expect(find.text('admin.account.credentials.set'), findsOneWidget);
      expect(find.byKey(const Key('approval-approve-17')), findsOneWidget);
      expect(find.byKey(const Key('approval-reject-17')), findsOneWidget);

      await tester.tap(find.byKey(const Key('approval-reject-17')));
      await tester.pumpAndSettle();
      expect(calls.map((call) => '${call.method} ${call.path}'), [
        'GET /api/admin/approvals',
        'GET /api/admin/approvals/mine',
        'POST /api/admin/approvals/17/review',
      ]);
      expect(calls.last.body, '{"decision":"reject"}');
      expect(find.text('Request rejected.'), findsOneWidget);
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });

  testWidgets(
    'renders security events as read-only and reports access failure',
    (tester) async {
      final calls = <String>[];
      final http = FakeApiHttpClient((method, uri, headers, body) {
        calls.add('$method ${uri.path}');
        if (uri.path == '/api/admin/security/suspicious-events') {
          return (
            statusCode: HttpStatus.ok,
            body: {
              'events': [
                {
                  'eventId': 29,
                  'operationKey': 'admin.role.assign',
                  'actorAccountId': 4,
                  'resultKey': 'success',
                  'occurredAt': '2030-01-01T00:00:00Z',
                },
              ],
            },
          );
        }
        return (statusCode: HttpStatus.forbidden, body: {'error': 'forbidden'});
      });
      final api = _api(http);
      try {
        await tester.pumpWidget(_app(SuspiciousEventsScreen(apiClient: api)));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('suspicious-events-list')), findsOneWidget);
        expect(find.text('admin.role.assign'), findsOneWidget);
        expect(
          find.text('Event 29 · account 4 · success\n2030-01-01T00:00:00Z'),
          findsOneWidget,
        );
        expect(find.byType(OutlinedButton), findsNothing);
        expect(calls, ['GET /api/admin/security/suspicious-events']);
      } finally {
        api.close(force: true);
        http.close(force: true);
      }

      final deniedHttp = FakeApiHttpClient(
        (method, uri, headers, body) =>
            (statusCode: HttpStatus.forbidden, body: {'error': 'forbidden'}),
      );
      final deniedApi = _api(deniedHttp);
      try {
        await tester.pumpWidget(
          _app(
            SuspiciousEventsScreen(
              key: const ValueKey('denied-audit'),
              apiClient: deniedApi,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('suspicious-events-list')), findsOneWidget);
        expect(find.textContaining('forbidden'), findsNothing);
        expect(find.text('admin.role.assign'), findsNothing);
      } finally {
        deniedApi.close(force: true);
        deniedHttp.close(force: true);
      }
    },
  );
}

ApiClient _api(HttpClient http) => ApiClient(
  baseUri: Uri.parse('http://fixture.test/'),
  tokenStore: _MemoryTokenStore(),
  httpClient: http,
);

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

final class _MemoryTokenStore implements SessionTokenStore {
  static final _session = StoredSessionToken(
    token: 'fixture-admin-token',
    sessionId: 77,
    expiresAt: DateTime.utc(2099),
    principalKind: SessionPrincipalKind.employee,
  );
  @override
  Future<StoredSessionToken?> read() async => _session;
  @override
  Future<void> write(StoredSessionToken token) async {}
  @override
  Future<void> clear() async {}
}
