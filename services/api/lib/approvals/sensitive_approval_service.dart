import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:postgres/postgres.dart';

/// Opaque request data for a sensitive operation. It contains references only,
/// never an operation payload or credential.
final class ApprovalRequest {
  const ApprovalRequest({
    required this.approvalId,
    required this.operationKey,
    required this.targetResourceKey,
    required this.targetRecordKey,
    required this.requesterAccountId,
    required this.requestedAt,
    required this.status,
    required this.reviewerAccountId,
    required this.reviewedAt,
  });

  final int approvalId;
  final String operationKey;
  final String targetResourceKey;
  final String targetRecordKey;
  final int requesterAccountId;
  final DateTime requestedAt;
  final String status;
  final int? reviewerAccountId;
  final DateTime? reviewedAt;
}

/// Every authorization decision is supplied by the application composition
/// root. No approver role, operation list, or self-review rule is assumed here.
abstract interface class ApprovalPolicy {
  Future<bool> canRequest({
    required int requesterAccountId,
    required String operationKey,
    required String targetResourceKey,
    required String targetRecordKey,
  });

  Future<bool> canListPending({required int reviewerAccountId});

  Future<bool> canViewRequest({
    required int reviewerAccountId,
    required ApprovalRequest request,
  });

  Future<bool> canReview({
    required int reviewerAccountId,
    required ApprovalRequest request,
  });
}

final class ApprovalAuthorizationException implements Exception {
  const ApprovalAuthorizationException();
}

final class ApprovalConflictException implements Exception {
  const ApprovalConflictException();
}

final class ApprovalValidationException implements Exception {
  const ApprovalValidationException();
}

/// Stores and reviews approval requests. This service deliberately has no
/// operation executor: an approved record cannot mutate account or business
/// data until a separately approved policy and executor are added.
final class SensitiveApprovalService {
  SensitiveApprovalService({
    required Connection connection,
    required ApprovalPolicy policy,
    required AuditEventStore auditEvents,
  }) : _connection = connection,
       _policy = policy,
       _auditEvents = auditEvents;

  final Connection _connection;
  final ApprovalPolicy _policy;
  final AuditEventStore _auditEvents;

  Future<int> request({
    required int requesterAccountId,
    required String operationKey,
    required String targetResourceKey,
    required String targetRecordKey,
  }) async {
    if (requesterAccountId <= 0 ||
        operationKey.trim().isEmpty ||
        targetResourceKey.trim().isEmpty ||
        targetRecordKey.trim().isEmpty) {
      throw const ApprovalValidationException();
    }

    final permitted = await _policy.canRequest(
      requesterAccountId: requesterAccountId,
      operationKey: operationKey,
      targetResourceKey: targetResourceKey,
      targetRecordKey: targetRecordKey,
    );
    if (!permitted) {
      await _auditEvents.append(
        actorAccountId: requesterAccountId,
        operationKey: 'admin.approval.request',
        resultKey: 'denied',
      );
      throw const ApprovalAuthorizationException();
    }

    try {
      return await _connection.runTx<int>((transaction) async {
        final audit = await _auditEvents.appendInTransaction(
          transaction,
          actorAccountId: requesterAccountId,
          operationKey: 'admin.approval.request',
          resultKey: 'success',
        );
        final rows = await transaction.execute(
          Sql.named('''
            INSERT INTO sensitive_approval_requests
              (operation_key, target_resource_key, target_record_key,
               requester_account_id, status, request_audit_event_id)
            VALUES
              (@operationKey, @targetResourceKey, @targetRecordKey,
               @requesterAccountId, 'pending', @auditEventId)
            RETURNING approval_id
          '''),
          parameters: {
            'operationKey': operationKey,
            'targetResourceKey': targetResourceKey,
            'targetRecordKey': targetRecordKey,
            'requesterAccountId': requesterAccountId,
            'auditEventId': audit.eventId,
          },
        );
        return rows.single[0] as int;
      });
    } catch (_) {
      await _auditEvents.append(
        actorAccountId: requesterAccountId,
        operationKey: 'admin.approval.request',
        resultKey: 'failure',
      );
      rethrow;
    }
  }

