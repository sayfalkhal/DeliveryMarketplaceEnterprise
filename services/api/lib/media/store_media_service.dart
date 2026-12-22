import 'dart:math';
import 'dart:typed_data';

import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/storage/object_storage.dart';

import 'store_media.dart';
import 'store_media_config.dart';
import 'store_media_repository.dart';

class StoreMediaService {
  StoreMediaService({
    required StoreMediaRepository repository,
    required ObjectStorageClient objectStorage,
    required String bucket,
    required StoreMediaConfig config,
    required AuthorizationService authorization,
  }) : _repository = repository,
       _objectStorage = objectStorage,
       _bucket = bucket,
       _config = config,
       _authorization = authorization {
    if (bucket.trim().isEmpty) throw ArgumentError('bucket must not be blank.');
  }

  final StoreMediaRepository _repository;
  final ObjectStorageClient _objectStorage;
  final String _bucket;
  final StoreMediaConfig _config;
  final AuthorizationService _authorization;

  int get maxBytes => _config.maxBytes;
  Set<String> get allowedMimeTypes => _config.allowedMimeTypes;

  Future<StoreMediaMetadata> upload({
    required int actorAccountId,
    required int storeId,
    required StoreMediaKind kind,
    required Uint8List bytes,
    required String contentType,
  }) async {
    await _authorize(actorAccountId, AuthorizationAction.edit);
    _validateBytes(bytes, contentType);
    if (!await _repository.storeExists(storeId)) {
      throw const StoreMediaNotFoundException();
    }
    final objectKey = _newObjectKey(storeId, kind);
    final next = StoreMediaMetadata(
      storeId: storeId,
      kind: kind,
      objectKey: objectKey,
      contentType: contentType,
      byteSize: bytes.length,
    );
    await _objectStorage.uploadBytes(
      bucket: _bucket,
      key: objectKey,
      bytes: bytes,
      contentType: contentType,
    );

    final StoreMediaMetadata? previous;
    try {
      previous = await _repository.replace(next);
    } catch (_) {
      await _deleteQuietly(objectKey);
      rethrow;
    }
    if (previous != null) {
      try {
        await _objectStorage.deleteObject(
          bucket: _bucket,
          key: previous.objectKey,
        );
      } catch (_) {
        try {
          await _repository.restore(previous);
          await _objectStorage.deleteObject(bucket: _bucket, key: objectKey);
        } catch (_) {
          throw const StoreMediaConsistencyException();
        }
        rethrow;
      }
    }
    return next;
  }

  Future<StoreMediaAsset> get({
    required int actorAccountId,
    required int storeId,
    required StoreMediaKind kind,
  }) async {
    await _authorize(actorAccountId, AuthorizationAction.view);
    return _read(storeId, kind);
  }

  Future<StoreMediaAsset> getPublic({
    required int storeId,
    required StoreMediaKind kind,
  }) async {
    if (!await _repository.storeExists(storeId, visibleOnly: true)) {
      throw const StoreMediaNotFoundException();
    }
    return _read(storeId, kind);
  }

  Future<bool> delete({
    required int actorAccountId,
    required int storeId,
    required StoreMediaKind kind,
  }) async {
    await _authorize(actorAccountId, AuthorizationAction.edit);
    final previous = await _repository.find(storeId, kind);
    if (previous == null) return false;
    if (!await _repository.remove(previous)) return false;
    try {
      await _objectStorage.deleteObject(
        bucket: _bucket,
        key: previous.objectKey,
      );
    } catch (_) {
      try {
        await _repository.restore(previous);
      } catch (_) {
        throw const StoreMediaConsistencyException();
      }
      rethrow;
    }
    return true;
  }

  Future<StoreMediaAsset> _read(int storeId, StoreMediaKind kind) async {
    final metadata = await _repository.find(storeId, kind);
    if (metadata == null) throw const StoreMediaNotFoundException();
    final bytes = await _objectStorage.getObjectBytes(
      bucket: _bucket,
      key: metadata.objectKey,
    );
    return StoreMediaAsset(contentType: metadata.contentType, bytes: bytes);
  }

  Future<void> _authorize(int accountId, AuthorizationAction action) async {
    if (accountId <= 0 ||
        !await _authorization.allowsAction(
          accountId: accountId,
          screenKey: 'admin.stores',
          action: action,
        )) {
      throw const StoreMediaAuthorizationException();
    }
  }

  void _validateBytes(Uint8List bytes, String contentType) {
    if (bytes.isEmpty || bytes.length > _config.maxBytes) {
      throw const FormatException(
        'Image size is outside the configured limit.',
      );
    }
    if (!_config.allowedMimeTypes.contains(contentType) ||
        !_signatureMatches(bytes, contentType)) {
      throw const FormatException(
        'Image content type is not allowed or does not match.',
      );
    }
  }

  bool _signatureMatches(Uint8List bytes, String type) {
    bool at(int index, int value) =>
        index < bytes.length && bytes[index] == value;
    return switch (type) {
      'image/jpeg' =>
        bytes.length >= 3 && at(0, 0xff) && at(1, 0xd8) && at(2, 0xff),
      'image/png' =>
        bytes.length >= 8 &&
            const [
              0x89,
              0x50,
              0x4e,
              0x47,
              0x0d,
              0x0a,
              0x1a,
              0x0a,
            ].indexed.every((entry) => at(entry.$1, entry.$2)),
      'image/webp' =>
        bytes.length >= 12 &&
            String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
            String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP',
      _ => false,
    };
  }

  String _newObjectKey(int storeId, StoreMediaKind kind) {
    final random = Random.secure();
    final suffix = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return 'stores/$storeId/${kind.name}/$suffix';
  }

  Future<void> _deleteQuietly(String key) async {
    try {
      await _objectStorage.deleteObject(bucket: _bucket, key: key);
    } catch (_) {
      // The failed upload path has no database reference to this object.
    }
  }
}

class StoreMediaAuthorizationException implements Exception {
  const StoreMediaAuthorizationException();
}

class StoreMediaNotFoundException implements Exception {
  const StoreMediaNotFoundException();
}

class StoreMediaConsistencyException implements Exception {
  const StoreMediaConsistencyException();
}
