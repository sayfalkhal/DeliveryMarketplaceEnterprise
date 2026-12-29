import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/cart/customer_cart.dart';
import 'package:delivery_marketplace_api/cart/customer_custom_cart_image_service.dart';
import 'package:delivery_marketplace_api/cart/customer_custom_cart_service.dart';

final class CustomerCustomCartRoutes {
  CustomerCustomCartRoutes({
    required CustomerCustomCartService customCart,
    required CustomerCustomCartImageService images,
  }) : _customCart = customCart,
       _images = images;

  static const _imagesPath = '/api/customer/cart/custom-item-images';
  static const _customLinesPath = '/api/customer/cart/custom-lines';
  static final _imagePath = RegExp(
    r'^/api/customer/cart/custom-item-images/([a-f0-9]{32})$',
  );
  static final _linePath = RegExp(
    r'^/api/customer/cart/custom-lines/([0-9]+)$',
  );
  static const _maximumJsonBodyBytes = 8192;

  final CustomerCustomCartService _customCart;
  final CustomerCustomCartImageService _images;

  bool matches(HttpRequest request) {
    final path = request.uri.path;
    return (path == _imagesPath && request.method == 'POST') ||
        (_imagePath.hasMatch(path) && request.method == 'GET') ||
        (path == _customLinesPath && request.method == 'POST') ||
        (_linePath.hasMatch(path) &&
            const {'PATCH', 'DELETE'}.contains(request.method));
  }

