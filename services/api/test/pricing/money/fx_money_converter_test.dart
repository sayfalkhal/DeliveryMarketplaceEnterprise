import 'package:delivery_marketplace_api/pricing/money/fx_money_converter.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:test/test.dart';

void main() {
  group('FxMoneyConverter exact minor-unit conversion', () {
    test('converts USD cents to LBP units using the explicit rate', () {
      final result = FxMoneyConverter.convertMinor(
        sourceMinor: 1250,
        policy: _policy(
          FxCurrency.USD,
          FxCurrency.LBP,
          rateNumerator: 15000,
          rateDenominator: 1,
          marginNumerator: 0,
          marginDenominator: 1,
          roundingMode: FxRoundingMode.halfUp,
        ),
      );

      expect(result, 187500);
    });

    test('converts LBP units to USD cents using the explicit inverse rate', () {
      final result = FxMoneyConverter.convertMinor(
        sourceMinor: 187500,
        policy: _policy(
          FxCurrency.LBP,
          FxCurrency.USD,
          rateNumerator: 1,
          rateDenominator: 15000,
          marginNumerator: 0,
          marginDenominator: 1,
          roundingMode: FxRoundingMode.halfUp,
        ),
      );

      expect(result, 1250);
    });

    test('applies the configured margin exactly without a default', () {
      final result = FxMoneyConverter.convertMinor(
        sourceMinor: 500,
        policy: _policy(
          FxCurrency.USD,
          FxCurrency.LBP,
          rateNumerator: 1,
          rateDenominator: 1,
          marginNumerator: 1,
          marginDenominator: 10,
          roundingMode: FxRoundingMode.halfUp,
        ),
      );

      // 500 USD minor units = 5 USD; 10% margin yields 5.5 LBP -> 6.
      expect(result, 6);
    });

    test('supports signed values and zero within signed BIGINT bounds', () {
      final policy = _policy(
        FxCurrency.LBP,
        FxCurrency.USD,
        rateNumerator: 1,
        rateDenominator: 100,
        marginNumerator: 0,
        marginDenominator: 1,
        roundingMode: FxRoundingMode.halfUp,
      );

      expect(
        FxMoneyConverter.convertMinor(
          sourceMinor: 9223372036854775807,
          policy: policy,
        ),
        9223372036854775807,
      );
      expect(
        FxMoneyConverter.convertMinor(
          sourceMinor: -9223372036854775808,
          policy: policy,
        ),
        -9223372036854775808,
      );
      expect(FxMoneyConverter.convertMinor(sourceMinor: 0, policy: policy), 0);
    });

    test('rejects results above or below signed BIGINT', () {
      final producesTooLarge = _policy(
        FxCurrency.LBP,
        FxCurrency.USD,
        rateNumerator: 9223372036854775807,
        rateDenominator: 100,
        marginNumerator: 0,
        marginDenominator: 1,
        roundingMode: FxRoundingMode.halfUp,
      );
      expect(
        () => FxMoneyConverter.convertMinor(
          sourceMinor: 2,
          policy: producesTooLarge,
        ),
        throwsA(
          isA<FxMoneyException>().having(
            (error) => error.code,
            'code',
            FxMoneyError.outputOutOfRange,
          ),
        ),
      );

      final producesTooSmall = _policy(
        FxCurrency.LBP,
        FxCurrency.USD,
        rateNumerator: 9223372036854775807,
        rateDenominator: 100,
        marginNumerator: 0,
        marginDenominator: 1,
        roundingMode: FxRoundingMode.halfUp,
      );
      expect(
        () => FxMoneyConverter.convertMinor(
          sourceMinor: -2,
          policy: producesTooSmall,
        ),
        throwsA(
          isA<FxMoneyException>().having(
            (error) => error.code,
            'code',
            FxMoneyError.outputOutOfRange,
          ),
        ),
      );
    });

    test('applies every rounding rule for positive and negative half ties', () {
      final cases = <(FxRoundingMode, int, int)>[
        (FxRoundingMode.towardZero, 0, 0),
        (FxRoundingMode.awayFromZero, 1, -1),
        (FxRoundingMode.floor, 0, -1),
        (FxRoundingMode.ceiling, 1, 0),
        (FxRoundingMode.halfUp, 1, -1),
        (FxRoundingMode.halfEven, 0, 0),
      ];

      for (final (roundingMode, positiveExpected, negativeExpected) in cases) {
        final policy = _policy(
          FxCurrency.USD,
          FxCurrency.LBP,
          rateNumerator: 1,
          rateDenominator: 1,
          marginNumerator: 0,
          marginDenominator: 1,
          roundingMode: roundingMode,
        );
        expect(
          FxMoneyConverter.convertMinor(sourceMinor: 50, policy: policy),
          positiveExpected,
          reason: '$roundingMode positive half tie',
        );
        expect(
          FxMoneyConverter.convertMinor(sourceMinor: -50, policy: policy),
          negativeExpected,
          reason: '$roundingMode negative half tie',
        );
      }
    });

    test('rejects invalid rate and margin policies', () {
      final invalidPolicies = [
        _policy(
          FxCurrency.USD,
          FxCurrency.LBP,
          rateNumerator: 0,
          rateDenominator: 1,
          marginNumerator: 0,
          marginDenominator: 1,
          roundingMode: FxRoundingMode.halfUp,
        ),
        _policy(
          FxCurrency.USD,
          FxCurrency.LBP,
          rateNumerator: -1,
          rateDenominator: 1,
          marginNumerator: 0,
          marginDenominator: 1,
          roundingMode: FxRoundingMode.halfUp,
        ),
        _policy(
          FxCurrency.USD,
          FxCurrency.LBP,
          rateNumerator: 1,
          rateDenominator: 0,
          marginNumerator: 0,
          marginDenominator: 1,
          roundingMode: FxRoundingMode.halfUp,
        ),
        _policy(
          FxCurrency.USD,
          FxCurrency.LBP,
          rateNumerator: 1,
          rateDenominator: -1,
          marginNumerator: 0,
          marginDenominator: 1,
          roundingMode: FxRoundingMode.halfUp,
        ),
        _policy(
          FxCurrency.USD,
          FxCurrency.LBP,
          rateNumerator: 1,
          rateDenominator: 1,
          marginNumerator: 0,
          marginDenominator: 0,
          roundingMode: FxRoundingMode.halfUp,
        ),
        _policy(
          FxCurrency.USD,
          FxCurrency.LBP,
          rateNumerator: 1,
          rateDenominator: 1,
          marginNumerator: -1,
          marginDenominator: 1,
          roundingMode: FxRoundingMode.halfUp,
        ),
        _policy(
          FxCurrency.USD,
          FxCurrency.USD,
          rateNumerator: 1,
          rateDenominator: 1,
          marginNumerator: 0,
          marginDenominator: 1,
          roundingMode: FxRoundingMode.halfUp,
        ),
        _policy(
          FxCurrency.LBP,
          FxCurrency.LBP,
          rateNumerator: 1,
          rateDenominator: 1,
          marginNumerator: 0,
          marginDenominator: 1,
          roundingMode: FxRoundingMode.halfUp,
        ),
      ];

      for (final policy in invalidPolicies) {
        expect(
          () => FxMoneyConverter.convertMinor(sourceMinor: 1, policy: policy),
          throwsA(
            isA<FxMoneyException>().having(
              (error) => error.code,
              'code',
              FxMoneyError.invalidPolicy,
            ),
          ),
        );
      }
    });
  });
}

FxMoneyPolicy _policy(
  FxCurrency sourceCurrency,
  FxCurrency targetCurrency, {
  required int rateNumerator,
  required int rateDenominator,
  required int marginNumerator,
  required int marginDenominator,
  required FxRoundingMode roundingMode,
}) => FxMoneyPolicy(
  sourceCurrency: sourceCurrency,
  targetCurrency: targetCurrency,
  rateNumerator: BigInt.from(rateNumerator),
  rateDenominator: BigInt.from(rateDenominator),
  marginNumerator: BigInt.from(marginNumerator),
  marginDenominator: BigInt.from(marginDenominator),
  roundingMode: roundingMode,
);
