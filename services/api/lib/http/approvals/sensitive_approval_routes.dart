import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/admin/admin_account_management_service.dart';
import 'package:delivery_marketplace_api/approvals/sensitive_approval_service.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';

/// HTTP boundary for approval workflows and the employee credential flow.
/// Credential approval requests store only the requested username and
/// nonsecret account/credential version data; password material is accepted
/// later by the authenticated execution route and never enters this service.
final class SensitiveApprovalRoutes {
  const SensitiveApprovalRoutes(this._service, this._adminAccounts);

  final SensitiveApprovalService _service;
  final AdminAccountManagementService _adminAccounts;

  bool matches(HttpRequest request) {
    final path = request.uri.path;
    final method = request.method;
    return (path == '/api/admin/approvals' &&
            (method == 'GET' || method == 'POST')) ||
        (path == '/api/admin/approvals/mine' && method == 'GET') ||
        (method == 'POST' &&
            RegExp(r'^/api/admin/accounts/[0-9]+/credentials/approval$')
                .hasMatch(path)) ||
        (method == 'POST' &&
            RegExp(r'^/api/admin/approvals/[0-9]+/review$').hasMatch(path));
  }

  Future<bool> handle(
    HttpRequest request, {
    required SessionClaims claims,
  }) async {
    if (!matches(request)) return false;
    if (claims.principalKind != SessionPrincipalKind.employee) {
      await _respond(request.response, HttpStatus.unauthorized, {
        'error': 'unauthorized',
      });
      return true;
    }

    if (request.uri.queryParametersAll.isNotEmpty) {
      await _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
      return true;
    }

    try {
      if (request.method == 'GET' &&
          request.uri.path == '/api/admin/approvals') {
        final requests = await _service.listPending(
          reviewerAccountId: claims.accountId,
        );
        await _respond(request.response, HttpStatus.ok, {
          'requests': [
            for (final item in requests)
              {
                'approvalId': item.approvalId,
                'operationKey': item.operationKey,
                'targetResourceKey': item.targetResourceKey,
                'targetRecordKey': item.targetRecordKey,
                'operationParameters': item.operationParameters,
                'requesterAccountId': item.requesterAccountId,
                'requestedAt': item.requestedAt.toUtc().toIso8601String(),
              },
          ],
        });
        return true;
      }

      if (request.method == 'GET' &&
          request.uri.path == '/api/admin/approvals/mine') {
        final requests = await _service.listMine(
          requesterAccountId: claims.accountId,
        );
        await _respond(request.response, HttpStatus.ok, {
          'requests': [
            for (final item in requests)
              {
                'approvalId': item.approvalId,
                'operationKey': item.operationKey,
                'targetAccountId':
                    item.operationKey == 'admin.account.credentials.set'
                    ? int.tryParse(item.targetRecordKey)
                    : null,
                'username': item.operationKey == 'admin.account.credentials.set'
                    ? item.operationParameters['username']
                    : null,
                'status': item.status,
                'requestedAt': item.requestedAt.toUtc().toIso8601String(),
                'reviewerAccountId': item.reviewerAccountId,
                'reviewedAt': item.reviewedAt?.toUtc().toIso8601String(),
              },
          ],
        });
        return true;
      }

      if (request.method == 'POST' &&
          RegExp(r'^/api/admin/accounts/[0-9]+/credentials/approval$')
              .hasMatch(request.uri.path)) {
        final body = await _readJsonObject(request);
        final targetAccountId = _accountIdFromCredentialApprovalPath(
          request.uri.path,
        );
        final username = body?['username'];
        if (targetAccountId == null ||
            body == null ||
            body.keys.toSet().length != 1 ||
            username is! String ||
            username.trim().isEmpty) {
          await _invalidRequest(request.response);
          return true;
        }
        final approvalId = await _adminAccounts
            .requestEmployeeCredentialApproval(
              actorAccountId: claims.accountId,
              targetAccountId: targetAccountId,
              username: username,
            );
        await _respond(request.response, HttpStatus.created, {
          'approvalId': approvalId,
        });
        return true;
      }

      if (request.method == 'POST' &&
          request.uri.path == '/api/admin/approvals') {
        final body = await _readJsonObject(request);
        if (body == null ||
            body.keys.toSet().length != 4 ||
            !body.keys.toSet().containsAll({
              'operationKey',
              'targetResourceKey',
              'targetRecordKey',
              'operationParameters',
            }) ||
            body['operationKey'] is! String ||
            body['targetResourceKey'] is! String ||
            body['targetRecordKey'] is! String ||
            body['operationParameters'] is! Map<String, dynamic> ||
            (body['operationKey'] as String).trim().isEmpty ||
            (body['targetResourceKey'] as String).trim().isEmpty ||
            (body['targetRecordKey'] as String).trim().isEmpty ||
            body['operationKey'] == 'admin.account.credentials.set') {
          await _invalidRequest(request.response);
          return true;
        }
        final operationParameters =
            body['operationParameters'] as Map<String, dynamic>;
        final approvalId = await _service.request(
          requesterAccountId: claims.accountId,
          operationKey: body['operationKey'] as String,
          targetResourceKey: body['targetResourceKey'] as String,
          targetRecordKey: body['targetRecordKey'] as String,
          operationParameters: operationParameters,
        );
        await _respond(request.response, HttpStatus.created, {
          'approvalId': approvalId,
        });
        return true;
      }

      final approvalId = _approvalIdFromReviewPath(request.uri.path);
      if (approvalId == null) {
        await _respond(request.response, HttpStatus.notFound, {
          'error': 'not_found',
        });
        return true;
      }
      final body = await _readJsonObject(request);
      if (body == null ||
          body.keys.toSet().length != 1 ||
          !body.keys.toSet().contains('decision') ||
          (body['decision'] != 'approve' && body['decision'] != 'reject')) {
        await _invalidRequest(request.response);
        return true;
      }

      await _service.review(
        reviewerAccountId: claims.accountId,
        approvalId: approvalId,
        approve: body['decision'] == 'approve',
      );
      await _respond(request.response, HttpStatus.ok, {'reviewed': true});
      return true;
    } on ApprovalAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
    } on AdminAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
    } on ApprovalConflictException {
      await _respond(request.response, HttpStatus.conflict, {
        'error': 'conflict',
      });
    } on ApprovalValidationException {
      await _invalidRequest(request.response);
    } catch (_) {
      await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_server_error',
      });
    }
    return true;
  }
}

int? _approvalIdFromReviewPath(String path) {
  final match = RegExp(r'^/api/admin/approvals/([0-9]+)/review$')
      .firstMatch(path);
  final approvalId = match == null ? null : int.tryParse(match.group(1)!);
  return approvalId != null && approvalId > 0 ? approvalId : null;
}

int? _accountIdFromCredentialApprovalPath(String path) {
  final match = RegExp(r'^/api/admin/accounts/([0-9]+)/credentials/approval$')
      .firstMatch(path);
  final accountId = match == null ? null : int.tryParse(match.group(1)!);
  return accountId != null && accountId > 0 ? accountId : null;
}

Future<Map<String, dynamic>?> _readJsonObject(HttpRequest request) async {
  try {
    final Object? decoded = jsonDecode(await utf8.decoder.bind(request).join());
    return decoded is Map<String, dynamic> ? decoded : null;
  } catch (_) {
    return null;
  }
}

Future<void> _invalidRequest(HttpResponse response) =>
    _respond(response, HttpStatus.badRequest, {'error': 'invalid_request'});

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
