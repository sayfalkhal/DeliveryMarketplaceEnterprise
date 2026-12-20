// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delivery_marketplace_client/main.dart';

void main() {
  testWidgets('renders the empty Flutter application shell', (tester) async {
    await tester.pumpWidget(const DeliveryMarketplaceApp());

    expect(find.byType(MaterialApp), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
