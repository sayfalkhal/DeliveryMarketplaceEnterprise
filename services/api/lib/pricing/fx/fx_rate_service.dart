import 'package:delivery_marketplace_api/approvals/sensitive_approval_service.dart';
import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_repository.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_converter.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';

final class FxRateAuthorizationException implements Exception {
  const FxRateAuthorizationException();
}

final class FxRateNotFoundException implements Exception {
  const FxRateNotFoundException();
}

final class FxRateConflictException implements Exception {
  const FxRateConflictException();
}

final class FxRateValidationException implements Exception {
  const FxRateValidationException();
}

final class FxRateService {
  FxRateService({
    required FxRateRepository repository,
    required AuthorizationService authorization,
    required SensitiveApprovalService approvals,
  }) : _repository = repository,
       _authorization = authorization,
       _approvals = approvals;

  static const screenKey = 'admin.pricing.fx';
  static const resourceKey = FxRateRepository.resourceKey;
  static const activationOperationKey = 'admin.pricing.fx.activate';
  static const approvalRequestAuditKey = 'admin.pricing.fx.approval.request';

  final FxRateRepository _repository;
  final AuthorizationService _authorization;
  final SensitiveApprovalService _approvals;

  Future<List<FxRateVersion>> list({required int actorAccountId}) async {
    await _requireAction(
      actorAccountId: actorAccountId,
      action: AuthorizationAction.view,
      operationKey: 'admin.pricing.fx.list',
    );
    try {
      return await _repository.listVisible(actorAccountId: actorAccountId);
    } catch (_) {
      await _repository.appendAudit(
        actorAccountId: actorAccountId,
        operationKey: 'admin.pricing.fx.list',
        resultKey: 'failure',
      );
      rethrow;
    }
  }

  Future<FxRateVersion> createDraft({
    required int actorAccountId,
    required FxMoneyPolicy policy,
    required DateTime effectiveFrom,
  }) async {
    try {
      FxMoneyConverter.convertMinor(sourceMinor: 0, policy: policy);
    } on FxMoneyException {
      throw const FxRateValidationException();
    }
    await _requireAction(
      actorAccountId: actorAccountId,
      action: AuthorizationAction.add,
      operationKey: 'admin.pricing.fx.create',
    );
    try {
      return await _repository.transaction(
        (transaction) => _repository.createDraft(
          transaction: transaction,
          actorAccountId: actorAccountId,
          policy: policy,
          effectiveFrom: effectiveFrom.toUtc(),
        ),
      );
    } catch (_) {
      await _repository.appendAudit(
        actorAccountId: actorAccountId,
        operationKey: 'admin.pricing.fx.create',
        resultKey: 'failure',
      );
      rethrow;
    }
  }

  Future<FxRateVersion> requestApproval({
    required int actorAccountId,
    required int versionId,
  }) async {
    _validateVersionId(versionId);
    await _requireRecordAction(
      actorAccountId: actorAccountId,
      action: AuthorizationAction.edit,
      versionId: versionId,
      operationKey: approvalRequestAuditKey,
    );
    try {
      return await _repository.transaction((transaction) async {
        final version = await _repository.findById(
          versionId,
          session: transaction,
          forUpdate: true,
        );
        if (version == null) throw const FxRateNotFoundException();
        if (version.state != 'draft') throw const FxRateConflictException();
        final approvalId = await _approvals.requestInTransaction(
          transaction: transaction,
          requesterAccountId: actorAccountId,
          operationKey: activationOperationKey,
          targetResourceKey: resourceKey,
          targetRecordKey: versionId.toString(),
          operationParameters: {'versionId': versionId},
        );
        final pending = await _repository.markPending(
          transaction: transaction,
          versionId: versionId,
          approvalId: approvalId,
        );
        if (pending == null) throw const FxRateConflictException();
        await _repository.appendAuditInTransaction(
          transaction,
          actorAccountId: actorAccountId,
          operationKey: approvalRequestAuditKey,
          resultKey: 'success',
        );
        return pending;
      });
    } on ApprovalAuthorizationException {
      await _repository.appendAudit(
        actorAccountId: actorAccountId,
        operationKey: approvalRequestAuditKey,
        resultKey: 'denied',
      );
      throw const FxRateAuthorizationException();
    } catch (_) {
      await _repository.appendAudit(
        actorAccountId: actorAccountId,
        operationKey: approvalRequestAuditKey,
        resultKey: 'failure',
      );
      rethrow;
    }
  }

