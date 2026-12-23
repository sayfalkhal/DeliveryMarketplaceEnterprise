import 'dart:math';
import 'dart:typed_data';

import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/storage/object_storage.dart';
import 'package:image/image.dart' as image;
import 'package:postgres/postgres.dart';

import 'product_media.dart';
import 'product_media_config.dart';
import 'product_media_repository.dart';

class ProductMediaService {
  ProductMediaService({
    required ProductMediaRepository repository,
    required ObjectStorageClient objectStorage,
    required String bucket,
    required ProductMediaConfig config,
    required AuthorizationService authorization,
  }) : _repository = repository,
       _objectStorage = objectStorage,
       _bucket = bucket,
       _config = config,
       _authorization = authorization {
    if (bucket.trim().isEmpty) throw ArgumentError('bucket must not be blank.');
  }

  final ProductMediaRepository _repository;
  final ObjectStorageClient _objectStorage;
  final String _bucket;
  final ProductMediaConfig _config;
  final AuthorizationService _authorization;

  int get maxInputBytes => _config.maxInputBytes;
  Set<String> get allowedMimeTypes => _config.allowedMimeTypes;

  Future<List<ProductMediaMetadata>> list({
    required int actorAccountId,
    required int productId,
  }) async {
    await _authorize(actorAccountId, AuthorizationAction.view);
    _validateIds(productId);
    if (!await _repository.productExists(productId)) {
      throw const ProductMediaNotFoundException();
    }
    return (await _repository.list(productId))
        .map((item) => item.metadata)
        .toList();
  }

  Future<ProductMediaMetadata> upload({
    required int actorAccountId,
    required int productId,
    required Uint8List bytes,
    required String contentType,
  }) async {
    await _authorize(actorAccountId, AuthorizationAction.edit);
    _validateIds(productId);
    if (!await _repository.productExists(productId)) {
      throw const ProductMediaNotFoundException();
    }
    final compressed = _compress(bytes, contentType);
    final objectKey = _newObjectKey(productId);
    await _objectStorage.uploadBytes(
      bucket: _bucket,
      key: objectKey,
      bytes: compressed,
      contentType: contentType,
    );
    try {
      final record = await _repository.add(
        productId: productId,
        objectKey: objectKey,
        contentType: contentType,
        sizeBytes: compressed.length,
        requestPrimary: false,
      );
      return record.metadata;
    } catch (_) {
      await _deleteQuietly(objectKey);
      rethrow;
    }
  }

  Future<ProductMediaAsset> read({
    required int actorAccountId,
    required int productId,
    required int mediaId,
  }) async {
    await _authorize(actorAccountId, AuthorizationAction.view);
    _validateIds(productId, mediaId);
    final record = await _repository.find(productId, mediaId);
    if (record == null) throw const ProductMediaNotFoundException();
    return _asset(record);
  }

  Future<ProductMediaAsset> readPublic({
    required int productId,
    required int mediaId,
  }) async {
    _validateIds(productId, mediaId);
    if (!await _repository.productIsVisible(productId)) {
      throw const ProductMediaNotFoundException();
    }
    final record = await _repository.find(productId, mediaId);
    if (record == null) throw const ProductMediaNotFoundException();
    return _asset(record);
  }

  Future<bool> delete({
    required int actorAccountId,
    required int productId,
    required int mediaId,
  }) async {
    await _authorize(actorAccountId, AuthorizationAction.edit);
    _validateIds(productId, mediaId);
    final removed = await _repository.remove(productId, mediaId);
    if (removed == null) return false;
    try {
      await _objectStorage.deleteObject(
        bucket: _bucket,
        key: removed.objectKey,
      );
    } catch (_) {
      try {
        await _repository.restore(removed);
      } catch (_) {
        throw const ProductMediaConsistencyException();
      }
      rethrow;
    }
    return true;
  }

  Future<ProductMediaMetadata?> updateMetadata({
    required int actorAccountId,
    required int productId,
    required int mediaId,
    required int position,
    required bool isPrimary,
  }) async {
    await _authorize(actorAccountId, AuthorizationAction.edit);
    _validateIds(productId, mediaId);
    if (position < 0)
      throw const FormatException('position must not be negative.');
    try {
      return (await _repository.updateMetadata(
        productId: productId,
        mediaId: mediaId,
        position: position,
        isPrimary: isPrimary,
      ))?.metadata;
    } on ServerException catch (error) {
      if (error.code == '23505' || error.code == '23514') {
        throw const ProductMediaConflictException();
      }
      rethrow;
    }
  }

