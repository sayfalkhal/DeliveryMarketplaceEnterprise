import 'package:delivery_marketplace_api/approvals/sensitive_approval_service.dart';
import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_repository.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:postgres/postgres.dart';

final class PromotionDefinitionService {
  PromotionDefinitionService({
    required PromotionDefinitionRepository repository,
    required AuthorizationService authorization,
    required SensitiveApprovalService approvals,
  }) : _repository = repository,
       _authorization = authorization,
       _approvals = approvals;

  static const screenKey = 'admin.promotions.definitions';
  static const resourceKey = PromotionDefinitionRepository.resourceKey;
  static const activationOperationKey = 'admin.promotions.definitions.activate';

  final PromotionDefinitionRepository _repository;
  final AuthorizationService _authorization;
  final SensitiveApprovalService _approvals;

  Future<List<PromotionDefinitionVersion>> list({
    required int actorAccountId,
  }) async {
    await _requireAction(
      actorAccountId,
      AuthorizationAction.view,
      'admin.promotions.definitions.list',
    );
    return _repository.listVisible(actorAccountId: actorAccountId);
  }

  Future<List<PromotionDefinitionVersion>> listEffective({
    required int actorAccountId,
    required DateTime atUtc,
  }) async {
    if (!atUtc.isUtc) {
      throw const PromotionDefinitionValidationException(
        'Effective read requires a UTC instant.',
      );
    }
    await _requireAction(
      actorAccountId,
      AuthorizationAction.view,
      'admin.promotions.definitions.listEffective',
    );
    return _repository.listEffectiveVisible(
      actorAccountId: actorAccountId,
      atUtc: atUtc,
    );
  }

  Future<PromotionDefinitionVersion> get({
    required int actorAccountId,
    required int versionId,
  }) async {
    _requirePositive(versionId);
    await _requireRecordAction(
      actorAccountId,
      versionId,
      AuthorizationAction.view,
      'admin.promotions.definitions.get',
    );
    final version = await _repository.findByVersionId(versionId);
    if (version == null) throw const PromotionDefinitionNotFoundException();
    return version;
  }

  Future<PromotionDefinitionVersion> createVersion({
    required int actorAccountId,
    required PromotionDefinitionTerms terms,
  }) async {
    _validateTerms(terms);
    await _requireAction(
      actorAccountId,
      AuthorizationAction.add,
      'admin.promotions.definitions.create',
    );
    return _repository.transaction((transaction) async {
      await _validateReferences(terms, transaction);
      final definitionId = await _repository.createDefinition(
        transaction: transaction,
        actorAccountId: actorAccountId,
      );
      final version = await _repository.createVersion(
        transaction: transaction,
        promotionDefinitionId: definitionId,
        versionNumber: 1,
        actorAccountId: actorAccountId,
        terms: terms,
      );
      await _appendAudit(
        transaction,
        actorAccountId,
        'admin.promotions.definitions.create',
        'success',
      );
      return version;
    });
  }

  Future<PromotionDefinitionVersion> appendVersion({
    required int actorAccountId,
    required int promotionDefinitionId,
    required PromotionDefinitionTerms terms,
  }) async {
    _requirePositive(promotionDefinitionId);
    _validateTerms(terms);
    await _requireAction(
      actorAccountId,
      AuthorizationAction.add,
      'admin.promotions.definitions.create',
    );
    final authorizedLatest = await _repository.latestVersion(
      promotionDefinitionId: promotionDefinitionId,
    );
    if (authorizedLatest == null) {
      throw const PromotionDefinitionNotFoundException();
    }
    await _requireRecordAction(
      actorAccountId,
      authorizedLatest.promotionVersionId,
      AuthorizationAction.edit,
      'admin.promotions.definitions.create',
    );
    try {
      return await _repository.transaction((transaction) async {
        await _repository.lockDefinition(
          transaction: transaction,
          promotionDefinitionId: promotionDefinitionId,
        );
        final latest = await _repository.latestVersion(
          promotionDefinitionId: promotionDefinitionId,
          session: transaction,
          forUpdate: true,
        );
        if (latest == null) throw const PromotionDefinitionNotFoundException();
        if (latest.promotionVersionId != authorizedLatest.promotionVersionId) {
          throw const PromotionDefinitionConflictException();
        }
        await _validateReferences(terms, transaction);
        final versionNumber = await _repository.nextVersionNumber(
          transaction: transaction,
          promotionDefinitionId: promotionDefinitionId,
        );
        final version = await _repository.createVersion(
          transaction: transaction,
          promotionDefinitionId: promotionDefinitionId,
          versionNumber: versionNumber,
          actorAccountId: actorAccountId,
          terms: terms,
        );
        await _appendAudit(
          transaction,
          actorAccountId,
          'admin.promotions.definitions.create',
          'success',
        );
        return version;
      });
    } on ServerException catch (error) {
      if (error.code == '23503' ||
          error.code == '23505' ||
          error.code == '23514' ||
          error.code == '23P01') {
        throw const PromotionDefinitionConflictException();
      }
      rethrow;
    }
  }

