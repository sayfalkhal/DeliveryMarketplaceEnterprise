import 'dart:math' as math;

import 'package:postgres/postgres.dart';

import 'product_media.dart';

class ProductMediaRepository {
  ProductMediaRepository(this._connection);

  final Connection _connection;

  Future<bool> productExists(int productId) async {
    final rows = await _connection.execute(
      Sql.named(
        'SELECT EXISTS (SELECT 1 FROM catalog_products WHERE product_id=@productId)',
      ),
      parameters: {'productId': productId},
    );
    return rows.single[0] as bool;
  }

  Future<bool> productIsVisible(int productId) async {
    final rows = await _connection.execute(
      Sql.named(
        'SELECT is_visible FROM catalog_products WHERE product_id=@productId',
      ),
      parameters: {'productId': productId},
    );
    return rows.isNotEmpty && rows.single[0] as bool;
  }

  Future<List<ProductMediaObjectRecord>> list(int productId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT media_id, product_id, object_key, position, is_primary,
               content_type, byte_size
        FROM catalog_product_media WHERE product_id=@productId
        ORDER BY position, media_id
      '''),
      parameters: {'productId': productId},
    );
    return [for (final row in rows) _fromRow(row)];
  }

  Future<ProductMediaObjectRecord?> find(int productId, int mediaId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT media_id, product_id, object_key, position, is_primary,
               content_type, byte_size
        FROM catalog_product_media
        WHERE product_id=@productId AND media_id=@mediaId
      '''),
      parameters: {'productId': productId, 'mediaId': mediaId},
    );
    return rows.isEmpty ? null : _fromRow(rows.single);
  }

  Future<ProductMediaObjectRecord> add({
    required int productId,
    required String objectKey,
    required String contentType,
    required int sizeBytes,
    required bool requestPrimary,
  }) async => _connection.runTx((transaction) async {
    final productRows = await transaction.execute(
      Sql.named(
        'SELECT product_id FROM catalog_products WHERE product_id=@productId FOR UPDATE',
      ),
      parameters: {'productId': productId},
    );
    if (productRows.isEmpty) throw const ProductMediaNotFoundException();
    final countRows = await transaction.execute(
      Sql.named('''
        SELECT COALESCE(MAX(position), -1) + 1,
               COALESCE(BOOL_OR(is_primary), FALSE)
        FROM catalog_product_media WHERE product_id=@productId
      '''),
      parameters: {'productId': productId},
    );
    final position = countRows.single[0] as int;
    final hadPrimary = countRows.single[1] as bool;
    final makePrimary = requestPrimary || !hadPrimary;
    if (makePrimary) {
      await transaction.execute(
        Sql.named('''
          UPDATE catalog_product_media SET is_primary=FALSE
          WHERE product_id=@productId
        '''),
        parameters: {'productId': productId},
      );
    }
    final rows = await transaction.execute(
      Sql.named('''
        INSERT INTO catalog_product_media
          (product_id, object_key, content_type, byte_size, position, is_primary)
        VALUES (@productId, @objectKey, @contentType, @sizeBytes, @position, @isPrimary)
        RETURNING media_id, product_id, object_key, position, is_primary,
                  content_type, byte_size
      '''),
      parameters: {
        'productId': productId,
        'objectKey': objectKey,
        'contentType': contentType,
        'sizeBytes': sizeBytes,
        'position': position,
        'isPrimary': makePrimary,
      },
    );
    return _fromRow(rows.single);
  });

  Future<ProductMediaObjectRecord?> updateMetadata({
    required int productId,
    required int mediaId,
    int? position,
    bool? isPrimary,
  }) async => _connection.runTx((transaction) async {
    final currentRows = await transaction.execute(
      Sql.named('''
        SELECT media_id, product_id, object_key, position, is_primary,
               content_type, byte_size
        FROM catalog_product_media
        WHERE product_id=@productId AND media_id=@mediaId FOR UPDATE
      '''),
      parameters: {'productId': productId, 'mediaId': mediaId},
    );
    if (currentRows.isEmpty) return null;
    final current = _fromRow(currentRows.single);
    if (position != null && position != current.metadata.position) {
      final ordered = await transaction.execute(
        Sql.named('''
          SELECT media_id FROM catalog_product_media
          WHERE product_id=@productId ORDER BY position, media_id
        '''),
        parameters: {'productId': productId},
      );
      if (position < 0 || position > ordered.length) {
        throw const FormatException(
          'position is outside the product media order.',
        );
      }
      final targetPosition = math.min(position, ordered.length - 1);
      final mediaIds = ordered.map((row) => row[0] as int).toList()
        ..remove(mediaId)
        ..insert(targetPosition, mediaId);
      await transaction.execute(
        Sql.named('''
          UPDATE catalog_product_media SET position=position+@offset
          WHERE product_id=@productId
        '''),
        parameters: {'productId': productId, 'offset': ordered.length + 1},
      );
      for (var index = 0; index < mediaIds.length; index++) {
        await transaction.execute(
          Sql.named('''
            UPDATE catalog_product_media SET position=@position
            WHERE product_id=@productId AND media_id=@mediaId
          '''),
          parameters: {
            'productId': productId,
            'mediaId': mediaIds[index],
            'position': index,
          },
        );
      }
    }
    var nextPrimary = isPrimary;
    if (isPrimary == true) {
      await transaction.execute(
        Sql.named('''
          UPDATE catalog_product_media SET is_primary=FALSE
          WHERE product_id=@productId AND media_id<>@mediaId
        '''),
        parameters: {'productId': productId, 'mediaId': mediaId},
      );
    } else if (isPrimary == false && current.metadata.isPrimary) {
      final others = await transaction.execute(
        Sql.named('''
          SELECT media_id FROM catalog_product_media
          WHERE product_id=@productId AND media_id<>@mediaId
          ORDER BY position, media_id LIMIT 1
        '''),
        parameters: {'productId': productId, 'mediaId': mediaId},
      );
      if (others.isEmpty) {
        nextPrimary = true;
      } else {
        await transaction.execute(
          Sql.named('''
            UPDATE catalog_product_media SET is_primary=TRUE, updated_at=now()
            WHERE media_id=@mediaId
          '''),
          parameters: {'mediaId': others.single[0]},
        );
      }
    }
    final updatedRows = await transaction.execute(
      Sql.named('''
        UPDATE catalog_product_media
        SET is_primary=COALESCE(@isPrimary, is_primary), updated_at=now()
        WHERE product_id=@productId AND media_id=@mediaId
        RETURNING media_id, product_id, object_key, position, is_primary,
                  content_type, byte_size
      '''),
      parameters: {
        'productId': productId,
        'mediaId': mediaId,
        'isPrimary': nextPrimary,
      },
    );
    return _fromRow(updatedRows.single);
  });

  Future<bool> reorder(int productId, List<int> mediaIds) async =>
      _connection.runTx((transaction) async {
        final rows = await transaction.execute(
          Sql.named('''
            SELECT media_id FROM catalog_product_media
            WHERE product_id=@productId ORDER BY position, media_id FOR UPDATE
          '''),
          parameters: {'productId': productId},
        );
        final currentIds = rows.map((row) => row[0] as int).toSet();
        if (mediaIds.length != currentIds.length ||
            mediaIds.toSet().length != mediaIds.length ||
            !mediaIds.toSet().containsAll(currentIds)) {
          return false;
        }
        for (var index = 0; index < mediaIds.length; index++) {
          await transaction.execute(
            Sql.named('''
              UPDATE catalog_product_media SET position=@position, updated_at=now()
              WHERE product_id=@productId AND media_id=@mediaId
            '''),
            parameters: {
              'productId': productId,
              'mediaId': mediaIds[index],
              'position': index,
            },
          );
        }
        return true;
      });

  Future<ProductMediaObjectRecord?> remove(int productId, int mediaId) async =>
      _connection.runTx((transaction) async {
        final rows = await transaction.execute(
          Sql.named('''
            DELETE FROM catalog_product_media
            WHERE product_id=@productId AND media_id=@mediaId
            RETURNING media_id, product_id, object_key, position, is_primary,
                      content_type, byte_size
          '''),
          parameters: {'productId': productId, 'mediaId': mediaId},
        );
        if (rows.isEmpty) return null;
        final removed = _fromRow(rows.single);
        if (removed.metadata.isPrimary) {
          await transaction.execute(
            Sql.named('''
              UPDATE catalog_product_media SET is_primary=TRUE, updated_at=now()
              WHERE media_id=(
                SELECT media_id FROM catalog_product_media
                WHERE product_id=@productId ORDER BY position, media_id LIMIT 1
              )
            '''),
            parameters: {'productId': productId},
          );
        }
        final remaining = await transaction.execute(
          Sql.named('''
            SELECT media_id FROM catalog_product_media
            WHERE product_id=@productId ORDER BY position, media_id
          '''),
          parameters: {'productId': productId},
        );
        for (var index = 0; index < remaining.length; index++) {
          await transaction.execute(
            Sql.named('''
              UPDATE catalog_product_media SET position=@position, updated_at=now()
              WHERE media_id=@mediaId
            '''),
            parameters: {
              'position': index,
              'mediaId': remaining[index][0] as int,
            },
          );
        }
        return removed;
      });

  Future<void> restore(ProductMediaObjectRecord record) async {
    await _connection.runTx((transaction) async {
      if (record.metadata.isPrimary) {
        await transaction.execute(
          Sql.named(
            'UPDATE catalog_product_media SET is_primary=FALSE WHERE product_id=@productId',
          ),
          parameters: {'productId': record.metadata.productId},
        );
      }
      await transaction.execute(
        Sql.named('''
          UPDATE catalog_product_media SET position=position+1
          WHERE product_id=@productId AND position>=@position
        '''),
        parameters: {
          'productId': record.metadata.productId,
          'position': record.metadata.position,
        },
      );
      await transaction.execute(
        Sql.named('''
          INSERT INTO catalog_product_media
            (media_id, product_id, object_key, content_type, byte_size, position, is_primary)
          VALUES (@mediaId, @productId, @objectKey, @contentType, @sizeBytes, @position, @isPrimary)
          ON CONFLICT (media_id) DO UPDATE SET
            object_key=EXCLUDED.object_key, content_type=EXCLUDED.content_type,
            byte_size=EXCLUDED.byte_size, position=EXCLUDED.position,
            is_primary=EXCLUDED.is_primary
        '''),
        parameters: {
          'mediaId': record.metadata.mediaId,
          'productId': record.metadata.productId,
          'objectKey': record.objectKey,
          'contentType': record.metadata.contentType,
          'sizeBytes': record.metadata.sizeBytes,
          'position': record.metadata.position,
          'isPrimary': record.metadata.isPrimary,
        },
      );
    });
  }

  ProductMediaObjectRecord _fromRow(ResultRow row) => ProductMediaObjectRecord(
    metadata: ProductMediaMetadata(
      mediaId: row[0] as int,
      productId: row[1] as int,
      position: row[3] as int,
      isPrimary: row[4] as bool,
      contentType: row[5] as String,
      sizeBytes: row[6] as int,
    ),
    objectKey: row[2] as String,
  );
}

class ProductMediaNotFoundException implements Exception {
  const ProductMediaNotFoundException();
}
