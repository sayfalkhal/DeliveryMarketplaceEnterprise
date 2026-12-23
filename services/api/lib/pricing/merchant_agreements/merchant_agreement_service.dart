import 'package:delivery_marketplace_api/approvals/sensitive_approval_service.dart';
import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_repository.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:delivery_marketplace_api/pricing/merchant_agreements/merchant_agreement_calculator.dart';
import 'package:delivery_marketplace_api/pricing/merchant_agreements/merchant_agreement_models.dart';
import 'package:delivery_marketplace_api/pricing/merchant_agreements/merchant_agreement_repository.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:postgres/postgres.dart';

final class MerchantAgreementService {
  MerchantAgreementService({
    required MerchantAgreementRepository repository,
    required AuthorizationService authorization,
    required SensitiveApprovalService approvals,
    required FxRateRepository fxRates,
  }) : _repository = repository,
       _authorization = authorization,
       _approvals = approvals,
       _fxRates = fxRates;

  static const screenKey = 'admin.pricing.merchant_agreements';
  static const resourceKey = MerchantAgreementRepository.resourceKey;
  static const subscriptionResourceKey =
      MerchantAgreementRepository.subscriptionResourceKey;
  static const activationOperationKey =
      'admin.pricing.merchant_agreements.activate';
  static const subscriptionActivationOperationKey =
      'admin.pricing.merchant_subscriptions.activate';

  final MerchantAgreementRepository _repository;
  final AuthorizationService _authorization;
  final SensitiveApprovalService _approvals;
  final FxRateRepository _fxRates;

  Future<List<MerchantAgreementVersion>> list({
    required int actorAccountId,
  }) async {
    await _requireAction(actorAccountId, AuthorizationAction.view, 'list');
    return _repository.listVisible(actorAccountId: actorAccountId);
  }

  Future<MerchantAgreementVersion> get({
    required int actorAccountId,
    required int versionId,
  }) async {
    _requirePositive(versionId);
    await _requireRecordAction(
      actorAccountId,
      versionId,
      AuthorizationAction.view,
      'get',
    );
    final version = await _repository.findAgreementById(versionId);
    if (version == null) throw const MerchantAgreementNotFoundException();
    return version;
  }

  Future<MerchantAgreementVersion> createDraft({
    required int actorAccountId,
    required int storeId,
    required MerchantAgreementScope scope,
    required int? branchId,
    required MerchantAgreementKind kind,
    required BigInt amountNumerator,
    required BigInt amountDenominator,
    required FxCurrency currency,
    required FxRoundingMode roundingMode,
    required int? fxRateVersionId,
    required int? priority,
    required MerchantAgreementSelectionPolicy selectionPolicy,
    required String? invoiceBasisKey,
    required DateTime effectiveFromUtc,
    required bool includeEffectiveFrom,
    required DateTime? effectiveUntilUtc,
    required bool? includeEffectiveUntil,
  }) async {
    _validateAgreementTerms(
      storeId: storeId,
      scope: scope,
      branchId: branchId,
      kind: kind,
      amountNumerator: amountNumerator,
      amountDenominator: amountDenominator,
      invoiceBasisKey: invoiceBasisKey,
      effectiveFromUtc: effectiveFromUtc,
      includeEffectiveFrom: includeEffectiveFrom,
      effectiveUntilUtc: effectiveUntilUtc,
      includeEffectiveUntil: includeEffectiveUntil,
    );
    await _requireAction(actorAccountId, AuthorizationAction.add, 'create');
    if (kind == MerchantAgreementKind.fixedPerOrder &&
        fxRateVersionId != null) {
      throw const MerchantAgreementValidationException(
        'Fixed per-order agreements cannot link an FX version.',
      );
    }
    if (!await _repository.storeExists(storeId)) {
      throw const MerchantAgreementValidationException('Unknown store.');
    }
    if (scope == MerchantAgreementScope.branch &&
        !await _repository.branchBelongsToStore(
          storeId: storeId,
          branchId: branchId!,
        )) {
      throw const MerchantAgreementValidationException(
        'Branch does not belong to store.',
      );
    }
    if (fxRateVersionId != null) {
      await _requireFxScope(actorAccountId, fxRateVersionId);
      final fx = await _fxRates.findById(fxRateVersionId);
      if (fx == null ||
          fx.state != 'approved' ||
          fx.policy.sourceCurrency == fx.policy.targetCurrency ||
          fx.policy.targetCurrency != currency) {
        throw const MerchantAgreementValidationException(
          'Linked FX version must be approved and target the agreement currency.',
        );
      }
    }
    return _repository.transaction(
      (transaction) => _repository.createAgreementDraft(
        transaction: transaction,
        actorAccountId: actorAccountId,
        storeId: storeId,
        scope: scope,
        branchId: branchId,
        kind: kind,
        amountNumerator: amountNumerator,
        amountDenominator: amountDenominator,
        currency: currency,
        roundingMode: roundingMode,
        fxRateVersionId: fxRateVersionId,
        priority: priority,
        selectionPolicy: selectionPolicy,
        invoiceBasisKey: invoiceBasisKey,
        effectiveFromUtc: effectiveFromUtc.toUtc(),
        includeEffectiveFrom: includeEffectiveFrom,
        effectiveUntilUtc: effectiveUntilUtc?.toUtc(),
        includeEffectiveUntil: includeEffectiveUntil,
      ),
    );
  }

