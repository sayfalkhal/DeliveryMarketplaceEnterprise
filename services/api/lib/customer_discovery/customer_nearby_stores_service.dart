import 'dart:math' as math;

import 'package:delivery_marketplace_api/customer_discovery/customer_nearby_store.dart';
import 'package:delivery_marketplace_api/customer_discovery/customer_nearby_stores_repository.dart';

class CustomerNearbyStoresService {
  CustomerNearbyStoresService(this._repository);

  static const _earthMeanRadiusMeters = 6371008.8;

  final CustomerNearbyStoresRepository _repository;

  Future<CustomerNearbyStoresResult> listForAddress({
    required int customerAccountId,
    required int customerAddressId,
  }) async {
    if (customerAccountId <= 0 || customerAddressId <= 0) {
      throw const CustomerNearbyStoresValidationException();
    }
    final destination = await _repository.findOwnedDestination(
      customerAccountId: customerAccountId,
      addressId: customerAddressId,
    );
    if (destination == null) {
      throw const CustomerNearbyAddressNotFoundException();
    }
    final records = await _repository.listVisibleBranchesInRegion(
      destination.deliveryRegionKey,
    );
    final grouped = <int, List<CustomerStoreDiscoveryRecord>>{};
    for (final record in records) {
      grouped.putIfAbsent(record.storeId, () => []).add(record);
    }

    final stores = <CustomerNearbyStore>[];
    for (final entries in grouped.values) {
      final first = entries.first;
      final branches = [
        for (final entry in entries)
          CustomerNearbyBranch(
            branchId: entry.branchId,
            address: entry.address,
            latitude: entry.latitude,
            longitude: entry.longitude,
            deliveryZone: entry.deliveryZone,
            approximateDistanceMeters:
                destination.hasCoordinates &&
                    entry.latitude != null &&
                    entry.longitude != null
                ? _straightLineApproximateMeters(
                    latitudeA: destination.latitude!,
                    longitudeA: destination.longitude!,
                    latitudeB: entry.latitude!,
                    longitudeB: entry.longitude!,
                  )
                : null,
          ),
      ];
      branches.sort((left, right) {
        final leftDistance = left.approximateDistanceMeters;
        final rightDistance = right.approximateDistanceMeters;
        if (leftDistance != null && rightDistance != null) {
          final byDistance = leftDistance.compareTo(rightDistance);
          if (byDistance != 0) return byDistance;
        } else if (leftDistance != null) {
          return -1;
        } else if (rightDistance != null) {
          return 1;
        }
        return left.branchId.compareTo(right.branchId);
      });
      stores.add(
        CustomerNearbyStore(
          storeId: first.storeId,
          nameAr: first.nameAr,
          nameEn: first.nameEn,
          branches: List.unmodifiable(branches),
        ),
      );
    }
    stores.sort((left, right) {
      final leftDistance = left.nearestApproximateDistanceMeters;
      final rightDistance = right.nearestApproximateDistanceMeters;
      if (leftDistance != null && rightDistance != null) {
        final byDistance = leftDistance.compareTo(rightDistance);
        if (byDistance != 0) return byDistance;
      } else if (leftDistance != null) {
        return -1;
      } else if (rightDistance != null) {
        return 1;
      }
      return left.storeId.compareTo(right.storeId);
    });
    return CustomerNearbyStoresResult(stores: List.unmodifiable(stores));
  }

  static int _straightLineApproximateMeters({
    required double latitudeA,
    required double longitudeA,
    required double latitudeB,
    required double longitudeB,
  }) {
    final latA = _radians(latitudeA);
    final latB = _radians(latitudeB);
    final deltaLat = latB - latA;
    final deltaLon = _radians(longitudeB - longitudeA);
    final sinLat = math.sin(deltaLat / 2);
    final sinLon = math.sin(deltaLon / 2);
    final haversine =
        sinLat * sinLat + math.cos(latA) * math.cos(latB) * sinLon * sinLon;
    final bounded = haversine.clamp(0.0, 1.0).toDouble();
    final meters = 2 * _earthMeanRadiusMeters * math.asin(math.sqrt(bounded));
    return meters.round();
  }

  static double _radians(double degrees) => degrees * math.pi / 180;
}