  Future<bool> reorder({
    required int actorAccountId,
    required int productId,
    required List<int> mediaIds,
  }) async {
    await _authorize(actorAccountId, AuthorizationAction.edit);
    _validateIds(productId);
    if (!await _repository.productExists(productId)) {
      throw const ProductMediaNotFoundException();
    }
    if (mediaIds.any((id) => id <= 0) ||
        mediaIds.toSet().length != mediaIds.length) {
      throw const FormatException('mediaIds must be unique positive IDs.');
    }
    return _repository.reorder(productId, mediaIds);
  }

  Future<bool> setPrimary({
    required int actorAccountId,
    required int productId,
    required int mediaId,
  }) async {
    await _authorize(actorAccountId, AuthorizationAction.edit);
    _validateIds(productId, mediaId);
    return await _repository.updateMetadata(
          productId: productId,
          mediaId: mediaId,
          isPrimary: true,
        ) !=
        null;
  }

  Future<bool> productIsVisible(int productId) {
    _validateIds(productId);
    return _repository.productIsVisible(productId);
  }

  Future<ProductMediaAsset> _asset(ProductMediaObjectRecord record) async {
    final bytes = await _objectStorage.getObjectBytes(
      bucket: _bucket,
      key: record.objectKey,
    );
    return ProductMediaAsset(metadata: record.metadata, bytes: bytes);
  }

  Uint8List _compress(Uint8List bytes, String contentType) {
    if (bytes.isEmpty || bytes.length > _config.maxInputBytes) {
      throw const FormatException(
        'Image upload is outside the configured limit.',
      );
    }
    if (!_config.allowedMimeTypes.contains(contentType)) {
      throw const FormatException('Image content type is not allowed.');
    }
    final expectedFormat = switch (contentType) {
      'image/jpeg' => image.ImageFormat.jpg,
      'image/png' => image.ImageFormat.png,
      'image/webp' => image.ImageFormat.webp,
      _ => image.ImageFormat.invalid,
    };
    if (image.findFormatForData(bytes) != expectedFormat) {
      throw const FormatException('Image bytes do not match the content type.');
    }
    final decoded = image.decodeImage(bytes);
    if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
      throw const FormatException('Image could not be decoded.');
    }
    final resized = _resize(decoded);
    final encoded = switch (contentType) {
      'image/jpeg' => image.encodeJpg(resized, quality: _config.jpegQuality),
      'image/png' => image.encodePng(
        resized,
        level: _config.pngCompressionLevel,
      ),
      'image/webp' => image.encodeWebP(
        resized,
        lossless: false,
        quality: _config.webpQuality,
      ),
      _ => throw const FormatException('Image content type is not supported.'),
    };
    if (encoded.isEmpty) throw const FormatException('Image encoding failed.');
    return Uint8List.fromList(encoded);
  }

  image.Image _resize(image.Image source) {
    final maxDimension = _config.maxDimension;
    if (source.width <= maxDimension && source.height <= maxDimension) {
      return source;
    }
    final scale = maxDimension / max(source.width, source.height);
    final width = max(1, (source.width * scale).round());
    final height = max(1, (source.height * scale).round());
    return image.copyResize(source, width: width, height: height);
  }

  Future<void> _authorize(int accountId, AuthorizationAction action) async {
    if (accountId <= 0 ||
        !await _authorization.allowsAction(
          accountId: accountId,
          screenKey: 'admin.catalog.products',
          action: action,
        )) {
      throw const ProductMediaAuthorizationException();
    }
  }

  void _validateIds(int productId, [int? mediaId]) {
    if (productId <= 0 || (mediaId != null && mediaId <= 0)) {
      throw const FormatException('Product and media IDs must be positive.');
    }
  }

  String _newObjectKey(int productId) {
    final random = Random.secure();
    final suffix = List.generate(
      24,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return 'products/$productId/$suffix';
  }

  Future<void> _deleteQuietly(String key) async {
    try {
      await _objectStorage.deleteObject(bucket: _bucket, key: key);
    } catch (_) {
      // Cleanup is best effort when metadata was not committed.
    }
  }
}

class ProductMediaAuthorizationException implements Exception {
  const ProductMediaAuthorizationException();
}

class ProductMediaNotFoundException implements Exception {
  const ProductMediaNotFoundException();
}

class ProductMediaConflictException implements Exception {
  const ProductMediaConflictException();
}

class ProductMediaConsistencyException implements Exception {
  const ProductMediaConsistencyException();
}
