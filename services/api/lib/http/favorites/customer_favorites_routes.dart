import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/favorites/favorite_models.dart';
import 'package:delivery_marketplace_api/favorites/favorite_service.dart';

final class CustomerFavoritesRoutes {
  CustomerFavoritesRoutes(this._service);

  static const _path = '/api/customer/favorites';
  static final _itemPath = RegExp(r'^/api/customer/favorites/([0-9]+)$');
  static const _maximumBodyBytes = 4096;

  final FavoriteService _service;

  bool matches(HttpRequest request) =>
      (request.uri.path == _path &&
          const {'GET', 'POST'}.contains(request.method)) ||
      (request.method == 'DELETE' && _itemPath.hasMatch(request.uri.path));

  Future<void> handle(
    HttpRequest request, {
    required SessionClaims claims,
  }) async {
    if (!matches(request)) {
      await _write(request.response, HttpStatus.notFound, {
        'error': 'not_found',
      });
      return;
    }
    if (claims.principalKind != SessionPrincipalKind.customer) {
      await _write(request.response, HttpStatus.unauthorized, {
        'error': 'unauthorized',
      });
      return;
    }
    try {
      if (request.method == 'GET') {
        if (request.uri.queryParametersAll.isNotEmpty) {
          await _write(request.response, HttpStatus.badRequest, {
            'error': 'invalid_request',
          });
          return;
        }
        final favorites = await _service.list(claims.accountId);
        await _write(request.response, HttpStatus.ok, {
          'favorites': [for (final favorite in favorites) favorite.toJson()],
        });
        return;
      }
      if (request.method == 'POST') {
        if (request.uri.queryParametersAll.isNotEmpty) {
          await _write(request.response, HttpStatus.badRequest, {
            'error': 'invalid_request',
          });
          return;
        }
        final body = await _readBody(request);
        if (body == null || body.length != 1) {
          await _write(request.response, HttpStatus.badRequest, {
            'error': 'invalid_request',
          });
          return;
        }
        final favorite = switch (body.keys.single) {
          'storeId' when body['storeId'] is int => await _service.addStore(
            customerAccountId: claims.accountId,
            storeId: body['storeId'] as int,
          ),
          'productId' when body['productId'] is int =>
            await _service.addProduct(
              customerAccountId: claims.accountId,
              productId: body['productId'] as int,
            ),
          _ => null,
        };
        if (favorite == null) {
          await _write(request.response, HttpStatus.badRequest, {
            'error': 'invalid_request',
          });
          return;
        }
        await _write(request.response, HttpStatus.created, {
          'favorite': favorite.toJson(),
        });
        return;
      }
      final match = _itemPath.firstMatch(request.uri.path)!;
      final favoriteId = int.tryParse(match.group(1)!);
      if (favoriteId == null || request.uri.queryParametersAll.isNotEmpty) {
        await _write(request.response, HttpStatus.badRequest, {
          'error': 'invalid_request',
        });
        return;
      }
      await _service.delete(
        customerAccountId: claims.accountId,
        favoriteId: favoriteId,
      );
      await _write(request.response, HttpStatus.ok, {'deleted': true});
    } on FavoriteNotFoundException {
      return _write(request.response, HttpStatus.notFound, {
        'error': 'not_found',
      });
    } on FavoriteConflictException {
      return _write(request.response, HttpStatus.conflict, {
        'error': 'conflict',
      });
    } on FavoriteValidationException {
      return _write(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
    } on FormatException {
      return _write(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
    } catch (_) {
      return _write(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
  }

  Future<Map<String, dynamic>?> _readBody(HttpRequest request) async {
    if (request.contentLength > _maximumBodyBytes) return null;
    final bytes = <int>[];
    try {
      await for (final chunk in request) {
        if (bytes.length + chunk.length > _maximumBodyBytes) return null;
        bytes.addAll(chunk);
      }
      final decoded = jsonDecode(utf8.decode(bytes));
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _write(HttpResponse response, int status, Object body) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.write(jsonEncode(body));
    await response.close();
  }
}
