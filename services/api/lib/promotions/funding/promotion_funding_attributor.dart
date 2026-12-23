import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:delivery_marketplace_api/pricing/merchant_agreements/merchant_agreement_models.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_converter.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/evaluation/promotion_evaluator_models.dart';

enum PromotionCommissionStatus {
  notRequested,
  quoted,
  noApplicableAgreement,
  unknown,
}

enum PromotionFundingError {
  invalidInput,
  unknownCommission,
  missingDeliveryFee,
  currencyMismatch,
  invalidCommissionQuote,
  negativeAmount,
  amountOutOfRange,
  missingFxVersion,
  invalidFxVersion,
  fxNotEffective,
  fxOutOfRange,
}

final class PromotionFundingException implements Exception {
  const PromotionFundingException(this.code);

  final PromotionFundingError code;

  @override
  String toString() => 'PromotionFundingException(${code.name})';
}

/// Explicit evidence for the separate merchant-commission reference.
///
/// A missing or unresolved commission is never interpreted as zero. Callers
/// must distinguish a quote, a confirmed lack of an applicable agreement,
/// an unknown result, or that a commission reference was not requested.
final class PromotionMerchantCommissionResolution {
  const PromotionMerchantCommissionResolution({
    required this.status,
    required this.storeId,
    required this.branchId,
    required this.quote,
  });

  final PromotionCommissionStatus status;
  final int storeId;
  final int? branchId;
  final MerchantAgreementQuote? quote;
}

final class PromotionMerchantStoreBranchScope {
  const PromotionMerchantStoreBranchScope({
    required this.storeId,
    required this.branchId,
  });

  final int storeId;
  final int? branchId;
}

final class PromotionMerchantCommissionAttribution {
  const PromotionMerchantCommissionAttribution({
    required this.storeId,
    required this.branchId,
    required this.status,
    required this.merchantCommissionMinor,
    required this.merchantCommissionCurrency,
    required this.agreementScope,
    required this.agreementVersionId,
    required this.agreementFxRateVersionId,
    required this.appliedCommissionFxRateVersionId,
  });

  final int storeId;
  final int? branchId;
  final PromotionCommissionStatus status;
  final BigInt? merchantCommissionMinor;
  final FxCurrency? merchantCommissionCurrency;
  final MerchantAgreementScope? agreementScope;
  final int? agreementVersionId;
  final int? agreementFxRateVersionId;
  final int? appliedCommissionFxRateVersionId;

  Map<String, Object?> toJson() => {
    'storeId': storeId,
    'branchId': branchId,
    'status': status.name,
    'merchantCommissionMinor': merchantCommissionMinor?.toString(),
    'merchantCommissionCurrency': merchantCommissionCurrency?.name,
    'agreementScope': agreementScope?.name,
    'agreementVersionId': agreementVersionId,
    'agreementFxRateVersionId': agreementFxRateVersionId,
    'appliedCommissionFxRateVersionId': appliedCommissionFxRateVersionId,
  };
}

/// Exact, non-mutating attribution for one evaluated promotion.
///
/// The customer discount and its platform/store funding amount are identical
/// in the evaluation currency. Merchant commission remains a separate quote
/// and is never netted against or capped by the promotion funding amount.
final class PromotionFundingAttribution {
  const PromotionFundingAttribution({
    required this.promotionDefinitionId,
    required this.promotionVersionId,
    required this.fundingSource,
    required this.fundingStoreId,
    required this.customerDiscountMinor,
    required this.customerCurrency,
    required this.fundedMinor,
    required this.fundingCurrency,
    required this.basisLineKeys,
    required this.basisLines,
    required this.promotionFxRateVersionIds,
    required this.isDeliveryDiscount,
    required this.deliveryFeeVersionId,
    required this.deliveryFeeFxRateVersionId,
    required this.commissionRequested,
    required this.commissionReferences,
  });

