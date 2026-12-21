import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:postgres/postgres.dart';

import 'suspicious_event_policy.dart';

/// A fixed, privacy-safe projection of an immutable audit event.
///
/// Only account references, application-defined keys, and the database time
/// are returned. No request payload, credentials, OTP, token, username, phone,
/// or other free-form user data is available on this model.
final class PrivacySafeSuspiciousEvent {
  const PrivacySafeSuspiciousEvent({
    required this.eventId,
    required this.actorAccountId,
    required this.subjectAccountId,
    required this.operationKey,
    required this.occurredAt,
    required this.resultKey,
  });

  final int eventId;
  final int? actorAccountId;
  final int? subjectAccountId;
  final String operationKey;
  final DateTime occurredAt;
  final String resultKey;

  Map<String, Object?> toJson() => {
    'eventId': eventId,
    'actorAccountId': actorAccountId,
    'subjectAccountId': subjectAccountId,
    'operationKey': operationKey,
    'occurredAt': occurredAt.toUtc().toIso8601String(),
    'resultKey': resultKey,
  };
}

/// Read-only, fail-closed API for reviewing configured suspicious audit events.
///
/// The caller passes claims returned by the server's bearer middleware.
final class SuspiciousEventsApi {
  SuspiciousEventsApi({
    required Connection connection,
    required AuthorizationService authorization,
    required AuditEventStore auditEvents,
    required SuspiciousEventPolicy policy,
    required String reviewScreenKey,
    required String eventResourceKey,
  }) : _connection = connection,
       _authorization = authorization,
       _auditEvents = auditEvents,
       _policy = policy,
       _reviewScreenKey = _requireKey(reviewScreenKey, 'reviewScreenKey'),
       _eventResourceKey = _requireKey(eventResourceKey, 'eventResourceKey');

  static const path = '/api/admin/security/suspicious-events';
  static const auditOperationKey = 'admin.audit.suspicious_events.list';

  final Connection _connection;
  final AuthorizationService _authorization;
  final AuditEventStore _auditEvents;
  final SuspiciousEventPolicy _policy;
  final String _reviewScreenKey;
  final String _eventResourceKey;

  Future<List<PrivacySafeSuspiciousEvent>> list({
    required SessionClaims claims,
  }) async {
    _requireEmployee(claims);
    final canView = await _authorization.allowsAction(
      accountId: claims.accountId,
      screenKey: _reviewScreenKey,
      action: AuthorizationAction.view,
    );
    if (!canView) throw const _SuspiciousReviewForbidden();
    return _queryVisibleEvents(claims: claims);
  }

  /// Reads one requested event only after an exact record-scope check.
  ///
  /// An out-of-scope event request is forbidden before its audit row is read.
  /// A scoped ID that is absent or is not classified for review returns null.
  Future<PrivacySafeSuspiciousEvent?> getById({
    required SessionClaims claims,
    required int eventId,
  }) async {
    _requireEmployee(claims);
    if (eventId <= 0) throw const FormatException('Invalid event ID.');

    final canViewRecord = await _authorization.allowsRecordAction(
      accountId: claims.accountId,
      screenKey: _reviewScreenKey,
      action: AuthorizationAction.view,
      resourceKey: _eventResourceKey,
      recordKey: eventId.toString(),
    );
    if (!canViewRecord) throw const _SuspiciousReviewForbidden();

    final events = await _queryVisibleEvents(
      claims: claims,
      eventId: eventId,
    );
    return events.isEmpty ? null : events.single;
  }

  void _requireEmployee(SessionClaims claims) {
    if (claims.principalKind != SessionPrincipalKind.employee) {
      throw const _SuspiciousReviewUnauthorized();
    }
  }