  Future<FxRateVersion> activate({
    required int actorAccountId,
    required int versionId,
    required int approvalId,
  }) async {
    _validateVersionId(versionId);
    if (approvalId <= 0) throw const FxRateValidationException();
    await _requireRecordAction(
      actorAccountId: actorAccountId,
      action: AuthorizationAction.edit,
      versionId: versionId,
      operationKey: activationOperationKey,
    );
    try {
      return await _approvals.executeApproved<FxRateVersion>(
        executorAccountId: actorAccountId,
        approvalId: approvalId,
        operationKey: activationOperationKey,
        targetResourceKey: resourceKey,
        targetRecordKey: versionId.toString(),
        expectedOperationParameters: {'versionId': versionId},
        execute: (transaction, request) async {
          final version = await _repository.markApproved(
            transaction: transaction,
            versionId: versionId,
            approvalId: request.approvalId,
          );
          if (version == null) throw const ApprovalConflictException();
          return version;
        },
      );
    } on ApprovalAuthorizationException {
      throw const FxRateAuthorizationException();
    } on ApprovalConflictException {
      throw const FxRateConflictException();
    }
  }

  Future<FxConversionResult> convert({
    required int actorAccountId,
    required int versionId,
    required int sourceMinor,
  }) async {
    _validateVersionId(versionId);
    await _requireRecordAction(
      actorAccountId: actorAccountId,
      action: AuthorizationAction.view,
      versionId: versionId,
      operationKey: 'admin.pricing.fx.convert',
    );
    try {
      final version = await _repository.findById(versionId);
      if (version == null) throw const FxRateNotFoundException();
      if (version.state != 'approved' ||
          version.effectiveFrom.isAfter(DateTime.now().toUtc())) {
        throw const FxRateConflictException();
      }
      final targetMinor = FxMoneyConverter.convertMinor(
        sourceMinor: sourceMinor,
        policy: version.policy,
      );
      await _repository.appendAudit(
        actorAccountId: actorAccountId,
        operationKey: 'admin.pricing.fx.convert',
        resultKey: 'success',
      );
      return FxConversionResult(
        version: version,
        sourceMinor: sourceMinor,
        targetMinor: targetMinor,
      );
    } on FxMoneyException {
      await _repository.appendAudit(
        actorAccountId: actorAccountId,
        operationKey: 'admin.pricing.fx.convert',
        resultKey: 'failure',
      );
      throw const FxRateValidationException();
    } on FxRateNotFoundException {
      await _repository.appendAudit(
        actorAccountId: actorAccountId,
        operationKey: 'admin.pricing.fx.convert',
        resultKey: 'failure',
      );
      rethrow;
    } on FxRateConflictException {
      await _repository.appendAudit(
        actorAccountId: actorAccountId,
        operationKey: 'admin.pricing.fx.convert',
        resultKey: 'failure',
      );
      rethrow;
    }
  }

  Future<void> _requireAction({
    required int actorAccountId,
    required AuthorizationAction action,
    required String operationKey,
  }) async {
    if (actorAccountId > 0 &&
        await _authorization.allowsAction(
          accountId: actorAccountId,
          screenKey: screenKey,
          action: action,
        )) {
      return;
    }
    await _repository.appendAudit(
      actorAccountId: actorAccountId > 0 ? actorAccountId : null,
      operationKey: operationKey,
      resultKey: 'denied',
    );
    throw const FxRateAuthorizationException();
  }

  Future<void> _requireRecordAction({
    required int actorAccountId,
    required AuthorizationAction action,
    required int versionId,
    required String operationKey,
  }) async {
    if (actorAccountId > 0 &&
        await _authorization.allowsRecordAction(
          accountId: actorAccountId,
          screenKey: screenKey,
          action: action,
          resourceKey: resourceKey,
          recordKey: versionId.toString(),
        )) {
      return;
    }
    await _repository.appendAudit(
      actorAccountId: actorAccountId > 0 ? actorAccountId : null,
      operationKey: operationKey,
      resultKey: 'denied',
    );
    throw const FxRateAuthorizationException();
  }

  static void _validateVersionId(int versionId) {
    if (versionId <= 0) throw const FxRateValidationException();
  }
}
