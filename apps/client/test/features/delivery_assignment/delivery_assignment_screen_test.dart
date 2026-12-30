// ignore_for_file: deprecated_member_use

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/delivery_assignment/delivery_assignment_screen.dart';
import 'package:delivery_marketplace_client/features/delivery_assignment/delivery_assignment_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

void main() {
  testWidgets('manual offer form states that account ID is not eligibility', (
    tester,
  ) async {
    final backend = _Backend();
    final api = _api(backend);

    await tester.pumpWidget(
      MaterialApp(
        home: DeliveryAssignmentScreen(
          service: DeliveryAssignmentService(api),
          canOffer: true,
          canReviewOffers: false,
          canViewSettings: false,
          canEditSettings: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Manual offer'), findsOneWidget);
    expect(
      find.textContaining('does not establish eligibility'),
      findsOneWidget,
    );
    expect(backend.requestCount, 0);
    api.close(force: true);
  });

  testWidgets('offer without a configured deadline has no courier actions', (
    tester,
  ) async {
    final backend = _Backend()
      ..response = {
        'offers': [
          {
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
          },
        ],
      };
    final api = _api(backend);

    await tester.pumpWidget(
      MaterialApp(
        home: DeliveryAssignmentScreen(
          service: DeliveryAssignmentService(api),
          canOffer: false,
          canReviewOffers: true,
          canViewSettings: false,
          canEditSettings: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Blocked: no configured offer deadline is available.'),
      findsOneWidget,
    );
    expect(
      tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
      isNull,
    );
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    api.close(force: true);
  });

  testWidgets(
    'server eligibility failure is shown without claim of assignment',
    (tester) async {
      final backend = _Backend()
        ..statusCode = 503
        ..errorCode = 'eligibility_provider_unavailable';
      final api = _api(backend);

      await tester.pumpWidget(
        MaterialApp(
          home: DeliveryAssignmentScreen(
            service: DeliveryAssignmentService(api),
            canOffer: true,
            canReviewOffers: false,
            canViewSettings: false,
            canEditSettings: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      for (final entry in <(int, String)>[
        (0, '17'),
        (1, '91'),
        (2, '208'),
        (3, '1'),
        (4, '0'),
      ]) {
        await tester.enterText(fields.at(entry.$1), entry.$2);
      }
      await tester.scrollUntilVisible(
        find.text('Offer unit'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Offer unit'));
      await tester.pumpAndSettle();
      expect(backend.requestCount, 1);
      await tester.drag(find.byType(ListView).first, const Offset(0, 700));
      await tester.pumpAndSettle();

      expect(find.textContaining('no offer was recorded'), findsOneWidget);
      expect(find.textContaining('Offer recorded.'), findsNothing);
      api.close(force: true);
    },
  );
}

ApiClient _api(_Backend backend) => ApiClient(
  baseUri: Uri.parse('https://fixture.invalid/'),
  tokenStore: const _EmployeeTokenStore(),
  httpClient: FakeApiHttpClient(backend.handle),
);

final class _Backend {
  int requestCount = 0;
  int statusCode = 200;
  String? errorCode;
  Map<String, Object?> response = {'offers': const []};

  FakeApiResponse handle(
    String method,
    Uri uri,
    Map<String, String> headers,
    String body,
  ) {
    requestCount++;
    if (method == 'POST') {
      return (
        statusCode: statusCode,
        body: errorCode == null ? response : {'error': errorCode},
      );
    }
    return (statusCode: statusCode, body: response);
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
