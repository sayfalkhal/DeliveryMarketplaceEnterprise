import 'dart:typed_data';

import 'package:delivery_marketplace_client/core/network/api_client.dart';

final class ProductMedia {
  const ProductMedia({
    required this.mediaId,
    required this.productId,
    required this.position,
    required this.isPrimary,
    required this.contentType,
    required this.sizeBytes,
  });

  final int mediaId;
  final int productId;
  final int position;
  final bool isPrimary;
  final String contentType;
  final int sizeBytes;

  factory ProductMedia.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['mediaId'] is! int ||
        value['productId'] is! int ||
        value['position'] is! int ||
        value['isPrimary'] is! bool ||
        value['contentType'] is! String ||
        value['sizeBytes'] is! int) {
      throw const ApiProtocolException();
    }
    final contentType = value['contentType'] as String;
    if (!const {
      'image/jpeg',
      'image/png',
      'image/webp',
    }.contains(contentType)) {
      throw const ApiProtocolException();
    }
    return ProductMedia(
      mediaId: value['mediaId'] as int,
      productId: value['productId'] as int,
      position: value['position'] as int,
      isPrimary: value['isPrimary'] as bool,
      contentType: contentType,
      sizeBytes: value['sizeBytes'] as int,
    );
  }
}

final class ProductMediaService {
  const ProductMediaService(this._apiClient);

  final ApiClient _apiClient;

  Future<List<ProductMedia>> list(int productId) async {
    _validateId(productId);
    final response = await _apiClient.getJson(
      _collectionPath(productId),
      authenticated: true,
    );
    final values = response['media'];
    if (values is! List) throw const ApiProtocolException();
    final media = values.map(ProductMedia.fromJson).toList(growable: false);
    if (media.any((item) => item.productId != productId)) {
      throw const ApiProtocolException();
    }
    return media;
  }

  Future<Uint8List> get(int productId, int mediaId) async {
    _validateId(productId);
    _validateId(mediaId);
    return _apiClient.getBytes(
      '${_collectionPath(productId)}/$mediaId',
      authenticated: true,
    );
  }

  Future<ProductMedia> upload(
    int productId,
    Uint8List bytes,
    String contentType,
  ) async {
    _validateId(productId);
    if (bytes.isEmpty ||
        !const {
          'image/jpeg',
          'image/png',
          'image/webp',
        }.contains(contentType)) {
      throw const ApiProtocolException();
    }
    final response = await _apiClient.postBytes(
      _collectionPath(productId),
      bytes,
      contentType: contentType,
      authenticated: true,
    );
    return _parseMedia(response, productId);
  }

  Future<ProductMedia> update({
    required int productId,
    required int mediaId,
    required int position,
    required bool isPrimary,
  }) async {
    _validateId(productId);
    _validateId(mediaId);
    if (position < 0) throw const ApiProtocolException();
    final response = await _apiClient.putJson(
      '${_collectionPath(productId)}/$mediaId',
      {'position': position, 'isPrimary': isPrimary},
      authenticated: true,
    );
    return _parseMedia(response, productId);
  }

  Future<void> delete(int productId, int mediaId) async {
    _validateId(productId);
    _validateId(mediaId);
    await _apiClient.deleteJson(
      '${_collectionPath(productId)}/$mediaId',
      authenticated: true,
    );
  }

  Future<bool> setVisible(int productId, bool isVisible) async {
    _validateId(productId);
    final response = await _apiClient.patchJson(
      '/api/admin/catalog/products/$productId/visibility',
      {'isVisible': isVisible},
      authenticated: true,
    );
    if (response['productId'] != productId || response['isVisible'] is! bool) {
      throw const ApiProtocolException();
    }
    return response['isVisible'] as bool;
  }

  ProductMedia _parseMedia(Map<String, dynamic> response, int productId) {
    final item = ProductMedia.fromJson(response['media']);
    if (item.productId != productId) throw const ApiProtocolException();
    return item;
  }

  String _collectionPath(int productId) =>
      '/api/admin/catalog/products/$productId/media';

  void _validateId(int value) {
    if (value <= 0) throw const ApiProtocolException();
  }
}
