import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/admin/admin_account_management_service.dart';

final class AdminAccountRoutes {
  const AdminAccountRoutes(this._service);

  final AdminAccountManagementService _service;

  bool matches(HttpRequest request) {
    final method = request.method;
    final path = request.uri.path;
    return (path == '/api/admin/roles' &&
            (method == 'GET' || method == 'POST')) ||
        (path == '/api/admin/permissions' && method == 'GET') ||
        (RegExp(r'^/api/admin/roles/[0-9]+$').hasMatch(path) &&
            method == 'PATCH') ||
        (RegExp(r'^/api/admin/roles/[0-9]+/permissions$').hasMatch(path) &&
            method == 'PUT') ||
        (RegExp(r'^/api/admin/accounts/[0-9]+/role
  }

  Future<bool> handle(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    if (!matches(request)) return false;

    try {
      final path = request.uri.path;
      if (request.method == 'GET' && path == '/api/admin/roles') {
        final roles = await _service.listRoles(actorAccountId: actorAccountId);
        await _respond(request.response, HttpStatus.ok, {
          'roles': [
            for (final role in roles)
              {
                'roleId': role.roleId,
                'roleKey': role.roleKey,
                'displayName': role.displayName,
                'isSystemRole': role.isSystemRole,
                'isStaffRole': role.isStaffRole,
              },
          ],
        });
        return true;
      }

      if (request.method == 'POST' && path == '/api/admin/roles') {
        final body = await _readJsonObject(request);
        if (body == null ||
            body['roleKey'] is! String ||
            body['displayName'] is! String) {
          await _invalidRequest(request.response);
          return true;
        }
        final roleId = await _service.createRole(
          actorAccountId: actorAccountId,
          roleKey: body['roleKey'] as String,
          displayName: body['displayName'] as String,
        );
        await _respond(request.response, HttpStatus.created, {'roleId': roleId});
        return true;
      }

      if (request.method == 'PATCH' &&
          RegExp(r'^/api/admin/roles/[0-9]+$').hasMatch(path)) {
        final roleId = _pathId(path, r'^/api/admin/roles/([0-9]+)$');
        final body = await _readJsonObject(request);
        if (roleId == null ||
            body == null ||
            body['displayName'] is! String) {
          await _invalidRequest(request.response);
          return true;
        }
        await _service.renameRole(
          actorAccountId: actorAccountId,
          roleId: roleId,
          displayName: body['displayName'] as String,
        );
        await _respond(request.response, HttpStatus.ok, {'updated': true});
        return true;
      }

      if (request.method == 'GET' && path == '/api/admin/permissions') {
        final permissions = await _service.listPermissions(
          actorAccountId: actorAccountId,
        );
        await _respond(request.response, HttpStatus.ok, {
          'permissions': [
            for (final permission in permissions)
              {
                'permissionId': permission.permissionId,
                'screenKey': permission.screenKey,
                'actionKey': permission.actionKey,
              },
          ],
        });
        return true;
      }

      if (request.method == 'PUT' &&
          RegExp(r'^/api/admin/roles/[0-9]+/permissions$').hasMatch(path)) {
        final roleId = _pathId(
          path,
          r'^/api/admin/roles/([0-9]+)/permissions$',
        );
        final body = await _readJsonObject(request);
        final rawPermissionIds = body?['permissionIds'];
        if (roleId == null ||
            rawPermissionIds is! List ||
            rawPermissionIds.any((id) => id is! int || id <= 0)) {
          await _invalidRequest(request.response);
          return true;
        }
        final permissionIds = rawPermissionIds.cast<int>();
        if (permissionIds.toSet().length != permissionIds.length) {
          await _invalidRequest(request.response);
          return true;
        }
        await _service.replaceRolePermissions(
          actorAccountId: actorAccountId,
          roleId: roleId,
          permissionIds: permissionIds,
        );
        await _respond(request.response, HttpStatus.ok, {'updated': true});
        return true;
      }

      if (request.method == 'PUT' &&
          RegExp(r'^/api/admin/accounts/[0-9]+/credentials
        final targetAccountId = _pathId(
          path,
          r'^/api/admin/accounts/([0-9]+)/role$',
        );
        final body = await _readJsonObject(request);
        if (targetAccountId == null ||
            body == null ||
            body['roleId'] is! int ||
            (body['roleId'] as int) <= 0) {
          await _invalidRequest(request.response);
          return true;
        }
        final assigned = await _service.assignAccountRole(
          actorAccountId: actorAccountId,
          targetAccountId: targetAccountId,
          roleId: body['roleId'] as int,
        );
        if (!assigned) {
          await _respond(request.response, HttpStatus.notFound, {
            'error': 'not_found',
          });
          return true;
        }
        await _respond(request.response, HttpStatus.ok, {'assigned': true});
        return true;
      }
    } on EmployeeUsernameConflictException {
      await _respond(request.response, HttpStatus.conflict, {
        'error': 'conflict',
      });
      return true;
    } on AdminAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
      return true;
    } on RoleManagementException {
      await _invalidRequest(request.response);
      return true;
    }
    return true;
  }

  Future<void> _noContent(HttpResponse response) async {
    response.statusCode = HttpStatus.noContent;
    await response.close();
  }

  Future<Map<String, dynamic>?> _readJsonObject(HttpRequest request) async {
    try {
      final decoded = jsonDecode(await utf8.decoder.bind(request).join());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  int? _pathId(String path, String pattern) {
    final match = RegExp(pattern).firstMatch(path);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  Future<void> _invalidRequest(HttpResponse response) {
    return _respond(response, HttpStatus.badRequest, {
      'error': 'invalid_request',
    });
  }

  Future<void> _respond(
    HttpResponse response,
    int statusCode,
    Map<String, Object?> body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }
}
).hasMatch(path) &&
            method == 'PUT') ||
        (RegExp(r'^/api/admin/accounts/[0-9]+/credentials
  }

  Future<bool> handle(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    if (!matches(request)) return false;

    try {
      final path = request.uri.path;
      if (request.method == 'GET' && path == '/api/admin/roles') {
        final roles = await _service.listRoles(actorAccountId: actorAccountId);
        await _respond(request.response, HttpStatus.ok, {
          'roles': [
            for (final role in roles)
              {
                'roleId': role.roleId,
                'roleKey': role.roleKey,
                'displayName': role.displayName,
                'isSystemRole': role.isSystemRole,
                'isStaffRole': role.isStaffRole,
              },
          ],
        });
        return true;
      }

      if (request.method == 'POST' && path == '/api/admin/roles') {
        final body = await _readJsonObject(request);
        if (body == null ||
            body['roleKey'] is! String ||
            body['displayName'] is! String) {
          await _invalidRequest(request.response);
          return true;
        }
        final roleId = await _service.createRole(
          actorAccountId: actorAccountId,
          roleKey: body['roleKey'] as String,
          displayName: body['displayName'] as String,
        );
        await _respond(request.response, HttpStatus.created, {'roleId': roleId});
        return true;
      }

      if (request.method == 'PATCH' &&
          RegExp(r'^/api/admin/roles/[0-9]+$').hasMatch(path)) {
        final roleId = _pathId(path, r'^/api/admin/roles/([0-9]+)$');
        final body = await _readJsonObject(request);
        if (roleId == null ||
            body == null ||
            body['displayName'] is! String) {
          await _invalidRequest(request.response);
          return true;
        }
        await _service.renameRole(
          actorAccountId: actorAccountId,
          roleId: roleId,
          displayName: body['displayName'] as String,
        );
        await _respond(request.response, HttpStatus.ok, {'updated': true});
        return true;
      }

      if (request.method == 'GET' && path == '/api/admin/permissions') {
        final permissions = await _service.listPermissions(
          actorAccountId: actorAccountId,
        );
        await _respond(request.response, HttpStatus.ok, {
          'permissions': [
            for (final permission in permissions)
              {
                'permissionId': permission.permissionId,
                'screenKey': permission.screenKey,
                'actionKey': permission.actionKey,
              },
          ],
        });
        return true;
      }

      if (request.method == 'PUT' &&
          RegExp(r'^/api/admin/roles/[0-9]+/permissions$').hasMatch(path)) {
        final roleId = _pathId(
          path,
          r'^/api/admin/roles/([0-9]+)/permissions$',
        );
        final body = await _readJsonObject(request);
        final rawPermissionIds = body?['permissionIds'];
        if (roleId == null ||
            rawPermissionIds is! List ||
            rawPermissionIds.any((id) => id is! int || id <= 0)) {
          await _invalidRequest(request.response);
          return true;
        }
        final permissionIds = rawPermissionIds.cast<int>();
        if (permissionIds.toSet().length != permissionIds.length) {
          await _invalidRequest(request.response);
          return true;
        }
        await _service.replaceRolePermissions(
          actorAccountId: actorAccountId,
          roleId: roleId,
          permissionIds: permissionIds,
        );
        await _respond(request.response, HttpStatus.ok, {'updated': true});
        return true;
      }

      if (request.method == 'PUT' &&
          RegExp(r'^/api/admin/accounts/[0-9]+/role$').hasMatch(path)) {
        final targetAccountId = _pathId(
          path,
          r'^/api/admin/accounts/([0-9]+)/role$',
        );
        final body = await _readJsonObject(request);
        if (targetAccountId == null ||
            body == null ||
            body['roleId'] is! int ||
            (body['roleId'] as int) <= 0) {
          await _invalidRequest(request.response);
          return true;
        }
        final assigned = await _service.assignAccountRole(
          actorAccountId: actorAccountId,
          targetAccountId: targetAccountId,
          roleId: body['roleId'] as int,
        );
        if (!assigned) {
          await _respond(request.response, HttpStatus.notFound, {
            'error': 'not_found',
          });
          return true;
        }
        await _respond(request.response, HttpStatus.ok, {'assigned': true});
        return true;
      }
    } on AdminAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
      return true;
    } on RoleManagementException {
      await _invalidRequest(request.response);
      return true;
    }
    return true;
  }

  Future<Map<String, dynamic>?> _readJsonObject(HttpRequest request) async {
    try {
      final decoded = jsonDecode(await utf8.decoder.bind(request).join());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  int? _pathId(String path, String pattern) {
    final match = RegExp(pattern).firstMatch(path);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  Future<void> _invalidRequest(HttpResponse response) {
    return _respond(response, HttpStatus.badRequest, {
      'error': 'invalid_request',
    });
  }

  Future<void> _respond(
    HttpResponse response,
    int statusCode,
    Map<String, Object?> body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }
}
).hasMatch(path) &&
            method == 'PUT');
  }

  Future<bool> handle(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    if (!matches(request)) return false;

    try {
      final path = request.uri.path;
      if (request.method == 'GET' && path == '/api/admin/roles') {
        final roles = await _service.listRoles(actorAccountId: actorAccountId);
        await _respond(request.response, HttpStatus.ok, {
          'roles': [
            for (final role in roles)
              {
                'roleId': role.roleId,
                'roleKey': role.roleKey,
                'displayName': role.displayName,
                'isSystemRole': role.isSystemRole,
                'isStaffRole': role.isStaffRole,
              },
          ],
        });
        return true;
      }

      if (request.method == 'POST' && path == '/api/admin/roles') {
        final body = await _readJsonObject(request);
        if (body == null ||
            body['roleKey'] is! String ||
            body['displayName'] is! String) {
          await _invalidRequest(request.response);
          return true;
        }
        final roleId = await _service.createRole(
          actorAccountId: actorAccountId,
          roleKey: body['roleKey'] as String,
          displayName: body['displayName'] as String,
        );
        await _respond(request.response, HttpStatus.created, {'roleId': roleId});
        return true;
      }

      if (request.method == 'PATCH' &&
          RegExp(r'^/api/admin/roles/[0-9]+$').hasMatch(path)) {
        final roleId = _pathId(path, r'^/api/admin/roles/([0-9]+)$');
        final body = await _readJsonObject(request);
        if (roleId == null ||
            body == null ||
            body['displayName'] is! String) {
          await _invalidRequest(request.response);
          return true;
        }
        await _service.renameRole(
          actorAccountId: actorAccountId,
          roleId: roleId,
          displayName: body['displayName'] as String,
        );
        await _respond(request.response, HttpStatus.ok, {'updated': true});
        return true;
      }

      if (request.method == 'GET' && path == '/api/admin/permissions') {
        final permissions = await _service.listPermissions(
          actorAccountId: actorAccountId,
        );
        await _respond(request.response, HttpStatus.ok, {
          'permissions': [
            for (final permission in permissions)
              {
                'permissionId': permission.permissionId,
                'screenKey': permission.screenKey,
                'actionKey': permission.actionKey,
              },
          ],
        });
        return true;
      }

      if (request.method == 'PUT' &&
          RegExp(r'^/api/admin/roles/[0-9]+/permissions$').hasMatch(path)) {
        final roleId = _pathId(
          path,
          r'^/api/admin/roles/([0-9]+)/permissions$',
        );
        final body = await _readJsonObject(request);
        final rawPermissionIds = body?['permissionIds'];
        if (roleId == null ||
            rawPermissionIds is! List ||
            rawPermissionIds.any((id) => id is! int || id <= 0)) {
          await _invalidRequest(request.response);
          return true;
        }
        final permissionIds = rawPermissionIds.cast<int>();
        if (permissionIds.toSet().length != permissionIds.length) {
          await _invalidRequest(request.response);
          return true;
        }
        await _service.replaceRolePermissions(
          actorAccountId: actorAccountId,
          roleId: roleId,
          permissionIds: permissionIds,
        );
        await _respond(request.response, HttpStatus.ok, {'updated': true});
        return true;
      }

      if (request.method == 'PUT' &&
          RegExp(r'^/api/admin/accounts/[0-9]+/role$').hasMatch(path)) {
        final targetAccountId = _pathId(
          path,
          r'^/api/admin/accounts/([0-9]+)/role$',
        );
        final body = await _readJsonObject(request);
        if (targetAccountId == null ||
            body == null ||
            body['roleId'] is! int ||
            (body['roleId'] as int) <= 0) {
          await _invalidRequest(request.response);
          return true;
        }
        final assigned = await _service.assignAccountRole(
          actorAccountId: actorAccountId,
          targetAccountId: targetAccountId,
          roleId: body['roleId'] as int,
        );
        if (!assigned) {
          await _respond(request.response, HttpStatus.notFound, {
            'error': 'not_found',
          });
          return true;
        }
        await _respond(request.response, HttpStatus.ok, {'assigned': true});
        return true;
      }
    } on AdminAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
      return true;
    } on RoleManagementException {
      await _invalidRequest(request.response);
      return true;
    }
    return true;
  }