  Future<MerchantAgreementVersion> requestApproval({
    required int actorAccountId,
    required int versionId,
  }) async {
    _requirePositive(versionId);
    await _requireRecordAction(
      actorAccountId,
      versionId,
      AuthorizationAction.edit,
      'approval.request',
    );
    return _repository.transaction((transaction) async {
      final current = await _repository.findAgreementById(
        versionId,
        session: transaction,
        forUpdate: true,
      );
      if (current == null) throw const MerchantAgreementNotFoundException();
      if (current.state != MerchantAgreementState.draft) {
        throw const MerchantAgreementConflictException();
      }
      if (current.fxRateVersionId != null) {
        await _requireFxScope(actorAccountId, current.fxRateVersionId!);
      }
      final approvalId = await _approvals.requestInTransaction(
        transaction: transaction,
        requesterAccountId: actorAccountId,
        operationKey: activationOperationKey,
        targetResourceKey: resourceKey,
        targetRecordKey: versionId.toString(),
        operationParameters: {'versionId': versionId},
      );
      final pending = await _repository.markAgreementPending(
        transaction: transaction,
        versionId: versionId,
        approvalId: approvalId,
      );
      if (pending == null) throw const MerchantAgreementConflictException();
      await _repository.appendAuditInTransaction(
        transaction,
        actorAccountId: actorAccountId,
        operationKey: 'admin.pricing.merchant_agreements.approval.request',
        resultKey: 'success',
      );
      return pending;
    });
  }

  Future<MerchantAgreementVersion> activate({
    required int actorAccountId,
    required int versionId,
    required int approvalId,
  }) async {
    _requirePositive(versionId);
    _requirePositive(approvalId);
    await _requireRecordAction(
      actorAccountId,
      versionId,
      AuthorizationAction.edit,
      'activate',
    );
    try {
      return await _approvals.executeApproved<MerchantAgreementVersion>(
        executorAccountId: actorAccountId,
        approvalId: approvalId,
        operationKey: activationOperationKey,
        targetResourceKey: resourceKey,
        targetRecordKey: versionId.toString(),
        expectedOperationParameters: {'versionId': versionId},
        execute: (transaction, request) async {
          final version = await _repository.markAgreementApproved(
            transaction: transaction,
            versionId: versionId,
            approvalId: request.approvalId,
          );
          if (version == null) throw const ApprovalConflictException();
          return version;
        },
      );
    } on ApprovalAuthorizationException {
      throw const MerchantAgreementAuthorizationException();
    } on ApprovalConflictException {
      throw const MerchantAgreementConflictException();
    } on ServerException catch (error) {
      if (error.code == '23P01' ||
          error.code == '23505' ||
          error.code == '23514') {
        throw const MerchantAgreementConflictException();
      }
      rethrow;
    }
  }

