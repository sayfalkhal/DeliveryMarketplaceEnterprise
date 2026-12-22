import 'package:postgres/postgres.dart';

import 'store_media.dart';

class StoreMediaRepository {
  StoreMediaRepository(this._connection);

  final Connection _connection;

  Future<bool> storeExists(int storeId, {bool visibleOnly = false}) async {
    final visibility = visibleOnly ? ' AND is_visible = TRUE' : '';
    final rows = await _connection.execute(
      Sql.named(
        'SELECT EXISTS (SELECT 1 FROM stores WHERE store_id=@storeId$visibility)',
      ),
      parameters: {'storeId': storeId},
    );
    return rows.single[0] as bool;
  }

  Future<StoreMediaMetadata?> find(int storeId, StoreMediaKind kind) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT store_id, media_kind, object_key, content_type, byte_size
        FROM store_media
        WHERE store_id = @storeId AND media_kind = @kind
      '''),
      parameters: {'storeId': storeId, 'kind': kind.name},
    );
    return rows.isEmpty ? null : _fromRow(rows.single);
  }

  Future<StoreMediaMetadata?> replace(StoreMediaMetadata next) async {
    return _connection.runTx((transaction) async {
      final oldRows = await transaction.execute(
        Sql.named('''
          SELECT store_id, media_kind, object_key, content_type, byte_size
          FROM store_media WHERE store_id=@storeId AND media_kind=@kind
          FOR UPDATE
        '''),
        parameters: {'storeId': next.storeId, 'kind': next.kind.name},
      );
      await transaction.execute(
        Sql.named('''
          INSERT INTO store_media (store_id, media_kind, object_key, content_type, byte_size)
          VALUES (@storeId, @kind, @objectKey, @contentType, @byteSize)
          ON CONFLICT (store_id, media_kind) DO UPDATE SET
            object_key=EXCLUDED.object_key,
            content_type=EXCLUDED.content_type,
            byte_size=EXCLUDED.byte_size,
            updated_at=now()
        '''),
        parameters: {
          'storeId': next.storeId,
          'kind': next.kind.name,
          'objectKey': next.objectKey,
          'contentType': next.contentType,
          'byteSize': next.byteSize,
        },
      );
      return oldRows.isEmpty ? null : _fromRow(oldRows.single);
    });
  }

  Future<void> restore(StoreMediaMetadata old) async {
    await _connection.execute(
      Sql.named('''
        INSERT INTO store_media (store_id, media_kind, object_key, content_type, byte_size)
        VALUES (@storeId, @kind, @objectKey, @contentType, @byteSize)
        ON CONFLICT (store_id, media_kind) DO UPDATE SET
          object_key=EXCLUDED.object_key,
          content_type=EXCLUDED.content_type,
          byte_size=EXCLUDED.byte_size,
          updated_at=now()
      '''),
      parameters: {
        'storeId': old.storeId,
        'kind': old.kind.name,
        'objectKey': old.objectKey,
        'contentType': old.contentType,
        'byteSize': old.byteSize,
      },
    );
  }

  Future<bool> remove(StoreMediaMetadata metadata) async {
    final rows = await _connection.execute(
      Sql.named('''
        DELETE FROM store_media
        WHERE store_id=@storeId AND media_kind=@kind AND object_key=@objectKey
        RETURNING store_id
      '''),
      parameters: {
        'storeId': metadata.storeId,
        'kind': metadata.kind.name,
        'objectKey': metadata.objectKey,
      },
    );
    return rows.isNotEmpty;
  }

  StoreMediaMetadata _fromRow(ResultRow row) => StoreMediaMetadata(
    storeId: row[0] as int,
    kind: StoreMediaKind.values.byName(row[1] as String),
    objectKey: row[2] as String,
    contentType: row[3] as String,
    byteSize: row[4] as int,
  );
}
