import 'package:delivery_marketplace_api/customer_discovery/customer_nearby_store.dart';
import 'package:postgres/postgres.dart';

class CustomerNearbyStoresRepository {
  CustomerNearbyStoresRepository(this._connection);

  final Connection _connection;

  Future<CustomerDeliveryDestination?> findOwnedDestination({
    required int customerAccountId,
    required int addressId,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT delivery_region_key, latitude, longitude
        FROM customer_addresses
        WHERE address_id = @addressId
          AND customer_account_id = @customerAccountId
      '''),
      parameters: {
        'addressId': addressId,
        'customerAccountId': customerAccountId,
      },
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return CustomerDeliveryDestination(
      deliveryRegionKey: row[0] as String,
      latitude: (row[1] as num?)?.toDouble(),
      longitude: (row[2] as num?)?.toDouble(),
    );
  }

  Future<List<CustomerStoreDiscoveryRecord>> listVisibleBranchesInRegion(
    String deliveryRegionKey,
  ) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT store.store_id, store.name_ar, store.name_en,
               branch.branch_id, branch.address, branch.latitude,
               branch.longitude, branch.delivery_zone
        FROM stores store
        JOIN store_branches branch ON branch.store_id = store.store_id
        WHERE store.status = 'open' AND store.is_visible
          AND branch.is_visible
          AND branch.delivery_zone = @deliveryRegionKey
        ORDER BY store.store_id, branch.branch_id
      '''),
      parameters: {'deliveryRegionKey': deliveryRegionKey},
    );
    return [
      for (final row in rows)
        CustomerStoreDiscoveryRecord(
          storeId: row[0] as int,
          nameAr: row[1] as String,
          nameEn: row[2] as String,
          branchId: row[3] as int,
          address: row[4] as String,
          latitude: (row[5] as num?)?.toDouble(),
          longitude: (row[6] as num?)?.toDouble(),
          deliveryZone: row[7] as String,
        ),
    ];
  }
}
