import 'package:delivery_marketplace_api/approvals/sensitive_approval_service.dart';
import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_calculator.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_repository.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_repository.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:postgres/postgres.dart';

final class DeliveryFeeService {
  DeliveryFeeService({
    required DeliveryFeeRepository repository,
    required AuthorizationService authorization,
    required SensitiveApprovalService approvals,
    required FxRateRepository fxRates,
  }) : _repository = repository,
       _authorization = authorization,
       _approvals = approvals,
       _fxRates = fxRates;

  static const screenKey = 'admin.pricing.fees';
  static const resourceKey = DeliveryFeeRepository.resourceKey;
  static const activationOperationKey = 'admin.pricing.fees.activate';
  static const approvalRequestAuditKey = 'admin.pricing.fees.approval.request';

  final DeliveryFeeRepository _repository;
  final AuthorizationService _authorization;
  final SensitiveApprovalService _approvals;
  final FxRateRepository _fxRates;

  Future<List<DeliveryFeePolicyVersion>> list({
    required int actorAccountId,
  }) async {
    await _requireAction(
      actorAccountId: actorAccountId,
      action: AuthorizationAction.view,
      operationKey: 'admin.pricing.fees.list',
    );
    try {
      return await _repository.listVisible(actorAccountId: actorAccountId);
    } catch (_) {
      await _repository.appendAudit(
        actorAccountId: actorAccountId,
        operationKey: 'admin.pricing.fees.list',
        resultKey: 'failure',
      );
      rethrow;
    }
  }

  Future<DeliveryFeePolicyVersion> createDraft({
    required int actorAccountId,
    required int fxRateVersionId,
    required FxCurrency currency,
    required String regionKey,
    required DateTime effectiveFrom,
    required DeliveryFeeAggregationPolicy aggregationPolicy,
    required List<DeliveryFeeRule> rules,
  }) async {
    if (actorAccountId <= 0 ||
        fxRateVersionId <= 0 ||
        regionKey.trim().isEmpty ||
        rules.isEmpty) {
      throw const DeliveryFeeValidationException(
        'A complete delivery fee version is required.',
      );
    }
    await _requireAction(
      actorAccountId: actorAccountId,
      action: AuthorizationAction.add,
      operationKey: 'admin.pricing.fees.create',
    );
    await _requireFxVersionScope(
      actorAccountId: actorAccountId,
      fxRateVersionId: fxRateVersionId,
      operationKey: 'admin.pricing.fees.create',
    );
    try {
      if (!await _repository.regionExists(regionKey: regionKey)) {
        throw const DeliveryFeeValidationException(
          'Unknown delivery zone key.',
        );
      }
      final fxRateVersion = await _requiredFxVersion(fxRateVersionId);
      final draft = DeliveryFeePolicyVersion(
        deliveryFeeVersionId: 0,
        fxRateVersionId: fxRateVersionId,
        currency: currency,
        regionKey: regionKey,
        effectiveFrom: effectiveFrom.toUtc(),
        state: 'draft',
        approvalId: null,
        aggregationPolicy: aggregationPolicy,
        rules: List.unmodifiable(rules),
      );
      DeliveryFeeCalculator.validateConfiguration(
        policy: draft,
        fxRateVersion: fxRateVersion,
      );
      return await _repository.transaction(
        (transaction) => _repository.createDraft(
          transaction: transaction,
          actorAccountId: actorAccountId,
          fxRateVersionId: fxRateVersionId,
          currency: currency,
          regionKey: regionKey,
          effectiveFrom: effectiveFrom.toUtc(),
          aggregationPolicy: aggregationPolicy,
          rules: rules,
        ),
      );
    } on DeliveryFeeCalculationException catch (error) {
      await _auditFailure(actorAccountId, 'admin.pricing.fees.create');
      throw DeliveryFeeValidationException(error.code.name);
    } catch (_) {
      await _auditFailure(actorAccountId, 'admin.pricing.fees.create');
      rethrow;
    }
  }

