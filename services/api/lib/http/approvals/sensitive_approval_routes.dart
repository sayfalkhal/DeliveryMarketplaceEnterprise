import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/approvals/sensitive_approval_service.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';

/// HTTP boundary for generic approval workflow requests.
///
/// It only stores/returns opaque operation and record references; there is no
/// API here that applies an approved change to the target record.
final class SensitiveApprovalRoutes {
  const SensitiveApprovalRoutes(this._service);

  final SensitiveApprovalService _service;

  bool matches(HttpRequest request) {
    final path = request.uri.path;
    final method = request.method;
    return (path == '/api/admin/approvals' &&
            (method == 'GET' || method == 'POST')) ||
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
                'requesterAccountId': item.requesterAccountId,
                'requestedAt': item.requestedAt.toUtc().toIso8601String(),
              },
          ],
        });
        return true;
      }

      if (request.method == 'POST' &&
          request.uri.path == '/api/admin/approvals') {
        final body = await _readJsonObject(request);
        if (body == null ||
            body.keys.toSet().length != 3 ||
            !body.keys.toSet().containsAll({
              'operationKey',
              'targetResourceKey',
              'targetRecordKey',
            }) ||
            body['operationKey'] is! String ||
            body['targetResourceKey'] is! String ||
            body['targetRecordKey'] is! String ||
            (body['operationKey'] as String).trim().isEmpty ||
            (body['targetResourceKey'] as String).trim().isEmpty ||
            (body['targetRecordKey'] as String).trim().isEmpty) {
          await _invalidRequest(request.response);
          return true;
        }

        final approvalId = await _service.request(
          requesterAccountId: claims.accountId,
          operationKey: body['operationKey'] as String,
          targetResourceKey: body['targetResourceKey'] as String,
          targetRecordKey: body['targetRecordKey'] as String,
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
  final match = RegExp(r'^/api/admin/approvals/([0-9]+)/review$').firstMatch(path);
  final approvalId = match == null ? null : int.tryParse(match.group(1)!);
  return approvalId != null && approvalId > 0 ? approvalId : null;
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
