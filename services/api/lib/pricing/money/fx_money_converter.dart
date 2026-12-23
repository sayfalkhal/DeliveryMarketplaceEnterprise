import 'fx_money_policy.dart';

enum FxMoneyError { invalidPolicy, inputOutOfRange, outputOutOfRange }

final class FxMoneyException implements Exception {
  const FxMoneyException(this.code);

  final FxMoneyError code;

  @override
  String toString() => 'FxMoneyException(${code.name})';
}

final class FxMoneyConverter {
  FxMoneyConverter._();

  static final BigInt _minSignedBigint = BigInt.parse('-9223372036854775808');
  static final BigInt _maxSignedBigint = BigInt.parse('9223372036854775807');

  /// Converts minor units using only exact integer arithmetic.
  ///
  /// [policy] must include an explicit rate, margin and rounding mode. No
  /// defaults are inferred. Negative values are supported for signed inputs;
  /// a zero amount is valid and converts to zero.
  static int convertMinor({
    required int sourceMinor,
    required FxMoneyPolicy policy,
  }) {
    final source = BigInt.from(sourceMinor);
    if (source < _minSignedBigint || source > _maxSignedBigint) {
      throw const FxMoneyException(FxMoneyError.inputOutOfRange);
    }
    if (policy.sourceCurrency == policy.targetCurrency ||
        policy.rateNumerator <= BigInt.zero ||
        policy.rateDenominator <= BigInt.zero ||
        policy.marginDenominator <= BigInt.zero ||
        policy.marginDenominator + policy.marginNumerator <= BigInt.zero) {
      throw const FxMoneyException(FxMoneyError.invalidPolicy);
    }

    final sourceScale = _minorUnitsPerMajor(policy.sourceCurrency);
    final targetScale = _minorUnitsPerMajor(policy.targetCurrency);
    final numerator =
        source *
        policy.rateNumerator *
        targetScale *
        (policy.marginDenominator + policy.marginNumerator);
    final denominator =
        policy.rateDenominator * sourceScale * policy.marginDenominator;
    final quotient = numerator ~/ denominator;
    final remainder = numerator.remainder(denominator);
    final rounded = _round(
      quotient: quotient,
      remainder: remainder,
      denominator: denominator,
      mode: policy.roundingMode,
    );

    if (rounded < _minSignedBigint || rounded > _maxSignedBigint) {
      throw const FxMoneyException(FxMoneyError.outputOutOfRange);
    }
    return rounded.toInt();
  }

  static BigInt _minorUnitsPerMajor(FxCurrency currency) => switch (currency) {
    FxCurrency.USD => BigInt.from(100),
    FxCurrency.LBP => BigInt.one,
  };

  static BigInt _round({
    required BigInt quotient,
    required BigInt remainder,
    required BigInt denominator,
    required FxRoundingMode mode,
  }) {
    if (remainder == BigInt.zero) return quotient;
    final direction = remainder.isNegative ? -BigInt.one : BigInt.one;
    return switch (mode) {
      FxRoundingMode.towardZero => quotient,
      FxRoundingMode.awayFromZero => quotient + direction,
      FxRoundingMode.floor =>
        remainder.isNegative ? quotient - BigInt.one : quotient,
      FxRoundingMode.ceiling =>
        remainder.isNegative ? quotient : quotient + BigInt.one,
      FxRoundingMode.halfUp =>
        remainder.abs() * BigInt.two >= denominator
            ? quotient + direction
            : quotient,
      FxRoundingMode.halfEven => _halfEven(
        quotient: quotient,
        remainder: remainder,
        denominator: denominator,
        direction: direction,
      ),
    };
  }

  static BigInt _halfEven({
    required BigInt quotient,
    required BigInt remainder,
    required BigInt denominator,
    required BigInt direction,
  }) {
    final comparison = remainder.abs() * BigInt.two;
    if (comparison < denominator) return quotient;
    if (comparison > denominator || quotient.isOdd) return quotient + direction;
    return quotient;
  }
}
