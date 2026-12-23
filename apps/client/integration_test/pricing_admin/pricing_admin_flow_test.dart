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
      final couponId = setup.fixture['couponId'] as int;
      final couponCode = setup.fixture['couponCode'] as String;
      final couponOperationReference =
          setup.fixture['couponOperationReference'] as String;
      final customerPoints = setup.fixture['customerPoints'] as String;
      final customerEntryReference =
          setup.fixture['customerEntryReference'] as String;

      await tester.pumpWidget(
        DeliveryMarketplaceApp(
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
      final fxVersionId = await _createAndRequestFxDraft(tester);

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
      expect(find.textContaining('valid'), findsOneWidget);
      await tester.tap(find.text('سجل الاستخدام').last);
      await _waitFor(tester, find.textContaining(couponOperationReference));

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
          environmentConfig: environment,
          locale: const Locale('en'),
          tokenStore: store,
          httpClient: httpClient,
        ),
      );
      await _waitFor(tester, find.byKey(const Key('employee-admin-shell')));
      expect(find.text('Pricing administration'), findsOneWidget);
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
          environmentConfig: environment,
          locale: const Locale('en'),
          tokenStore: store,
          httpClient: httpClient,
        ),
      );
      await _waitFor(tester, find.byKey(const Key('employee-admin-shell')));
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
          environmentConfig: environment,
          locale: const Locale('ar'),
          tokenStore: store,
          httpClient: httpClient,
        ),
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

Future<int> _createAndRequestFxDraft(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('pricing-fx-create')));
  await _waitFor(tester, find.byKey(const Key('pricing-field-rateNumerator')));
  for (final entry in const {
    'rateNumerator': '2',
    'rateDenominator': '1',
    'marginNumerator': '0',
    'marginDenominator': '1',
    'effectiveFrom': '2099-01-01T00:00:00Z',
  }.entries) {
    await tester.enterText(
      find.byKey(Key('pricing-field-${entry.key}')),
      entry.value,
    );
  }
  for (final entry in const {
    'sourceCurrency': 'USD',
    'targetCurrency': 'LBP',
    'roundingMode': 'halfUp',
  }.entries) {
    await tester.tap(find.byKey(Key('pricing-field-${entry.key}')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(entry.value).last);
    await tester.pumpAndSettle();
  }
  await tester.tap(find.byKey(const Key('pricing-fx-save-draft')));
  final versionFinder = find.byWidgetPredicate(
    (widget) =>
        widget.key is ValueKey<String> &&
        (widget.key! as ValueKey<String>).value.startsWith(
          'pricing-fx-version-',
        ),
  );
  await _waitFor(tester, versionFinder);
  final versionKey =
      tester.widget(versionFinder.first).key! as ValueKey<String>;
  final versionId = int.parse(
    versionKey.value.substring('pricing-fx-version-'.length),
  );
  await tester.tap(find.byKey(Key('pricing-request-approval-$versionId')));
  await _waitFor(
    tester,
    find.descendant(
      of: find.byKey(Key('pricing-fx-version-$versionId')),
      matching: find.text('بانتظار الموافقة'),
    ),
  );
  return versionId;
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
