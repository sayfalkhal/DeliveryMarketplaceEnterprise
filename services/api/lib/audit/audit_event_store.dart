import 'package:postgres/postgres.dart';

/// One immutable audit fact. It intentionally has no payload/details field.
final class AuditEvent {
  const AuditEvent({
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
}

/// Appends an audit fact using only account references and safe keys.
///
/// Callers must pass stable, application-defined operation/result keys. Never
/// pass request bodies, usernames, phone numbers, credentials, OTPs, tokens,
/// headers, or other user-supplied values. Read access belongs behind the
/// AuthorizationService and record-scope checks at the API boundary.
final class AuditEventStore {
  const AuditEventStore(this._connection);

  final Connection _connection;

  Future<AuditEvent> append({
    int? actorAccountId,
    int? subjectAccountId,
    required String operationKey,
    required String resultKey,
  }) async {
    if (actorAccountId != null && actorAccountId <= 0) {
      throw ArgumentError.value(
        actorAccountId,
        'actorAccountId',
        'must be a positive account ID',
      );
    }
    if (subjectAccountId != null && subjectAccountId <= 0) {
      throw ArgumentError.value(
        subjectAccountId,
        'subjectAccountId',
        'must be a positive account ID',
      );
    }
    _validateKey(operationKey, 'operationKey');
    _validateKey(resultKey, 'resultKey');

    final rows = await _connection.execute(
      Sql.named('''
        INSERT INTO audit_events
          (actor_account_id, subject_account_id, operation_key, result_key)
        VALUES
          (@actorAccountId, @subjectAccountId, @operationKey, @resultKey)
        RETURNING event_id, actor_account_id, subject_account_id,
                  operation_key, occurred_at, result_key
      '''),
      parameters: {
        'actorAccountId': actorAccountId,
        'subjectAccountId': subjectAccountId,
        'operationKey': operationKey,
        'resultKey': resultKey,
      },
    );

    final row = rows.single;
    return AuditEvent(
      eventId: row[0] as int,
      actorAccountId: row[1] as int?,
      subjectAccountId: row[2] as int?,
      operationKey: row[3] as String,
      occurredAt: (row[4] as DateTime).toUtc(),
      resultKey: row[5] as String,
    );
  }
}

void _validateKey(String value, String name) {
  if (value.length > 128 ||
      !RegExp(r'^[a-z][a-z0-9._-]*$').hasMatch(value)) {
    throw ArgumentError.value(
      value,
      name,
      'must be a lowercase application-defined key',
    );
  }
}
