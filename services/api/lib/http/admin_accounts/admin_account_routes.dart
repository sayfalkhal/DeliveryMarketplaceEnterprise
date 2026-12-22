import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/admin/admin_account_management_service.dart';
import 'package:delivery_marketplace_api/approvals/sensitive_approval_service.dart';

final class AdminAccountRoutes {
  const AdminAccountRoutes(this._service);

  final AdminAccountManagementService _service;

  bool matches(HttpRequest request) {
    final method = request.method;
    final path = request.uri.path;
    return (path == '/api/admin/roles' &&
            (method == 'GET' || method == 'POST')) ||
        (path == '/api/admin/auth/permissions' && method == 'GET') ||
        (path == '/api/admin/accounts/creation-options' && method == 'GET') ||
        (path == '/api/admin/accounts' &&
            (method == 'GET' || method == 'POST')) ||
        (path == '/api/admin/permissions' && method == 'GET') ||
        (RegExp(r'^/api/admin/roles/[0-9]+$').hasMatch(path) &&
            method == 'PATCH') ||
        (RegExp(r'^/api/admin/roles/[0-9]+/permissions$').hasMatch(path) &&
            method == 'GET') ||
        (RegExp(r'^/api/admin/roles/[0-9]+/permissions$').hasMatch(path) &&
            method == 'PUT') ||
        (RegExp(r'^/api/admin/accounts/[0-9]+/role$').hasMatch(path) &&
            method == 'PUT') ||
        (RegExp(r'^/api/admin/accounts/[0-9]+/credentials$').hasMatch(path) &&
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

      if (request.method == 'GET' && path == '/api/admin/auth/permissions') {
        final permissions = await _service.listCurrentPermissions(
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

      if (request.method == 'GET' && path == '/api/admin/accounts') {
        final accounts = await _service.listAccounts(
          actorAccountId: actorAccountId,
        );
        await _respond(request.response, HttpStatus.ok, {
          'accounts': [
            for (final account in accounts)
              {
                'accountId': account.accountId,
                'status': account.status,
                'roleId': account.roleId,
                'roleKey': account.roleKey,
                'roleName': account.roleName,
              },
          ],
        });
        return true;
      }

      if (request.method == 'GET' &&
          path == '/api/admin/accounts/creation-options') {
        final options = await _service.staffAccountCreationOptions(
          actorAccountId: actorAccountId,
        );
        await _respond(request.response, HttpStatus.ok, {
          'statuses': options.statuses,
          'roles': [
            for (final role in options.roles)
              {
                'roleId': role.roleId,
                'roleKey': role.roleKey,
                'displayName': role.displayName,
              },
          ],
        });
        return true;
      }

      if (request.method == 'POST' && path == '/api/admin/accounts') {
        final body = await _readJsonObject(request);
        if (body == null ||
            body.keys.toSet().length != 2 ||
            !body.keys.toSet().containsAll({'roleId', 'status'}) ||
            body['roleId'] is! int ||
            (body['roleId'] as int) <= 0 ||
            body['status'] is! String ||
            (body['status'] as String).trim().isEmpty) {
          await _invalidRequest(request.response);
          return true;
        }
        final account = await _service.createStaffAccount(
          actorAccountId: actorAccountId,
          roleId: body['roleId'] as int,
          status: body['status'] as String,
        );
        await _respond(request.response, HttpStatus.created, {
          'accountId': account.accountId,
          'status': account.status,
          'roleId': account.roleId,
          'roleKey': account.roleKey,
          'roleName': account.roleName,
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
        await _respond(request.response, HttpStatus.created, {
          'roleId': roleId,
        });
        return true;
      }

      if (request.method == 'PATCH' &&
          RegExp(r'^/api/admin/roles/[0-9]+$').hasMatch(path)) {
        final roleId = _pathId(path, r'^/api/admin/roles/([0-9]+)$');
        final body = await _readJsonObject(request);
        if (roleId == null || body == null || body['displayName'] is! String) {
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

      if (request.method == 'GET' &&
          RegExp(r'^/api/admin/roles/[0-9]+/permissions$').hasMatch(path)) {
        final roleId = _pathId(
          path,
          r'^/api/admin/roles/([0-9]+)/permissions$',
        );
        if (roleId == null) {
          await _invalidRequest(request.response);
          return true;
        }
        final permissions = await _service.listRolePermissions(
          actorAccountId: actorAccountId,
          roleId: roleId,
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
          RegExp(r'^/api/admin/accounts/[0-9]+/credentials$').hasMatch(path)) {
        final targetAccountId = _pathId(
          path,
          r'^/api/admin/accounts/([0-9]+)/credentials$',
        );
        final body = await _readJsonObject(request);
        if (targetAccountId == null ||
            body == null ||
            body['username'] is! String ||
            (body['username'] as String).trim().isEmpty ||
            body['password'] is! String ||
            (body['password'] as String).isEmpty ||
            body['approvalId'] is! int ||
            (body['approvalId'] as int) <= 0) {
          await _invalidRequest(request.response);
          return true;
        }
        await _service.setEmployeeCredentials(
          actorAccountId: actorAccountId,
          targetAccountId: targetAccountId,
          username: body['username'] as String,
          password: body['password'] as String,
          approvalId: body['approvalId'] as int,
        );
        await _noContent(request.response);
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
    } on ApprovalConflictException {
      await _respond(request.response, HttpStatus.conflict, {
        'error': 'conflict',
      });
      return true;
    } on ApprovalAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
      return true;
    } on RoleManagementConflictException {
      if (!await _recordOutcome(request, actorAccountId, 'failure')) {
        await _serviceUnavailable(request.response);
        return true;
      }
      await _respond(request.response, HttpStatus.conflict, {
        'error': 'conflict',
      });
      return true;
    } on EmployeeUsernameConflictException {
      if (!await _recordOutcome(request, actorAccountId, 'failure')) {
        await _serviceUnavailable(request.response);
        return true;
      }
      await _respond(request.response, HttpStatus.conflict, {
        'error': 'conflict',
      });
      return true;
    } on AdminAuthorizationException {
      if (!await _recordOutcome(request, actorAccountId, 'denied')) {
        await _serviceUnavailable(request.response);
        return true;
      }
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
      return true;
    } on RoleManagementException {
      if (!await _recordOutcome(request, actorAccountId, 'failure')) {
        await _serviceUnavailable(request.response);
        return true;
      }
      await _invalidRequest(request.response);
      return true;
    } catch (_) {
      await _serviceUnavailable(request.response);
      return true;
    }
    return true;
  }

  Future<bool> _recordOutcome(
    HttpRequest request,
    int actorAccountId,
    String resultKey,
  ) async {
    final operationKey = _operationKey(request);
    if (operationKey == null) return true;
    try {
      await _service.recordOutcome(
        actorAccountId: actorAccountId,
        operationKey: operationKey,
        resultKey: resultKey,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  String? _operationKey(HttpRequest request) {
    final path = request.uri.path;
    if (path == '/api/admin/accounts' && request.method == 'GET') {
      return 'admin.account.list';
    }
    if (path == '/api/admin/accounts' && request.method == 'POST') {
      return 'admin.account.create';
    }
    if (path == '/api/admin/roles' && request.method == 'GET') {
      return 'admin.role.list';
    }
    if (path == '/api/admin/roles' && request.method == 'POST') {
      return 'admin.role.create';
    }
    if (RegExp(r'^/api/admin/roles/[0-9]+$').hasMatch(path) &&
        request.method == 'PATCH') {
      return 'admin.role.rename';
    }
    if (RegExp(r'^/api/admin/roles/[0-9]+/permissions$').hasMatch(path) &&
        request.method == 'PUT') {
      return 'admin.role.permissions.replace';
    }
    if (RegExp(r'^/api/admin/roles/[0-9]+/permissions$').hasMatch(path) &&
        request.method == 'GET') {
      return 'admin.role.permissions.list';
    }
    if (RegExp(r'^/api/admin/accounts/[0-9]+/role$').hasMatch(path) &&
        request.method == 'PUT') {
      return 'admin.account.role.assign';
    }
    if (RegExp(r'^/api/admin/accounts/[0-9]+/credentials$').hasMatch(path) &&
        request.method == 'PUT') {
      return 'admin.account.credentials.set';
    }
    return null;
  }

  Future<void> _serviceUnavailable(HttpResponse response) => _respond(
    response,
    HttpStatus.internalServerError,
    {'error': 'service_unavailable'},
  );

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