  Future<MerchantAgreementQuote> calculateReference({
    required int storeId,
    required int? branchId,
    required DateTime occurredAtUtc,
    required BigInt invoiceMinor,
    required FxCurrency invoiceCurrency,
    required String? invoiceBasisKey,
  }) async {
    final candidates = await _repository.applicableAgreements(
      storeId: storeId,
      branchId: branchId,
      occurredAtUtc: occurredAtUtc.toUtc(),
    );
    if (candidates.isEmpty) {
      throw const MerchantAgreementCalculationException(
        MerchantAgreementError.configurationMissing,
      );
    }
    final selected = MerchantAgreementCalculator.selectVersion(candidates);
    FxRateVersion? fxVersion;
    final fxVersionId = selected.fxRateVersionId;
    if (fxVersionId != null) {
      fxVersion = await _fxRates.findById(fxVersionId);
    }
    return MerchantAgreementCalculator.calculate(
      candidates: candidates,
      input: MerchantAgreementQuoteInput(
        storeId: storeId,
        branchId: branchId,
        occurredAtUtc: occurredAtUtc.toUtc(),
        invoiceMinor: invoiceMinor,
        invoiceCurrency: invoiceCurrency,
        invoiceBasisKey: invoiceBasisKey,
      ),
      fxVersion: fxVersion,
    );
  }

  Future<List<MerchantSubscriptionVersion>> listSubscriptions({
    required int actorAccountId,
    required int storeId,
  }) async {
    _requirePositive(storeId);
    await _requireAction(
      actorAccountId,
      AuthorizationAction.view,
      'subscriptions.list',
      operationKey: 'admin.pricing.merchant_subscriptions.list',
    );
    return _repository.listSubscriptionsVisible(
      actorAccountId: actorAccountId,
      storeId: storeId,
    );
  }

  Future<MerchantSubscriptionVersion> createSubscriptionDraft({
    required int actorAccountId,
    required int storeId,
    required MerchantSubscriptionStatus status,
    required BigInt? feeMinor,
    required FxCurrency? feeCurrency,
    required DateTime effectiveFromUtc,
    required bool includeEffectiveFrom,
    required DateTime? effectiveUntilUtc,
    required bool? includeEffectiveUntil,
  }) async {
    _validateSubscriptionTerms(
      storeId: storeId,
      status: status,
      feeMinor: feeMinor,
      feeCurrency: feeCurrency,
      effectiveFromUtc: effectiveFromUtc,
      includeEffectiveFrom: includeEffectiveFrom,
      effectiveUntilUtc: effectiveUntilUtc,
      includeEffectiveUntil: includeEffectiveUntil,
    );
    await _requireAction(
      actorAccountId,
      AuthorizationAction.add,
      'subscriptions.create',
      operationKey: 'admin.pricing.merchant_subscriptions.create',
    );
    if (!await _repository.storeExists(storeId)) {
      throw const MerchantAgreementValidationException('Unknown store.');
    }
    return _repository.transaction(
      (transaction) => _repository.createSubscriptionDraft(
        transaction: transaction,
        actorAccountId: actorAccountId,
        storeId: storeId,
        status: status,
        feeMinor: feeMinor,
        feeCurrency: feeCurrency,
        effectiveFromUtc: effectiveFromUtc.toUtc(),
        includeEffectiveFrom: includeEffectiveFrom,
        effectiveUntilUtc: effectiveUntilUtc?.toUtc(),
        includeEffectiveUntil: includeEffectiveUntil,
      ),
    );
  }

  Future<MerchantSubscriptionVersion> requestSubscriptionApproval({
    required int actorAccountId,
    required int versionId,
  }) async {
    _requirePositive(versionId);
    await _requireSubscriptionRecordAction(
      actorAccountId,
      versionId,
      AuthorizationAction.edit,
      'approval.request',
    );
    return _repository.transaction((transaction) async {
      final current = await _repository.findSubscriptionById(
        versionId,
        session: transaction,
        forUpdate: true,
      );
      if (current == null) throw const MerchantAgreementNotFoundException();
      if (current.state != MerchantAgreementState.draft) {
        throw const MerchantAgreementConflictException();
      }
      final approvalId = await _approvals.requestInTransaction(
        transaction: transaction,
        requesterAccountId: actorAccountId,
        operationKey: subscriptionActivationOperationKey,
        targetResourceKey: subscriptionResourceKey,
        targetRecordKey: versionId.toString(),
        operationParameters: {'subscriptionVersionId': versionId},
      );
      final pending = await _repository.markSubscriptionPending(
        transaction: transaction,
        versionId: versionId,
        approvalId: approvalId,
      );
      if (pending == null) throw const MerchantAgreementConflictException();
      await _repository.appendAuditInTransaction(
        transaction,
        actorAccountId: actorAccountId,
        operationKey: 'admin.pricing.merchant_subscriptions.approval.request',
        resultKey: 'success',
      );
      return pending;
    });
  }

