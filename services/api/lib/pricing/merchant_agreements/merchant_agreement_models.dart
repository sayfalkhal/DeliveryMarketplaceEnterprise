import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';

enum MerchantAgreementScope { store, branch }

enum MerchantAgreementKind { percentageOfInvoice, fixedPerOrder }

enum MerchantAgreementSelectionPolicy {
  lowestPriorityWins,
  highestPriorityWins,
}

enum MerchantAgreementState { draft, pending, approved, rejected }

enum MerchantSubscriptionStatus { active, inactive }

enum MerchantAgreementError {
  invalidPolicy,
  configurationMissing,
  conflict,
  basisMismatch,
  invalidFxVersion,
  outputOutOfRange,
}

final class MerchantAgreementCalculationException implements Exception {
  const MerchantAgreementCalculationException(this.code);

  final MerchantAgreementError code;

  @override
  String toString() => 'MerchantAgreementCalculationException(${code.name})';
}

final class MerchantAgreementValidationException implements Exception {
  const MerchantAgreementValidationException(this.message);

  final String message;
}

final class MerchantAgreementAuthorizationException implements Exception {
  const MerchantAgreementAuthorizationException();
}

final class MerchantAgreementNotFoundException implements Exception {
  const MerchantAgreementNotFoundException();
}

final class MerchantAgreementConflictException implements Exception {
  const MerchantAgreementConflictException();
}

final class MerchantAgreementVersion {
  const MerchantAgreementVersion({
    required this.agreementVersionId,
    required this.storeId,
    required this.branchId,
    required this.scope,
    required this.kind,
    required this.amountNumerator,
    required this.amountDenominator,
    required this.currency,
    required this.roundingMode,
    required this.fxRateVersionId,
    required this.priority,
    required this.selectionPolicy,
    required this.invoiceBasisKey,
    required this.effectiveFromUtc,
    required this.includeEffectiveFrom,
    required this.effectiveUntilUtc,
    required this.includeEffectiveUntil,
    required this.state,
    required this.approvalId,
    required this.createdByAccountId,
    required this.createdAtUtc,
  });

  final int agreementVersionId;
  final int storeId;
  final int? branchId;
  final MerchantAgreementScope scope;
  final MerchantAgreementKind kind;
  final BigInt amountNumerator;
  final BigInt amountDenominator;
  final FxCurrency currency;
  final FxRoundingMode roundingMode;
  final int? fxRateVersionId;
  final int? priority;
  final MerchantAgreementSelectionPolicy selectionPolicy;
  final String? invoiceBasisKey;
  final DateTime effectiveFromUtc;
  final bool includeEffectiveFrom;
  final DateTime? effectiveUntilUtc;
  final bool? includeEffectiveUntil;
  final MerchantAgreementState state;
  final int? approvalId;
  final int createdByAccountId;
  final DateTime createdAtUtc;

  static MerchantAgreementVersion fromRow(List<Object?> row) =>
      MerchantAgreementVersion(
        agreementVersionId: row[0] as int,
        storeId: row[1] as int,
        branchId: row[2] as int?,
        scope: MerchantAgreementScope.values.byName(row[3] as String),
        kind: MerchantAgreementKind.values.byName(row[4] as String),
        amountNumerator: BigInt.parse(row[5] as String),
        amountDenominator: BigInt.parse(row[6] as String),
        currency: FxCurrency.values.byName(row[7] as String),
        roundingMode: FxRoundingMode.values.byName(row[8] as String),
        fxRateVersionId: row[9] as int?,
        priority: row[10] as int?,
        selectionPolicy: MerchantAgreementSelectionPolicy.values.byName(
          row[11] as String,
        ),
        invoiceBasisKey: row[12] as String?,
        effectiveFromUtc: (row[13] as DateTime).toUtc(),
        includeEffectiveFrom: row[14] as bool,
        effectiveUntilUtc: (row[15] as DateTime?)?.toUtc(),
        includeEffectiveUntil: row[16] as bool?,
        state: MerchantAgreementState.values.byName(row[17] as String),
        approvalId: row[18] as int?,
        createdByAccountId: row[19] as int,
        createdAtUtc: (row[20] as DateTime).toUtc(),
      );

  Map<String, Object?> toJson() => {
    'agreementVersionId': agreementVersionId,
    'storeId': storeId,
    'branchId': branchId,
    'scope': scope.name,
    'kind': kind.name,
    'amountNumerator': amountNumerator.toString(),
    'amountDenominator': amountDenominator.toString(),
    'currency': currency.name,
    'roundingMode': roundingMode.name,
    'fxRateVersionId': fxRateVersionId,
    'priority': priority,
    'selectionPolicy': selectionPolicy.name,
    'invoiceBasisKey': invoiceBasisKey,
    'effectiveFromUtc': effectiveFromUtc.toIso8601String(),
    'includeEffectiveFrom': includeEffectiveFrom,
    'effectiveUntilUtc': effectiveUntilUtc?.toIso8601String(),
    'includeEffectiveUntil': includeEffectiveUntil,
    'state': state.name,
    'approvalId': approvalId,
    'createdByAccountId': createdByAccountId,
    'createdAtUtc': createdAtUtc.toIso8601String(),
  };
}

