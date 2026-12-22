import 'dart:typed_data';

import 'package:delivery_marketplace_client/core/network/api_client.dart';

enum StoreMediaKind { logo, cover }

final class StoreMediaSelection {
  const StoreMediaSelection({
    required this.name,
    required this.bytes,
    required this.mimeType,
  });

  final String name;
  final Uint8List bytes;
  final String mimeType;
}

abstract interface class StoreMediaPicker {
  Future<StoreMediaSelection?> pickImage();
}

final class StoreMediaPickerException implements Exception {
  const StoreMediaPickerException();
}

/// Store-specific logo and cover API calls.
final class StoreMediaService {
  const StoreMediaService(this._apiClient);

  final ApiClient _apiClient;

  Future<Uint8List?> getMedia({
    required int storeId,
    required StoreMediaKind kind,
  }) async {
    _validateStoreId(storeId);
    try {
      return await _apiClient.getBytes(
        _path(storeId, kind),
        authenticated: true,
      );
    } on ApiClientException catch (error) {
      if (error.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<void> uploadMedia({
    required int storeId,
    required StoreMediaKind kind,
    required StoreMediaSelection selection,
  }) async {
    _validateStoreId(storeId);
    if (selection.name.trim().isEmpty ||
        selection.bytes.isEmpty ||
        !const {
          'image/jpeg',
          'image/png',
          'image/webp',
        }.contains(selection.mimeType)) {
      throw const ApiProtocolException();
    }
    final response = await _apiClient.postBytes(
      _path(storeId, kind),
      selection.bytes,
      contentType: selection.mimeType,
      authenticated: true,
    );
    final media = response['media'];
    if (media is! Map<String, dynamic> ||
        media['contentType'] != selection.mimeType ||
        media['sizeBytes'] != selection.bytes.length) {
      throw const ApiProtocolException();
    }
  }

  Future<void> deleteMedia({
    required int storeId,
    required StoreMediaKind kind,
  }) async {
    _validateStoreId(storeId);
    await _apiClient.deleteJson(_path(storeId, kind), authenticated: true);
  }

  static String _path(int storeId, StoreMediaKind kind) =>
      '/api/admin/stores/$storeId/media/${kind.name}';

  static void _validateStoreId(int storeId) {
    if (storeId <= 0) throw const ApiProtocolException();
  }
}