  Future<MerchantSubscriptionVersion> activateSubscription({
    required int actorAccountId,
    required int versionId,
    required int approvalId,
  }) async {
    _requirePositive(versionId);
    _requirePositive(approvalId);
    await _requireSubscriptionRecordAction(
      actorAccountId,
      versionId,
      AuthorizationAction.edit,
      'activate',
    );
    try {
      return await _approvals.executeApproved<MerchantSubscriptionVersion>(
        executorAccountId: actorAccountId,
        approvalId: approvalId,
        operationKey: subscriptionActivationOperationKey,
        targetResourceKey: subscriptionResourceKey,
        targetRecordKey: versionId.toString(),
        expectedOperationParameters: {'subscriptionVersionId': versionId},
        execute: (transaction, request) async {
          final version = await _repository.markSubscriptionApproved(
            transaction: transaction,
            versionId: versionId,
            approvalId: request.approvalId,
          );
          if (version == null) throw const ApprovalConflictException();
          return version;
        },
      );
    } on ApprovalAuthorizationException {
      throw const MerchantAgreementAuthorizationException();
    } on ApprovalConflictException {
      throw const MerchantAgreementConflictException();
    } on ServerException catch (error) {
      if (error.code == '23P01' ||
          error.code == '23505' ||
          error.code == '23514') {
        throw const MerchantAgreementConflictException();
      }
      rethrow;
    }
  }

  Future<MerchantAgreementVersion> reject({
    required TxSession transaction,
    required int actorAccountId,
    required int versionId,
    required int approvalId,
  }) async {
    final version = await _repository.markAgreementRejected(
      transaction: transaction,
      versionId: versionId,
      approvalId: approvalId,
    );
    if (version == null) throw const MerchantAgreementConflictException();
    return version;
  }

  Future<MerchantSubscriptionVersion> rejectSubscription({
    required TxSession transaction,
    required int actorAccountId,
    required int versionId,
    required int approvalId,
  }) async {
    final version = await _repository.markSubscriptionRejected(
      transaction: transaction,
      versionId: versionId,
      approvalId: approvalId,
    );
    if (version == null) throw const MerchantAgreementConflictException();
    return version;
  }

  Future<void> _requireAction(
    int actorAccountId,
    AuthorizationAction action,
    String operation, {
    String? operationKey,
  }) async {
    if (actorAccountId <= 0 ||
        !await _authorization.allowsAction(
          accountId: actorAccountId,
          screenKey: screenKey,
          action: action,
        )) {
      await _repository.appendAudit(
        actorAccountId: actorAccountId,
        operationKey:
            operationKey ?? 'admin.pricing.merchant_agreements.$operation',
        resultKey: 'denied',
      );
      throw const MerchantAgreementAuthorizationException();
    }
  }

  Future<void> _requireRecordAction(
    int actorAccountId,
    int versionId,
    AuthorizationAction action,
    String operation,
  ) async {
    if (!await _authorization.allowsRecordAction(
      accountId: actorAccountId,
      screenKey: screenKey,
      action: action,
      resourceKey: resourceKey,
      recordKey: versionId.toString(),
    )) {
      await _repository.appendAudit(
        actorAccountId: actorAccountId,
        operationKey: 'admin.pricing.merchant_agreements.$operation',
        resultKey: 'denied',
      );
      throw const MerchantAgreementAuthorizationException();
    }
  }