final class MerchantSubscriptionVersion {
  const MerchantSubscriptionVersion({
    required this.subscriptionVersionId,
    required this.storeId,
    required this.feeMinor,
    required this.feeCurrency,
    required this.status,
    required this.effectiveFromUtc,
    required this.includeEffectiveFrom,
    required this.effectiveUntilUtc,
    required this.includeEffectiveUntil,
    required this.state,
    required this.approvalId,
    required this.createdByAccountId,
    required this.createdAtUtc,
  });

  final int subscriptionVersionId;
  final int storeId;
  final BigInt? feeMinor;
  final FxCurrency? feeCurrency;
  final MerchantSubscriptionStatus status;
  final DateTime effectiveFromUtc;
  final bool includeEffectiveFrom;
  final DateTime? effectiveUntilUtc;
  final bool? includeEffectiveUntil;
  final MerchantAgreementState state;
  final int? approvalId;
  final int createdByAccountId;
  final DateTime createdAtUtc;

  static MerchantSubscriptionVersion fromRow(List<Object?> row) =>
      MerchantSubscriptionVersion(
        subscriptionVersionId: row[0] as int,
        storeId: row[1] as int,
        feeMinor: row[2] == null ? null : BigInt.parse(row[2] as String),
        feeCurrency: row[3] == null
            ? null
            : FxCurrency.values.byName(row[3] as String),
        status: MerchantSubscriptionStatus.values.byName(row[4] as String),
        effectiveFromUtc: (row[5] as DateTime).toUtc(),
        includeEffectiveFrom: row[6] as bool,
        effectiveUntilUtc: (row[7] as DateTime?)?.toUtc(),
        includeEffectiveUntil: row[8] as bool?,
        state: MerchantAgreementState.values.byName(row[9] as String),
        approvalId: row[10] as int?,
        createdByAccountId: row[11] as int,
        createdAtUtc: (row[12] as DateTime).toUtc(),
      );

  Map<String, Object?> toJson() => {
    'subscriptionVersionId': subscriptionVersionId,
    'storeId': storeId,
    'feeMinor': feeMinor?.toString(),
    'feeCurrency': feeCurrency?.name,
    'status': status.name,
    'effectiveFromUtc': effectiveFromUtc.toIso8601String(),
    'includeEffectiveFrom': includeEffectiveFrom,
    'effectiveUntilUtc': effectiveUntilUtc?.toIso8601String(),
    'includeEffectiveUntil': includeEffectiveUntil,
    'state': state.name,
    'approvalId': approvalId,
    'createdByAccountId': createdByAccountId,
    'createdAtUtc': createdAtUtc.toIso8601String(),
  };
}

final class MerchantAgreementQuoteInput {
  const MerchantAgreementQuoteInput({
    required this.storeId,
    required this.branchId,
    required this.occurredAtUtc,
    required this.invoiceMinor,
    required this.invoiceCurrency,
    required this.invoiceBasisKey,
  });

  final int storeId;
  final int? branchId;
  final DateTime occurredAtUtc;
  final BigInt invoiceMinor;
  final FxCurrency invoiceCurrency;
  final String? invoiceBasisKey;
}

final class MerchantAgreementQuote {
  const MerchantAgreementQuote({
    required this.agreementVersionId,
    required this.storeId,
    required this.branchId,
    required this.scope,
    required this.kind,
    required this.invoiceBasisKey,
    required this.invoiceMinor,
    required this.invoiceCurrency,
    required this.resultMinor,
    required this.agreementCurrency,
    required this.fxRateVersionId,
    required this.appliedFxRateVersionId,
    required this.occurredAtUtc,
  });

  final int agreementVersionId;
  final int storeId;
  final int? branchId;
  final MerchantAgreementScope scope;
  final MerchantAgreementKind kind;
  final String? invoiceBasisKey;
  final BigInt invoiceMinor;
  final FxCurrency invoiceCurrency;
  final BigInt resultMinor;
  final FxCurrency agreementCurrency;
  final int? fxRateVersionId;
  final int? appliedFxRateVersionId;
  final DateTime occurredAtUtc;

  Map<String, Object?> toJson() => {
    'agreementVersionId': agreementVersionId,
    'storeId': storeId,
    'branchId': branchId,
    'scope': scope.name,
    'kind': kind.name,
    'invoiceBasisKey': invoiceBasisKey,
    'invoiceMinor': invoiceMinor.toString(),
    'invoiceCurrency': invoiceCurrency.name,
    'resultMinor': resultMinor.toString(),
    'agreementCurrency': agreementCurrency.name,
    'fxRateVersionId': fxRateVersionId,
    'appliedFxRateVersionId': appliedFxRateVersionId,
    'occurredAtUtc': occurredAtUtc.toUtc().toIso8601String(),
  };
}
