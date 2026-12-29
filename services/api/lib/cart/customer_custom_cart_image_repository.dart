import 'package:postgres/postgres.dart';

class CustomerCustomCartImageRecord {
  const CustomerCustomCartImageRecord({
    required this.imageId,
    required this.customerAccountId,
    required this.objectKey,
    required this.contentType,
    required this.byteSize,
  });

  final String imageId;
  final int customerAccountId;
  final String objectKey;
  final String contentType;
  final int byteSize;
}

class CustomerCustomCartImageRepository {
  CustomerCustomCartImageRepository(this._connection);

  final Connection _connection;

  Future<void> create(CustomerCustomCartImageRecord image) async {
    await _connection.execute(
      Sql.named('''
        INSERT INTO customer_cart_custom_item_images
          (image_id, customer_account_id, object_key, content_type, byte_size)
        VALUES (@imageId, @customerAccountId, @objectKey, @contentType, @byteSize)
      '''),
      parameters: {
        'imageId': image.imageId,
        'customerAccountId': image.customerAccountId,
        'objectKey': image.objectKey,
        'contentType': image.contentType,
        'byteSize': image.byteSize,
      },
    );
  }

  Future<CustomerCustomCartImageRecord?> findOwned({
    required int customerAccountId,
    required String imageId,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT image_id, customer_account_id, object_key, content_type, byte_size
        FROM customer_cart_custom_item_images
        WHERE customer_account_id=@customerAccountId AND image_id=@imageId
      '''),
      parameters: {'customerAccountId': customerAccountId, 'imageId': imageId},
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return CustomerCustomCartImageRecord(
      imageId: row[0] as String,
      customerAccountId: row[1] as int,
      objectKey: row[2] as String,
      contentType: row[3] as String,
      byteSize: row[4] as int,
    );
  }
}
