import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:delivery_marketplace_api/pricing/merchant_agreements/merchant_agreement_models.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_converter.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';

final class MerchantAgreementCalculator {
  MerchantAgreementCalculator._();

  static final BigInt _minSignedBigint = BigInt.parse('-9223372036854775808');
  static final BigInt _maxSignedBigint = BigInt.parse('9223372036854775807');

  static MerchantAgreementQuote calculate({
    required List<MerchantAgreementVersion> candidates,
    required MerchantAgreementQuoteInput input,
    required FxRateVersion? fxVersion,
  }) {
    if (input.storeId <= 0 ||
        (input.branchId != null && input.branchId! <= 0) ||
        input.invoiceMinor < BigInt.zero ||
        input.invoiceMinor > _maxSignedBigint ||
        input.occurredAtUtc.isUtc != true) {
      throw const MerchantAgreementCalculationException(
        MerchantAgreementError.invalidPolicy,
      );
    }

    final applicable = candidates
        .where(
          (version) =>
              version.state == MerchantAgreementState.approved &&
              version.storeId == input.storeId &&
              (version.scope == MerchantAgreementScope.store
                  ? version.branchId == null
                  : version.branchId == input.branchId &&
                        input.branchId != null) &&
              _contains(version, input.occurredAtUtc),
        )
        .toList(growable: false);
    if (applicable.isEmpty) {
      throw const MerchantAgreementCalculationException(
        MerchantAgreementError.configurationMissing,
      );
    }

    final selected = selectVersion(applicable);
    _validateVersion(selected);

    var invoiceInAgreementCurrency = input.invoiceMinor;
    int? appliedFxVersionId;
    if (selected.kind == MerchantAgreementKind.percentageOfInvoice) {
      if (selected.invoiceBasisKey == null ||
          selected.invoiceBasisKey!.trim().isEmpty ||
          input.invoiceBasisKey != selected.invoiceBasisKey) {
        throw const MerchantAgreementCalculationException(
          MerchantAgreementError.basisMismatch,
        );
      }
      if (input.invoiceCurrency != selected.currency) {
        if (fxVersion == null ||
            selected.fxRateVersionId != fxVersion.fxRateVersionId ||
            fxVersion.state != 'approved' ||
            fxVersion.policy.sourceCurrency != input.invoiceCurrency ||
            fxVersion.policy.targetCurrency != selected.currency ||
            fxVersion.effectiveFromUtcCheck(input.occurredAtUtc) == false) {
          throw const MerchantAgreementCalculationException(
            MerchantAgreementError.invalidFxVersion,
          );
        }
        try {
          invoiceInAgreementCurrency = BigInt.from(
            FxMoneyConverter.convertMinor(
              sourceMinor: input.invoiceMinor.toInt(),
              policy: fxVersion.policy,
            ),
          );
        } on FxMoneyException {
          throw const MerchantAgreementCalculationException(
            MerchantAgreementError.invalidFxVersion,
          );
        }
        appliedFxVersionId = fxVersion.fxRateVersionId;
      } else if (selected.fxRateVersionId != null) {
        if (fxVersion == null ||
            fxVersion.fxRateVersionId != selected.fxRateVersionId ||
            fxVersion.state != 'approved' ||
            fxVersion.effectiveFrom.isAfter(input.occurredAtUtc)) {
          throw const MerchantAgreementCalculationException(
            MerchantAgreementError.invalidFxVersion,
          );
        }
      }
    }

    final basis = selected.kind == MerchantAgreementKind.percentageOfInvoice
        ? invoiceInAgreementCurrency
        : BigInt.one;
    final resultNumerator = basis * selected.amountNumerator;
    final result = _roundRatio(
      resultNumerator,
      selected.amountDenominator,
      selected.roundingMode,
    );
    if (result < _minSignedBigint || result > _maxSignedBigint) {
      throw const MerchantAgreementCalculationException(
        MerchantAgreementError.outputOutOfRange,
      );
    }

    return MerchantAgreementQuote(
      agreementVersionId: selected.agreementVersionId,
      storeId: selected.storeId,
      branchId: selected.branchId,
      scope: selected.scope,
      kind: selected.kind,
      invoiceBasisKey: selected.invoiceBasisKey,
      invoiceMinor: input.invoiceMinor,
      invoiceCurrency: input.invoiceCurrency,
      resultMinor: result,
      agreementCurrency: selected.currency,
      fxRateVersionId: selected.fxRateVersionId,
      appliedFxRateVersionId: appliedFxVersionId,
      occurredAtUtc: input.occurredAtUtc,
    );
  }