  Future<List<PrivacySafeSuspiciousEvent>> _queryVisibleEvents({
    required SessionClaims claims,
    int? eventId,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT e.event_id, e.actor_account_id, e.subject_account_id,
               e.operation_key, e.occurred_at, e.result_key
        FROM audit_events AS e
        WHERE e.operation_key = ANY(@operationKeys)
          AND e.operation_key <> @reviewAuditOperationKey
          AND (@eventId:int8 IS NULL OR e.event_id = @eventId:int8)
          AND EXISTS (
            SELECT 1
            FROM account_resource_scopes AS scope
            WHERE scope.account_id = @actorAccountId
              AND scope.resource_key = @eventResourceKey
              AND scope.record_key = e.event_id::text
          )
          AND EXISTS (
            SELECT 1
            FROM accounts AS reviewer
            INNER JOIN roles AS r ON r.role_id = reviewer.role_id
            INNER JOIN role_permission_grants AS g
              ON g.role_id = r.role_id
            INNER JOIN permissions AS p
              ON p.permission_id = g.permission_id
            WHERE reviewer.account_id = @actorAccountId
              AND p.screen_key = @reviewScreenKey
              AND p.action_key = @viewAction
          )
        ORDER BY e.occurred_at DESC, e.event_id DESC
      '''),
      parameters: {
        'actorAccountId': claims.accountId,
        'eventResourceKey': _eventResourceKey,
        'reviewScreenKey': _reviewScreenKey,
        'viewAction': AuthorizationAction.view.name,
        'operationKeys': _policy.operationKeys.toList(growable: false),
        'reviewAuditOperationKey': auditOperationKey,
        'eventId': eventId,
      },
    );

    return rows
        .map(
          (row) => PrivacySafeSuspiciousEvent(
            eventId: row[0] as int,
            actorAccountId: row[1] as int?,
            subjectAccountId: row[2] as int?,
            operationKey: row[3] as String,
            occurredAt: (row[4] as DateTime).toUtc(),
            resultKey: row[5] as String,
          ),
        )
        .toList(growable: false);
  }

  /// Handles only this read-only path; returns false for other paths.
  ///
  /// Exactly one allowlisted audit outcome is appended for each matching
  /// request. Response data is sent only after that append succeeds.
  Future<bool> handle(
    HttpRequest request, {
    required SessionClaims? claims,
  }) async {
    if (request.uri.path != path) return false;

    var statusCode = HttpStatus.internalServerError;
    Map<String, Object?> body = const {'error': 'internal_server_error'};
    var resultKey = 'failure';

    try {
      if (claims == null) {
        statusCode = HttpStatus.unauthorized;
        body = const {'error': 'unauthorized'};
        resultKey = 'denied';
      } else if (claims.principalKind != SessionPrincipalKind.employee) {
        statusCode = HttpStatus.unauthorized;
        body = const {'error': 'unauthorized'};
        resultKey = 'denied';
      } else if (request.method != 'GET') {
        statusCode = HttpStatus.methodNotAllowed;
        body = const {'error': 'method_not_allowed'};
        resultKey = 'denied';
      } else {
        final eventIdValues = request.uri.queryParametersAll['eventId'];
        if (request.uri.queryParametersAll.keys.any(
              (key) => key != 'eventId',
            ) ||
            (eventIdValues != null && eventIdValues.length != 1)) {
          statusCode = HttpStatus.badRequest;
          body = const {'error': 'invalid_request'};
        } else if (eventIdValues != null) {
          final eventId = int.tryParse(eventIdValues.single);
          if (eventId == null || eventId <= 0) {
            statusCode = HttpStatus.badRequest;
            body = const {'error': 'invalid_request'};
          } else {
            final event = await getById(claims: claims, eventId: eventId);
            if (event == null) {
              statusCode = HttpStatus.notFound;
              body = const {'error': 'not_found'};
            } else {
              statusCode = HttpStatus.ok;
              body = {'event': event.toJson()};
              resultKey = 'success';
            }
          }
        } else {
          final events = await list(claims: claims);
          statusCode = HttpStatus.ok;
          body = {'events': [for (final event in events) event.toJson()]};
          resultKey = 'success';
        }
      }
    } on _SuspiciousReviewUnauthorized {
      statusCode = HttpStatus.unauthorized;
      body = const {'error': 'unauthorized'};
      resultKey = 'denied';
    } on _SuspiciousReviewForbidden {
      statusCode = HttpStatus.forbidden;
      body = const {'error': 'forbidden'};
      resultKey = 'denied';
    } on FormatException {
      statusCode = HttpStatus.badRequest;
      body = const {'error': 'invalid_request'};
      resultKey = 'failure';
    } catch (_) {
      statusCode = HttpStatus.internalServerError;
      body = const {'error': 'internal_server_error'};
      resultKey = 'failure';
    }

    try {
      await _auditEvents.append(
        actorAccountId: claims?.accountId,
        operationKey: auditOperationKey,
        resultKey: resultKey,
      );
    } catch (_) {
      statusCode = HttpStatus.internalServerError;
      body = const {'error': 'internal_server_error'};
    }

    await _respond(request.response, statusCode, body);
    return true;
  }
}

String _requireKey(String value, String name) {
  if (value.trim().isEmpty) {
    throw ArgumentError.value(value, name, 'must be configured.');
  }
  return value;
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

final class _SuspiciousReviewUnauthorized implements Exception {
  const _SuspiciousReviewUnauthorized();
}

final class _SuspiciousReviewForbidden implements Exception {
  const _SuspiciousReviewForbidden();
}
