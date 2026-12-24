import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';

/// An immutable conversion policy version stored by the FX administration API.
final class FxRateVersion {
  const FxRateVersion({
    required this.fxRateVersionId,
    required this.policy,
    required this.effectiveFrom,
    required this.state,
    required this.approvalId,
    required this.createdByAccountId,
    required this.createdAt,
  });

  final int fxRateVersionId;
  final FxMoneyPolicy policy;
  final DateTime effectiveFrom;
  final String state;
  final int? approvalId;
  final int createdByAccountId;
  final DateTime createdAt;

  static FxRateVersion fromRow(List<Object?> row) => FxRateVersion(
    fxRateVersionId: row[0] as int,
    policy: FxMoneyPolicy(
      sourceCurrency: FxCurrency.values.byName(row[1] as String),
      targetCurrency: FxCurrency.values.byName(row[2] as String),
      rateNumerator: BigInt.parse(row[3] as String),
      rateDenominator: BigInt.parse(row[4] as String),
      marginNumerator: BigInt.parse(row[5] as String),
      marginDenominator: BigInt.parse(row[6] as String),
      roundingMode: FxRoundingMode.values.byName(row[7] as String),
    ),
    effectiveFrom: (row[8] as DateTime).toUtc(),
    state: row[9] as String,
    approvalId: row[10] as int?,
    createdByAccountId: row[11] as int,
    createdAt: (row[12] as DateTime).toUtc(),
  );

  Map<String, Object?> toJson() => {
    'fxRateVersionId': fxRateVersionId,
    'sourceCurrency': policy.sourceCurrency.name,
    'targetCurrency': policy.targetCurrency.name,
    'rateNumerator': policy.rateNumerator.toString(),
    'rateDenominator': policy.rateDenominator.toString(),
    'marginNumerator': policy.marginNumerator.toString(),
    'marginDenominator': policy.marginDenominator.toString(),
    'roundingMode': policy.roundingMode.name,
    'effectiveFrom': effectiveFrom.toUtc().toIso8601String(),
    'state': state,
    'approvalId': approvalId,
    'createdAt': createdAt.toUtc().toIso8601String(),
  };
}

final class FxConversionResult {
  const FxConversionResult({
    required this.version,
    required this.sourceMinor,
    required this.targetMinor,
  });

  final FxRateVersion version;
  final int sourceMinor;
  final int targetMinor;

  Map<String, Object?> toJson() => {
    'versionId': version.fxRateVersionId,
    'sourceCurrency': version.policy.sourceCurrency.name,
    'targetCurrency': version.policy.targetCurrency.name,
    'sourceMinor': sourceMinor,
    'targetMinor': targetMinor,
    'rateNumerator': version.policy.rateNumerator.toString(),
    'rateDenominator': version.policy.rateDenominator.toString(),
    'marginNumerator': version.policy.marginNumerator.toString(),
    'marginDenominator': version.policy.marginDenominator.toString(),
    'roundingMode': version.policy.roundingMode.name,
    'effectiveFrom': version.effectiveFrom.toUtc().toIso8601String(),
  };
}