  final int promotionDefinitionId;
  final int promotionVersionId;
  final PromotionFundingSource fundingSource;
  final int? fundingStoreId;
  final BigInt customerDiscountMinor;
  final FxCurrency customerCurrency;
  final BigInt fundedMinor;
  final FxCurrency fundingCurrency;
  final List<String> basisLineKeys;
  final List<PromotionEvaluationLineInput> basisLines;
  final List<int> promotionFxRateVersionIds;
  final bool isDeliveryDiscount;
  final int? deliveryFeeVersionId;
  final int? deliveryFeeFxRateVersionId;
  final bool commissionRequested;
  final List<PromotionMerchantCommissionAttribution> commissionReferences;

  Map<String, Object?> toJson() => {
    'promotionDefinitionId': promotionDefinitionId,
    'promotionVersionId': promotionVersionId,
    'fundingSource': fundingSource.name,
    'fundingStoreId': fundingStoreId,
    'customerDiscountMinor': customerDiscountMinor.toString(),
    'customerCurrency': customerCurrency.name,
    'fundedMinor': fundedMinor.toString(),
    'fundingCurrency': fundingCurrency.name,
    'basisLineKeys': basisLineKeys,
    'basisLines': basisLines
        .map(
          (line) => {
            'lineKey': line.lineKey,
            'productId': line.productId,
            'storeId': line.storeId,
            'branchId': line.branchId,
            'quantity': line.quantity,
            'unitPriceMinor': line.unitPriceMinor.toString(),
            'currency': line.currency.name,
          },
        )
        .toList(growable: false),
    'promotionFxRateVersionIds': promotionFxRateVersionIds,
    'isDeliveryDiscount': isDeliveryDiscount,
    'deliveryFeeVersionId': deliveryFeeVersionId,
    'deliveryFeeFxRateVersionId': deliveryFeeFxRateVersionId,
    'commissionRequested': commissionRequested,
    'commissionReferences': commissionReferences
        .map((commission) => commission.toJson())
        .toList(growable: false),
  };
}

final class PromotionFundingAttributor {
  PromotionFundingAttributor._();

  static final BigInt _maxSignedBigint = BigInt.parse('9223372036854775807');

