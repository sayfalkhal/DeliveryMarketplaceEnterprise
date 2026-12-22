import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:delivery_marketplace_client/main.dart';
import 'package:delivery_marketplace_client/theme/app_theme.dart';
import 'package:delivery_marketplace_client/theme/design_tokens.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('initial shell renders sign-in and foundation themes', (
    tester,
  ) async {
    await tester.pumpWidget(
      DeliveryMarketplaceApp(
        locale: const Locale('en'),
        tokenStore: _MemorySessionTokenStore(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MaterialApp), findsOneWidget);
    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.byKey(const ValueKey('auth-screen')), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.supportedLocales, contains(const Locale('en')));
    expect(app.localizationsDelegates, contains(AppLocalizations.delegate));
    expect(app.theme, same(AppTheme.lightTheme));
    expect(app.darkTheme, same(AppTheme.darkTheme));
    expect(
      app.theme!.colorScheme.primary,
      DesignTokens.lightColorScheme.primary,
    );
    expect(
      app.darkTheme!.colorScheme.primary,
      DesignTokens.darkColorScheme.primary,
    );
    expect(
      app.theme!.textTheme.bodyLarge!.fontSize,
      DesignTokens.textTheme.bodyLarge!.fontSize,
    );
  });
}

final class _MemorySessionTokenStore implements SessionTokenStore {
  StoredSessionToken? _session;

  @override
  Future<StoredSessionToken?> read() async => _session;

  @override
  Future<void> write(StoredSessionToken session) async => _session = session;

  @override
  Future<void> clear() async => _session = null;
}