  Future<List<ApprovalRequest>> listPending({
    required int reviewerAccountId,
  }) async {
    if (reviewerAccountId <= 0) throw const ApprovalValidationException();
    if (!await _policy.canListPending(reviewerAccountId: reviewerAccountId)) {
      await _auditEvents.append(
        actorAccountId: reviewerAccountId,
        operationKey: 'admin.approval.list',
        resultKey: 'denied',
      );
      throw const ApprovalAuthorizationException();
    }

    try {
      final rows = await _connection.execute(
        '''
          SELECT approval_id, operation_key, target_resource_key,
                 target_record_key, requester_account_id, requested_at,
                 status, reviewer_account_id, reviewed_at
          FROM sensitive_approval_requests
          WHERE status = 'pending'
          ORDER BY requested_at, approval_id
        ''',
      );
      final visible = <ApprovalRequest>[];
      for (final row in rows) {
        final request = _requestFromRow(row);
        if (await _policy.canViewRequest(
          reviewerAccountId: reviewerAccountId,
          request: request,
        )) {
          visible.add(request);
        }
      }
      await _auditEvents.append(
        actorAccountId: reviewerAccountId,
        operationKey: 'admin.approval.list',
        resultKey: 'success',
      );
      return visible;
    } catch (_) {
      await _auditEvents.append(
        actorAccountId: reviewerAccountId,
        operationKey: 'admin.approval.list',
        resultKey: 'failure',
      );
      rethrow;
    }
  }

  Future<void> review({
    required int reviewerAccountId,
    required int approvalId,
    required bool approve,
  }) async {
    if (reviewerAccountId <= 0 || approvalId <= 0) {
      throw const ApprovalValidationException();
    }

    try {
      await _connection.runTx<void>((transaction) async {
        final rows = await transaction.execute(
          Sql.named('''
            SELECT approval_id, operation_key, target_resource_key,
                   target_record_key, requester_account_id, requested_at,
                   status, reviewer_account_id, reviewed_at
            FROM sensitive_approval_requests
            WHERE approval_id = @approvalId
            FOR UPDATE
          '''),
          parameters: {'approvalId': approvalId},
        );
        if (rows.isEmpty) throw const ApprovalConflictException();
        final request = _requestFromRow(rows.single);
        if (request.status != 'pending') {
          throw const ApprovalConflictException();
        }
        if (!await _policy.canReview(
          reviewerAccountId: reviewerAccountId,
          request: request,
        )) {
          throw const ApprovalAuthorizationException();
        }

        final audit = await _auditEvents.appendInTransaction(
          transaction,
          actorAccountId: reviewerAccountId,
          subjectAccountId: request.requesterAccountId,
          operationKey: 'admin.approval.review',
          resultKey: approve ? 'approved' : 'rejected',
        );
        final updated = await transaction.execute(
          Sql.named('''
            UPDATE sensitive_approval_requests
            SET status = @status,
                reviewer_account_id = @reviewerAccountId,
                reviewed_at = CURRENT_TIMESTAMP,
                review_audit_event_id = @auditEventId
            WHERE approval_id = @approvalId
              AND status = 'pending'
            RETURNING approval_id
          '''),
          parameters: {
            'status': approve ? 'approved' : 'rejected',
            'reviewerAccountId': reviewerAccountId,
            'auditEventId': audit.eventId,
            'approvalId': approvalId,
          },
        );
        if (updated.isEmpty) throw const ApprovalConflictException();
      });
    } on ApprovalAuthorizationException {
      await _auditEvents.append(
        actorAccountId: reviewerAccountId,
        operationKey: 'admin.approval.review',
        resultKey: 'denied',
      );
      rethrow;
    } on ApprovalConflictException {
      await _auditEvents.append(
        actorAccountId: reviewerAccountId,
        operationKey: 'admin.approval.review',
        resultKey: 'failure',
      );
      rethrow;
    } catch (_) {
      await _auditEvents.append(
        actorAccountId: reviewerAccountId,
        operationKey: 'admin.approval.review',
        resultKey: 'failure',
      );
      rethrow;
    }
  }

  ApprovalRequest _requestFromRow(List<Object?> row) => ApprovalRequest(
    approvalId: row[0] as int,
    operationKey: row[1] as String,
    targetResourceKey: row[2] as String,
    targetRecordKey: row[3] as String,
    requesterAccountId: row[4] as int,
    requestedAt: (row[5] as DateTime).toUtc(),
    status: row[6] as String,
    reviewerAccountId: row[7] as int?,
    reviewedAt: (row[8] as DateTime?)?.toUtc(),
  );
}
