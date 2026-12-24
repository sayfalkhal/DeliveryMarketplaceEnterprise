import 'dart:convert';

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
    required this.operationParameters,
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
  final Map<String, Object?> operationParameters;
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
    Map<String, Object?> operationParameters = const {},
    TxSession? transaction,
  });

  Future<bool> canListPending({required int reviewerAccountId});

  Future<bool> canViewRequest({
    required int reviewerAccountId,
    required ApprovalRequest request,
    TxSession? transaction,
  });

  Future<bool> canReview({
    required int reviewerAccountId,
    required ApprovalRequest request,
    required bool approve,
    TxSession? transaction,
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

/// Stores and reviews approval requests and offers one transaction boundary
/// for executing an approved intent. Operation-specific authorization and
/// mutations remain in the callback, which receives the same transaction.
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
    Map<String, Object?> operationParameters = const {},
  }) async {
    if (requesterAccountId <= 0 ||
        operationKey.trim().isEmpty ||
        targetResourceKey.trim().isEmpty ||
        targetRecordKey.trim().isEmpty) {
      throw const ApprovalValidationException();
    }
    _validateOperationParameters(operationParameters);

    final permitted = await _policy.canRequest(
      requesterAccountId: requesterAccountId,
      operationKey: operationKey,
      targetResourceKey: targetResourceKey,
      targetRecordKey: targetRecordKey,
      operationParameters: operationParameters,
    );
    if (!permitted) {
      await _auditEvents.append(
        actorAccountId: requesterAccountId,
        subjectAccountId: _auditSubjectAccountId(operationKey, targetRecordKey),
        operationKey: 'admin.approval.request',
        resultKey: 'denied',
      );
      throw const ApprovalAuthorizationException();
    }

    try {
      return await _connection.runTx<int>((transaction) async {
        return requestInTransaction(
          transaction: transaction,
          requesterAccountId: requesterAccountId,
          operationKey: operationKey,
          targetResourceKey: targetResourceKey,
          targetRecordKey: targetRecordKey,
          operationParameters: operationParameters,
        );
      });
    } on ApprovalAuthorizationException {
      await _auditEvents.append(
        actorAccountId: requesterAccountId,
        subjectAccountId: _auditSubjectAccountId(operationKey, targetRecordKey),
        operationKey: 'admin.approval.request',
        resultKey: 'denied',
      );
      rethrow;
    } catch (_) {
      await _auditEvents.append(
        actorAccountId: requesterAccountId,
        subjectAccountId: _auditSubjectAccountId(operationKey, targetRecordKey),
        operationKey: 'admin.approval.request',
        resultKey: 'failure',
      );
      rethrow;
    }
  }

  /// Inserts a pending request into a caller-owned transaction. FX version
  /// creation and its activation approval request use this to keep both state
  /// transitions and the approval record atomic.
  Future<int> requestInTransaction({
    required TxSession transaction,
    required int requesterAccountId,
    required String operationKey,
    required String targetResourceKey,
    required String targetRecordKey,
    Map<String, Object?> operationParameters = const {},
  }) async {
    if (requesterAccountId <= 0 ||
        operationKey.trim().isEmpty ||
        targetResourceKey.trim().isEmpty ||
        targetRecordKey.trim().isEmpty) {
      throw const ApprovalValidationException();
    }
    _validateOperationParameters(operationParameters);
    if (!await _policy.canRequest(
      requesterAccountId: requesterAccountId,
      operationKey: operationKey,
      targetResourceKey: targetResourceKey,
      targetRecordKey: targetRecordKey,
      operationParameters: operationParameters,
      transaction: transaction,
    )) {
      throw const ApprovalAuthorizationException();
    }
    final audit = await _auditEvents.appendInTransaction(
      transaction,
      actorAccountId: requesterAccountId,
      subjectAccountId: _auditSubjectAccountId(operationKey, targetRecordKey),
      operationKey: 'admin.approval.request',
      resultKey: 'success',
    );
    final rows = await transaction.execute(
      Sql.named('''
        INSERT INTO sensitive_approval_requests
          (operation_key, target_resource_key, target_record_key,
           operation_parameters, requester_account_id, status,
           request_audit_event_id)
        VALUES
          (@operationKey, @targetResourceKey, @targetRecordKey,
           CAST(@operationParameters AS JSONB), @requesterAccountId, 'pending',
           @auditEventId)
        RETURNING approval_id
      '''),
      parameters: {
        'operationKey': operationKey,
        'targetResourceKey': targetResourceKey,
        'targetRecordKey': targetRecordKey,
        'operationParameters': jsonEncode(operationParameters),
        'requesterAccountId': requesterAccountId,
        'auditEventId': audit.eventId,
      },
    );
    return rows.single[0] as int;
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
      final rows = await _connection.execute('''
          SELECT approval_id, operation_key, target_resource_key,
                 target_record_key, operation_parameters,
                 requester_account_id, requested_at, status,
                 reviewer_account_id, reviewed_at
          FROM sensitive_approval_requests
          WHERE status = 'pending'
          ORDER BY requested_at, approval_id
        ''');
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

  /// Returns only the authenticated requester's own approval history. The
  /// requester ID is part of the SQL predicate, so records for other requesters
  /// are never loaded for projection.
  Future<List<ApprovalRequest>> listMine({
    required int requesterAccountId,
  }) async {
    if (requesterAccountId <= 0) {
      throw const ApprovalValidationException();
    }
    try {
      final rows = await _connection.execute(
        Sql.named('''
          SELECT approval_id, operation_key, target_resource_key,
                 target_record_key, operation_parameters,
                 requester_account_id, requested_at, status,
                 reviewer_account_id, reviewed_at
          FROM sensitive_approval_requests
          WHERE requester_account_id = @requesterAccountId
          ORDER BY requested_at DESC, approval_id DESC
        '''),
        parameters: {'requesterAccountId': requesterAccountId},
      );
      await _auditEvents.append(
        actorAccountId: requesterAccountId,
        operationKey: 'admin.approval.list',
        resultKey: 'success',
      );
      return rows.map(_requestFromRow).toList(growable: false);
    } catch (_) {
      await _auditEvents.append(
        actorAccountId: requesterAccountId,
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
                 target_record_key, operation_parameters,
                 requester_account_id, requested_at, status,
                 reviewer_account_id, reviewed_at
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
        if (reviewerAccountId == request.requesterAccountId ||
            (request.operationKey == 'admin.account.credentials.set' &&
                reviewerAccountId.toString() == request.targetRecordKey)) {
          throw const ApprovalAuthorizationException();
        }
        if (!await _policy.canReview(
          reviewerAccountId: reviewerAccountId,
          request: request,
          approve: approve,
          transaction: transaction,
        )) {
          throw const ApprovalAuthorizationException();
        }

        final audit = await _auditEvents.appendInTransaction(
          transaction,
          actorAccountId: reviewerAccountId,
          subjectAccountId: _auditSubjectAccountId(
            request.operationKey,
            request.targetRecordKey,
          ),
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
        if (!approve && request.operationKey == 'admin.pricing.fx.activate') {
          final versionId = int.tryParse(request.targetRecordKey);
          if (versionId == null || versionId <= 0) {
            throw const ApprovalConflictException();
          }
          final rejected = await transaction.execute(
            Sql.named('''
              UPDATE fx_rate_versions
              SET state = 'rejected'
              WHERE fx_rate_version_id = @versionId
                AND state = 'pending'
                AND approval_id = @approvalId
              RETURNING fx_rate_version_id
            '''),
            parameters: {'versionId': versionId, 'approvalId': approvalId},
          );
          if (rejected.isEmpty) throw const ApprovalConflictException();
        }
        if (!approve && request.operationKey == 'admin.pricing.fees.activate') {
          final versionId = int.tryParse(request.targetRecordKey);
          if (versionId == null || versionId <= 0) {
            throw const ApprovalConflictException();
          }
          final rejected = await transaction.execute(
            Sql.named('''
              UPDATE delivery_fee_versions
              SET state = 'rejected'
              WHERE delivery_fee_version_id = @versionId
                AND state = 'pending'
                AND approval_id = @approvalId
              RETURNING delivery_fee_version_id
            '''),
            parameters: {'versionId': versionId, 'approvalId': approvalId},
          );
          if (rejected.isEmpty) throw const ApprovalConflictException();
        }
        if (!approve &&
            request.operationKey ==
                'admin.pricing.merchant_agreements.activate') {
          final versionId = int.tryParse(request.targetRecordKey);
          if (versionId == null || versionId <= 0) {
            throw const ApprovalConflictException();
          }
          final rejected = await transaction.execute(
            Sql.named('''
              UPDATE merchant_agreement_versions
              SET state = 'rejected'
              WHERE agreement_version_id = @versionId
                AND state = 'pending'
                AND approval_id = @approvalId
              RETURNING agreement_version_id
            '''),
            parameters: {'versionId': versionId, 'approvalId': approvalId},
          );
          if (rejected.isEmpty) throw const ApprovalConflictException();
        }
        if (!approve &&
            request.operationKey ==
                'admin.pricing.merchant_subscriptions.activate') {
          final versionId = int.tryParse(request.targetRecordKey);
          if (versionId == null || versionId <= 0) {
            throw const ApprovalConflictException();
          }
          final rejected = await transaction.execute(
            Sql.named('''
              UPDATE merchant_subscription_versions
              SET state = 'rejected'
              WHERE subscription_version_id = @versionId
                AND state = 'pending'
                AND approval_id = @approvalId
              RETURNING subscription_version_id
            '''),
            parameters: {'versionId': versionId, 'approvalId': approvalId},
          );
          if (rejected.isEmpty) throw const ApprovalConflictException();
        }
        if (!approve &&
            request.operationKey == 'admin.promotions.definitions.activate') {
          final versionId = int.tryParse(request.targetRecordKey);
          if (versionId == null || versionId <= 0) {
            throw const ApprovalConflictException();
          }
          final rejected = await transaction.execute(
            Sql.named('''
              UPDATE promotion_definition_versions
              SET state = 'rejected'
              WHERE promotion_version_id = @versionId
                AND state = 'pending'
                AND approval_id = @approvalId
              RETURNING promotion_version_id
            '''),
            parameters: {'versionId': versionId, 'approvalId': approvalId},
          );
          if (rejected.isEmpty) throw const ApprovalConflictException();
        }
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

  /// Executes an already approved intent exactly once. The operation callback
  /// must recheck current actor/target eligibility and authorization, then
  /// perform all mutations and their operation audit through [transaction].
  /// Approval consumption and a credential-operation audit are committed in
  /// the same transaction as the callback.
  Future<T> executeApproved<T>({
    required int executorAccountId,
    required int approvalId,
    required String operationKey,
    required String targetResourceKey,
    required String targetRecordKey,
    required Map<String, Object?> expectedOperationParameters,
    required Future<T> Function(TxSession transaction, ApprovalRequest request)
    execute,
  }) async {
    if (executorAccountId <= 0 ||
        approvalId <= 0 ||
        operationKey.trim().isEmpty ||
        targetResourceKey.trim().isEmpty ||
        targetRecordKey.trim().isEmpty) {
      throw const ApprovalValidationException();
    }
    _validateOperationParameters(expectedOperationParameters);

    try {
      return await _connection.runTx<T>((transaction) async {
        final rows = await transaction.execute(
          Sql.named('''
            SELECT approval_id, operation_key, target_resource_key,
                   target_record_key, operation_parameters,
                   requester_account_id, requested_at, status,
                   reviewer_account_id, reviewed_at
            FROM sensitive_approval_requests
            WHERE approval_id = @approvalId
            FOR UPDATE
          '''),
          parameters: {'approvalId': approvalId},
        );
        if (rows.isEmpty) throw const ApprovalConflictException();
        final request = _requestFromRow(rows.single);
        if (request.status != 'approved' ||
            request.operationKey != operationKey ||
            request.targetResourceKey != targetResourceKey ||
            request.targetRecordKey != targetRecordKey ||
            !_sameParameters(
              request.operationParameters,
              expectedOperationParameters,
            )) {
          throw const ApprovalConflictException();
        }

        final reviewerAccountId = request.reviewerAccountId;
        if (reviewerAccountId == null ||
            reviewerAccountId == request.requesterAccountId ||
            (request.operationKey == 'admin.account.credentials.set' &&
                reviewerAccountId.toString() == request.targetRecordKey) ||
            !await _policy.canReview(
              reviewerAccountId: reviewerAccountId,
              request: request,
              approve: true,
              transaction: transaction,
            )) {
          throw const ApprovalAuthorizationException();
        }

        final result = await execute(transaction, request);
        final audit = await _auditEvents.appendInTransaction(
          transaction,
          actorAccountId: executorAccountId,
          subjectAccountId: _auditSubjectAccountId(
            request.operationKey,
            request.targetRecordKey,
          ),
          operationKey: operationKey,
          resultKey: 'success',
        );
        final consumed = await transaction.execute(
          Sql.named('''
            UPDATE sensitive_approval_requests
            SET status = 'consumed',
                execution_audit_event_id = @auditEventId,
                executed_at = CURRENT_TIMESTAMP
            WHERE approval_id = @approvalId
              AND status = 'approved'
            RETURNING approval_id
          '''),
          parameters: {'approvalId': approvalId, 'auditEventId': audit.eventId},
        );
        if (consumed.isEmpty) throw const ApprovalConflictException();
        return result;
      });
    } on ApprovalAuthorizationException {
      await _auditEvents.append(
        actorAccountId: executorAccountId,
        operationKey: operationKey,
        resultKey: 'denied',
      );
      rethrow;
    } on ApprovalConflictException {
      await _auditEvents.append(
        actorAccountId: executorAccountId,
        operationKey: operationKey,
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
    operationParameters: _parametersFromJson(row[4]),
    requesterAccountId: row[5] as int,
    requestedAt: (row[6] as DateTime).toUtc(),
    status: row[7] as String,
    reviewerAccountId: row[8] as int?,
    reviewedAt: (row[9] as DateTime?)?.toUtc(),
  );

  static Map<String, Object?> _parametersFromJson(Object? value) {
    if (value is Map<String, dynamic>) return Map<String, Object?>.from(value);
    if (value is String) {
      final decoded = jsonDecode(value);
      if (decoded is Map<String, dynamic>) {
        return Map<String, Object?>.from(decoded);
      }
    }
    throw const ApprovalValidationException();
  }

  static void _validateOperationParameters(Map<String, Object?> parameters) {
    final forbiddenKey = RegExp(
      r'(password|secret|token|hash)',
      caseSensitive: false,
    );
    for (final entry in parameters.entries) {
      if (entry.key.trim().isEmpty || forbiddenKey.hasMatch(entry.key)) {
        throw const ApprovalValidationException();
      }
      final value = entry.value;
      if (value != null &&
          value is! String &&
          value is! num &&
          value is! bool) {
        throw const ApprovalValidationException();
      }
    }
  }

  static int? _auditSubjectAccountId(String operationKey, String targetKey) =>
      const {
        'admin.pricing.fx.activate',
        'admin.pricing.fees.activate',
        'admin.pricing.merchant_agreements.activate',
        'admin.pricing.merchant_subscriptions.activate',
        'admin.promotions.definitions.activate',
      }.contains(operationKey)
      ? null
      : int.tryParse(targetKey);

  static bool _sameParameters(
    Map<String, Object?> actual,
    Map<String, Object?> expected,
  ) {
    if (actual.length != expected.length) return false;
    for (final entry in expected.entries) {
      if (!actual.containsKey(entry.key) || actual[entry.key] != entry.value) {
        return false;
      }
    }
    return true;
  }
}
