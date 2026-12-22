import 'package:delivery_marketplace_client/core/network/api_client.dart';

final class RequesterApprovalSummary {
  const RequesterApprovalSummary({
    required this.approvalId,
    required this.status,
    required this.operationKey,
    required this.targetAccountId,
    required this.username,
    required this.requestedAt,
    required this.reviewerAccountId,
    required this.reviewedAt,
  });

  final int approvalId;
  final String status;
  final String operationKey;
  final int? targetAccountId;
  final String? username;
  final DateTime requestedAt;
  final int? reviewerAccountId;
  final DateTime? reviewedAt;

  static RequesterApprovalSummary fromJson(Object? value) {
    if (value is! Map<String, dynamic>) throw const ApiProtocolException();
    final id = value['approvalId'];
    final status = value['status'];
    final operation = value['operationKey'];
    final rawTargetId = value['targetAccountId'];
    final targetKey = value['targetRecordKey'];
    final targetId = rawTargetId is int
        ? rawTargetId
        : targetKey is String
        ? int.tryParse(targetKey)
        : null;
    final username = value['username'];
    final requested = value['requestedAt'];
    final reviewer = value['reviewerAccountId'];
    final reviewed = value['reviewedAt'];
    final requestedAt = requested is String
        ? DateTime.tryParse(requested)
        : null;
    final reviewedAt = reviewed is String ? DateTime.tryParse(reviewed) : null;
    if (id is! int ||
        id <= 0 ||
        status is! String ||
        !const {
          'pending',
          'approved',
          'rejected',
          'consumed',
        }.contains(status) ||
        operation is! String ||
        (targetId != null && targetId <= 0) ||
        (username != null && username is! String) ||
        requestedAt == null ||
        (reviewer != null && reviewer is! int) ||
        (reviewed != null && reviewedAt == null)) {
      throw const ApiProtocolException();
    }
    return RequesterApprovalSummary(
      approvalId: id,
      status: status,
      operationKey: operation,
      targetAccountId: targetId,
      username: username as String?,
      requestedAt: requestedAt.toUtc(),
      reviewerAccountId: reviewer as int?,
      reviewedAt: reviewedAt?.toUtc(),
    );
  }
}

final class ApprovalHistoryService {
  const ApprovalHistoryService(this._apiClient);
  final ApiClient _apiClient;

  Future<List<RequesterApprovalSummary>> listMine() async {
    final response = await _apiClient.getJson(
      '/api/admin/approvals/mine',
      authenticated: true,
    );
    final raw = response['requests'];
    if (raw is! List) throw const ApiProtocolException();
    return raw.map(RequesterApprovalSummary.fromJson).toList(growable: false);
  }
}
