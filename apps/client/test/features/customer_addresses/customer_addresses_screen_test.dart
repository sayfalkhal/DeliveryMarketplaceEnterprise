import 'package:delivery_marketplace_client/features/customer_addresses/customer_addresses_screen.dart';
import 'package:delivery_marketplace_client/features/customer_addresses/customer_addresses_service.dart';
import 'package:delivery_marketplace_client/features/customer_addresses/customer_location_provider.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'manual address remains available after permission denial and device location is explicit',
    (tester) async {
      final service = _MemoryAddressGateway();
      final locationProvider = _FakeLocationProvider(denied: true);
      int? selectedAddressId;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CustomerAddressesScreen(
            service: service,
            locationProvider: locationProvider,
            onAddressSelected: (address) {
              selectedAddressId = address?.addressId;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('customer-address-add')));
      await tester.pumpAndSettle();
      expect(locationProvider.callCount, 0);
      await tester.enterText(
        find.byKey(const Key('customer-address-label')),
        'home',
      );
      await tester.enterText(
        find.byKey(const Key('customer-address-text')),
        'Fixture manual address, Beirut',
      );
      await tester.tap(
        find.byKey(const Key('customer-address-use-device-location')),
      );
      await tester.pumpAndSettle();
      expect(locationProvider.callCount, 1);
      expect(
        find.byKey(const Key('customer-address-location-message')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('customer-address-save')),
        findsOneWidget,
        reason: 'permission denial must leave the manual address form usable',
      );
      await tester.tap(find.byKey(const Key('customer-address-save')));
      await tester.pumpAndSettle();
      expect(service.addresses, isEmpty);
      expect(find.byKey(const Key('customer-address-region')), findsOneWidget);
      await _chooseRegion(tester);
      await tester.tap(find.byKey(const Key('customer-address-save')));
      await tester.pumpAndSettle();
      expect(service.addresses, hasLength(1));
      expect(service.addresses.single.locationSource, 'manual');
      expect(service.addresses.single.latitude, isNull);
      expect(service.addresses.single.longitude, isNull);
      expect(service.addresses.single.deliveryRegionKey, 't051-zone-active');

      locationProvider.denied = false;
      await tester.tap(find.byKey(const Key('customer-address-add')));
      await tester.pumpAndSettle();
      expect(locationProvider.callCount, 1);
      await tester.enterText(
        find.byKey(const Key('customer-address-label')),
        'work',
      );
      await tester.enterText(
        find.byKey(const Key('customer-address-text')),
        'Fixture office address, Beirut',
      );
      await _chooseRegion(tester);
      await tester.tap(
        find.byKey(const Key('customer-address-use-device-location')),
      );
      await tester.pumpAndSettle();
      expect(locationProvider.callCount, 2);
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('customer-address-latitude')),
            )
            .controller
            ?.text,
        '33.8938',
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('customer-address-longitude')),
            )
            .controller
            ?.text,
        '35.5018',
      );
      await tester.tap(find.byKey(const Key('customer-address-save')));
      await tester.pumpAndSettle();
      expect(service.addresses, hasLength(2));
      final deviceAddress = service.addresses.last;
      expect(deviceAddress.locationSource, 'device');
      expect(deviceAddress.latitude, 33.8938);
      expect(deviceAddress.longitude, 35.5018);
      expect(deviceAddress.deliveryRegionKey, 't051-zone-active');

      await tester.tap(
        find.byKey(Key('customer-address-select-${deviceAddress.addressId}')),
      );
      await tester.pumpAndSettle();
      expect(selectedAddressId, deviceAddress.addressId);
      expect(
        find.byKey(Key('customer-address-selected-${deviceAddress.addressId}')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(Key('customer-address-edit-${deviceAddress.addressId}')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('customer-address-text')),
        'Fixture updated office, Beirut',
      );
      await tester.tap(find.byKey(const Key('customer-address-save')));
      await tester.pumpAndSettle();
      expect(
        service.addresses.last.addressText,
        'Fixture updated office, Beirut',
      );

      await tester.tap(
        find.byKey(Key('customer-address-delete-${deviceAddress.addressId}')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          Key('customer-address-delete-confirm-${deviceAddress.addressId}'),
        ),
      );
      await tester.pumpAndSettle();
      expect(service.addresses, hasLength(1));
      expect(service.addresses.single.label, 'home');
      expect(selectedAddressId, isNull);
      expect(
        find.byKey(Key('customer-address-selected-${deviceAddress.addressId}')),
        findsNothing,
      );
    },
  );
}

Future<void> _chooseRegion(WidgetTester tester) async {
  final field = find.byKey(const Key('customer-address-region'));
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.tap(find.text('t051-zone-active').last);
  await tester.pumpAndSettle();
}

final class _MemoryAddressGateway implements CustomerAddressesGateway {
  final List<CustomerAddress> addresses = [];
  var _nextAddressId = 1;

  @override
  Future<List<String>> listDeliveryRegions() async => const [
    't051-zone-active',
  ];

  @override
  Future<List<CustomerAddress>> listOwnAddresses() async =>
      List.unmodifiable(addresses);

  @override
  Future<CustomerAddress> createAddress({
    required String label,
    required String addressText,
    required double? latitude,
    required double? longitude,
    required String locationSource,
    required String deliveryRegionKey,
  }) async {
    final address = _address(
      _nextAddressId++,
      label,
      addressText,
      latitude,
      longitude,
      locationSource,
      deliveryRegionKey,
    );
    addresses.add(address);
    return address;
  }

  @override
  Future<CustomerAddress> updateAddress(
    int addressId, {
    required String label,
    required String addressText,
    required double? latitude,
    required double? longitude,
    required String locationSource,
    required String deliveryRegionKey,
  }) async {
    final index = addresses.indexWhere(
      (address) => address.addressId == addressId,
    );
    if (index < 0) throw StateError('Address not found');
    final address = _address(
      addressId,
      label,
      addressText,
      latitude,
      longitude,
      locationSource,
      deliveryRegionKey,
    );
    addresses[index] = address;
    return address;
  }

  @override
  Future<void> deleteAddress(int addressId) async {
    addresses.removeWhere((address) => address.addressId == addressId);
  }

  CustomerAddress _address(
    int id,
    String label,
    String addressText,
    double? latitude,
    double? longitude,
    String locationSource,
    String deliveryRegionKey,
  ) => CustomerAddress(
    addressId: id,
    label: label,
    addressText: addressText,
    latitude: latitude,
    longitude: longitude,
    locationSource: locationSource,
    deliveryRegionKey: deliveryRegionKey,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );
}

final class _FakeLocationProvider implements CustomerLocationProvider {
  _FakeLocationProvider({required this.denied});

  bool denied;
  int callCount = 0;

  @override
  Future<CustomerDeviceLocation> getCurrentLocation() async {
    callCount++;
    if (denied) {
      throw const CustomerLocationException(
        CustomerLocationFailure.permissionDenied,
      );
    }
    return const CustomerDeviceLocation(latitude: 33.8938, longitude: 35.5018);
  }
}