  static MerchantAgreementVersion selectVersion(
    List<MerchantAgreementVersion> applicable,
  ) {
    if (applicable.isEmpty) {
      throw const MerchantAgreementCalculationException(
        MerchantAgreementError.configurationMissing,
      );
    }
    return _select(applicable);
  }

  static MerchantAgreementVersion _select(
    List<MerchantAgreementVersion> applicable,
  ) {
    if (applicable.length == 1) return applicable.single;
    final policy = applicable.first.selectionPolicy;
    if (applicable.any((version) => version.selectionPolicy != policy)) {
      throw const MerchantAgreementCalculationException(
        MerchantAgreementError.conflict,
      );
    }
    if (applicable.any((version) => version.priority == null)) {
      throw const MerchantAgreementCalculationException(
        MerchantAgreementError.conflict,
      );
    }
    final priorities = applicable.map((version) => version.priority!).toSet();
    if (priorities.length != applicable.length) {
      throw const MerchantAgreementCalculationException(
        MerchantAgreementError.conflict,
      );
    }
    final sorted = applicable.toList()
      ..sort((left, right) {
        final compared = left.priority!.compareTo(right.priority!);
        return policy == MerchantAgreementSelectionPolicy.lowestPriorityWins
            ? compared
            : -compared;
      });
    return sorted.first;
  }

  static bool _contains(MerchantAgreementVersion version, DateTime instant) {
    final afterStart = version.includeEffectiveFrom
        ? !instant.isBefore(version.effectiveFromUtc)
        : instant.isAfter(version.effectiveFromUtc);
    final until = version.effectiveUntilUtc;
    if (until == null) return afterStart;
    final untilInclusive = version.includeEffectiveUntil;
    if (untilInclusive == null) {
      throw const MerchantAgreementCalculationException(
        MerchantAgreementError.invalidPolicy,
      );
    }
    return afterStart &&
        (untilInclusive ? !instant.isAfter(until) : instant.isBefore(until));
  }

  static void _validateVersion(MerchantAgreementVersion version) {
    if (version.agreementVersionId <= 0 ||
        version.storeId <= 0 ||
        (version.scope == MerchantAgreementScope.branch &&
            (version.branchId == null || version.branchId! <= 0)) ||
        (version.scope == MerchantAgreementScope.store &&
            version.branchId != null) ||
        version.amountNumerator < BigInt.zero ||
        version.amountDenominator <= BigInt.zero ||
        version.amountNumerator > _maxSignedBigint ||
        version.amountDenominator > _maxSignedBigint ||
        (version.kind == MerchantAgreementKind.fixedPerOrder &&
            version.fxRateVersionId != null) ||
        (version.effectiveUntilUtc != null &&
            (version.includeEffectiveUntil == null ||
                version.effectiveUntilUtc!.isBefore(version.effectiveFromUtc) ||
                (version.effectiveUntilUtc == version.effectiveFromUtc &&
                    !(version.includeEffectiveFrom &&
                        version.includeEffectiveUntil!)))) ||
        (version.effectiveUntilUtc == null &&
            version.includeEffectiveUntil != null)) {
      throw const MerchantAgreementCalculationException(
        MerchantAgreementError.invalidPolicy,
      );
    }
  }

  static BigInt _roundRatio(
    BigInt numerator,
    BigInt denominator,
    FxRoundingMode mode,
  ) {
    final quotient = numerator ~/ denominator;
    final remainder = numerator.remainder(denominator);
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
      FxRoundingMode.halfEven => _halfEven(quotient, remainder, denominator),
    };
  }

  static BigInt _halfEven(
    BigInt quotient,
    BigInt remainder,
    BigInt denominator,
  ) {
    final comparison = remainder.abs() * BigInt.two;
    if (comparison < denominator) return quotient;
    final direction = remainder.isNegative ? -BigInt.one : BigInt.one;
    if (comparison > denominator || quotient.isOdd) return quotient + direction;
    return quotient;
  }
}

extension on FxRateVersion {
  bool effectiveFromUtcCheck(DateTime instant) =>
      !effectiveFrom.isAfter(instant);
}
