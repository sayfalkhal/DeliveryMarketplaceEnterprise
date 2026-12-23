import 'package:delivery_marketplace_client/main.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'pricing_admin_test_api.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final setup = PricingAdminTestApi.fromEnvironment();
  if (setup == null) {
    testWidgets(
      'real T050 pricing/promotion API flow is opt-in',
      (tester) async {},
      skip: true,
    );
    return;
  }
  final httpClient = setup.createPinnedClient();
  testWidgets(
    'real HTTPS API covers T049 navigation, approvals, coupons and loyalty',
    (tester) async {
      addTearDown(() => httpClient.close(force: true));
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final managerSession = setup.session('managerSession');
      final reviewerSession = setup.session('reviewerSession');
      final customerSession = setup.session('customerSession');
      final store = PricingAdminMemorySessionStore(managerSession);
      final environment = setup.environment;
      final draftVersionId = setup.fixture['promotionDraftVersionId'] as int;
      final fxVersionId = setup.fixture['fxDraftVersionId'] as int;
      final couponId = setup.fixture['couponId'] as int;
      final couponCode = setup.fixture['couponCode'] as String;
      final couponOperationReference =
          setup.fixture['couponOperationReference'] as String;
      final customerPoints = setup.fixture['customerPoints'] as String;
      final customerEntryReference =
          setup.fixture['customerEntryReference'] as String;

      await tester.pumpWidget(
        DeliveryMarketplaceApp(
          key: const ValueKey('manager-session'),
          environmentConfig: environment,
          locale: const Locale('ar'),
          tokenStore: store,
          httpClient: httpClient,
        ),
      );
      await _waitFor(tester, find.byKey(const Key('employee-admin-shell')));
      await _waitFor(tester, find.byKey(const Key('admin-nav-pricing')));
      expect(find.byKey(const Key('admin-nav-promotions')), findsOneWidget);
      expect(find.byKey(const Key('admin-nav-coupons')), findsOneWidget);
      expect(find.byKey(const Key('admin-nav-loyalty')), findsOneWidget);
      expect(find.text('العروض'), findsOneWidget);
      expect(find.text('القسائم'), findsOneWidget);
      expect(find.text('الولاء'), findsOneWidget);
      expect(
        Directionality.of(
          tester.element(find.byKey(const Key('admin-nav-promotions'))),
        ),
        TextDirection.rtl,
      );

      await tester.tap(find.byKey(const Key('admin-nav-pricing')));
      await _waitFor(tester, find.byKey(const Key('pricing-fx-list')));
      expect(find.byKey(const Key('admin-pricing-route')), findsOneWidget);
      await _waitFor(
        tester,
        find.byKey(Key('pricing-fx-version-$fxVersionId')),
      );
      expect(
        find.byKey(Key('pricing-request-approval-$fxVersionId')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(Key('pricing-request-approval-$fxVersionId')),
      );
      await _waitFor(
        tester,
        find.descendant(
          of: find.byKey(Key('pricing-fx-version-$fxVersionId')),
          matching: find.text('بانتظار الموافقة'),
        ),
      );

      await tester.tap(find.byKey(const Key('admin-nav-promotions')));
      await _waitFor(
        tester,
        find.byKey(Key('promotion-version-$draftVersionId')),
      );
      final requestApproval = find.byKey(
        Key('promotion-request-approval-$draftVersionId'),
      );
      expect(requestApproval, findsOneWidget);
      expect(
        find.byKey(Key('promotion-activate-$draftVersionId')),
        findsNothing,
      );
      await tester.tap(requestApproval);
      await _waitFor(
        tester,
        find.byKey(Key('promotion-pending-$draftVersionId')),
      );

      await tester.tap(find.byKey(const Key('admin-nav-coupons')));
      await _waitFor(tester, find.byKey(Key('promotion-coupon-$couponId')));
      await tester.enterText(
        find.byKey(const Key('coupon-preview-code')),
        couponCode,
      );
      await tester.tap(find.byKey(const Key('promotion-coupon-preview')));
      await _waitFor(tester, find.byKey(const Key('coupon-preview-result')));
      await tester.pumpAndSettle();
      expect(find.textContaining('exhausted'), findsOneWidget);
      final directUsesPayload = await tester.runAsync(
        () => setup.getJson(
          httpClient,
          '/api/admin/promotions/coupons/$couponId/uses',
          token: managerSession.token,
        ),
      );
      expect(directUsesPayload, isNotNull);
      final directUses = (directUsesPayload!['uses'] as List)
          .cast<Map<String, dynamic>>();
      expect(
        directUses.singleWhere(
          (row) => row['operationReference'] == couponOperationReference,
        )['status'],
        'consumed',
      );
      final couponCard = find.byKey(Key('promotion-coupon-$couponId'));
      final usesButton = find.descendant(
        of: couponCard,
        matching: find.widgetWithText(TextButton, 'سجل الاستخدام'),
      );
      expect(usesButton, findsOneWidget);
      await tester.ensureVisible(usesButton);
      await tester.pumpAndSettle();
      final usesTextButton = tester.widget<TextButton>(usesButton);
      expect(usesTextButton.onPressed, isNotNull);
      await tester.tap(usesButton);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pump();
      final consumedUse = find.textContaining(
        '$couponOperationReference · consumed',
      );
      expect(
        find.byKey(const Key('admin-promotion-coupons-route')),
        findsOneWidget,
      );
      final couponScrollable = find
          .descendant(
            of: find.byKey(const Key('promotion-coupons-list')),
            matching: find.byType(Scrollable),
          )
          .first;
      expect(couponScrollable, findsOneWidget);
      await tester.scrollUntilVisible(
        consumedUse,
        400,
        scrollable: couponScrollable,
      );
      await tester.pumpAndSettle();
      expect(consumedUse, findsOneWidget);
      expect(find.byKey(const Key('promotion-coupons-error')), findsNothing);

      await tester.tap(find.byKey(const Key('admin-nav-loyalty')));
      await _waitFor(
        tester,
        find.byKey(const Key('admin-loyalty-programs-route')),
      );
      expect(find.byKey(const Key('loyalty-programs-list')), findsOneWidget);
      expect(find.byKey(const Key('loyalty-programs-error')), findsNothing);

      final approvalPayload = await tester.runAsync(
        () => setup.getJson(
          httpClient,
          '/api/admin/approvals',
          token: reviewerSession.token,
        ),
      );
      expect(approvalPayload, isNotNull);
      final requests = approvalPayload!['requests'];
      expect(requests, isA<List>());
      final approval = (requests as List)
          .cast<Map<String, dynamic>>()
          .singleWhere(
            (row) =>
                row['operationKey'] ==
                    'admin.promotions.definitions.activate' &&
                row['targetRecordKey'].toString() == '$draftVersionId',
          );
      final approvalId = approval['approvalId'] as int;
      final fxApproval = requests.cast<Map<String, dynamic>>().singleWhere(
        (row) =>
            row['operationKey'] == 'admin.pricing.fx.activate' &&
            row['targetRecordKey'].toString() == '$fxVersionId',
      );
      final fxApprovalId = fxApproval['approvalId'] as int;

      store.value = reviewerSession;
      await tester.pumpWidget(
        DeliveryMarketplaceApp(
          key: const ValueKey('reviewer-session'),
          environmentConfig: environment,
          locale: const Locale('en'),
          tokenStore: store,
          httpClient: httpClient,
        ),
      );
      await _waitFor(tester, find.byKey(const Key('employee-admin-shell')));
      await _waitFor(tester, find.byKey(const Key('admin-nav-approvals')));
      expect(find.text('Administration'), findsOneWidget);
      await tester.tap(find.byKey(const Key('admin-nav-approvals')));
      await _waitFor(tester, find.byKey(Key('approval-approve-$approvalId')));
      expect(
        find.text('admin.promotions.definitions.activate'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(Key('approval-approve-$approvalId')));
      await _waitFor(tester, find.text('Approval recorded.'));
      await _waitFor(tester, find.byKey(Key('approval-approve-$fxApprovalId')));
      await tester.tap(find.byKey(Key('approval-approve-$fxApprovalId')));
      await _waitUntilGone(
        tester,
        find.byKey(Key('approval-approve-$fxApprovalId')),
      );

      store.value = managerSession;
      await tester.pumpWidget(
        DeliveryMarketplaceApp(
          key: const ValueKey('manager-return-session'),
          environmentConfig: environment,
          locale: const Locale('en'),
          tokenStore: store,
          httpClient: httpClient,
        ),
      );
      await _waitFor(tester, find.byKey(const Key('employee-admin-shell')));
      await _waitFor(tester, find.byKey(const Key('admin-nav-promotions')));
      await tester.tap(find.byKey(const Key('admin-nav-promotions')));
      await _waitFor(
        tester,
        find.byKey(Key('promotion-version-$draftVersionId')),
      );
      expect(
        find.byKey(Key('promotion-pending-$draftVersionId')),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('promotion-activate-$draftVersionId')),
        findsNothing,
      );
      final ownApprovalPayload = await tester.runAsync(
        () => setup.getJson(
          httpClient,
          '/api/admin/approvals/mine',
          token: managerSession.token,
        ),
      );
      expect(ownApprovalPayload, isNotNull);
      final ownRequests = (ownApprovalPayload!['requests'] as List)
          .cast<Map<String, dynamic>>();
      for (final approvedId in [approvalId, fxApprovalId]) {
        expect(
          ownRequests.singleWhere(
            (row) => row['approvalId'] == approvedId,
          )['status'],
          'approved',
        );
      }

      store.value = customerSession;
      await tester.pumpWidget(
        DeliveryMarketplaceApp(
          key: const ValueKey('customer-session'),
          environmentConfig: environment,
          locale: const Locale('ar'),
          tokenStore: store,
          httpClient: httpClient,
        ),
      );
      await _waitFor(
        tester,
        find.byKey(const Key('active-customer-catalog-screen')),
      );
      await _waitFor(tester, find.byKey(const Key('customer-catalog-loyalty')));
      await tester.tap(find.byKey(const Key('customer-catalog-loyalty')));
      await _waitFor(tester, find.byKey(const Key('loyalty-self-balance')));
      expect(find.text(customerPoints), findsAtLeastNWidgets(1));
      expect(find.textContaining(customerEntryReference), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
      expect(find.textContaining('استبدال'), findsNothing);
      expect(tester.takeException(), isNull);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 120; attempt++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  }
  expect(finder, findsOneWidget);
}

Future<void> _waitUntilGone(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 120; attempt++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  }
  expect(finder, findsNothing);
}
