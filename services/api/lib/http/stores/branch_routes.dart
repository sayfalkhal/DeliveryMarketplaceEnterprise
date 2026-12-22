import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/stores/branches/branch_service.dart';
import 'package:delivery_marketplace_api/stores/branches/store_branch.dart';

final class BranchRoutes {
  BranchRoutes(this._service);

  final BranchService _service;

  bool matchesAdmin(HttpRequest request) {
    final path = request.uri.path;
    return (RegExp(r'^/api/admin/stores/[0-9]+/branches$').hasMatch(path) &&
            (request.method == 'GET' || request.method == 'POST')) ||
        (RegExp(r'^/api/admin/branches/[0-9]+$').hasMatch(path) &&
            (request.method == 'PUT' || request.method == 'DELETE'));
  }

  bool matchesPublic(HttpRequest request) =>
      request.method == 'GET' &&
      RegExp(r'^/api/stores/[0-9]+/branches$').hasMatch(request.uri.path);

  Future<bool> handleAdmin(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    if (!matchesAdmin(request)) return false;
    try {
      final path = request.uri.path;
      final storeId = _pathId(path, r'^/api/admin/stores/([0-9]+)/branches$');
      if (storeId != null && request.method == 'GET') {
        final branches = await _service.listAdminBranches(
          actorAccountId: actorAccountId,
          storeId: storeId,
        );
        await _respond(request.response, HttpStatus.ok, {
          'branches': [for (final branch in branches) _branchJson(branch)],
        });
        return true;
      }
      if (storeId != null) {
        final body = await _readJson(request);
        if (body == null) {
          await _invalid(request.response);
          return true;
        }
        final branch = await _service.createBranch(
          actorAccountId: actorAccountId,
          storeId: storeId,
          address: _string(body, 'address') ?? '',
          latitude: _number(body, 'latitude'),
          longitude: _number(body, 'longitude'),
          phone: _string(body, 'phone') ?? '',
          openingHours: _string(body, 'openingHours') ?? '',
          deliveryZone: _string(body, 'deliveryZone') ?? '',
          isVisible: _bool(body, 'isVisible'),
        );
        await _respond(request.response, HttpStatus.created, {
          'branch': _branchJson(branch),
        });
        return true;
      }

      final branchId = _pathId(path, r'^/api/admin/branches/([0-9]+)$');
      if (branchId == null) return false;
      if (request.method == 'DELETE') {
        final deleted = await _service.deleteBranch(
          actorAccountId: actorAccountId,
          branchId: branchId,
        );
        await _respond(
          request.response,
          deleted ? HttpStatus.ok : HttpStatus.notFound,
          {'deleted': deleted},
        );
        return true;
      }
      final body = await _readJson(request);
      if (body == null) {
        await _invalid(request.response);
        return true;
      }
      final branch = await _service.updateBranch(
        actorAccountId: actorAccountId,
        branchId: branchId,
        address: _string(body, 'address') ?? '',
        latitude: _number(body, 'latitude'),
        longitude: _number(body, 'longitude'),
        phone: _string(body, 'phone') ?? '',
        openingHours: _string(body, 'openingHours') ?? '',
        deliveryZone: _string(body, 'deliveryZone') ?? '',
        isVisible: _bool(body, 'isVisible'),
      );
      if (branch == null) {
        await _respond(request.response, HttpStatus.notFound, {
          'error': 'not_found',
        });
      } else {
        await _respond(request.response, HttpStatus.ok, {
          'branch': _branchJson(branch),
        });
      }
      return true;
    } on BranchAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
      return true;
    } on BranchNotFoundException {
      await _respond(request.response, HttpStatus.notFound, {
        'error': 'not_found',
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

  Future<bool> handlePublic(HttpRequest request) async {
    if (!matchesPublic(request)) return false;
    final storeId = _pathId(
      request.uri.path,
      r'^/api/stores/([0-9]+)/branches$',
    );
    if (storeId == null) return _invalid(request.response);
    try {
      final branches = await _service.listPublicBranches(storeId: storeId);
      await _respond(request.response, HttpStatus.ok, {
        'branches': [for (final branch in branches) _branchJson(branch)],
      });
    } on FormatException {
      await _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
    } catch (_) {
      await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'server_error',
      });
    }
    return true;
  }

  Map<String, Object?> _branchJson(StoreBranch branch) => {
    'branchId': branch.branchId,
    'storeId': branch.storeId,
    'address': branch.address,
    'latitude': branch.latitude,
    'longitude': branch.longitude,
    'phone': branch.phone,
    'openingHours': branch.openingHours,
    'deliveryZone': branch.deliveryZone,
    'isVisible': branch.isVisible,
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

  double _number(Map<String, Object?> body, String key) => body[key] is num
      ? (body[key] as num).toDouble()
      : (throw FormatException('$key must be a number.'));

  bool _bool(Map<String, Object?> body, String key) => body[key] is bool
      ? body[key] as bool
      : (throw FormatException('$key must be a boolean.'));

  Future<bool> _invalid(HttpResponse response) async {
    await _respond(response, HttpStatus.badRequest, {
      'error': 'invalid_request',
    });
    return true;
  }

  Future<void> _respond(HttpResponse response, int status, Object body) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }
}