  Future<void> _requireSubscriptionRecordAction(
    int actorAccountId,
    int versionId,
    AuthorizationAction action,
    String operation,
  ) async {
    if (!await _authorization.allowsRecordAction(
      accountId: actorAccountId,
      screenKey: screenKey,
      action: action,
      resourceKey: subscriptionResourceKey,
      recordKey: versionId.toString(),
    )) {
      await _repository.appendAudit(
        actorAccountId: actorAccountId,
        operationKey: 'admin.pricing.merchant_subscriptions.$operation',
        resultKey: 'denied',
      );
      throw const MerchantAgreementAuthorizationException();
    }
  }

  Future<void> _requireFxScope(int actorAccountId, int fxVersionId) async {
    if (!await _authorization.allowsRecordAction(
      accountId: actorAccountId,
      screenKey: 'admin.pricing.fx',
      action: AuthorizationAction.view,
      resourceKey: 'pricing.fx.version',
      recordKey: fxVersionId.toString(),
    )) {
      await _repository.appendAudit(
        actorAccountId: actorAccountId,
        operationKey: 'admin.pricing.merchant_agreements.fx.scope',
        resultKey: 'denied',
      );
      throw const MerchantAgreementAuthorizationException();
    }
  }

  static void _requirePositive(int value) {
    if (value <= 0)
      throw const MerchantAgreementValidationException('Invalid id.');
  }

  static final BigInt _max = BigInt.parse('9223372036854775807');

  static void _validateAgreementTerms({
    required int storeId,
    required MerchantAgreementScope scope,
    required int? branchId,
    required MerchantAgreementKind kind,
    required BigInt amountNumerator,
    required BigInt amountDenominator,
    required String? invoiceBasisKey,
    required DateTime effectiveFromUtc,
    required bool includeEffectiveFrom,
    required DateTime? effectiveUntilUtc,
    required bool? includeEffectiveUntil,
  }) {
    if (storeId <= 0 ||
        (scope == MerchantAgreementScope.store && branchId != null) ||
        (scope == MerchantAgreementScope.branch &&
            (branchId == null || branchId <= 0)) ||
        amountNumerator < BigInt.zero ||
        amountNumerator > _max ||
        amountDenominator <= BigInt.zero ||
        amountDenominator > _max ||
        (kind == MerchantAgreementKind.percentageOfInvoice &&
            (invoiceBasisKey == null || invoiceBasisKey.trim().isEmpty)) ||
        (kind == MerchantAgreementKind.fixedPerOrder &&
            invoiceBasisKey != null) ||
        (effectiveUntilUtc == null && includeEffectiveUntil != null) ||
        (effectiveUntilUtc != null &&
            (includeEffectiveUntil == null ||
                effectiveUntilUtc.isBefore(effectiveFromUtc) ||
                (effectiveUntilUtc == effectiveFromUtc &&
                    !(includeEffectiveFrom && includeEffectiveUntil))))) {
      throw const MerchantAgreementValidationException(
        'Invalid or incomplete agreement terms.',
      );
    }
  }

  static void _validateSubscriptionTerms({
    required int storeId,
    required MerchantSubscriptionStatus status,
    required BigInt? feeMinor,
    required FxCurrency? feeCurrency,
    required DateTime effectiveFromUtc,
    required bool includeEffectiveFrom,
    required DateTime? effectiveUntilUtc,
    required bool? includeEffectiveUntil,
  }) {
    if (storeId <= 0 ||
        (status == MerchantSubscriptionStatus.active &&
            (feeMinor == null ||
                feeMinor < BigInt.zero ||
                feeMinor > _max ||
                feeCurrency == null)) ||
        (status == MerchantSubscriptionStatus.inactive &&
            (feeMinor != null || feeCurrency != null)) ||
        (effectiveUntilUtc == null && includeEffectiveUntil != null) ||
        (effectiveUntilUtc != null &&
            (includeEffectiveUntil == null ||
                effectiveUntilUtc.isBefore(effectiveFromUtc) ||
                (effectiveUntilUtc == effectiveFromUtc &&
                    !(includeEffectiveFrom && includeEffectiveUntil))))) {
      throw const MerchantAgreementValidationException(
        'Invalid or incomplete subscription terms.',
      );
    }
  }
}
