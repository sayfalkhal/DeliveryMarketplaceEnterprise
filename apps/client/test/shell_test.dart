// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delivery_marketplace_client/main.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';

void main() {
  testWidgets('renders the sign-in application shell', (tester) async {
    await tester.pumpWidget(
      DeliveryMarketplaceApp(tokenStore: _MemoryTokenStore()),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MaterialApp), findsOneWidget);
    expect(find.byKey(const Key('auth-screen')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

final class _MemoryTokenStore implements SessionTokenStore {
  @override
  Future<StoredSessionToken?> read() async => null;

  @override
  Future<void> write(StoredSessionToken session) async {}

  @override
  Future<void> clear() async {}
}
