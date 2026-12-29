import 'package:postgres/postgres.dart';

import 'customer_address.dart';

class CustomerAddressRepository {
  CustomerAddressRepository(this._connection);

  final Connection _connection;

  Future<List<String>> listAvailableRegions() async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT DISTINCT branch.delivery_zone
        FROM stores store
        JOIN store_branches branch ON branch.store_id = store.store_id
        WHERE store.status = 'open' AND store.is_visible AND branch.is_visible
        ORDER BY branch.delivery_zone
      '''),
    );
    return List.unmodifiable(rows.map((row) => row[0] as String));
  }

  Future<List<CustomerAddress>> listOwned(int customerAccountId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT address_id, customer_account_id, label, address_text,
               delivery_region_key, latitude, longitude, location_source,
               created_at, updated_at
        FROM customer_addresses
        WHERE customer_account_id = @customerAccountId
        ORDER BY created_at, address_id
      '''),
      parameters: {'customerAccountId': customerAccountId},
    );
    return [for (final row in rows) _fromRow(row)];
  }

  Future<CustomerAddress> createOwned({
    required int customerAccountId,
    required CustomerAddressInput input,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        INSERT INTO customer_addresses (
          customer_account_id, label, address_text, delivery_region_key,
          latitude, longitude, location_source
        ) VALUES (
          @customerAccountId, @label, @addressText, @deliveryRegionKey,
          @latitude, @longitude, @locationSource
        )
        RETURNING address_id, customer_account_id, label, address_text,
                  delivery_region_key, latitude, longitude, location_source,
                  created_at, updated_at
      '''),
      parameters: {
        'customerAccountId': customerAccountId,
        'label': input.label,
        'addressText': input.addressText,
        'deliveryRegionKey': input.deliveryRegionKey,
        'latitude': input.latitude,
        'longitude': input.longitude,
        'locationSource': input.locationSource.name,
      },
    );
    return _fromRow(rows.single);
  }

  Future<CustomerAddress?> updateOwned({
    required int customerAccountId,
    required int addressId,
    required CustomerAddressInput input,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        UPDATE customer_addresses
        SET label = @label, address_text = @addressText,
            delivery_region_key = @deliveryRegionKey,
            latitude = @latitude, longitude = @longitude,
            location_source = @locationSource, updated_at = now()
        WHERE address_id = @addressId
          AND customer_account_id = @customerAccountId
        RETURNING address_id, customer_account_id, label, address_text,
                  delivery_region_key, latitude, longitude, location_source,
                  created_at, updated_at
      '''),
      parameters: {
        'addressId': addressId,
        'customerAccountId': customerAccountId,
        'label': input.label,
        'addressText': input.addressText,
        'deliveryRegionKey': input.deliveryRegionKey,
        'latitude': input.latitude,
        'longitude': input.longitude,
        'locationSource': input.locationSource.name,
      },
    );
    return rows.isEmpty ? null : _fromRow(rows.single);
  }

  Future<bool> deleteOwned({
    required int customerAccountId,
    required int addressId,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        DELETE FROM customer_addresses
        WHERE address_id = @addressId
          AND customer_account_id = @customerAccountId
        RETURNING address_id
      '''),
      parameters: {
        'addressId': addressId,
        'customerAccountId': customerAccountId,
      },
    );
    return rows.isNotEmpty;
  }

  CustomerAddress _fromRow(ResultRow row) => CustomerAddress(
    addressId: row[0] as int,
    customerAccountId: row[1] as int,
    label: row[2] as String,
    addressText: row[3] as String,
    deliveryRegionKey: row[4] as String,
    latitude: (row[5] as num?)?.toDouble(),
    longitude: (row[6] as num?)?.toDouble(),
    locationSource: CustomerAddressLocationSource.values.byName(
      row[7] as String,
    ),
    createdAtUtc: (row[8] as DateTime).toUtc(),
    updatedAtUtc: (row[9] as DateTime).toUtc(),
  );
}
