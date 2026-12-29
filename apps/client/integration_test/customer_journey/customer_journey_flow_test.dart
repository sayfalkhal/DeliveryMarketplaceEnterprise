import 'package:delivery_marketplace_client/main.dart';
import 'package:delivery_marketplace_client/core/network/api_client.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'customer_journey_test_api.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final setup = CustomerJourneyTestApi.fromEnvironment();
  testWidgets(
    'real T060 customer session traverses address, offers, multi-store cart and checkout',
    (tester) async {
      final api = setup!;
      final httpClient = api.createPinnedClient();
      addTearDown(() => httpClient.close(force: true));
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = CustomerJourneyMemorySessionStore(
        api.session('customerSession'),
      );
      final otherStore = CustomerJourneyMemorySessionStore(
        api.session('otherCustomerSession'),
      );
      final otherClient = ApiClient(
        baseUri: api.apiUri,
        tokenStore: otherStore,
        httpClient: httpClient,
      );
      final customerClient = ApiClient(
        baseUri: api.apiUri,
        tokenStore: store,
        httpClient: httpClient,
      );
      final unauthenticatedClient = ApiClient(
        baseUri: api.apiUri,
        tokenStore: CustomerJourneyMemorySessionStore(null),
        httpClient: httpClient,
      );
      final customerAddress = await _loadCustomerAddress(
        tester,
        customerClient,
        api.fixture['addressId'] as int,
      );
      final unauthenticatedBaseline = await tester.runAsync(
        () => customerClient.getJson('/api/customer/cart', authenticated: true),
      );
      expect(unauthenticatedBaseline, isNotNull);
      final unauthenticatedFailure = await tester.runAsync(() async {
        try {
          await unauthenticatedClient.postJson(
            '/api/customer/cart/custom-lines',
            {
              'expectedVersion': unauthenticatedBaseline!['version'] as int,
              'sourceStoreName': 'Unauthenticated T060 request',
              'description': 'must be rejected',
              'quantity': 1,
              'customerNote': '',
            },
          );
          return null;
        } on ApiClientException catch (error) {
          return error;
        }
      });
      expect(unauthenticatedFailure, isA<ApiClientException>());
      expect(unauthenticatedFailure!.statusCode, 401);
      final unauthenticatedAfter = await tester.runAsync(
        () => customerClient.getJson('/api/customer/cart', authenticated: true),
      );
      expect(unauthenticatedAfter, isNotNull);
      expect(
        unauthenticatedAfter!['version'],
        unauthenticatedBaseline!['version'],
      );
      expect(unauthenticatedAfter['lines'], isEmpty);
      expect(unauthenticatedAfter['customLines'], isEmpty);
      final otherCart = await tester.runAsync(
        () => otherClient.getJson('/api/customer/cart', authenticated: true),
      );
      expect(otherCart, isNotNull);
      expect((otherCart!['lines'] as List), isEmpty);
      final otherAddresses = await tester.runAsync(
        () =>
            otherClient.getJson('/api/customer/addresses', authenticated: true),
      );
      expect(otherAddresses, isNotNull);
      final ownedAddressIds = (otherAddresses!['addresses'] as List)
          .map((row) => (row as Map<String, dynamic>)['addressId'])
          .toSet();
      expect(ownedAddressIds, contains(api.fixture['otherAddressId']));
      expect(ownedAddressIds, isNot(contains(api.fixture['addressId'])));
      final foreignOffersError = await tester.runAsync(() async {
        try {
          await otherClient.getJson(
            '/api/customer/offers?addressId=${api.fixture['addressId']}',
            authenticated: true,
          );
          return null;
        } on ApiClientException catch (error) {
          return error;
        }
      });
      expect(foreignOffersError, isA<ApiClientException>());
      expect(foreignOffersError!.statusCode, 422);
      expect(foreignOffersError.code, 'offer_context_unavailable');

      await tester.pumpWidget(
        DeliveryMarketplaceApp(
          environmentConfig: api.environment,
          locale: const Locale('ar'),
          tokenStore: store,
          httpClient: httpClient,
        ),
      );
      await _waitFor(tester, find.byKey(const Key('customer-home-navigation')));
      expect(
        Directionality.of(
          tester.element(find.byKey(const Key('customer-home-navigation'))),
        ),
        TextDirection.rtl,
      );

      await tester.tap(find.byKey(const Key('customer-navigation-addresses')));
      await _waitFor(tester, find.byKey(const Key('customer-addresses-list')));
      expect(
        find.byKey(Key('customer-address-select-${api.fixture['addressId']}')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('customer-navigation-catalog')));
      await _waitFor(
        tester,
        find.byKey(const Key('customer-catalog-favorites')),
      );
      await tester.tap(find.byKey(const Key('customer-catalog-favorites')));
      await _waitFor(
        tester,
        find.byKey(const Key('customer-favorites-offers-screen')),
      );
      await _waitFor(
        tester,
        find.byKey(const Key('customer-offers-address-selector')),
      );
      await _selectDropdownLabel(
        tester,
        find.byKey(const Key('customer-offers-address-selector')),
        customerAddress.label,
      );
      await _waitFor(
        tester,
        find.byKey(
          Key('customer-offer-row-${api.fixture['promotionVersionId']}'),
        ),
      );
      expect(find.text(api.fixture['offerName'] as String), findsOneWidget);

      await _popMaterialRoute(
        tester,
        find.byKey(const Key('customer-favorites-offers-screen')),
      );
      await _waitFor(tester, find.byKey(const Key('customer-catalog-store')));
      await _selectDropdownLabel(
        tester,
        find.byKey(const Key('customer-catalog-store')),
        (api.fixture['storeNameAr'] as List)[0] as String,
        fallbackLabel: (api.fixture['storeNameEn'] as List)[0] as String,
      );
      await _waitUntilGone(
        tester,
        find.byKey(const Key('customer-catalog-branches-loading')),
      );
      await _waitFor(tester, find.byKey(const Key('customer-catalog-branch')));
      final firstBranchAddress = await _loadBranchAddress(
        tester,
        customerClient,
        (api.fixture['storeIds'] as List)[0] as int,
        (api.fixture['branchIds'] as List)[0] as int,
      );
      await _selectDropdownLabel(
        tester,
        find.byKey(const Key('customer-catalog-branch')),
        firstBranchAddress,
      );
      await _waitFor(
        tester,
        find.byKey(Key('customer-cart-add-${api.fixture['productId']}')),
      );
      final firstStoreAdd = find.byKey(
        Key('customer-cart-add-${api.fixture['productId']}'),
      );
      await tester.ensureVisible(firstStoreAdd);
      await tester.pumpAndSettle();
      await tester.tap(firstStoreAdd);
      await tester.pumpAndSettle();

      final storesAfterFirstAdd = await tester.runAsync(
        () => customerClient.getJson('/api/stores'),
      );
      expect(storesAfterFirstAdd, isNotNull);
      final storeIdsAfterFirstAdd = (storesAfterFirstAdd!['stores'] as List)
          .map((row) => (row as Map<String, dynamic>)['storeId'])
          .toSet();
      expect(
        storeIdsAfterFirstAdd,
        containsAll(api.fixture['storeIds'] as List),
      );

      expect(
        find.byKey(
          const Key('active-customer-catalog-screen'),
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<NavigationBar>(
              find.byKey(const Key('customer-home-navigation')),
            )
            .selectedIndex,
        0,
      );
      final catalogStoreField = find.byKey(
        const Key('customer-catalog-store'),
        skipOffstage: false,
      );
      expect(catalogStoreField, findsOneWidget);
      await _waitFor(tester, catalogStoreField);
      await _selectDropdownLabel(
        tester,
        catalogStoreField,
        (api.fixture['storeNameAr'] as List)[1] as String,
        fallbackLabel: (api.fixture['storeNameEn'] as List)[1] as String,
      );
      await _waitUntilGone(
        tester,
        find.byKey(const Key('customer-catalog-branches-loading')),
      );
      await _waitFor(tester, find.byKey(const Key('customer-catalog-branch')));
      final secondBranchAddress = await _loadBranchAddress(
        tester,
        customerClient,
        (api.fixture['storeIds'] as List)[1] as int,
        (api.fixture['branchIds'] as List)[1] as int,
      );
      await _selectDropdownLabel(
        tester,
        find.byKey(const Key('customer-catalog-branch')),
        secondBranchAddress,
      );
      final secondStoreAdd = find.byKey(
        Key('customer-cart-add-${api.fixture['productId']}'),
      );
      await _waitFor(tester, secondStoreAdd);
      await tester.ensureVisible(secondStoreAdd);
      await tester.pumpAndSettle();
      await tester.tap(secondStoreAdd);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('customer-catalog-cart')));
      await _waitFor(
        tester,
        find.byKey(const Key('customer-cart-custom-item-editor')),
      );
      final cartBeforeCustomAdd = await tester.runAsync(
        () => customerClient.getJson('/api/customer/cart', authenticated: true),
      );
      expect(cartBeforeCustomAdd, isNotNull);
      expect((cartBeforeCustomAdd!['lines'] as List), hasLength(2));
      expect((cartBeforeCustomAdd['customLines'] as List), isEmpty);
      final cartLines = _cartLineFinder();
      await _waitForCount(tester, cartLines, 2);
      expect(
        find.descendant(
          of: cartLines.first,
          matching: find.textContaining(
            (api.fixture['storeNameAr'] as List)[0] as String,
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: cartLines.last,
          matching: find.textContaining(
            (api.fixture['storeNameAr'] as List)[1] as String,
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: cartLines.first,
          matching: find.text(
            (api.fixture['branchAddressEn'] as List)[0] as String,
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: cartLines.last,
          matching: find.text(
            (api.fixture['branchAddressEn'] as List)[1] as String,
          ),
        ),
        findsOneWidget,
      );
      final customLine = api.fixture['customLine'] as Map<String, dynamic>;
      await tester.enterText(
        find.byKey(const Key('customer-cart-custom-store-name')),
        customLine['storeName'] as String,
      );
      await tester.enterText(
        find.byKey(const Key('customer-cart-custom-description')),
        customLine['description'] as String,
      );
      final customAddButton = find.byKey(const Key('customer-cart-custom-add'));
      await tester.ensureVisible(customAddButton);
      await tester.pumpAndSettle();
      await tester.tap(customAddButton);
      final customAddUiError = await _waitForCustomAddResult(tester);
      final cartAfterCustomAdd = await tester.runAsync(
        () => customerClient.getJson('/api/customer/cart', authenticated: true),
      );
      expect(cartAfterCustomAdd, isNotNull);
      final customRows = cartAfterCustomAdd!['customLines'] as List;
      if (customAddUiError != null) {
        throw StateError(
          'UI rejected custom add: "$customAddUiError"; authenticated cart '
          'snapshot after the attempt has version '
          '${cartAfterCustomAdd['version']}, '
          '${(cartAfterCustomAdd['lines'] as List).length} standard line(s), '
          'and ${customRows.length} custom line(s).',
        );
      }
      expect(customRows, hasLength(1));
      expect(
        (customRows.single as Map<String, dynamic>)['description'],
        customLine['description'],
      );
      await _waitForCount(tester, _customCartLineFinder(), 1);
      await _waitFor(tester, find.byKey(const Key('customer-cart-checkout')));

      // A custom line cannot be quoted until a scoped staff price exists.
      final checkoutButton = find.byKey(const Key('customer-cart-checkout'));
      await tester.ensureVisible(checkoutButton);
      await tester.pumpAndSettle();
      await tester.tap(checkoutButton);
      await _waitFor(tester, find.byKey(const Key('customer-checkout-screen')));
      await _waitForCheckoutReady(tester);
      await _selectDropdownLabel(
        tester,
        find.byKey(const Key('customer-checkout-address')),
        '${customerAddress.label}: ${customerAddress.addressText}',
      );
      final blockedQuote = tester.widget<FilledButton>(
        find.byKey(const Key('customer-checkout-request-quote')),
      );
      expect(blockedQuote.onPressed, isNull);
      final blockedPricingNotice = find.byKey(
        const Key('customer-checkout-custom-pricing-blocked'),
      );
      expect(blockedPricingNotice, findsOneWidget);
      expect(
        find.descendant(
          of: blockedPricingNotice,
          matching: find.textContaining(
            'تحتاج الأصناف المخصصة إلى سعر من موظف مخوّل',
          ),
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('customer-checkout-request-quote')),
        warnIfMissed: false,
      );
      expect(
        find.byKey(const Key('customer-checkout-quote-review')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('customer-checkout-confirmed-order')),
        findsNothing,
      );
      final ordersAfterBlockedQuote = await tester.runAsync(
        () =>
            customerClient.getJson('/api/customer/orders', authenticated: true),
      );
      expect(ordersAfterBlockedQuote, isNotNull);
      expect((ordersAfterBlockedQuote!['orders'] as List), isEmpty);
      await _popMaterialRoute(
        tester,
        find.byKey(const Key('customer-checkout-screen')),
      );

      // Custom requests are unpriced. Remove this draft before the authoritative quote.
      final customRemove = find.byWidgetPredicate(
        (widget) =>
            widget.key is ValueKey<String> &&
            (widget.key! as ValueKey<String>).value.startsWith(
              'customer-cart-custom-remove-',
            ),
      );
      expect(customRemove, findsOneWidget);
      await tester.ensureVisible(customRemove.first);
      await tester.pumpAndSettle();
      final removeButton = tester.widget<IconButton>(customRemove.first);
      expect(removeButton.onPressed, isNotNull);
      expect(customRemove.hitTestable(), findsOneWidget);
      await tester.tap(customRemove.first);
      final customRemoveError = find.byKey(
        const Key('customer-cart-custom-error'),
      );
      for (var i = 0; i < 150; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (_customCartLineFinder().evaluate().isEmpty ||
            customRemoveError.evaluate().isNotEmpty) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
      }
      final cartAfterCustomRemoval = await tester.runAsync(
        () => customerClient.getJson('/api/customer/cart', authenticated: true),
      );
      expect(cartAfterCustomRemoval, isNotNull);
      expect((cartAfterCustomRemoval!['lines'] as List), hasLength(2));
      expect(
        (cartAfterCustomRemoval['customLines'] as List),
        isEmpty,
        reason:
            'Custom removal did not complete. UI error: '
            '${customRemoveError.evaluate().isEmpty ? "none" : tester.widget<Text>(customRemoveError).data}; '
            'cart version: ${cartAfterCustomRemoval['version']}',
      );
      await tester.tap(find.byKey(const Key('customer-cart-checkout')));
      await _waitFor(tester, find.byKey(const Key('customer-checkout-screen')));
      await _waitForCheckoutReady(tester);
      await _waitFor(
        tester,
        find.byKey(const Key('customer-checkout-address')),
      );
      expect(
        find.byKey(const Key('customer-checkout-request-quote')),
        findsOneWidget,
      );
      await _selectDropdownLabel(
        tester,
        find.byKey(const Key('customer-checkout-address')),
        '${customerAddress.label}: ${customerAddress.addressText}',
      );
      await _selectDropdownLabel(
        tester,
        find.byKey(const Key('customer-checkout-currency')),
        'USD',
      );
      await _selectDropdownLabel(
        tester,
        find.byKey(const Key('customer-checkout-payment-method')),
        'الدفع النقدي عند التسليم',
      );
      await _selectDropdownLabel(
        tester,
        find.byKey(const Key('customer-checkout-payment-currency')),
        'USD',
      );
      await _selectDropdownLabel(
        tester,
        find.byKey(const Key('customer-checkout-delivery-timing')),
        'فوري',
      );
      final couponCode = api.fixture['couponCode'] as String;
      final couponDiscountMinor = BigInt.parse(
        api.fixture['couponDiscountMinor'] as String,
      );
      final couponCodeField = find.byKey(
        const Key('customer-checkout-coupon-code'),
      );
      await tester.ensureVisible(couponCodeField);
      await tester.enterText(couponCodeField, couponCode);
      await tester.pumpAndSettle();
      final requestQuoteButton = find.byKey(
        const Key('customer-checkout-request-quote'),
      );
      expect(
        tester.widget<FilledButton>(requestQuoteButton).onPressed,
        isNotNull,
      );
      await tester.tap(requestQuoteButton);
      await _waitForQuoteReview(tester);
      expect(find.text('USD 1.25'), findsNWidgets(2));
      final couponRow = find.byKey(
        const Key('customer-checkout-coupon-applied'),
      );
      expect(couponRow, findsOneWidget);
      final appliedCouponTile = tester.widget<ListTile>(couponRow);
      expect((appliedCouponTile.title as Text).data, contains(couponCode));
      expect(
        (appliedCouponTile.trailing as Text).data,
        _moneyFromMinor(couponDiscountMinor, 'USD'),
      );
      final checkoutScroll = find.descendant(
        of: find.byKey(const Key('customer-checkout-screen')),
        matching: find.byType(Scrollable),
      );
      final validateQuoteButton = find.byKey(
        const Key('customer-checkout-validate-quote'),
      );
      await tester.scrollUntilVisible(
        validateQuoteButton,
        250,
        scrollable: checkoutScroll,
      );
      await tester.tap(validateQuoteButton);
      await _waitFor(
        tester,
        find.byKey(const Key('customer-checkout-quote-validation')),
      );
      final confirmButton = find.byKey(
        const Key('customer-checkout-confirm-disabled'),
      );
      await tester.scrollUntilVisible(
        confirmButton,
        250,
        scrollable: checkoutScroll,
      );
      await tester.tap(confirmButton);
      await _waitFor(
        tester,
        find.byKey(const Key('customer-checkout-confirmed-order')),
      );
      final confirmedHistory = await tester.runAsync(
        () =>
            customerClient.getJson('/api/customer/orders', authenticated: true),
      );
      expect(confirmedHistory, isNotNull);
      final confirmedRows = confirmedHistory!['orders'] as List;
      expect(confirmedRows, hasLength(1));
      final confirmedOrderId =
          (confirmedRows.single as Map<String, dynamic>)['orderId'] as int;
      final confirmedDetail = await tester.runAsync(
        () => customerClient.getJson(
          '/api/customer/orders/$confirmedOrderId',
          authenticated: true,
        ),
      );
      expect(confirmedDetail, isNotNull);
      final confirmedOrder = confirmedDetail!['order'] as Map<String, dynamic>;
      final orderSnapshot = confirmedOrder['snapshot'] as Map<String, dynamic>;
      final quoteSnapshot = orderSnapshot['quote'] as Map<String, dynamic>;
      final trustedCoupon =
          (quoteSnapshot['quote'] as Map<String, dynamic>)['coupon']
              as Map<String, dynamic>;
      expect(trustedCoupon['code'], couponCode);
      expect(
        trustedCoupon['customerDiscountMinor'],
        couponDiscountMinor.toString(),
      );
      final reservation =
          orderSnapshot['couponReservation'] as Map<String, dynamic>;
      expect(reservation['couponUseId'], greaterThan(0));
      expect(
        reservation['promotionVersionId'],
        trustedCoupon['promotionVersionId'],
      );
      expect(reservation['operationReference'], isA<String>());
      expect((reservation['operationReference'] as String).trim(), isNotEmpty);
      expect(reservation['status'], 'reserved');
      final reservedDiscounts = reservation['discountByCurrency'] as Map;
      expect(reservedDiscounts['USD'], couponDiscountMinor.toString());
      await _popMaterialRoute(
        tester,
        find.byKey(const Key('customer-checkout-screen')),
      );
      await _popMaterialRoute(
        tester,
        find.byKey(const Key('customer-cart-checkout')),
      );
      await tester.tap(
        find.byKey(const Key('customer-navigation-order-history')),
      );
      final orderHistoryRefresh = find.byKey(
        const Key('customer-order-history-refresh'),
      );
      await _waitFor(tester, orderHistoryRefresh);
      await _waitForEnabledIconButton(tester, orderHistoryRefresh);
      await tester.tap(orderHistoryRefresh);
      await _waitFor(
        tester,
        find.byKey(const Key('customer-order-history-list')),
      );
      final orderRow = find.byWidgetPredicate(
        (widget) =>
            widget.key is ValueKey<String> &&
            RegExp(r'^customer-order-history-[0-9]+$')
                .hasMatch((widget.key! as ValueKey<String>).value),
      );
      await _waitFor(tester, orderRow.first);
      await tester.ensureVisible(orderRow.first);
      await tester.tap(orderRow.first);
      await _waitFor(tester, find.byKey(const Key('customer-order-detail')));
      final orderDetailList = find.byKey(const Key('customer-order-detail'));
      final orderDetailScroll = find.descendant(
        of: orderDetailList,
        matching: find.byType(Scrollable),
      );
      expect(orderDetailScroll, findsOneWidget);
      final reorderButton = find.byKey(const Key('customer-order-reorder'));
      await tester.scrollUntilVisible(
        reorderButton,
        250,
        scrollable: orderDetailScroll,
      );
      await tester.tap(reorderButton);
      final reorderResult = find.byKey(
        const Key('customer-order-reorder-result'),
      );
      await _waitFor(tester, reorderResult);
      await tester.scrollUntilVisible(
        reorderResult,
        250,
        scrollable: orderDetailScroll,
      );
      final customerOrdersAfterReorder = await tester.runAsync(
        () =>
            customerClient.getJson('/api/customer/orders', authenticated: true),
      );
      expect(customerOrdersAfterReorder, isNotNull);
      expect((customerOrdersAfterReorder!['orders'] as List), hasLength(1));
      final draftCartAfterReorder = await tester.runAsync(
        () => customerClient.getJson('/api/customer/cart', authenticated: true),
      );
      expect(draftCartAfterReorder, isNotNull);
      expect((draftCartAfterReorder!['lines'] as List), hasLength(2));
      expect((draftCartAfterReorder['customLines'] as List), isEmpty);
      final otherCustomerOrders = await tester.runAsync(
        () => otherClient.getJson('/api/customer/orders', authenticated: true),
      );
      expect(otherCustomerOrders, isNotNull);
      expect((otherCustomerOrders!['orders'] as List), isEmpty);
      expect(tester.takeException(), isNull);
    },
    skip: setup == null,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

String _moneyFromMinor(BigInt minor, String currency) {
  if (currency == 'USD') {
    final digits = minor.toString().padLeft(3, '0');
    final splitAt = digits.length - 2;
    return '$currency ${digits.substring(0, splitAt)}.${digits.substring(splitAt)}';
  }
  return '$currency ${minor.toString()}';
}

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 150; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  }
  expect(finder, findsOneWidget);
}

Future<void> _waitForEnabledIconButton(
  WidgetTester tester,
  Finder finder,
) async {
  for (var i = 0; i < 150; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty &&
        tester.widget<IconButton>(finder).onPressed != null) {
      return;
    }
  }
  throw StateError('Button remained disabled: $finder');
}

