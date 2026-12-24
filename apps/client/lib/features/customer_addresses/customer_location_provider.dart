import 'package:geolocator/geolocator.dart';

enum CustomerLocationFailure {
  permissionDenied,
  permissionDeniedForever,
  serviceDisabled,
  unavailable,
}

final class CustomerLocationException implements Exception {
  const CustomerLocationException(this.failure);

  final CustomerLocationFailure failure;
}

final class CustomerDeviceLocation {
  const CustomerDeviceLocation({
    required this.latitude,
    required this.longitude,
  });

  final double latitude;
  final double longitude;
}

abstract interface class CustomerLocationProvider {
  Future<CustomerDeviceLocation> getCurrentLocation();
}

/// Obtains one location only when the customer explicitly asks for it.
/// No background updates or third-party maps/geocoding services are used.
final class GeolocatorCustomerLocationProvider
    implements CustomerLocationProvider {
  const GeolocatorCustomerLocationProvider();

  @override
  Future<CustomerDeviceLocation> getCurrentLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const CustomerLocationException(
          CustomerLocationFailure.serviceDisabled,
        );
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied) {
        throw const CustomerLocationException(
          CustomerLocationFailure.permissionDenied,
        );
      }
      if (permission == LocationPermission.deniedForever) {
        throw const CustomerLocationException(
          CustomerLocationFailure.permissionDeniedForever,
        );
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      if (!position.latitude.isFinite ||
          !position.longitude.isFinite ||
          position.latitude < -90 ||
          position.latitude > 90 ||
          position.longitude < -180 ||
          position.longitude > 180) {
        throw const CustomerLocationException(
          CustomerLocationFailure.unavailable,
        );
      }
      return CustomerDeviceLocation(
        latitude: position.latitude,
        longitude: position.longitude,
      );
    } on CustomerLocationException {
      rethrow;
    } catch (_) {
      throw const CustomerLocationException(
        CustomerLocationFailure.unavailable,
      );
    }
  }
}
