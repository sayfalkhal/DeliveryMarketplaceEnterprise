enum FxCurrency { USD, LBP }

enum FxRoundingMode {
  towardZero,
  awayFromZero,
  floor,
  ceiling,
  halfUp,
  halfEven,
}

final class FxMoneyPolicy {
  const FxMoneyPolicy({
    required this.sourceCurrency,
    required this.targetCurrency,
    required this.rateNumerator,
    required this.rateDenominator,
    required this.marginNumerator,
    required this.marginDenominator,
    required this.roundingMode,
  });

  final FxCurrency sourceCurrency;
  final FxCurrency targetCurrency;
  final BigInt rateNumerator;
  final BigInt rateDenominator;
  final BigInt marginNumerator;
  final BigInt marginDenominator;
  final FxRoundingMode roundingMode;
}
