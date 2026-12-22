import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/admin_branches/admin_branches_screen.dart';
import 'package:delivery_marketplace_client/features/admin_branches/admin_branches_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets(
    'shows two separate branches and updates visibility independently',
    (tester) async {
      final calls = <({String method, String path, String body})>[];
      var branches = <Map<String, Object?>>[
        {
          'branchId': 501,
          'storeId': 55,
          'address': 'First location',
          'latitude': 33.8938,
          'longitude': 35.5018,
          'phone': '+96100000001',
          'openingHours': '09:00-17:00',
          'deliveryZone': 'Central',
          'isVisible': true,
        },
        {
          'branchId': 502,
          'storeId': 55,
          'address': 'Second location',
          'latitude': 34.4367,
          'longitude': 35.8497,
          'phone': '+96100000002',
          'openingHours': '10:00-18:00',
          'deliveryZone': 'North',
          'isVisible': true,
        },
      ];
      final http = FakeApiHttpClient((method, uri, headers, body) {
        calls.add((method: method, path: uri.path, body: body));
        if (method == 'GET' && uri.path == '/api/admin/stores') {
          return (
            statusCode: HttpStatus.ok,
            body: {
              'stores': [
                {
                  'storeId': 55,
                  'nameAr': 'متجر فرعين',
                  'nameEn': 'Two Branches',
                },
              ],
            },
          );
        }
        if (method == 'GET' && uri.path == '/api/admin/stores/55/branches') {
          return (statusCode: HttpStatus.ok, body: {'branches': branches});
        }
        if (method == 'PUT' && uri.path == '/api/admin/branches/501') {
          final input = jsonDecode(body) as Map<String, dynamic>;
          branches = [
            {...branches.first, ...input},
            branches.last,
          ];
          return (statusCode: HttpStatus.ok, body: {'branch': branches.first});
        }
        return (statusCode: HttpStatus.forbidden, body: {'error': 'forbidden'});
      });
      final api = ApiClient(
        baseUri: Uri.parse('http://fixture.test/'),
        tokenStore: _MemoryTokenStore(),
        httpClient: http,
      );
      try {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AdminBranchesScreen(
              service: AdminBranchesService(api),
              canView: true,
              canCreate: true,
              canEdit: true,
              canDelete: true,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('admin-branch-501')), findsOneWidget);
        expect(find.byKey(const Key('admin-branch-502')), findsOneWidget);
        expect(find.text('First location'), findsOneWidget);
        expect(find.textContaining('33.8938'), findsOneWidget);
        expect(find.textContaining('35.8497'), findsOneWidget);
        expect(find.textContaining('+96100000002'), findsOneWidget);
        expect(find.textContaining('North'), findsOneWidget);

        await tester.tap(find.byKey(const Key('admin-branch-edit-501')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('admin-branch-visible')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Hidden from customers').last);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('admin-branch-save')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('admin-branch-save')));
        await tester.pumpAndSettle();

        final update = calls.singleWhere((call) => call.method == 'PUT');
        expect(update.path, '/api/admin/branches/501');
        expect((jsonDecode(update.body) as Map)['isVisible'], isFalse);
        expect(find.byKey(const Key('admin-branch-501')), findsOneWidget);
        expect(find.byKey(const Key('admin-branch-502')), findsOneWidget);
        expect(find.text('Second location'), findsOneWidget);
        expect(
          (branches.last['isVisible'] as bool),
          isTrue,
          reason: 'Editing the first branch must not change its sibling.',
        );
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );
}

final class _MemoryTokenStore implements SessionTokenStore {
  static final _session = StoredSessionToken(
    token: 'fixture-admin-token',
    sessionId: 77,
    expiresAt: DateTime.utc(2099),
    principalKind: SessionPrincipalKind.employee,
  );

  @override
  Future<void> clear() async {}
  @override
  Future<StoredSessionToken?> read() async => _session;
  @override
  Future<void> write(StoredSessionToken token) async {}
}