  Future<Map<String, dynamic>?> _readJsonObject(HttpRequest request) async {
    try {
      final decoded = jsonDecode(await utf8.decoder.bind(request).join());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  int? _pathId(String path, String pattern) {
    final match = RegExp(pattern).firstMatch(path);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  Future<void> _invalidRequest(HttpResponse response) {
    return _respond(response, HttpStatus.badRequest, {
      'error': 'invalid_request',
    });
  }

  Future<void> _respond(
    HttpResponse response,
    int statusCode,
    Map<String, Object?> body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }
}
).hasMatch(path)) {
        final targetAccountId = _pathId(
          path,
          r'^/api/admin/accounts/([0-9]+)/credentials
        final targetAccountId = _pathId(
          path,
          r'^/api/admin/accounts/([0-9]+)/role$',
        );
        final body = await _readJsonObject(request);
        if (targetAccountId == null ||
            body == null ||
            body['roleId'] is! int ||
            (body['roleId'] as int) <= 0) {
          await _invalidRequest(request.response);
          return true;
        }
        final assigned = await _service.assignAccountRole(
          actorAccountId: actorAccountId,
          targetAccountId: targetAccountId,
          roleId: body['roleId'] as int,
        );
        if (!assigned) {
          await _respond(request.response, HttpStatus.notFound, {
            'error': 'not_found',
          });
          return true;
        }
        await _respond(request.response, HttpStatus.ok, {'assigned': true});
        return true;
      }
    } on AdminAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
      return true;
    } on RoleManagementException {
      await _invalidRequest(request.response);
      return true;
    }
    return true;
  }

  Future<Map<String, dynamic>?> _readJsonObject(HttpRequest request) async {
    try {
      final decoded = jsonDecode(await utf8.decoder.bind(request).join());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  int? _pathId(String path, String pattern) {
    final match = RegExp(pattern).firstMatch(path);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  Future<void> _invalidRequest(HttpResponse response) {
    return _respond(response, HttpStatus.badRequest, {
      'error': 'invalid_request',
    });
  }

  Future<void> _respond(
    HttpResponse response,
    int statusCode,
    Map<String, Object?> body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }
}
).hasMatch(path) &&
            method == 'PUT') ||
        (RegExp(r'^/api/admin/accounts/[0-9]+/credentials
  }

  Future<bool> handle(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    if (!matches(request)) return false;

    try {
      final path = request.uri.path;
      if (request.method == 'GET' && path == '/api/admin/roles') {
        final roles = await _service.listRoles(actorAccountId: actorAccountId);
        await _respond(request.response, HttpStatus.ok, {
          'roles': [
            for (final role in roles)
              {
                'roleId': role.roleId,
                'roleKey': role.roleKey,
                'displayName': role.displayName,
                'isSystemRole': role.isSystemRole,
                'isStaffRole': role.isStaffRole,
              },
          ],
        });
        return true;
      }

      if (request.method == 'POST' && path == '/api/admin/roles') {
        final body = await _readJsonObject(request);
        if (body == null ||
            body['roleKey'] is! String ||
            body['displayName'] is! String) {
          await _invalidRequest(request.response);
          return true;
        }
        final roleId = await _service.createRole(
          actorAccountId: actorAccountId,
          roleKey: body['roleKey'] as String,
          displayName: body['displayName'] as String,
        );
        await _respond(request.response, HttpStatus.created, {'roleId': roleId});
        return true;
      }

      if (request.method == 'PATCH' &&
          RegExp(r'^/api/admin/roles/[0-9]+$').hasMatch(path)) {
        final roleId = _pathId(path, r'^/api/admin/roles/([0-9]+)$');
        final body = await _readJsonObject(request);
        if (roleId == null ||
            body == null ||
            body['displayName'] is! String) {
          await _invalidRequest(request.response);
          return true;
        }
        await _service.renameRole(
          actorAccountId: actorAccountId,
          roleId: roleId,
          displayName: body['displayName'] as String,
        );
        await _respond(request.response, HttpStatus.ok, {'updated': true});
        return true;
      }

      if (request.method == 'GET' && path == '/api/admin/permissions') {
        final permissions = await _service.listPermissions(
          actorAccountId: actorAccountId,
        );
        await _respond(request.response, HttpStatus.ok, {
          'permissions': [
            for (final permission in permissions)
              {
                'permissionId': permission.permissionId,
                'screenKey': permission.screenKey,
                'actionKey': permission.actionKey,
              },
          ],
        });
        return true;
      }

      if (request.method == 'PUT' &&
          RegExp(r'^/api/admin/roles/[0-9]+/permissions$').hasMatch(path)) {
        final roleId = _pathId(
          path,
          r'^/api/admin/roles/([0-9]+)/permissions$',
        );
        final body = await _readJsonObject(request);
        final rawPermissionIds = body?['permissionIds'];
        if (roleId == null ||
            rawPermissionIds is! List ||
            rawPermissionIds.any((id) => id is! int || id <= 0)) {
          await _invalidRequest(request.response);
          return true;
        }
        final permissionIds = rawPermissionIds.cast<int>();
        if (permissionIds.toSet().length != permissionIds.length) {
          await _invalidRequest(request.response);
          return true;
        }
        await _service.replaceRolePermissions(
          actorAccountId: actorAccountId,
          roleId: roleId,
          permissionIds: permissionIds,
        );
        await _respond(request.response, HttpStatus.ok, {'updated': true});
        return true;
      }

      if (request.method == 'PUT' &&
          RegExp(r'^/api/admin/accounts/[0-9]+/role$').hasMatch(path)) {
        final targetAccountId = _pathId(
          path,
          r'^/api/admin/accounts/([0-9]+)/role$',
        );
        final body = await _readJsonObject(request);
        if (targetAccountId == null ||
            body == null ||
            body['roleId'] is! int ||
            (body['roleId'] as int) <= 0) {
          await _invalidRequest(request.response);
          return true;
        }
        final assigned = await _service.assignAccountRole(
          actorAccountId: actorAccountId,
          targetAccountId: targetAccountId,
          roleId: body['roleId'] as int,
        );
        if (!assigned) {
          await _respond(request.response, HttpStatus.notFound, {
            'error': 'not_found',
          });
          return true;
        }
        await _respond(request.response, HttpStatus.ok, {'assigned': true});
        return true;
      }
    } on AdminAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
      return true;
    } on RoleManagementException {
      await _invalidRequest(request.response);
      return true;
    }
    return true;
  }

  Future<Map<String, dynamic>?> _readJsonObject(HttpRequest request) async {
    try {
      final decoded = jsonDecode(await utf8.decoder.bind(request).join());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  int? _pathId(String path, String pattern) {
    final match = RegExp(pattern).firstMatch(path);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  Future<void> _invalidRequest(HttpResponse response) {
    return _respond(response, HttpStatus.badRequest, {
      'error': 'invalid_request',
    });
  }

  Future<void> _respond(
    HttpResponse response,
    int statusCode,
    Map<String, Object?> body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }
}
).hasMatch(path) &&
            method == 'PUT');
  }

  Future<bool> handle(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    if (!matches(request)) return false;

    try {
      final path = request.uri.path;
      if (request.method == 'GET' && path == '/api/admin/roles') {
        final roles = await _service.listRoles(actorAccountId: actorAccountId);
        await _respond(request.response, HttpStatus.ok, {
          'roles': [
            for (final role in roles)
              {
                'roleId': role.roleId,
                'roleKey': role.roleKey,
                'displayName': role.displayName,
                'isSystemRole': role.isSystemRole,
                'isStaffRole': role.isStaffRole,
              },
          ],
        });
        return true;
      }

      if (request.method == 'POST' && path == '/api/admin/roles') {
        final body = await _readJsonObject(request);
        if (body == null ||
            body['roleKey'] is! String ||
            body['displayName'] is! String) {
          await _invalidRequest(request.response);
          return true;
        }
        final roleId = await _service.createRole(
          actorAccountId: actorAccountId,
          roleKey: body['roleKey'] as String,
          displayName: body['displayName'] as String,
        );
        await _respond(request.response, HttpStatus.created, {'roleId': roleId});
        return true;
      }

      if (request.method == 'PATCH' &&
          RegExp(r'^/api/admin/roles/[0-9]+$').hasMatch(path)) {
        final roleId = _pathId(path, r'^/api/admin/roles/([0-9]+)$');
        final body = await _readJsonObject(request);
        if (roleId == null ||
            body == null ||
            body['displayName'] is! String) {
          await _invalidRequest(request.response);
          return true;
        }
        await _service.renameRole(
          actorAccountId: actorAccountId,
          roleId: roleId,
          displayName: body['displayName'] as String,
        );
        await _respond(request.response, HttpStatus.ok, {'updated': true});
        return true;
      }

      if (request.method == 'GET' && path == '/api/admin/permissions') {
        final permissions = await _service.listPermissions(
          actorAccountId: actorAccountId,
        );
        await _respond(request.response, HttpStatus.ok, {
          'permissions': [
            for (final permission in permissions)
              {
                'permissionId': permission.permissionId,
                'screenKey': permission.screenKey,
                'actionKey': permission.actionKey,
              },
          ],
        });
        return true;
      }

      if (request.method == 'PUT' &&
          RegExp(r'^/api/admin/roles/[0-9]+/permissions$').hasMatch(path)) {
        final roleId = _pathId(
          path,
          r'^/api/admin/roles/([0-9]+)/permissions$',
        );
        final body = await _readJsonObject(request);
        final rawPermissionIds = body?['permissionIds'];
        if (roleId == null ||
            rawPermissionIds is! List ||
            rawPermissionIds.any((id) => id is! int || id <= 0)) {
          await _invalidRequest(request.response);
          return true;
        }
        final permissionIds = rawPermissionIds.cast<int>();
        if (permissionIds.toSet().length != permissionIds.length) {
          await _invalidRequest(request.response);
          return true;
        }
        await _service.replaceRolePermissions(
          actorAccountId: actorAccountId,
          roleId: roleId,
          permissionIds: permissionIds,
        );
        await _respond(request.response, HttpStatus.ok, {'updated': true});
        return true;
      }

      if (request.method == 'PUT' &&
          RegExp(r'^/api/admin/accounts/[0-9]+/role$').hasMatch(path)) {
        final targetAccountId = _pathId(
          path,
          r'^/api/admin/accounts/([0-9]+)/role$',
        );
        final body = await _readJsonObject(request);
        if (targetAccountId == null ||
            body == null ||
            body['roleId'] is! int ||
            (body['roleId'] as int) <= 0) {
          await _invalidRequest(request.response);
          return true;
        }
        final assigned = await _service.assignAccountRole(
          actorAccountId: actorAccountId,
          targetAccountId: targetAccountId,
          roleId: body['roleId'] as int,
        );
        if (!assigned) {
          await _respond(request.response, HttpStatus.notFound, {
            'error': 'not_found',
          });
          return true;
        }
        await _respond(request.response, HttpStatus.ok, {'assigned': true});
        return true;
      }
    } on AdminAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
      return true;
    } on RoleManagementException {
      await _invalidRequest(request.response);
      return true;
    }
    return true;
  }

  Future<Map<String, dynamic>?> _readJsonObject(HttpRequest request) async {
    try {
      final decoded = jsonDecode(await utf8.decoder.bind(request).join());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  int? _pathId(String path, String pattern) {
    final match = RegExp(pattern).firstMatch(path);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  Future<void> _invalidRequest(HttpResponse response) {
    return _respond(response, HttpStatus.badRequest, {
      'error': 'invalid_request',
    });
  }

  Future<void> _respond(
    HttpResponse response,
    int statusCode,
    Map<String, Object?> body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }
}
,
        );
        final body = await _readJsonObject(request);
        if (targetAccountId == null ||
            body == null ||
            body['username'] is! String ||
            (body['username'] as String).trim().isEmpty ||
            body['password'] is! String ||
            (body['password'] as String).isEmpty) {
          await _invalidRequest(request.response);
          return true;
        }
        await _service.setEmployeeCredentials(
          actorAccountId: actorAccountId,
          targetAccountId: targetAccountId,
          username: body['username'] as String,
          password: body['password'] as String,
        );
        await _noContent(request.response);
        return true;
      }

      if (request.method == 'PUT' &&
          RegExp(r'^/api/admin/accounts/[0-9]+/role
        final targetAccountId = _pathId(
          path,
          r'^/api/admin/accounts/([0-9]+)/role$',
        );
        final body = await _readJsonObject(request);
        if (targetAccountId == null ||
            body == null ||
            body['roleId'] is! int ||
            (body['roleId'] as int) <= 0) {
          await _invalidRequest(request.response);
          return true;
        }
        final assigned = await _service.assignAccountRole(
          actorAccountId: actorAccountId,
          targetAccountId: targetAccountId,
          roleId: body['roleId'] as int,
        );
        if (!assigned) {
          await _respond(request.response, HttpStatus.notFound, {
            'error': 'not_found',
          });
          return true;
        }
        await _respond(request.response, HttpStatus.ok, {'assigned': true});
        return true;
      }
    } on AdminAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
      return true;
    } on RoleManagementException {
      await _invalidRequest(request.response);
      return true;
    }
    return true;
  }

  Future<Map<String, dynamic>?> _readJsonObject(HttpRequest request) async {
    try {
      final decoded = jsonDecode(await utf8.decoder.bind(request).join());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  int? _pathId(String path, String pattern) {
    final match = RegExp(pattern).firstMatch(path);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  Future<void> _invalidRequest(HttpResponse response) {
    return _respond(response, HttpStatus.badRequest, {
      'error': 'invalid_request',
    });
  }

  Future<void> _respond(
    HttpResponse response,
    int statusCode,
    Map<String, Object?> body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }
}
).hasMatch(path) &&
            method == 'PUT') ||
        (RegExp(r'^/api/admin/accounts/[0-9]+/credentials
  }

  Future<bool> handle(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    if (!matches(request)) return false;

    try {
      final path = request.uri.path;
      if (request.method == 'GET' && path == '/api/admin/roles') {
        final roles = await _service.listRoles(actorAccountId: actorAccountId);
        await _respond(request.response, HttpStatus.ok, {
          'roles': [
            for (final role in roles)
              {
                'roleId': role.roleId,
                'roleKey': role.roleKey,
                'displayName': role.displayName,
                'isSystemRole': role.isSystemRole,
                'isStaffRole': role.isStaffRole,
              },
          ],
        });
        return true;
      }

      if (request.method == 'POST' && path == '/api/admin/roles') {
        final body = await _readJsonObject(request);
        if (body == null ||
            body['roleKey'] is! String ||
            body['displayName'] is! String) {
          await _invalidRequest(request.response);
          return true;
        }
        final roleId = await _service.createRole(
          actorAccountId: actorAccountId,
          roleKey: body['roleKey'] as String,
          displayName: body['displayName'] as String,
        );
        await _respond(request.response, HttpStatus.created, {'roleId': roleId});
        return true;
      }

      if (request.method == 'PATCH' &&
          RegExp(r'^/api/admin/roles/[0-9]+$').hasMatch(path)) {
        final roleId = _pathId(path, r'^/api/admin/roles/([0-9]+)$');
        final body = await _readJsonObject(request);
        if (roleId == null ||
            body == null ||
            body['displayName'] is! String) {
          await _invalidRequest(request.response);
          return true;
        }
        await _service.renameRole(
          actorAccountId: actorAccountId,
          roleId: roleId,
          displayName: body['displayName'] as String,
        );
        await _respond(request.response, HttpStatus.ok, {'updated': true});
        return true;
      }

      if (request.method == 'GET' && path == '/api/admin/permissions') {
        final permissions = await _service.listPermissions(
          actorAccountId: actorAccountId,
        );
        await _respond(request.response, HttpStatus.ok, {
          'permissions': [
            for (final permission in permissions)
              {
                'permissionId': permission.permissionId,
                'screenKey': permission.screenKey,
                'actionKey': permission.actionKey,
              },
          ],
        });
        return true;
      }

      if (request.method == 'PUT' &&
          RegExp(r'^/api/admin/roles/[0-9]+/permissions$').hasMatch(path)) {
        final roleId = _pathId(
          path,
          r'^/api/admin/roles/([0-9]+)/permissions$',
        );
        final body = await _readJsonObject(request);
        final rawPermissionIds = body?['permissionIds'];
        if (roleId == null ||
            rawPermissionIds is! List ||
            rawPermissionIds.any((id) => id is! int || id <= 0)) {
          await _invalidRequest(request.response);
          return true;
        }
        final permissionIds = rawPermissionIds.cast<int>();
        if (permissionIds.toSet().length != permissionIds.length) {
          await _invalidRequest(request.response);
          return true;
        }
        await _service.replaceRolePermissions(
          actorAccountId: actorAccountId,
          roleId: roleId,
          permissionIds: permissionIds,
        );
        await _respond(request.response, HttpStatus.ok, {'updated': true});
        return true;
      }

      if (request.method == 'PUT' &&
          RegExp(r'^/api/admin/accounts/[0-9]+/role$').hasMatch(path)) {
        final targetAccountId = _pathId(
          path,
          r'^/api/admin/accounts/([0-9]+)/role$',
        );
        final body = await _readJsonObject(request);
        if (targetAccountId == null ||
            body == null ||
            body['roleId'] is! int ||
            (body['roleId'] as int) <= 0) {
          await _invalidRequest(request.response);
          return true;
        }
        final assigned = await _service.assignAccountRole(
          actorAccountId: actorAccountId,
          targetAccountId: targetAccountId,
          roleId: body['roleId'] as int,
        );
        if (!assigned) {
          await _respond(request.response, HttpStatus.notFound, {
            'error': 'not_found',
          });
          return true;
        }
        await _respond(request.response, HttpStatus.ok, {'assigned': true});
        return true;
      }
    } on AdminAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
      return true;
    } on RoleManagementException {
      await _invalidRequest(request.response);
      return true;
    }
    return true;
  }

  Future<Map<String, dynamic>?> _readJsonObject(HttpRequest request) async {
    try {
      final decoded = jsonDecode(await utf8.decoder.bind(request).join());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  int? _pathId(String path, String pattern) {
    final match = RegExp(pattern).firstMatch(path);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  Future<void> _invalidRequest(HttpResponse response) {
    return _respond(response, HttpStatus.badRequest, {
      'error': 'invalid_request',
    });
  }

  Future<void> _respond(
    HttpResponse response,
    int statusCode,
    Map<String, Object?> body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }
}
).hasMatch(path) &&
            method == 'PUT');
  }

  Future<bool> handle(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    if (!matches(request)) return false;

    try {
      final path = request.uri.path;
      if (request.method == 'GET' && path == '/api/admin/roles') {
        final roles = await _service.listRoles(actorAccountId: actorAccountId);
        await _respond(request.response, HttpStatus.ok, {
          'roles': [
            for (final role in roles)
              {
                'roleId': role.roleId,
                'roleKey': role.roleKey,
                'displayName': role.displayName,
                'isSystemRole': role.isSystemRole,
                'isStaffRole': role.isStaffRole,
              },
          ],
        });
        return true;
      }

      if (request.method == 'POST' && path == '/api/admin/roles') {
        final body = await _readJsonObject(request);
        if (body == null ||
            body['roleKey'] is! String ||
            body['displayName'] is! String) {
          await _invalidRequest(request.response);
          return true;
        }
        final roleId = await _service.createRole(
          actorAccountId: actorAccountId,
          roleKey: body['roleKey'] as String,
          displayName: body['displayName'] as String,
        );
        await _respond(request.response, HttpStatus.created, {'roleId': roleId});
        return true;
      }

      if (request.method == 'PATCH' &&
          RegExp(r'^/api/admin/roles/[0-9]+$').hasMatch(path)) {
        final roleId = _pathId(path, r'^/api/admin/roles/([0-9]+)$');
        final body = await _readJsonObject(request);
        if (roleId == null ||
            body == null ||
            body['displayName'] is! String) {
          await _invalidRequest(request.response);
          return true;
        }
        await _service.renameRole(
          actorAccountId: actorAccountId,
          roleId: roleId,
          displayName: body['displayName'] as String,
        );
        await _respond(request.response, HttpStatus.ok, {'updated': true});
        return true;
      }

      if (request.method == 'GET' && path == '/api/admin/permissions') {
        final permissions = await _service.listPermissions(
          actorAccountId: actorAccountId,
        );
        await _respond(request.response, HttpStatus.ok, {
          'permissions': [
            for (final permission in permissions)
              {
                'permissionId': permission.permissionId,
                'screenKey': permission.screenKey,
                'actionKey': permission.actionKey,
              },
          ],
        });
        return true;
      }

      if (request.method == 'PUT' &&
          RegExp(r'^/api/admin/roles/[0-9]+/permissions$').hasMatch(path)) {
        final roleId = _pathId(
          path,
          r'^/api/admin/roles/([0-9]+)/permissions$',
        );
        final body = await _readJsonObject(request);
        final rawPermissionIds = body?['permissionIds'];
        if (roleId == null ||
            rawPermissionIds is! List ||
            rawPermissionIds.any((id) => id is! int || id <= 0)) {
          await _invalidRequest(request.response);
          return true;
        }
        final permissionIds = rawPermissionIds.cast<int>();
        if (permissionIds.toSet().length != permissionIds.length) {
          await _invalidRequest(request.response);
          return true;
        }
        await _service.replaceRolePermissions(
          actorAccountId: actorAccountId,
          roleId: roleId,
          permissionIds: permissionIds,
        );
        await _respond(request.response, HttpStatus.ok, {'updated': true});
        return true;
      }

      if (request.method == 'PUT' &&
          RegExp(r'^/api/admin/accounts/[0-9]+/role$').hasMatch(path)) {
        final targetAccountId = _pathId(
          path,
          r'^/api/admin/accounts/([0-9]+)/role$',
        );
        final body = await _readJsonObject(request);
        if (targetAccountId == null ||
            body == null ||
            body['roleId'] is! int ||
            (body['roleId'] as int) <= 0) {
          await _invalidRequest(request.response);
          return true;
        }
        final assigned = await _service.assignAccountRole(
          actorAccountId: actorAccountId,
          targetAccountId: targetAccountId,
          roleId: body['roleId'] as int,
        );
        if (!assigned) {
          await _respond(request.response, HttpStatus.notFound, {
            'error': 'not_found',
          });
          return true;
        }
        await _respond(request.response, HttpStatus.ok, {'assigned': true});
        return true;
      }
    } on AdminAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
      return true;
    } on RoleManagementException {
      await _invalidRequest(request.response);
      return true;
    }
    return true;
  }

  Future<Map<String, dynamic>?> _readJsonObject(HttpRequest request) async {
    try {
      final decoded = jsonDecode(await utf8.decoder.bind(request).join());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  int? _pathId(String path, String pattern) {
    final match = RegExp(pattern).firstMatch(path);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  Future<void> _invalidRequest(HttpResponse response) {
    return _respond(response, HttpStatus.badRequest, {
      'error': 'invalid_request',
    });
  }

  Future<void> _respond(
    HttpResponse response,
    int statusCode,
    Map<String, Object?> body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }
}
).hasMatch(path)) {
        final targetAccountId = _pathId(
          path,
          r'^/api/admin/accounts/([0-9]+)/role$',
        );
        final body = await _readJsonObject(request);
        if (targetAccountId == null ||
            body == null ||
            body['roleId'] is! int ||
            (body['roleId'] as int) <= 0) {
          await _invalidRequest(request.response);
          return true;
        }
        final assigned = await _service.assignAccountRole(
          actorAccountId: actorAccountId,
          targetAccountId: targetAccountId,
          roleId: body['roleId'] as int,
        );
        if (!assigned) {
          await _respond(request.response, HttpStatus.notFound, {
            'error': 'not_found',
          });
          return true;
        }
        await _respond(request.response, HttpStatus.ok, {'assigned': true});
        return true;
      }
    } on AdminAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
      return true;
    } on RoleManagementException {
      await _invalidRequest(request.response);
      return true;
    }
    return true;
  }

  Future<Map<String, dynamic>?> _readJsonObject(HttpRequest request) async {
    try {
      final decoded = jsonDecode(await utf8.decoder.bind(request).join());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  int? _pathId(String path, String pattern) {
    final match = RegExp(pattern).firstMatch(path);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  Future<void> _invalidRequest(HttpResponse response) {
    return _respond(response, HttpStatus.badRequest, {
      'error': 'invalid_request',
    });
  }

  Future<void> _respond(
    HttpResponse response,
    int statusCode,
    Map<String, Object?> body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }
}
).hasMatch(path) &&
            method == 'PUT') ||
        (RegExp(r'^/api/admin/accounts/[0-9]+/credentials
  }

  Future<bool> handle(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    if (!matches(request)) return false;

    try {
      final path = request.uri.path;
      if (request.method == 'GET' && path == '/api/admin/roles') {
        final roles = await _service.listRoles(actorAccountId: actorAccountId);
        await _respond(request.response, HttpStatus.ok, {
          'roles': [
            for (final role in roles)
              {
                'roleId': role.roleId,
                'roleKey': role.roleKey,
                'displayName': role.displayName,
                'isSystemRole': role.isSystemRole,
                'isStaffRole': role.isStaffRole,
              },
          ],
        });
        return true;
      }

      if (request.method == 'POST' && path == '/api/admin/roles') {
        final body = await _readJsonObject(request);
        if (body == null ||
            body['roleKey'] is! String ||
            body['displayName'] is! String) {
          await _invalidRequest(request.response);
          return true;
        }
        final roleId = await _service.createRole(
          actorAccountId: actorAccountId,
          roleKey: body['roleKey'] as String,
          displayName: body['displayName'] as String,
        );
        await _respond(request.response, HttpStatus.created, {'roleId': roleId});
        return true;
      }

      if (request.method == 'PATCH' &&
          RegExp(r'^/api/admin/roles/[0-9]+$').hasMatch(path)) {
        final roleId = _pathId(path, r'^/api/admin/roles/([0-9]+)$');
        final body = await _readJsonObject(request);
        if (roleId == null ||
            body == null ||
            body['displayName'] is! String) {
          await _invalidRequest(request.response);
          return true;
        }
        await _service.renameRole(
          actorAccountId: actorAccountId,
          roleId: roleId,
          displayName: body['displayName'] as String,
        );
        await _respond(request.response, HttpStatus.ok, {'updated': true});
        return true;
      }

      if (request.method == 'GET' && path == '/api/admin/permissions') {
        final permissions = await _service.listPermissions(
          actorAccountId: actorAccountId,
        );
        await _respond(request.response, HttpStatus.ok, {
          'permissions': [
            for (final permission in permissions)
              {
                'permissionId': permission.permissionId,
                'screenKey': permission.screenKey,
                'actionKey': permission.actionKey,
              },
          ],
        });
        return true;
      }

      if (request.method == 'PUT' &&
          RegExp(r'^/api/admin/roles/[0-9]+/permissions$').hasMatch(path)) {
        final roleId = _pathId(
          path,
          r'^/api/admin/roles/([0-9]+)/permissions$',
        );
        final body = await _readJsonObject(request);
        final rawPermissionIds = body?['permissionIds'];
        if (roleId == null ||
            rawPermissionIds is! List ||
            rawPermissionIds.any((id) => id is! int || id <= 0)) {
          await _invalidRequest(request.response);
          return true;
        }
        final permissionIds = rawPermissionIds.cast<int>();
        if (permissionIds.toSet().length != permissionIds.length) {
          await _invalidRequest(request.response);
          return true;
        }
        await _service.replaceRolePermissions(
          actorAccountId: actorAccountId,
          roleId: roleId,
          permissionIds: permissionIds,
        );
        await _respond(request.response, HttpStatus.ok, {'updated': true});
        return true;
      }

      if (request.method == 'PUT' &&
          RegExp(r'^/api/admin/accounts/[0-9]+/role$').hasMatch(path)) {
        final targetAccountId = _pathId(
          path,
          r'^/api/admin/accounts/([0-9]+)/role$',
        );
        final body = await _readJsonObject(request);
        if (targetAccountId == null ||
            body == null ||
            body['roleId'] is! int ||
            (body['roleId'] as int) <= 0) {
          await _invalidRequest(request.response);
          return true;
        }
        final assigned = await _service.assignAccountRole(
          actorAccountId: actorAccountId,
          targetAccountId: targetAccountId,
          roleId: body['roleId'] as int,
        );
        if (!assigned) {
          await _respond(request.response, HttpStatus.notFound, {
            'error': 'not_found',
          });
          return true;
        }
        await _respond(request.response, HttpStatus.ok, {'assigned': true});
        return true;
      }
    } on AdminAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
      return true;
    } on RoleManagementException {
      await _invalidRequest(request.response);
      return true;
    }
    return true;
  }

  Future<Map<String, dynamic>?> _readJsonObject(HttpRequest request) async {
    try {
      final decoded = jsonDecode(await utf8.decoder.bind(request).join());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  int? _pathId(String path, String pattern) {
    final match = RegExp(pattern).firstMatch(path);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  Future<void> _invalidRequest(HttpResponse response) {
    return _respond(response, HttpStatus.badRequest, {
      'error': 'invalid_request',
    });
  }

  Future<void> _respond(
    HttpResponse response,
    int statusCode,
    Map<String, Object?> body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }
}
).hasMatch(path) &&
            method == 'PUT');
  }

  Future<bool> handle(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    if (!matches(request)) return false;

    try {
      final path = request.uri.path;
      if (request.method == 'GET' && path == '/api/admin/roles') {
        final roles = await _service.listRoles(actorAccountId: actorAccountId);
        await _respond(request.response, HttpStatus.ok, {
          'roles': [
            for (final role in roles)
              {
                'roleId': role.roleId,
                'roleKey': role.roleKey,
                'displayName': role.displayName,
                'isSystemRole': role.isSystemRole,
                'isStaffRole': role.isStaffRole,
              },
          ],
        });
        return true;
      }

      if (request.method == 'POST' && path == '/api/admin/roles') {
        final body = await _readJsonObject(request);
        if (body == null ||
            body['roleKey'] is! String ||
            body['displayName'] is! String) {
          await _invalidRequest(request.response);
          return true;
        }
        final roleId = await _service.createRole(
          actorAccountId: actorAccountId,
          roleKey: body['roleKey'] as String,
          displayName: body['displayName'] as String,
        );
        await _respond(request.response, HttpStatus.created, {'roleId': roleId});
        return true;
      }

      if (request.method == 'PATCH' &&
          RegExp(r'^/api/admin/roles/[0-9]+$').hasMatch(path)) {
        final roleId = _pathId(path, r'^/api/admin/roles/([0-9]+)$');
        final body = await _readJsonObject(request);
        if (roleId == null ||
            body == null ||
            body['displayName'] is! String) {
          await _invalidRequest(request.response);
          return true;
        }
        await _service.renameRole(
          actorAccountId: actorAccountId,
          roleId: roleId,
          displayName: body['displayName'] as String,
        );
        await _respond(request.response, HttpStatus.ok, {'updated': true});
        return true;
      }

      if (request.method == 'GET' && path == '/api/admin/permissions') {
        final permissions = await _service.listPermissions(
          actorAccountId: actorAccountId,
        );
        await _respond(request.response, HttpStatus.ok, {
          'permissions': [
            for (final permission in permissions)
              {
                'permissionId': permission.permissionId,
                'screenKey': permission.screenKey,
                'actionKey': permission.actionKey,
              },
          ],
        });
        return true;
      }

      if (request.method == 'PUT' &&
          RegExp(r'^/api/admin/roles/[0-9]+/permissions$').hasMatch(path)) {
        final roleId = _pathId(
          path,
          r'^/api/admin/roles/([0-9]+)/permissions$',
        );
        final body = await _readJsonObject(request);
        final rawPermissionIds = body?['permissionIds'];
        if (roleId == null ||
            rawPermissionIds is! List ||
            rawPermissionIds.any((id) => id is! int || id <= 0)) {
          await _invalidRequest(request.response);
          return true;
        }
        final permissionIds = rawPermissionIds.cast<int>();
        if (permissionIds.toSet().length != permissionIds.length) {
          await _invalidRequest(request.response);
          return true;
        }
        await _service.replaceRolePermissions(
          actorAccountId: actorAccountId,
          roleId: roleId,
          permissionIds: permissionIds,
        );
        await _respond(request.response, HttpStatus.ok, {'updated': true});
        return true;
      }

      if (request.method == 'PUT' &&
          RegExp(r'^/api/admin/accounts/[0-9]+/role$').hasMatch(path)) {
        final targetAccountId = _pathId(
          path,
          r'^/api/admin/accounts/([0-9]+)/role$',
        );
        final body = await _readJsonObject(request);
        if (targetAccountId == null ||
            body == null ||
            body['roleId'] is! int ||
            (body['roleId'] as int) <= 0) {
          await _invalidRequest(request.response);
          return true;
        }
        final assigned = await _service.assignAccountRole(
          actorAccountId: actorAccountId,
          targetAccountId: targetAccountId,
          roleId: body['roleId'] as int,
        );
        if (!assigned) {
          await _respond(request.response, HttpStatus.notFound, {
            'error': 'not_found',
          });
          return true;
        }
        await _respond(request.response, HttpStatus.ok, {'assigned': true});
        return true;
      }
    } on AdminAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
      return true;
    } on RoleManagementException {
      await _invalidRequest(request.response);
      return true;
    }
    return true;
  }

  Future<Map<String, dynamic>?> _readJsonObject(HttpRequest request) async {
    try {
      final decoded = jsonDecode(await utf8.decoder.bind(request).join());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  int? _pathId(String path, String pattern) {
    final match = RegExp(pattern).firstMatch(path);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  Future<void> _invalidRequest(HttpResponse response) {
    return _respond(response, HttpStatus.badRequest, {
      'error': 'invalid_request',
    });
  }

  Future<void> _respond(
    HttpResponse response,
    int statusCode,
    Map<String, Object?> body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }
}