  /// Attributes an evaluated line without creating a hold, order, or ledger.
  ///
  /// Commission references are independent of the promotion sponsor and
  /// follow each participating store/branch scope. If not requested, callers
  /// must explicitly set [commissionRequested] to false and provide no
  /// resolutions. If requested, each basis store/branch needs one explicit
  /// quote, no-applicable-agreement, or unknown result. A missing resolution
  /// is a typed unknown, never a zero amount.
  static PromotionFundingAttribution attribute({
    required PromotionAppliedResult applied,
    required DateTime atUtc,
    required bool commissionRequested,
    required List<PromotionMerchantStoreBranchScope> commissionScopes,
    required List<PromotionMerchantCommissionResolution> commissionResolutions,
    required DeliveryFeeQuote? deliveryFeeQuote,
  }) {
    final basisKeySet = applied.basisLineKeys.toSet();
    final basisLineKeySet = applied.basisLines
        .map((line) => line.lineKey)
        .toSet();
    if (!atUtc.isUtc ||
        applied.promotionDefinitionId <= 0 ||
        applied.promotionVersionId <= 0 ||
        basisKeySet.length != applied.basisLineKeys.length ||
        basisLineKeySet.length != applied.basisLines.length ||
        basisKeySet.length != basisLineKeySet.length ||
        !basisKeySet.containsAll(basisLineKeySet) ||
        applied.basisLineKeys.any((key) => key.trim().isEmpty) ||
        applied.basisLines.any(
          (line) =>
              line.lineKey.trim().isEmpty ||
              line.productId <= 0 ||
              line.storeId <= 0 ||
              (line.branchId != null && line.branchId! <= 0) ||
              line.quantity <= 0 ||
              line.unitPriceMinor < BigInt.zero,
        ) ||
        applied.fxRateVersionIds.any((id) => id <= 0) ||
        applied.fxRateVersionIds.toSet().length !=
            applied.fxRateVersionIds.length) {
      throw const PromotionFundingException(PromotionFundingError.invalidInput);
    }
    _validateAmount(applied.customerDiscountMinor);
    if (applied.fundingSource == PromotionFundingSource.store) {
      if (applied.fundingStoreId == null || applied.fundingStoreId! <= 0) {
        throw const PromotionFundingException(
          PromotionFundingError.invalidInput,
        );
      }
    } else if (applied.fundingStoreId != null) {
      throw const PromotionFundingException(PromotionFundingError.invalidInput);
    }

    int? deliveryFeeVersionId;
    int? deliveryFeeFxRateVersionId;
    if (applied.isDeliveryDiscount) {
      final quote = deliveryFeeQuote;
      if (quote == null) {
        throw const PromotionFundingException(
          PromotionFundingError.missingDeliveryFee,
        );
      }
      if (quote.deliveryFeeVersionId <= 0 ||
          quote.fxRateVersionId <= 0 ||
          applied.deliveryFeeVersionId != quote.deliveryFeeVersionId ||
          applied.deliveryFeeFxRateVersionId != quote.fxRateVersionId ||
          quote.currency != applied.currency ||
          quote.totalMinor < 0 ||
          BigInt.from(quote.totalMinor) > _maxSignedBigint) {
        throw const PromotionFundingException(
          PromotionFundingError.currencyMismatch,
        );
      }
      deliveryFeeVersionId = quote.deliveryFeeVersionId;
      deliveryFeeFxRateVersionId = quote.fxRateVersionId;
    } else if (deliveryFeeQuote != null ||
        applied.deliveryFeeVersionId != null ||
        applied.deliveryFeeFxRateVersionId != null) {
      throw const PromotionFundingException(PromotionFundingError.invalidInput);
    }

    final commissions = _resolveCommissions(
      applied: applied,
      requested: commissionRequested,
      scopes: commissionScopes,
      resolutions: commissionResolutions,
      atUtc: atUtc,
    );
    return PromotionFundingAttribution(
      promotionDefinitionId: applied.promotionDefinitionId,
      promotionVersionId: applied.promotionVersionId,
      fundingSource: applied.fundingSource,
      fundingStoreId: applied.fundingStoreId,
      customerDiscountMinor: applied.customerDiscountMinor,
      customerCurrency: applied.currency,
      fundedMinor: applied.customerDiscountMinor,
      fundingCurrency: applied.currency,
      basisLineKeys: List.unmodifiable(applied.basisLineKeys),
      basisLines: List.unmodifiable(applied.basisLines),
      promotionFxRateVersionIds: List.unmodifiable(applied.fxRateVersionIds),
      isDeliveryDiscount: applied.isDeliveryDiscount,
      deliveryFeeVersionId: deliveryFeeVersionId,
      deliveryFeeFxRateVersionId: deliveryFeeFxRateVersionId,
      commissionRequested: commissionRequested,
      commissionReferences: commissions,
    );
  }