  Future<PromotionDefinitionVersion> requestApproval({
    required int actorAccountId,
    required int versionId,
  }) async {
    _requirePositive(versionId);
    await _requireRecordAction(
      actorAccountId,
      versionId,
      AuthorizationAction.edit,
      'admin.promotions.definitions.approval.request',
    );
    return _repository.transaction((transaction) async {
      final current = await _repository.findByVersionId(
        versionId,
        session: transaction,
        forUpdate: true,
      );
      if (current == null) throw const PromotionDefinitionNotFoundException();
      if (current.state != PromotionState.draft) {
        throw const PromotionDefinitionConflictException();
      }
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
      if (pending == null) throw const PromotionDefinitionConflictException();
      await _appendAudit(
        transaction,
        actorAccountId,
        'admin.promotions.definitions.approval.request',
        'success',
      );
      return pending;
    });
  }

  Future<PromotionDefinitionVersion> activate({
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
      activationOperationKey,
    );
    try {
      return await _approvals.executeApproved<PromotionDefinitionVersion>(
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
      throw const PromotionDefinitionAuthorizationException();
    } on ApprovalConflictException {
      throw const PromotionDefinitionConflictException();
    } on ServerException catch (error) {
      if (error.code == '23503' ||
          error.code == '23505' ||
          error.code == '23514' ||
          error.code == '23P01') {
        throw const PromotionDefinitionConflictException();
      }
      rethrow;
    }
  }

  Future<PromotionDefinitionVersion> reject({
    required TxSession transaction,
    required int actorAccountId,
    required int versionId,
    required int approvalId,
  }) async {
    final version = await _repository.markRejected(
      transaction: transaction,
      versionId: versionId,
      approvalId: approvalId,
    );
    if (version == null) throw const PromotionDefinitionConflictException();
    return version;
  }

  Future<void> _validateReferences(
    PromotionDefinitionTerms terms,
    TxSession transaction,
  ) async {
    if (!await _repository.referenceExists(
      scopeKind: terms.scopeKind,
      scopeRefId: terms.scopeRefId,
      session: transaction,
    )) {
      throw const PromotionDefinitionValidationException(
        'Promotion scope reference does not exist.',
      );
    }
    for (final productId in [terms.buyProductId, terms.getProductId]) {
      if (productId != null &&
          !await _repository.referenceExists(
            scopeKind: PromotionScopeKind.product,
            scopeRefId: productId,
            session: transaction,
          )) {
        throw const PromotionDefinitionValidationException(
          'Buy X / Get Y product reference does not exist.',
        );
      }
    }
    if (terms.fundingSource != PromotionFundingSource.platform &&
        !await _repository.storeExists(
          terms.fundingStoreId!,
          session: transaction,
        )) {
      throw const PromotionDefinitionValidationException(
        'Funding store does not exist.',
      );
    }
    if (terms.regionKey != null &&
        !await _repository.regionExists(
          terms.regionKey!,
          session: transaction,
        )) {
      throw const PromotionDefinitionValidationException(
        'Promotion region does not exist.',
      );
    }
  }

  Future<void> _requireAction(
    int actorAccountId,
    AuthorizationAction action,
    String operationKey,
  ) async {
    if (actorAccountId <= 0 ||
        !await _authorization.allowsAction(
          accountId: actorAccountId,
          screenKey: screenKey,
          action: action,
        )) {
      await _repository.appendAudit(
        actorAccountId: actorAccountId,
        operationKey: operationKey,
        resultKey: 'denied',
      );
      throw const PromotionDefinitionAuthorizationException();
    }
  }

  Future<void> _requireRecordAction(
    int actorAccountId,
    int versionId,
    AuthorizationAction action,
    String operationKey,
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
        operationKey: operationKey,
        resultKey: 'denied',
      );
      throw const PromotionDefinitionAuthorizationException();
    }
  }

  Future<void> _appendAudit(
    TxSession transaction,
    int actorAccountId,
    String operationKey,
    String resultKey,
  ) => _repository.appendAuditInTransaction(
    transaction,
    actorAccountId: actorAccountId,
    operationKey: operationKey,
    resultKey: resultKey,
  );

  static final BigInt _maxSignedBigInt = BigInt.parse('9223372036854775807');

  static void _requirePositive(int value) {
    if (value <= 0) {
      throw const PromotionDefinitionValidationException('Invalid id.');
    }
  }

  static void _validateTerms(PromotionDefinitionTerms terms) {
    if (terms.fundingSource == PromotionFundingSource.merchantCommission &&
        terms.kind != PromotionKind.freeDelivery &&
        terms.kind != PromotionKind.discountedDelivery) {
      throw const PromotionDefinitionValidationException(
        'Merchant commission can fund delivery promotions only.',
      );
    }
    if (terms.name.trim().isEmpty ||
        terms.scopeRefId <= 0 ||
        (terms.firstOrderEligibilityKey != null &&
            terms.firstOrderEligibilityKey!.trim().isEmpty) ||
        (terms.regionKey != null && terms.regionKey!.trim().isEmpty) ||
        terms.customerSegmentKeys.any((key) => key.trim().isEmpty) ||
        terms.customerSegmentKeys.toSet().length !=
            terms.customerSegmentKeys.length ||
        (terms.minimumOrderMinor == null) !=
            (terms.minimumOrderCurrency == null) ||
        (terms.minimumOrderMinor != null &&
            (terms.minimumOrderMinor! < BigInt.zero ||
                terms.minimumOrderMinor! > _maxSignedBigInt)) ||
        (terms.endsAtUtc == null && terms.includeEnd != null) ||
        (terms.endsAtUtc != null &&
            (terms.includeEnd == null ||
                terms.endsAtUtc!.isBefore(terms.startsAtUtc) ||
                (terms.endsAtUtc == terms.startsAtUtc &&
                    !(terms.includeStart && terms.includeEnd!))))) {
      throw const PromotionDefinitionValidationException(
        'Invalid promotion definition terms.',
      );
    }

    switch (terms.kind) {
      case PromotionKind.discount:
      case PromotionKind.discountedDelivery:
        _validateMonetaryValue(
          terms.valueKind,
          terms.valueNumerator,
          terms.valueDenominator,
          terms.valueCurrency,
          terms.valueRoundingMode,
        );
        _requireNull([
          terms.buyProductId,
          terms.buyQuantity,
          terms.getProductId,
          terms.getQuantity,
          terms.benefitKind,
          terms.benefitNumerator,
          terms.benefitDenominator,
          terms.benefitCurrency,
          terms.benefitRoundingMode,
        ]);
      case PromotionKind.freeDelivery:
        _requireNull([
          terms.valueKind,
          terms.valueNumerator,
          terms.valueDenominator,
          terms.valueCurrency,
          terms.valueRoundingMode,
          terms.buyProductId,
          terms.buyQuantity,
          terms.getProductId,
          terms.getQuantity,
          terms.benefitKind,
          terms.benefitNumerator,
          terms.benefitDenominator,
          terms.benefitCurrency,
          terms.benefitRoundingMode,
        ]);
      case PromotionKind.buyXGetY:
        _requireNull([
          terms.valueKind,
          terms.valueNumerator,
          terms.valueDenominator,
          terms.valueCurrency,
          terms.valueRoundingMode,
        ]);
        if (terms.buyProductId == null ||
            terms.buyProductId! <= 0 ||
            terms.buyQuantity == null ||
            terms.buyQuantity! <= 0 ||
            terms.getProductId == null ||
            terms.getProductId! <= 0 ||
            terms.getQuantity == null ||
            terms.getQuantity! <= 0 ||
            terms.benefitKind == null) {
          throw const PromotionDefinitionValidationException(
            'Buy X / Get Y requires explicit products and positive quantities.',
          );
        }
        if (terms.benefitKind == PromotionBenefitKind.free) {
          _requireNull([
            terms.benefitNumerator,
            terms.benefitDenominator,
            terms.benefitCurrency,
            terms.benefitRoundingMode,
          ]);
        } else {
          _validateMonetaryValue(
            terms.benefitKind == PromotionBenefitKind.percentage
                ? PromotionValueKind.percentage
                : PromotionValueKind.fixed,
            terms.benefitNumerator,
            terms.benefitDenominator,
            terms.benefitCurrency,
            terms.benefitRoundingMode,
          );
        }
    }

    if (terms.fundingSource == PromotionFundingSource.platform &&
        terms.fundingStoreId != null) {
      throw const PromotionDefinitionValidationException(
        'Platform-funded promotions cannot name a funding store.',
      );
    }
    if (terms.fundingSource != PromotionFundingSource.platform &&
        (terms.fundingStoreId == null || terms.fundingStoreId! <= 0)) {
      throw const PromotionDefinitionValidationException(
        'Store or merchant-commission-funded promotions require an explicit store.',
      );
    }
  }

  static void _validateMonetaryValue(
    PromotionValueKind? kind,
    BigInt? numerator,
    BigInt? denominator,
    FxCurrency? currency,
    FxRoundingMode? roundingMode,
  ) {
    if (kind == null ||
        numerator == null ||
        numerator < BigInt.zero ||
        numerator > _maxSignedBigInt ||
        denominator == null ||
        denominator <= BigInt.zero ||
        denominator > _maxSignedBigInt ||
        roundingMode == null ||
        (kind == PromotionValueKind.percentage && currency != null) ||
        (kind == PromotionValueKind.fixed &&
            (currency == null || denominator != BigInt.one))) {
      throw const PromotionDefinitionValidationException(
        'Discount/benefit amount needs an explicit valid exact value.',
      );
    }
  }

  static void _requireNull(List<Object?> values) {
    if (values.any((value) => value != null)) {
      throw const PromotionDefinitionValidationException(
        'Fields for another promotion kind must be null.',
      );
    }
  }
}
