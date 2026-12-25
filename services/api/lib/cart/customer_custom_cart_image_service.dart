import 'dart:math';
import 'dart:typed_data';

import 'package:delivery_marketplace_api/catalog/product_media/product_media_config.dart';
import 'package:delivery_marketplace_api/storage/object_storage.dart';
import 'package:image/image.dart' as image;

import 'customer_cart.dart';
import 'customer_custom_cart_image_repository.dart';

class CustomerCustomCartImage {
  const CustomerCustomCartImage({required this.imageId});

  final String imageId;
}

class CustomerCustomCartImageAsset {
  const CustomerCustomCartImageAsset({
    required this.contentType,
    required this.bytes,
  });

  final String contentType;
  final Uint8List bytes;
}

class CustomerCustomCartImageService {
  CustomerCustomCartImageService({
    required CustomerCustomCartImageRepository repository,
    required ObjectStorageClient objectStorage,
    required String bucket,
    required ProductMediaConfig config,
  }) : _repository = repository,
       _objectStorage = objectStorage,
       _bucket = bucket,
       _config = config {
    if (bucket.trim().isEmpty) throw ArgumentError('bucket must not be blank.');
  }

  final CustomerCustomCartImageRepository _repository;
  final ObjectStorageClient _objectStorage;
  final String _bucket;
  final ProductMediaConfig _config;

  int get maxInputBytes => _config.maxInputBytes;
  Set<String> get allowedMimeTypes => _config.allowedMimeTypes;

  Future<CustomerCustomCartImage> upload({
    required int customerAccountId,
    required Uint8List bytes,
    required String contentType,
  }) async {
    _validateOwner(customerAccountId);
    final normalized = _normalizeImage(bytes, contentType);
    final imageId = _newImageId();
    final objectKey =
        'customer-cart/custom-item-images/$customerAccountId/$imageId';
    await _objectStorage.uploadBytes(
      bucket: _bucket,
      key: objectKey,
      bytes: normalized,
      contentType: contentType,
    );
    try {
      await _repository.create(
        CustomerCustomCartImageRecord(
          imageId: imageId,
          customerAccountId: customerAccountId,
          objectKey: objectKey,
          contentType: contentType,
          byteSize: normalized.length,
        ),
      );
    } catch (_) {
      try {
        await _objectStorage.deleteObject(bucket: _bucket, key: objectKey);
      } catch (_) {
        throw const CustomerCustomCartImageConsistencyException();
      }
      rethrow;
    }
    return CustomerCustomCartImage(imageId: imageId);
  }

  Future<CustomerCustomCartImageAsset> get({
    required int customerAccountId,
    required String imageId,
  }) async {
    _validateOwner(customerAccountId);
    if (!_validImageId(imageId)) {
      throw const CustomerCustomCartImageNotFoundException();
    }
    final record = await _repository.findOwned(
      customerAccountId: customerAccountId,
      imageId: imageId,
    );
    if (record == null) throw const CustomerCustomCartImageNotFoundException();
    final bytes = await _objectStorage.getObjectBytes(
      bucket: _bucket,
      key: record.objectKey,
    );
    return CustomerCustomCartImageAsset(
      contentType: record.contentType,
      bytes: bytes,
    );
  }

  Uint8List _normalizeImage(Uint8List bytes, String contentType) {
    if (bytes.isEmpty || bytes.length > _config.maxInputBytes) {
      throw const CustomerCartValidationException();
    }
    if (!_config.allowedMimeTypes.contains(contentType)) {
      throw const CustomerCartValidationException();
    }
    final expectedFormat = switch (contentType) {
      'image/jpeg' => image.ImageFormat.jpg,
      'image/png' => image.ImageFormat.png,
      'image/webp' => image.ImageFormat.webp,
      _ => image.ImageFormat.invalid,
    };
    if (image.findFormatForData(bytes) != expectedFormat) {
      throw const CustomerCartValidationException();
    }
    final image.Image? decoded;
    try {
      decoded = image.decodeImage(bytes);
    } catch (_) {
      throw const CustomerCartValidationException();
    }
    if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
      throw const CustomerCartValidationException();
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
      _ => throw const CustomerCartValidationException(),
    };
    if (encoded.isEmpty) throw const CustomerCartValidationException();
    return Uint8List.fromList(encoded);
  }

  image.Image _resize(image.Image source) {
    if (source.width <= _config.maxDimension &&
        source.height <= _config.maxDimension) {
      return source;
    }
    final scale = _config.maxDimension / max(source.width, source.height);
    return image.copyResize(
      source,
      width: max(1, (source.width * scale).round()),
      height: max(1, (source.height * scale).round()),
    );
  }

  String _newImageId() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  bool _validImageId(String value) => RegExp(r'^[0-9a-f]{32}$').hasMatch(value);

  void _validateOwner(int customerAccountId) {
    if (customerAccountId <= 0) {
      throw const CustomerCartValidationException();
    }
  }
}
