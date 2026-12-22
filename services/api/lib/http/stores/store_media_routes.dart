import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:delivery_marketplace_api/media/store_media.dart';
import 'package:delivery_marketplace_api/media/store_media_service.dart';

final class StoreMediaRoutes {
  StoreMediaRoutes(this._service);

  final StoreMediaService _service;

  bool matchesAdmin(HttpRequest request) =>
      RegExp(r'^/api/admin/stores/[0-9]+/media/(logo|cover)$')
          .hasMatch(request.uri.path) &&
      const {'GET', 'POST', 'DELETE'}.contains(request.method);

  bool matchesPublic(HttpRequest request) =>
      request.method == 'GET' &&
      RegExp(r'^/api/stores/[0-9]+/media/(logo|cover)$')
          .hasMatch(request.uri.path);

  Future<bool> handleAdmin(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    if (!matchesAdmin(request)) return false;
    final target = _target(request.uri.path, isAdmin: true);
    if (target == null)
      return _json(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
    try {
      switch (request.method) {
        case 'GET':
          final asset = await _service.get(
            actorAccountId: actorAccountId,
            storeId: target.storeId,
            kind: target.kind,
          );
          await _image(request.response, asset.bytes, asset.contentType);
          return true;
        case 'POST':
          final contentType = request.headers.contentType?.mimeType;
          if (contentType == null ||
              !_service.allowedMimeTypes.contains(contentType)) {
            final oversized = await _discardBounded(request, _service.maxBytes);
            if (oversized) request.response.persistentConnection = false;
            await _json(request.response, HttpStatus.unsupportedMediaType, {
              'error': 'unsupported_media_type',
            });
            return true;
          }
          final bytes = await _readBounded(request, _service.maxBytes);
          if (bytes == null) {
            request.response.persistentConnection = false;
            await _json(request.response, HttpStatus.requestEntityTooLarge, {
              'error': 'file_too_large',
            });
            return true;
          }
          final media = await _service.upload(
            actorAccountId: actorAccountId,
            storeId: target.storeId,
            kind: target.kind,
            bytes: bytes,
            contentType: contentType,
          );
          await _json(request.response, HttpStatus.ok, {
            'media': {
              'contentType': media.contentType,
              'sizeBytes': media.byteSize,
            },
          });
          return true;
        case 'DELETE':
          final deleted = await _service.delete(
            actorAccountId: actorAccountId,
            storeId: target.storeId,
            kind: target.kind,
          );
          await _json(
            request.response,
            deleted ? HttpStatus.ok : HttpStatus.notFound,
            {'deleted': deleted},
          );
          return true;
      }
    } on StoreMediaAuthorizationException {
      await _json(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
      return true;
    } on StoreMediaNotFoundException {
      await _json(request.response, HttpStatus.notFound, {
        'error': 'not_found',
      });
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
    final target = _target(request.uri.path, isAdmin: false);
    if (target == null)
      return _json(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
    try {
      final asset = await _service.getPublic(
        storeId: target.storeId,
        kind: target.kind,
      );
      await _image(request.response, asset.bytes, asset.contentType);
    } on StoreMediaNotFoundException {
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

  _StoreMediaTarget? _target(String path, {required bool isAdmin}) {
    final pattern = isAdmin
        ? r'^/api/admin/stores/([0-9]+)/media/(logo|cover)$'
        : r'^/api/stores/([0-9]+)/media/(logo|cover)$';
    final match = RegExp(pattern).firstMatch(path);
    if (match == null) return null;
    final storeId = int.tryParse(match.group(1)!);
    if (storeId == null || storeId <= 0) return null;
    return _StoreMediaTarget(
      storeId,
      StoreMediaKind.values.byName(match.group(2)!),
    );
  }

  Future<Uint8List?> _readBounded(HttpRequest request, int maxBytes) async {
    final builder = BytesBuilder(copy: false);
    var exceededLimit = false;
    final iterator = StreamIterator<List<int>>(request);
    final elapsed = Stopwatch()..start();
    try {
      while (true) {
        final remaining = const Duration(seconds: 30) - elapsed.elapsed;
        if (remaining <= Duration.zero)
          throw TimeoutException('Media upload timed out.');
        if (!await iterator.moveNext().timeout(remaining)) break;
        final chunk = iterator.current;
        if (exceededLimit || builder.length + chunk.length > maxBytes) {
          exceededLimit = true;
        } else {
          builder.add(chunk);
        }
      }
    } on TimeoutException {
      await iterator.cancel();
      request.response.persistentConnection = false;
      rethrow;
    }
    if (exceededLimit) return null;
    return Uint8List.fromList(builder.takeBytes());
  }

  Future<bool> _discardBounded(HttpRequest request, int maxBytes) async {
    var consumed = 0;
    final iterator = StreamIterator<List<int>>(request);
    final elapsed = Stopwatch()..start();
    try {
      while (true) {
        final remaining = const Duration(seconds: 30) - elapsed.elapsed;
        if (remaining <= Duration.zero)
          throw TimeoutException('Media upload timed out.');
        if (!await iterator.moveNext().timeout(remaining)) break;
        consumed += iterator.current.length;
        if (consumed > maxBytes) {
          await iterator.cancel();
          return true;
        }
      }
    } on TimeoutException {
      await iterator.cancel();
      request.response.persistentConnection = false;
      rethrow;
    }
    return false;
  }

  Future<bool> _image(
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
    return true;
  }

  Future<bool> _json(HttpResponse response, int status, Object body) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.write(jsonEncode(body));
    await response.close();
    return true;
  }
}

final class _StoreMediaTarget {
  const _StoreMediaTarget(this.storeId, this.kind);

  final int storeId;
  final StoreMediaKind kind;
}
