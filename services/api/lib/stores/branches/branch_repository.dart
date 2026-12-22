import 'package:postgres/postgres.dart';

import 'store_branch.dart';

abstract interface class BranchRepository {
  Future<bool> storeExists(int storeId);

  Future<List<StoreBranch>> listAdminBranches(int storeId);

  Future<List<StoreBranch>> listPublicBranches(int storeId);

  Future<StoreBranch> createBranch({
    required int storeId,
    required String address,
    required double latitude,
    required double longitude,
    required String phone,
    required String openingHours,
    required String deliveryZone,
    required bool isVisible,
  });

  Future<StoreBranch?> updateBranch({
    required int branchId,
    required String address,
    required double latitude,
    required double longitude,
    required String phone,
    required String openingHours,
    required String deliveryZone,
    required bool isVisible,
  });

  Future<bool> deleteBranch(int branchId);
}

class PostgresBranchRepository implements BranchRepository {
  PostgresBranchRepository(this._connection);

  final Connection _connection;

  @override
  Future<bool> storeExists(int storeId) async {
    final rows = await _connection.execute(
      Sql.named(
        'SELECT EXISTS (SELECT 1 FROM stores WHERE store_id = @storeId)',
      ),
      parameters: {'storeId': storeId},
    );
    return rows.single[0] as bool;
  }

  @override
  Future<List<StoreBranch>> listAdminBranches(int storeId) =>
      _list('b.store_id = @storeId', {'storeId': storeId});

  @override
  Future<List<StoreBranch>> listPublicBranches(int storeId) => _list(
    'b.store_id = @storeId AND b.is_visible = TRUE AND s.is_visible = TRUE',
    {'storeId': storeId},
  );

  Future<List<StoreBranch>> _list(
    String condition,
    Map<String, Object?> parameters,
  ) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT b.branch_id, b.store_id, b.address, b.latitude, b.longitude,
               b.phone, b.opening_hours, b.delivery_zone, b.is_visible
        FROM store_branches b
        INNER JOIN stores s ON s.store_id = b.store_id
        WHERE $condition
        ORDER BY b.branch_id
      '''),
      parameters: parameters,
    );
    return [for (final row in rows) _fromRow(row)];
  }

  @override
  Future<StoreBranch> createBranch({
    required int storeId,
    required String address,
    required double latitude,
    required double longitude,
    required String phone,
    required String openingHours,
    required String deliveryZone,
    required bool isVisible,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        INSERT INTO store_branches
          (store_id, address, latitude, longitude, phone, opening_hours,
           delivery_zone, is_visible)
        VALUES
          (@storeId, @address, @latitude, @longitude, @phone, @openingHours,
           @deliveryZone, @isVisible)
        RETURNING branch_id, store_id, address, latitude, longitude, phone,
                  opening_hours, delivery_zone, is_visible
      '''),
      parameters: {
        'storeId': storeId,
        'address': address,
        'latitude': latitude,
        'longitude': longitude,
        'phone': phone,
        'openingHours': openingHours,
        'deliveryZone': deliveryZone,
        'isVisible': isVisible,
      },
    );
    return _fromRow(rows.single);
  }

  @override
  Future<StoreBranch?> updateBranch({
    required int branchId,
    required String address,
    required double latitude,
    required double longitude,
    required String phone,
    required String openingHours,
    required String deliveryZone,
    required bool isVisible,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        UPDATE store_branches
        SET address = @address, latitude = @latitude, longitude = @longitude,
            phone = @phone, opening_hours = @openingHours,
            delivery_zone = @deliveryZone, is_visible = @isVisible,
            updated_at = now()
        WHERE branch_id = @branchId
        RETURNING branch_id, store_id, address, latitude, longitude, phone,
                  opening_hours, delivery_zone, is_visible
      '''),
      parameters: {
        'branchId': branchId,
        'address': address,
        'latitude': latitude,
        'longitude': longitude,
        'phone': phone,
        'openingHours': openingHours,
        'deliveryZone': deliveryZone,
        'isVisible': isVisible,
      },
    );
    return rows.isEmpty ? null : _fromRow(rows.single);
  }

  @override
  Future<bool> deleteBranch(int branchId) async {
    final rows = await _connection.execute(
      Sql.named(
        'DELETE FROM store_branches WHERE branch_id = @branchId RETURNING branch_id',
      ),
      parameters: {'branchId': branchId},
    );
    return rows.isNotEmpty;
  }

  StoreBranch _fromRow(ResultRow row) => StoreBranch(
    branchId: row[0] as int,
    storeId: row[1] as int,
    address: row[2] as String,
    latitude: (row[3] as num).toDouble(),
    longitude: (row[4] as num).toDouble(),
    phone: row[5] as String,
    openingHours: row[6] as String,
    deliveryZone: row[7] as String,
    isVisible: row[8] as bool,
  );
}
