// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:delivery_marketplace_client/main.dart';
import 'package:delivery_marketplace_client/theme/app_theme.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';

void main() {
  testWidgets('switching English to Arabic updates text and direction', (
    tester,
  ) async {
    await tester.pumpWidget(
      DeliveryMarketplaceApp(
        locale: const Locale('en'),
        tokenStore: _MemoryTokenStore(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sign in'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text('Sign in'))),
      TextDirection.ltr,
    );
    _expectLocalizationWiring(tester, 'Sign in', 'Delivery Marketplace');

    await tester.pumpWidget(
      DeliveryMarketplaceApp(
        locale: const Locale('ar'),
        tokenStore: _MemoryTokenStore(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('تسجيل الدخول'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text('تسجيل الدخول'))),
      TextDirection.rtl,
    );
    _expectLocalizationWiring(tester, 'تسجيل الدخول', 'سوق التوصيل');
  });
}

void _expectLocalizationWiring(
  WidgetTester tester,
  String screenTitle,
  String localizedTitle,
) {
  final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
  expect(app.supportedLocales, contains(const Locale('en')));
  expect(app.supportedLocales, contains(const Locale('ar')));
  expect(app.localizationsDelegates, contains(AppLocalizations.delegate));
  expect(app.onGenerateTitle, isNotNull);
  expect(
    app.onGenerateTitle!(tester.element(find.text(screenTitle))),
    localizedTitle,
  );
  expect(app.theme, same(AppTheme.lightTheme));
  expect(app.darkTheme, same(AppTheme.darkTheme));
}

final class _MemoryTokenStore implements SessionTokenStore {
  @override
  Future<StoredSessionToken?> read() async => null;

  @override
  Future<void> write(StoredSessionToken session) async {}

  @override
  Future<void> clear() async {}
}