  Future<void> handle(
    HttpRequest request, {
    required SessionClaims claims,
  }) async {
    if (!matches(request)) {
      return _respond(request.response, HttpStatus.notFound, {
        'error': 'not_found',
      });
    }
    if (claims.principalKind != SessionPrincipalKind.customer ||
        claims.accountId <= 0) {
      return _respond(request.response, HttpStatus.unauthorized, {
        'error': 'unauthorized',
      });
    }
    try {
      if (request.uri.path == _imagesPath && request.method == 'POST') {
        return await _uploadImage(request, claims.accountId);
      }
      final imageMatch = _imagePath.firstMatch(request.uri.path);
      if (imageMatch != null) {
        if (request.uri.queryParametersAll.isNotEmpty) {
          return await _invalid(request.response);
        }
        final asset = await _images.get(
          customerAccountId: claims.accountId,
          imageId: imageMatch.group(1)!,
        );
        return await _image(request.response, asset.bytes, asset.contentType);
      }
      if (request.uri.path == _customLinesPath && request.method == 'POST') {
        if (request.uri.queryParametersAll.isNotEmpty) {
          return await _invalid(request.response);
        }
        final body = await _readJson(request, _maximumJsonBodyBytes);
        if (body == null || !_validLineBody(body)) {
          return await _invalid(request.response);
        }
        final cart = await _customCart.add(
          customerAccountId: claims.accountId,
          expectedVersion: body['expectedVersion'] as int,
          sourceStoreName: body['sourceStoreName'] as String,
          itemDescription: body['description'] as String?,
          imageId: body['imageId'] as String?,
          quantity: body['quantity'] as int,
          customerNote: body['customerNote'] as String,
        );
        return await _respond(request.response, HttpStatus.ok, cart.toJson());
      }

      final lineMatch = _linePath.firstMatch(request.uri.path)!;
      final customLineId = int.tryParse(lineMatch.group(1)!);
      if (customLineId == null || customLineId <= 0) {
        return await _invalid(request.response);
      }
      if (request.method == 'DELETE') {
        final query = request.uri.queryParametersAll;
        final expectedVersion = int.tryParse(
          query['expectedVersion']?.singleOrNull ?? '',
        );
        final body = await _readJson(request, _maximumJsonBodyBytes);
        if (body == null ||
            body.isNotEmpty ||
            query.keys.length != 1 ||
            !query.containsKey('expectedVersion') ||
            expectedVersion == null) {
          return await _invalid(request.response);
        }
        final cart = await _customCart.remove(
          customerAccountId: claims.accountId,
          expectedVersion: expectedVersion,
          customLineId: customLineId,
        );
        return await _respond(request.response, HttpStatus.ok, cart.toJson());
      }

      if (request.uri.queryParametersAll.isNotEmpty) {
        return await _invalid(request.response);
      }
      final body = await _readJson(request, _maximumJsonBodyBytes);
      if (body == null || !_validLineBody(body)) {
        return await _invalid(request.response);
      }
      final cart = await _customCart.update(
        customerAccountId: claims.accountId,
        expectedVersion: body['expectedVersion'] as int,
        customLineId: customLineId,
        sourceStoreName: body['sourceStoreName'] as String,
        itemDescription: body['description'] as String?,
        imageId: body['imageId'] as String?,
        quantity: body['quantity'] as int,
        customerNote: body['customerNote'] as String,
      );
      return await _respond(request.response, HttpStatus.ok, cart.toJson());
    } on CustomerCartConflictException {
      return _respond(request.response, HttpStatus.conflict, {
        'error': 'cart_version_conflict',
      });
    } on CustomerCustomCartLineNotFoundException {
      return _respond(request.response, HttpStatus.notFound, {
        'error': 'custom_cart_line_not_found',
      });
    } on CustomerCustomCartImageNotFoundException {
      return _respond(request.response, HttpStatus.notFound, {
        'error': 'custom_cart_image_not_found',
      });
    } on CustomerCustomCartImageConsistencyException {
      return _respond(request.response, HttpStatus.serviceUnavailable, {
        'error': 'custom_cart_image_unavailable',
      });
    } on CustomerCartValidationException {
      return _invalid(request.response);
    } on FormatException {
      return _invalid(request.response);
    } catch (_) {
      return _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
  }

  Future<void> _uploadImage(HttpRequest request, int customerAccountId) async {
    if (request.uri.queryParametersAll.isNotEmpty) {
      return _invalid(request.response);
    }
    final contentType = request.headers.contentType?.mimeType;
    if (contentType == null ||
        !_images.allowedMimeTypes.contains(contentType)) {
      await _discardBounded(request, _images.maxInputBytes);
      return _respond(request.response, HttpStatus.unsupportedMediaType, {
        'error': 'unsupported_media_type',
      });
    }
    final bytes = await _readBounded(request, _images.maxInputBytes);
    if (bytes == null) {
      request.response.persistentConnection = false;
      return _respond(request.response, HttpStatus.requestEntityTooLarge, {
        'error': 'file_too_large',
      });
    }
    final image = await _images.upload(
      customerAccountId: customerAccountId,
      bytes: bytes,
      contentType: contentType,
    );
    return _respond(request.response, HttpStatus.created, {
      'imageId': image.imageId,
    });
  }

  static bool _validLineBody(Map<String, dynamic> body) {
    const allowedKeys = {
      'expectedVersion',
      'sourceStoreName',
      'description',
      'imageId',
      'quantity',
      'customerNote',
    };
    return body.keys.every(allowedKeys.contains) &&
        const {
          'expectedVersion',
          'sourceStoreName',
          'quantity',
          'customerNote',
        }.every(body.containsKey) &&
        body['expectedVersion'] is int &&
        (body['expectedVersion'] as int) >= 0 &&
        body['sourceStoreName'] is String &&
        body['quantity'] is int &&
        body['customerNote'] is String &&
        (!body.containsKey('description') || body['description'] is String) &&
        (!body.containsKey('imageId') || body['imageId'] is String) &&
        ((body['description'] as String?)?.trim().isNotEmpty == true ||
            (body['imageId'] as String?)?.isNotEmpty == true);
  }

  static Future<Uint8List?> _readBounded(
    HttpRequest request,
    int maxBytes,
  ) async {
    if (request.contentLength > maxBytes) return null;
    final builder = BytesBuilder(copy: false);
    final iterator = StreamIterator<List<int>>(request);
    final elapsed = Stopwatch()..start();
    try {
      while (true) {
        final remaining = const Duration(seconds: 30) - elapsed.elapsed;
        if (remaining <= Duration.zero)
          throw TimeoutException('upload timeout');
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

  static Future<void> _discardBounded(HttpRequest request, int maxBytes) async {
    final iterator = StreamIterator<List<int>>(request);
    final elapsed = Stopwatch()..start();
    var total = 0;
    try {
      while (true) {
        final remaining = const Duration(seconds: 30) - elapsed.elapsed;
        if (remaining <= Duration.zero)
          throw TimeoutException('upload timeout');
        if (!await iterator.moveNext().timeout(remaining)) return;
        total += iterator.current.length;
        if (total > maxBytes) {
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

  static Future<Map<String, dynamic>?> _readJson(
    HttpRequest request,
    int maximumBytes,
  ) async {
    final bytes = await _readBounded(request, maximumBytes);
    if (bytes == null) return null;
    if (bytes.isEmpty) return <String, dynamic>{};
    try {
      final value = jsonDecode(utf8.decode(bytes));
      return value is Map<String, dynamic> ? value : null;
    } on FormatException {
      return null;
    }
  }

  static Future<void> _image(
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

  static Future<void> _invalid(HttpResponse response) =>
      _respond(response, HttpStatus.badRequest, {'error': 'invalid_request'});

  static Future<void> _respond(
    HttpResponse response,
    int status,
    Object body,
  ) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.write(jsonEncode(body));
    await response.close();
  }
}