  static List<PromotionMerchantCommissionAttribution> _resolveCommissions({
    required PromotionAppliedResult applied,
    required bool requested,
    required List<PromotionMerchantStoreBranchScope> scopes,
    required List<PromotionMerchantCommissionResolution> resolutions,
    required DateTime atUtc,
  }) {
    if (!requested) {
      if (resolutions.isNotEmpty || scopes.isNotEmpty) {
        throw const PromotionFundingException(
          PromotionFundingError.invalidInput,
        );
      }
      return const [];
    }
    if (scopes.isEmpty) {
      throw const PromotionFundingException(
        PromotionFundingError.unknownCommission,
      );
    }
    final requestedScopes = <(int, int?)>{};
    for (final scope in scopes) {
      if (scope.storeId <= 0 ||
          (scope.branchId != null && scope.branchId! <= 0) ||
          !requestedScopes.add((scope.storeId, scope.branchId))) {
        throw const PromotionFundingException(
          PromotionFundingError.invalidCommissionQuote,
        );
      }
    }
    final byScope = <(int, int?), PromotionMerchantCommissionResolution>{};
    for (final resolution in resolutions) {
      if (resolution.storeId <= 0 ||
          (resolution.branchId != null && resolution.branchId! <= 0)) {
        throw const PromotionFundingException(
          PromotionFundingError.invalidCommissionQuote,
        );
      }
      final key = (resolution.storeId, resolution.branchId);
      if (byScope.containsKey(key)) {
        throw const PromotionFundingException(
          PromotionFundingError.invalidCommissionQuote,
        );
      }
      byScope[key] = resolution;
    }
    final basisScopes = <(int, int?)>{};
    for (final line in applied.basisLines) {
      if (line.storeId <= 0 || (line.branchId != null && line.branchId! <= 0)) {
        throw const PromotionFundingException(
          PromotionFundingError.invalidInput,
        );
      }
      basisScopes.add((line.storeId, line.branchId));
    }
    if (basisScopes.isNotEmpty &&
        (basisScopes.length != requestedScopes.length ||
            basisScopes.any((scope) => !requestedScopes.contains(scope)))) {
      throw const PromotionFundingException(
        PromotionFundingError.invalidCommissionQuote,
      );
    }
    if (byScope.length != requestedScopes.length ||
        requestedScopes.any((scope) => !byScope.containsKey(scope))) {
      throw const PromotionFundingException(
        PromotionFundingError.unknownCommission,
      );
    }
    if (byScope.keys.any((scope) => !requestedScopes.contains(scope))) {
      throw const PromotionFundingException(
        PromotionFundingError.invalidCommissionQuote,
      );
    }
    final sortedScopes = byScope.keys.toList()
      ..sort((left, right) {
        final storeCompare = left.$1.compareTo(right.$1);
        if (storeCompare != 0) return storeCompare;
        return (left.$2 ?? 0).compareTo(right.$2 ?? 0);
      });
    return List.unmodifiable([
      for (final scope in sortedScopes)
        _resolveCommission(resolution: byScope[scope]!, atUtc: atUtc),
    ]);
  }

  static PromotionMerchantCommissionAttribution _resolveCommission({
    required PromotionMerchantCommissionResolution resolution,
    required DateTime atUtc,
  }) {
    final quote = resolution.quote;
    if (resolution.status == PromotionCommissionStatus.notRequested) {
      throw const PromotionFundingException(
        PromotionFundingError.invalidCommissionQuote,
      );
    }
    if (resolution.status == PromotionCommissionStatus.quoted) {
      if (quote == null ||
          resolution.storeId != quote.storeId ||
          quote.storeId <= 0 ||
          quote.agreementVersionId <= 0 ||
          quote.occurredAtUtc.toUtc() != atUtc.toUtc() ||
          (quote.scope == MerchantAgreementScope.store &&
              quote.branchId != null) ||
          (quote.scope == MerchantAgreementScope.branch &&
              (quote.branchId == null ||
                  quote.branchId != resolution.branchId)) ||
          (resolution.branchId == null &&
              quote.scope != MerchantAgreementScope.store)) {
        throw const PromotionFundingException(
          PromotionFundingError.invalidCommissionQuote,
        );
      }
      _validateAmount(quote.resultMinor);
      if (quote.fxRateVersionId != null && quote.fxRateVersionId! <= 0) {
        throw const PromotionFundingException(
          PromotionFundingError.invalidCommissionQuote,
        );
      }
      if (quote.appliedFxRateVersionId != null &&
          quote.appliedFxRateVersionId! <= 0) {
        throw const PromotionFundingException(
          PromotionFundingError.invalidCommissionQuote,
        );
      }
      return PromotionMerchantCommissionAttribution(
        storeId: resolution.storeId,
        branchId: resolution.branchId,
        status: PromotionCommissionStatus.quoted,
        merchantCommissionMinor: quote.resultMinor,
        merchantCommissionCurrency: quote.agreementCurrency,
        agreementScope: quote.scope,
        agreementVersionId: quote.agreementVersionId,
        agreementFxRateVersionId: quote.fxRateVersionId,
        appliedCommissionFxRateVersionId: quote.appliedFxRateVersionId,
      );
    }
    if (quote != null) {
      throw const PromotionFundingException(
        PromotionFundingError.invalidCommissionQuote,
      );
    }
    if (resolution.status == PromotionCommissionStatus.unknown) {
      return PromotionMerchantCommissionAttribution(
        storeId: resolution.storeId,
        branchId: resolution.branchId,
        status: PromotionCommissionStatus.unknown,
        merchantCommissionMinor: null,
        merchantCommissionCurrency: null,
        agreementScope: null,
        agreementVersionId: null,
        agreementFxRateVersionId: null,
        appliedCommissionFxRateVersionId: null,
      );
    }
    if (resolution.status == PromotionCommissionStatus.noApplicableAgreement) {
      return PromotionMerchantCommissionAttribution(
        storeId: resolution.storeId,
        branchId: resolution.branchId,
        status: PromotionCommissionStatus.noApplicableAgreement,
        merchantCommissionMinor: null,
        merchantCommissionCurrency: null,
        agreementScope: null,
        agreementVersionId: null,
        agreementFxRateVersionId: null,
        appliedCommissionFxRateVersionId: null,
      );
    }
    throw const PromotionFundingException(
      PromotionFundingError.invalidCommissionQuote,
    );
  }