  Future<DeliveryFeePolicyVersion> requestApproval({
    required int actorAccountId,
    required int versionId,
  }) async {
    _validateId(versionId);
    await _requireRecordAction(
      actorAccountId: actorAccountId,
      action: AuthorizationAction.edit,
      versionId: versionId,
      operationKey: approvalRequestAuditKey,
    );
    final visibleVersion = await _repository.findById(versionId);
    if (visibleVersion == null) throw const DeliveryFeeNotFoundException();
    await _requireFxVersionScope(
      actorAccountId: actorAccountId,
      fxRateVersionId: visibleVersion.fxRateVersionId,
      operationKey: approvalRequestAuditKey,
    );
    try {
      return await _repository.transaction((transaction) async {
        final version = await _repository.findById(
          versionId,
          session: transaction,
          forUpdate: true,
        );
        if (version == null) throw const DeliveryFeeNotFoundException();
        if (version.state != 'draft') {
          throw const DeliveryFeeConflictException();
        }
        final fxRateVersion = await _requiredFxVersion(
          version.fxRateVersionId,
          session: transaction,
        );
        if (!await _repository.regionExists(
          regionKey: version.regionKey,
          session: transaction,
        )) {
          throw const DeliveryFeeConflictException();
        }
        DeliveryFeeCalculator.validateConfiguration(
          policy: version,
          fxRateVersion: fxRateVersion,
        );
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
        if (pending == null) throw const DeliveryFeeConflictException();
        await _repository.appendAuditInTransaction(
          transaction,
          actorAccountId: actorAccountId,
          operationKey: approvalRequestAuditKey,
          resultKey: 'success',
        );
        return pending;
      });
    } on ApprovalAuthorizationException {
      await _auditFailure(actorAccountId, approvalRequestAuditKey, 'denied');
      throw const DeliveryFeeAuthorizationException();
    } on DeliveryFeeAuthorizationException {
      await _auditFailure(actorAccountId, approvalRequestAuditKey, 'denied');
      rethrow;
    } on DeliveryFeeNotFoundException {
      await _auditFailure(actorAccountId, approvalRequestAuditKey);
      rethrow;
    } on DeliveryFeeConflictException {
      await _auditFailure(actorAccountId, approvalRequestAuditKey);
      rethrow;
    } catch (_) {
      await _auditFailure(actorAccountId, approvalRequestAuditKey);
      rethrow;
    }
  }

  Future<DeliveryFeePolicyVersion> activate({
    required int actorAccountId,
    required int versionId,
    required int approvalId,
  }) async {
    _validateId(versionId);
    if (approvalId <= 0) {
      throw const DeliveryFeeValidationException('Invalid approval id.');
    }
    await _requireRecordAction(
      actorAccountId: actorAccountId,
      action: AuthorizationAction.edit,
      versionId: versionId,
      operationKey: activationOperationKey,
    );
    try {
      return await _approvals.executeApproved<DeliveryFeePolicyVersion>(
        executorAccountId: actorAccountId,
        approvalId: approvalId,
        operationKey: activationOperationKey,
        targetResourceKey: resourceKey,
        targetRecordKey: versionId.toString(),
        expectedOperationParameters: {'versionId': versionId},
        execute: (transaction, request) async {
          final version = await _repository.findById(
            versionId,
            session: transaction,
            forUpdate: true,
          );
          if (version == null) throw const ApprovalConflictException();
          final fxRateVersion = await _requiredFxVersion(
            version.fxRateVersionId,
            session: transaction,
          );
          if (!await _repository.regionExists(
            regionKey: version.regionKey,
            session: transaction,
          )) {
            throw const DeliveryFeeConflictException();
          }
          DeliveryFeeCalculator.validateConfiguration(
            policy: version,
            fxRateVersion: fxRateVersion,
          );
          final activated = await _repository.markApproved(
            transaction: transaction,
            versionId: versionId,
            approvalId: request.approvalId,
          );
          if (activated == null) throw const ApprovalConflictException();
          return activated;
        },
      );
    } on ApprovalAuthorizationException {
      throw const DeliveryFeeAuthorizationException();
    } on ApprovalConflictException {
      throw const DeliveryFeeConflictException();
    } on DeliveryFeeNotFoundException {
      rethrow;
    } on DeliveryFeeConflictException {
      rethrow;
    } catch (_) {
      rethrow;
    }
  }

