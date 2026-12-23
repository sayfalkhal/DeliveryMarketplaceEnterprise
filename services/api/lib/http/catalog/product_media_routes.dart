import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:delivery_marketplace_api/catalog/product_media/product_media_service.dart';
import 'package:delivery_marketplace_api/catalog/product_media/product_media.dart';

final class ProductMediaRoutes {
  ProductMediaRoutes(this._media);

  final ProductMediaService _media;

  bool matchesAdmin(HttpRequest request) {
    final path = request.uri.path;
    return (RegExp(r'^/api/admin/catalog/products/[0-9]+/media$')
                .hasMatch(path) &&
            const {'GET', 'POST'}.contains(request.method)) ||
        (RegExp(r'^/api/admin/catalog/products/[0-9]+/media/[0-9]+$')
                .hasMatch(path) &&
            const {'GET', 'PUT', 'DELETE'}.contains(request.method));
  }

  bool matchesPublic(HttpRequest request) =>
      request.method == 'GET' &&
      RegExp(r'^/api/catalog/products/[0-9]+/media/[0-9]+$')
          .hasMatch(request.uri.path);

  Future<bool> handleAdmin(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    if (!matchesAdmin(request)) return false;
    final collection = RegExp(r'^/api/admin/catalog/products/([0-9]+)/media$')
        .firstMatch(request.uri.path);
    final item = RegExp(
      r'^/api/admin/catalog/products/([0-9]+)/media/([0-9]+)$',
    ).firstMatch(request.uri.path);
    final productId = int.tryParse(
      collection?.group(1) ?? item?.group(1) ?? '',
    );
    final mediaId = int.tryParse(item?.group(2) ?? '');
    if (productId == null ||
        productId <= 0 ||
        (item != null && (mediaId == null || mediaId <= 0))) {
      await _json(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
      return true;
    }
    try {
      if (collection != null && request.method == 'GET') {
        final values = await _media.list(
          actorAccountId: actorAccountId,
          productId: productId,
        );
        await _json(request.response, HttpStatus.ok, {
          'media': [for (final value in values) _metadataJson(value)],
        });
        return true;
      }
      if (collection != null && request.method == 'POST') {
        final contentType = request.headers.contentType?.mimeType;
        if (contentType == null ||
            !_media.allowedMimeTypes.contains(contentType)) {
          await _discardBounded(request, _media.maxInputBytes);
          await _json(request.response, HttpStatus.unsupportedMediaType, {
            'error': 'unsupported_media_type',
          });
          return true;
        }
        final bytes = await _readBounded(request, _media.maxInputBytes);
        if (bytes == null) {
          request.response.persistentConnection = false;
          await _json(request.response, HttpStatus.requestEntityTooLarge, {
            'error': 'file_too_large',
          });
          return true;
        }
        final value = await _media.upload(
          actorAccountId: actorAccountId,
          productId: productId,
          bytes: bytes,
          contentType: contentType,
        );
        await _json(request.response, HttpStatus.created, {
          'media': _metadataJson(value),
        });
        return true;
      }
      if (item != null && request.method == 'GET') {
        final asset = await _media.read(
          actorAccountId: actorAccountId,
          productId: productId,
          mediaId: mediaId!,
        );
        await _image(request.response, asset.bytes, asset.metadata.contentType);
        return true;
      }
      if (item != null && request.method == 'PUT') {
        final body = await _readJson(request);
        if (body == null ||
            body['position'] is! int ||
            (body['position'] as int) < 0 ||
            body['isPrimary'] is! bool) {
          await _json(request.response, HttpStatus.badRequest, {
            'error': 'invalid_request',
          });
          return true;
        }
        final value = await _media.updateMetadata(
          actorAccountId: actorAccountId,
          productId: productId,
          mediaId: mediaId!,
          position: body['position'] as int,
          isPrimary: body['isPrimary'] as bool,
        );
        if (value == null) {
          await _json(request.response, HttpStatus.notFound, {
            'error': 'not_found',
          });
        } else {
          await _json(request.response, HttpStatus.ok, {
            'media': _metadataJson(value),
          });
        }
        return true;
      }
      if (item != null && request.method == 'DELETE') {
        final deleted = await _media.delete(
          actorAccountId: actorAccountId,
          productId: productId,
          mediaId: mediaId!,
        );
        await _json(
          request.response,
          deleted ? HttpStatus.ok : HttpStatus.notFound,
          {'deleted': deleted},
        );
        return true;
      }
    } on ProductMediaAuthorizationException {
      await _json(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
      return true;
    } on ProductMediaNotFoundException {
      await _json(request.response, HttpStatus.notFound, {
        'error': 'not_found',
      });
      return true;
    } on ProductMediaConflictException {
      await _json(request.response, HttpStatus.conflict, {'error': 'conflict'});
      return true;
    } on FormatException {
      await _json(request.response, HttpStatus.badRequest, {
        'error': 'invalid_media',
      });
      return true;
    } catch (_) {
      await _json(request.response, HttpStatus.serviceUnavailable, {
        'error': 'media_unavailable',
      });
      return true;
    }
    return false;
  }

  Future<bool> handlePublic(HttpRequest request) async {
    if (!matchesPublic(request)) return false;
    final match = RegExp(r'^/api/catalog/products/([0-9]+)/media/([0-9]+)$')
        .firstMatch(request.uri.path)!;
    final productId = int.tryParse(match.group(1)!);
    final mediaId = int.tryParse(match.group(2)!);
    if (productId == null ||
        mediaId == null ||
        productId <= 0 ||
        mediaId <= 0) {
      await _json(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
      return true;
    }
    try {
      final asset = await _media.readPublic(
        productId: productId,
        mediaId: mediaId,
      );
      await _image(request.response, asset.bytes, asset.metadata.contentType);
    } on ProductMediaNotFoundException {
      await _json(request.response, HttpStatus.notFound, {
        'error': 'not_found',
      });
    } catch (_) {
      await _json(request.response, HttpStatus.serviceUnavailable, {
        'error': 'media_unavailable',
      });
    }
    return true;
  }

  Map<String, Object?> _metadataJson(ProductMediaMetadata value) => {
    'mediaId': value.mediaId,
    'productId': value.productId,
    'position': value.position,
    'isPrimary': value.isPrimary,
    'contentType': value.contentType,
    'sizeBytes': value.sizeBytes,
  };

  Future<Uint8List?> _readBounded(HttpRequest request, int maxBytes) async {
    final builder = BytesBuilder(copy: false);
    final iterator = StreamIterator<List<int>>(request);
    final elapsed = Stopwatch()..start();
    try {
      while (true) {
        final remaining = const Duration(seconds: 30) - elapsed.elapsed;
        if (remaining <= Duration.zero)
          throw TimeoutException('Upload timed out.');
        if (!await iterator.moveNext().timeout(remaining)) break;
        final chunk = iterator.current;
        if (builder.length + chunk.length > maxBytes) {
          await iterator.cancel();
          return null;
        }
        builder.add(chunk);
      }
    } on TimeoutException {
      await iterator.cancel();
      request.response.persistentConnection = false;
      rethrow;
    }
    return Uint8List.fromList(builder.takeBytes());
  }

  Future<void> _discardBounded(HttpRequest request, int maxBytes) async {
    var length = 0;
    final iterator = StreamIterator<List<int>>(request);
    final elapsed = Stopwatch()..start();
    try {
      while (true) {
        final remaining = const Duration(seconds: 30) - elapsed.elapsed;
        if (remaining <= Duration.zero) {
          throw TimeoutException('Upload timed out.');
        }
        if (!await iterator.moveNext().timeout(remaining)) return;
        length += iterator.current.length;
        if (length > maxBytes) {
          await iterator.cancel();
          request.response.persistentConnection = false;
          return;
        }
      }
    } on TimeoutException {
      await iterator.cancel();
      request.response.persistentConnection = false;
      rethrow;
    }
  }

  Future<Map<String, Object?>?> _readJson(HttpRequest request) async {
    try {
      final value = jsonDecode(await utf8.decoder.bind(request).join());
      return value is Map<String, Object?> ? value : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _image(
    HttpResponse response,
    List<int> bytes,
    String contentType,
  ) async {
    response.statusCode = HttpStatus.ok;
    response.headers.contentType = ContentType.parse(contentType);
    response.headers.contentLength = bytes.length;
    response.headers.set(HttpHeaders.cacheControlHeader, 'private, no-store');
    response.add(bytes);
    await response.close();
  }

  Future<void> _json(HttpResponse response, int status, Object body) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.write(jsonEncode(body));
    await response.close();
  }
}
