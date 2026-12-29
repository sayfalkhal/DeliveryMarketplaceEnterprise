import 'package:delivery_marketplace_client/features/customer_addresses/customer_addresses_service.dart';
import 'package:delivery_marketplace_client/features/customer_nearby/customer_nearby_screen.dart';
import 'package:delivery_marketplace_client/features/customer_nearby/customer_nearby_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'customer switches addresses, chooses a branch, and sees no fabricated distance without coordinates',
    (tester) async {
      final service = _FakeNearbyGateway();
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CustomerNearbyScreen(service: service),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('customer-nearby-address-required')),
        findsOneWidget,
      );
      expect(service.requestedAddressIds, isEmpty);

      await _selectAddress(tester, 'home · Fixture manual address');
      await tester.pumpAndSettle();
      expect(service.requestedAddressIds, [11]);
      expect(
        find.byKey(const Key('customer-nearby-branch-101')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('customer-nearby-distance-101')),
        findsNothing,
        reason:
            'manual address without coordinates must not show fake distance',
      );
      expect(
        find.byKey(const Key('customer-nearby-closest-branch-101')),
        findsNothing,
        reason: 'no branch is highlighted without available distances',
      );

      await tester.tap(
        find.byKey(const Key('customer-nearby-branch-select-101')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Branch selected'), findsOneWidget);

      await _selectAddress(tester, 'work · Fixture device address');
      await tester.pumpAndSettle();
      expect(service.requestedAddressIds, [11, 22]);
      expect(
        find.byKey(const Key('customer-nearby-branch-202')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('customer-nearby-branch-101')), findsNothing);
      expect(
        find.byKey(const Key('customer-nearby-distance-202')),
        findsOneWidget,
      );
      expect(
        find.textContaining('Approximate straight-line distance'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('customer-nearby-closest-branch-202')),
        findsOneWidget,
      );
      expect(
        find.textContaining('Closest by approximate straight-line distance'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('customer-nearby-branch-select-202')),
        findsOneWidget,
      );
    },
  );
}

Future<void> _selectAddress(WidgetTester tester, String label) async {
  await tester.tap(find.byKey(const Key('customer-nearby-address')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

final class _FakeNearbyGateway implements CustomerNearbyGateway {
  final List<int> requestedAddressIds = [];

  @override
  Future<List<CustomerAddress>> listOwnAddresses() async => [
    _address(
      id: 11,
      label: 'home',
      text: 'Fixture manual address',
      latitude: null,
      longitude: null,
    ),
    _address(
      id: 22,
      label: 'work',
      text: 'Fixture device address',
      latitude: 33.8938,
      longitude: 35.5018,
    ),
  ];

  @override
  Future<List<CustomerNearbyStore>> listNearbyStores(
    int customerAddressId,
  ) async {
    requestedAddressIds.add(customerAddressId);
    return switch (customerAddressId) {
      11 => const [
        CustomerNearbyStore(
          storeId: 1,
          nameAr: 'متجر تجريبي',
          nameEn: 'Fixture store',
          branches: [
            CustomerNearbyBranch(
              branchId: 101,
              address: 'Fixture manual-zone branch',
              latitude: 33.89,
              longitude: 35.50,
              deliveryZone: 'fixture-manual-zone',
              approximateDistanceMeters: 123,
            ),
          ],
        ),
      ],
      22 => const [
        CustomerNearbyStore(
          storeId: 2,
          nameAr: 'متجر آخر',
          nameEn: 'Other fixture store',
          branches: [
            CustomerNearbyBranch(
              branchId: 202,
              address: 'Fixture device-zone branch',
              latitude: 34.0,
              longitude: 36.0,
              deliveryZone: 'fixture-device-zone',
              approximateDistanceMeters: 50000,
            ),
          ],
        ),
      ],
      _ => throw StateError('Unexpected address id $customerAddressId'),
    };
  }

  CustomerAddress _address({
    required int id,
    required String label,
    required String text,
    required double? latitude,
    required double? longitude,
  }) => CustomerAddress(
    addressId: id,
    label: label,
    addressText: text,
    latitude: latitude,
    longitude: longitude,
    locationSource: latitude == null ? 'manual' : 'device',
    deliveryRegionKey: id == 11 ? 'fixture-manual-zone' : 'fixture-device-zone',
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );
}