  static void _validateAmount(BigInt amountMinor) {
    if (amountMinor < BigInt.zero) {
      throw const PromotionFundingException(
        PromotionFundingError.negativeAmount,
      );
    }
    if (amountMinor > _maxSignedBigint) {
      throw const PromotionFundingException(
        PromotionFundingError.amountOutOfRange,
      );
    }
  }
}

final class PromotionFundingConversion {
  PromotionFundingConversion._();

  static final BigInt _minSignedBigint = BigInt.parse('-9223372036854775808');
  static final BigInt _maxSignedBigint = BigInt.parse('9223372036854775807');

  /// Converts one explicitly requested report amount using an approved,
  /// effective T041 version whose exact currency direction is supplied.
  static PromotionConvertedMoney convert({
    required BigInt amountMinor,
    required FxCurrency sourceCurrency,
    required FxCurrency targetCurrency,
    required DateTime atUtc,
    required FxRateVersion? fxVersion,
  }) {
    if (!atUtc.isUtc) {
      throw const PromotionFundingException(PromotionFundingError.invalidInput);
    }
    if (amountMinor < _minSignedBigint || amountMinor > _maxSignedBigint) {
      throw const PromotionFundingException(
        PromotionFundingError.amountOutOfRange,
      );
    }
    if (sourceCurrency == targetCurrency) {
      if (fxVersion != null) {
        throw const PromotionFundingException(
          PromotionFundingError.invalidFxVersion,
        );
      }
      return PromotionConvertedMoney(
        amountMinor: amountMinor,
        currency: targetCurrency,
        fxRateVersionId: null,
        roundingMode: null,
      );
    }
    if (fxVersion == null) {
      throw const PromotionFundingException(
        PromotionFundingError.missingFxVersion,
      );
    }
    if (fxVersion.fxRateVersionId <= 0 ||
        fxVersion.state != 'approved' ||
        fxVersion.policy.sourceCurrency != sourceCurrency ||
        fxVersion.policy.targetCurrency != targetCurrency) {
      throw const PromotionFundingException(
        PromotionFundingError.invalidFxVersion,
      );
    }
    if (fxVersion.effectiveFrom.toUtc().isAfter(atUtc.toUtc())) {
      throw const PromotionFundingException(
        PromotionFundingError.fxNotEffective,
      );
    }
    try {
      final converted = FxMoneyConverter.convertMinor(
        sourceMinor: amountMinor.toInt(),
        policy: fxVersion.policy,
      );
      return PromotionConvertedMoney(
        amountMinor: BigInt.from(converted),
        currency: targetCurrency,
        fxRateVersionId: fxVersion.fxRateVersionId,
        roundingMode: fxVersion.policy.roundingMode,
      );
    } on FxMoneyException catch (error) {
      throw PromotionFundingException(
        error.code == FxMoneyError.invalidPolicy
            ? PromotionFundingError.invalidFxVersion
            : PromotionFundingError.fxOutOfRange,
      );
    }
  }
}

final class PromotionConvertedMoney {
  const PromotionConvertedMoney({
    required this.amountMinor,
    required this.currency,
    required this.fxRateVersionId,
    required this.roundingMode,
  });

  final BigInt amountMinor;
  final FxCurrency currency;
  final int? fxRateVersionId;
  final FxRoundingMode? roundingMode;
}