Future<void> _waitUntilGone(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 150; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  }
  expect(finder, findsNothing);
}

Finder _cartLineFinder() => find.byWidgetPredicate(
  (widget) =>
      widget.key is ValueKey<String> &&
      (widget.key! as ValueKey<String>).value.startsWith('customer-cart-line-'),
);

Finder _customCartLineFinder() => find.byWidgetPredicate(
  (widget) =>
      widget.key is ValueKey<String> &&
      (widget.key! as ValueKey<String>).value.startsWith(
        'customer-cart-custom-line-',
      ),
);

Future<void> _waitForCount(
  WidgetTester tester,
  Finder finder,
  int expectedCount,
) async {
  for (var i = 0; i < 150; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().length == expectedCount) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  }
  expect(finder, findsNWidgets(expectedCount));
}

Future<void> _waitForCheckoutReady(WidgetTester tester) async {
  final checkoutScreen = find.byKey(const Key('customer-checkout-screen'));
  final quoteButton = find.descendant(
    of: checkoutScreen,
    matching: find.byKey(const Key('customer-checkout-request-quote')),
  );
  final retryButton = find.descendant(
    of: checkoutScreen,
    matching: find.byKey(const Key('customer-checkout-retry')),
  );
  for (var i = 0; i < 150; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (quoteButton.evaluate().isNotEmpty) return;
    if (retryButton.evaluate().isNotEmpty) {
      throw StateError(
        'Checkout load failed: '
        '${_visibleCheckoutTextSummary(tester, checkoutScreen)}',
      );
    }
    final scrollable = find.descendant(
      of: checkoutScreen,
      matching: find.byType(Scrollable),
    );
    if (scrollable.evaluate().isNotEmpty) {
      await tester.scrollUntilVisible(
        quoteButton,
        250,
        scrollable: scrollable.first,
      );
      if (quoteButton.evaluate().isNotEmpty) return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  }
  throw StateError(
    'Checkout did not finish loading: '
    '${_visibleCheckoutTextSummary(tester, checkoutScreen)}',
  );
}

Future<void> _waitForQuoteReview(WidgetTester tester) async {
  final checkoutScreen = find.byKey(const Key('customer-checkout-screen'));
  final quoteReview = find.descendant(
    of: checkoutScreen,
    matching: find.byKey(const Key('customer-checkout-quote-review')),
  );
  final quoteError = find.descendant(
    of: checkoutScreen,
    matching: find.byKey(const Key('customer-checkout-error')),
  );
  for (var i = 0; i < 150; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (quoteReview.evaluate().isNotEmpty) return;
    if (quoteError.evaluate().isNotEmpty) {
      final errorText = find.descendant(
        of: quoteError,
        matching: find.byType(Text),
      );
      throw StateError(
        'Quote request failed: '
        '${errorText.evaluate().map((element) => (element.widget as Text).data).join(' | ')}',
      );
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  }
  throw StateError(
    'Quote review did not appear: '
    '${_visibleCheckoutTextSummary(tester, checkoutScreen)}',
  );
}

String _visibleCheckoutTextSummary(WidgetTester tester, Finder screen) => find
    .descendant(of: screen, matching: find.byType(Text))
    .evaluate()
    .map((element) => (element.widget as Text).data)
    .whereType<String>()
    .take(30)
    .join(' | ');

Future<String?> _waitForCustomAddResult(WidgetTester tester) async {
  final customRows = _customCartLineFinder();
  final error = find.byKey(const Key('customer-cart-custom-error'));
  for (var i = 0; i < 150; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (customRows.evaluate().isNotEmpty || error.evaluate().isNotEmpty) {
      if (error.evaluate().isNotEmpty) {
        final message = tester.widget<Text>(error).data;
        return message;
      }
      return null;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  }
  throw StateError(
    'Custom request add completed without a row or error. '
    'Mounted keys: ${_visibleKeySummary(tester)}',
  );
}

String _visibleKeySummary(WidgetTester tester) => tester.allWidgets
    .map((widget) => widget.key)
    .whereType<Key>()
    .map((key) => key.toString())
    .take(40)
    .join(', ');

Future<String> _loadBranchAddress(
  WidgetTester tester,
  ApiClient client,
  int storeId,
  int expectedBranchId,
) async {
  final result = await tester.runAsync(
    () => client.getJson('/api/stores/$storeId/branches', authenticated: true),
  );
  expect(result, isNotNull);
  final rows = result!['branches'] as List;
  expect(rows, hasLength(1));
  final branch = rows.single as Map<String, dynamic>;
  expect(branch['branchId'], expectedBranchId);
  return branch['address'] as String;
}

Future<({String label, String addressText})> _loadCustomerAddress(
  WidgetTester tester,
  ApiClient client,
  int addressId,
) async {
  final result = await tester.runAsync(
    () => client.getJson('/api/customer/addresses', authenticated: true),
  );
  expect(result, isNotNull);
  final rows = result!['addresses'] as List;
  final address = rows.cast<Map<String, dynamic>>().singleWhere(
    (row) => row['addressId'] == addressId,
  );
  return (
    label: address['label'] as String,
    addressText: address['addressText'] as String,
  );
}

Future<void> _popMaterialRoute(WidgetTester tester, Finder screen) async {
  Navigator.of(tester.element(screen)).pop();
  await tester.pumpAndSettle();
}

Future<void> _selectDropdownLabel(
  WidgetTester tester,
  Finder field,
  String label, {
  String? fallbackLabel,
}) async {
  expect(field, findsOneWidget);
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.tap(field);
  await tester.pumpAndSettle();
  final primaryOption = find.text(label);
  final fallbackOption = fallbackLabel == null
      ? null
      : find.text(fallbackLabel);
  final option = primaryOption.evaluate().isNotEmpty
      ? primaryOption.last
      : fallbackOption != null && fallbackOption.evaluate().isNotEmpty
      ? fallbackOption.last
      : null;
  expect(
    primaryOption.evaluate().length + (fallbackOption?.evaluate().length ?? 0),
    greaterThan(0),
    reason: 'Expected the visible dropdown to contain "$label".',
  );
  if (option == null) {
    throw StateError('Dropdown option "$label" is not rendered.');
  }
  await tester.tap(option);
  await tester.pumpAndSettle();
}
