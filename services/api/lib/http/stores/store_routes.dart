import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/stores/store.dart';
import 'package:delivery_marketplace_api/stores/store_service.dart';

final class StoreRoutes {
  StoreRoutes(this._service);

  final StoreService _service;

  bool matches(HttpRequest request) {
    final path = request.uri.path;
    final method = request.method;
    return (path == '/api/admin/stores' &&
            (method == 'GET' || method == 'POST')) ||
        (RegExp(r'^/api/admin/stores/[0-9]+$').hasMatch(path) &&
            (method == 'PUT' || method == 'DELETE')) ||
        (path == '/api/admin/store-categories' &&
            (method == 'GET' || method == 'POST')) ||
        (RegExp(r'^/api/admin/store-categories/[0-9]+$').hasMatch(path) &&
            (method == 'PUT' || method == 'DELETE'));
  }

  Future<bool> handle(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    if (!matches(request)) return false;
    try {
      final path = request.uri.path;
      if (path == '/api/admin/stores') {
        if (request.method == 'GET') {
          final stores = await _service.listStores(
            actorAccountId: actorAccountId,
          );
          await _respond(request.response, HttpStatus.ok, {
            'stores': [for (final store in stores) _storeJson(store)],
          });
        } else {
          final body = await _readJson(request);
          if (body == null) {
            await _invalid(request.response);
            return true;
          }
          final store = await _service.createStore(
            actorAccountId: actorAccountId,
            nameAr: _string(body, 'nameAr') ?? '',
            nameEn: _string(body, 'nameEn') ?? '',
            categoryIds: _ids(body['categoryIds']),
            status: _status(body['status']),
            isVisible: _bool(body['isVisible']),
          );
          await _respond(request.response, HttpStatus.created, {
            'store': _storeJson(store),
          });
        }
        return true;
      }

      if (path == '/api/admin/store-categories') {
        if (request.method == 'GET') {
          final categories = await _service.listCategories(
            actorAccountId: actorAccountId,
          );
          await _respond(request.response, HttpStatus.ok, {
            'categories': [
              for (final category in categories) _categoryJson(category),
            ],
          });
        } else {
          final body = await _readJson(request);
          if (body == null) {
            await _invalid(request.response);
            return true;
          }
          final category = await _service.createCategory(
            actorAccountId: actorAccountId,
            nameAr: _string(body, 'nameAr') ?? '',
            nameEn: _string(body, 'nameEn') ?? '',
          );
          await _respond(request.response, HttpStatus.created, {
            'category': _categoryJson(category),
          });
        }
        return true;
      }

      final storeId = _pathId(path, r'^/api/admin/stores/([0-9]+)$');
      if (storeId != null) {
        if (request.method == 'DELETE') {
          final deleted = await _service.deleteStore(
            actorAccountId: actorAccountId,
            storeId: storeId,
          );
          await _respond(
            request.response,
            deleted ? HttpStatus.ok : HttpStatus.notFound,
            {'deleted': deleted},
          );
        } else {
          final body = await _readJson(request);
          if (body == null) {
            await _invalid(request.response);
            return true;
          }
          final store = await _service.updateStore(
            actorAccountId: actorAccountId,
            storeId: storeId,
            nameAr: _string(body, 'nameAr') ?? '',
            nameEn: _string(body, 'nameEn') ?? '',
            categoryIds: _ids(body['categoryIds']),
            status: _status(body['status']),
            isVisible: _bool(body['isVisible']),
          );
          if (store == null) {
            await _respond(request.response, HttpStatus.notFound, {
              'error': 'not_found',
            });
          } else {
            await _respond(request.response, HttpStatus.ok, {
              'store': _storeJson(store),
            });
          }
        }
        return true;
      }

      final categoryId = _pathId(
        path,
        r'^/api/admin/store-categories/([0-9]+)$',
      );
      if (categoryId != null) {
        if (request.method == 'DELETE') {
          final deleted = await _service.deleteCategory(
            actorAccountId: actorAccountId,
            categoryId: categoryId,
          );
          await _respond(
            request.response,
            deleted ? HttpStatus.ok : HttpStatus.notFound,
            {'deleted': deleted},
          );
        } else {
          final body = await _readJson(request);
          if (body == null) {
            await _invalid(request.response);
            return true;
          }
          final category = await _service.updateCategory(
            actorAccountId: actorAccountId,
            categoryId: categoryId,
            nameAr: _string(body, 'nameAr') ?? '',
            nameEn: _string(body, 'nameEn') ?? '',
          );
          if (category == null) {
            await _respond(request.response, HttpStatus.notFound, {
              'error': 'not_found',
            });
          } else {
            await _respond(request.response, HttpStatus.ok, {
              'category': _categoryJson(category),
            });
          }
        }
        return true;
      }
      return false;
    } on StoreAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
      return true;
    } on FormatException {
      await _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
      return true;
    } catch (_) {
      await _respond(request.response, HttpStatus.conflict, {
        'error': 'conflict',
      });
      return true;
    }
  }

  Map<String, Object?> _storeJson(StoreRecord store) => {
    'storeId': store.storeId,
    'nameAr': store.nameAr,
    'nameEn': store.nameEn,
    'status': store.status.name,
    'isVisible': store.isVisible,
    'categories': [
      for (final category in store.categories) _categoryJson(category),
    ],
  };

  Map<String, Object?> _categoryJson(StoreCategory category) => {
    'categoryId': category.categoryId,
    'nameAr': category.nameAr,
    'nameEn': category.nameEn,
  };

  int? _pathId(String path, String pattern) {
    final match = RegExp(pattern).firstMatch(path);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  Future<Map<String, Object?>?> _readJson(HttpRequest request) async {
    try {
      final decoded = jsonDecode(await utf8.decoder.bind(request).join());
      return decoded is Map<String, Object?> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  String? _string(Map<String, Object?> body, String key) =>
      body[key] is String ? body[key] as String : null;

  List<int> _ids(Object? value) =>
      value is List && value.every((id) => id is int)
      ? value.cast<int>()
      : (throw const FormatException(
          'categoryIds must be a list of integers.',
        ));

  StoreStatus _status(Object? value) => value is String
      ? StoreStatus.values
                .where((status) => status.name == value)
                .firstOrNull ??
            (throw const FormatException('status is invalid.'))
      : (throw const FormatException('status is required.'));

  bool _bool(Object? value) => value is bool
      ? value
      : (throw const FormatException('isVisible is required.'));

  Future<void> _invalid(HttpResponse response) =>
      _respond(response, HttpStatus.badRequest, {'error': 'invalid_request'});

  Future<void> _respond(HttpResponse response, int status, Object body) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }
}