  /// Trusted internal quote path. HTTP routes intentionally do not expose it;
  /// callers must supply quantities obtained from trusted order/dispatch data.
  Future<DeliveryFeeQuote> calculateQuote({
    required int actorAccountId,
    required int versionId,
    required DeliveryFeeQuoteInput input,
  }) async {
    _validateId(versionId);
    await _requireRecordAction(
      actorAccountId: actorAccountId,
      action: AuthorizationAction.view,
      versionId: versionId,
      operationKey: 'admin.pricing.fees.quote',
    );
    final visibleVersion = await _repository.findById(versionId);
    if (visibleVersion == null) throw const DeliveryFeeNotFoundException();
    await _requireFxVersionScope(
      actorAccountId: actorAccountId,
      fxRateVersionId: visibleVersion.fxRateVersionId,
      operationKey: 'admin.pricing.fees.quote',
    );
    try {
      return await _repository.transaction((transaction) async {
        final version = await _repository.findById(
          versionId,
          session: transaction,
        );
        if (version == null) throw const DeliveryFeeNotFoundException();
        final fxRateVersion = await _requiredFxVersion(
          version.fxRateVersionId,
          session: transaction,
        );
        if (!await _repository.regionExists(
          regionKey: version.regionKey,
          session: transaction,
        )) {
          throw const DeliveryFeeConflictException();
        }
        final quote = DeliveryFeeCalculator.calculate(
          policy: version,
          input: input,
          fxRateVersion: fxRateVersion,
        );
        await _repository.appendAuditInTransaction(
          transaction,
          actorAccountId: actorAccountId,
          operationKey: 'admin.pricing.fees.quote',
          resultKey: 'success',
        );
        return quote;
      });
    } on DeliveryFeeNotFoundException {
      await _auditFailure(actorAccountId, 'admin.pricing.fees.quote');
      rethrow;
    } on DeliveryFeeAuthorizationException {
      await _auditFailure(actorAccountId, 'admin.pricing.fees.quote', 'denied');
      rethrow;
    } on DeliveryFeeCalculationException {
      await _auditFailure(actorAccountId, 'admin.pricing.fees.quote');
      rethrow;
    } catch (_) {
      await _auditFailure(actorAccountId, 'admin.pricing.fees.quote');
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
    await _auditFailure(actorAccountId, operationKey, 'denied');
    throw const DeliveryFeeAuthorizationException();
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
    await _auditFailure(actorAccountId, operationKey, 'denied');
    throw const DeliveryFeeAuthorizationException();
  }

  Future<void> _requireFxVersionScope({
    required int actorAccountId,
    required int fxRateVersionId,
    required String operationKey,
  }) async {
    if (await _authorization.allowsRecordAction(
      accountId: actorAccountId,
      screenKey: 'admin.pricing.fx',
      action: AuthorizationAction.view,
      resourceKey: FxRateRepository.resourceKey,
      recordKey: fxRateVersionId.toString(),
    )) {
      return;
    }
    await _auditFailure(actorAccountId, operationKey, 'denied');
    throw const DeliveryFeeAuthorizationException();
  }

  Future<FxRateVersion> _requiredFxVersion(
    int versionId, {
    Session? session,
  }) async {
    final fxRate = await _fxRates.findById(versionId, session: session);
    if (fxRate == null) throw const DeliveryFeeNotFoundException();
    if (fxRate.state != 'approved') throw const DeliveryFeeConflictException();
    return fxRate;
  }

  Future<void> _auditFailure(
    int actorAccountId,
    String operationKey, [
    String resultKey = 'failure',
  ]) => _repository.appendAudit(
    actorAccountId: actorAccountId > 0 ? actorAccountId : null,
    operationKey: operationKey,
    resultKey: resultKey,
  );

  void _validateId(int versionId) {
    if (versionId <= 0) {
      throw const DeliveryFeeValidationException('Invalid delivery fee id.');
    }
  }
}
