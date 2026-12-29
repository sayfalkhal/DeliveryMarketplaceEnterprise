import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_converter.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/evaluation/promotion_evaluator_models.dart';

final class PromotionEvaluator {
  PromotionEvaluator._();

  static final BigInt _maxSignedBigInt = BigInt.parse('9223372036854775807');

  static PromotionEvaluationResult evaluate({
    required List<PromotionDefinitionVersion> definitions,
    required PromotionEvaluationInput input,
  }) {
    _validateInput(input);
    final versionIds = definitions
        .map((item) => item.promotionVersionId)
        .toSet();
    if (versionIds.length != definitions.length) {
      throw const PromotionEvaluationException(
        PromotionEvaluationError.duplicatePromotionVersion,
      );
    }

    final orderTotals = _orderTotalsByCurrency(input.lines);
    final skipped = <PromotionEvaluationSkip>[];
    final applied = <PromotionAppliedResult>[];
    for (final version in definitions) {
      _validateDefinition(version);
      final eligibility = _eligibility(version, input, orderTotals);
      if (eligibility.reason != null) {
        skipped.add(
          PromotionEvaluationSkip(
            promotionDefinitionId: version.promotionDefinitionId,
            promotionVersionId: version.promotionVersionId,
            reason: eligibility.reason!,
          ),
        );
        continue;
      }

      final scopedLines = _matchingLines(version, input.lines);
      final firstAppliedIndex = applied.length;
      switch (version.kind) {
        case PromotionKind.discount:
          if (version.valueKind == PromotionValueKind.fixed) {
            applied.addAll(_fixedLines(version, scopedLines, input));
          } else {
            applied.addAll(_percentageLines(version, scopedLines));
          }
        case PromotionKind.discountedDelivery:
          final deliveryQuote = input.deliveryFeeQuote;
          if (deliveryQuote == null) {
            throw const PromotionEvaluationException(
              PromotionEvaluationError.deliveryFeeRequired,
            );
          }
          applied.add(
            version.valueKind == PromotionValueKind.fixed
                ? _deliveryFixedLine(version, deliveryQuote, scopedLines, input)
                : _deliveryPercentageLine(version, deliveryQuote, scopedLines),
          );
        case PromotionKind.freeDelivery:
          final deliveryQuote = input.deliveryFeeQuote;
          if (deliveryQuote == null) {
            throw const PromotionEvaluationException(
              PromotionEvaluationError.deliveryFeeRequired,
            );
          }
          applied.add(_freeDeliveryLine(version, deliveryQuote, scopedLines));
        case PromotionKind.buyXGetY:
          final cap =
              input.remainingUsageCapByPromotionVersionId[version
                  .promotionVersionId];
          if (cap == 0) {
            skipped.add(
              PromotionEvaluationSkip(
                promotionDefinitionId: version.promotionDefinitionId,
                promotionVersionId: version.promotionVersionId,
                reason: PromotionEvaluationSkipReason.usageCapReached,
              ),
            );
            continue;
          }
          final result = _buyXGetYLines(version, input, scopedLines, cap);
          if (result == null) {
            skipped.add(
              PromotionEvaluationSkip(
                promotionDefinitionId: version.promotionDefinitionId,
                promotionVersionId: version.promotionVersionId,
                reason: PromotionEvaluationSkipReason.buyXGetYNotMet,
              ),
            );
            continue;
          }
          applied.addAll(result);
      }
      if (eligibility.fxVersionIds.isNotEmpty) {
        for (var index = firstAppliedIndex; index < applied.length; index++) {
          applied[index] = _withAdditionalFx(
            applied[index],
            eligibility.fxVersionIds,
          );
        }
      }
    }

    final appliedPromotionIds = applied
        .map((line) => line.promotionVersionId)
        .toSet();
    if (appliedPromotionIds.length > 1 &&
        applied.any((line) {
          final version = definitions.firstWhere(
            (item) => item.promotionVersionId == line.promotionVersionId,
          );
          return version.combinationRule ==
              PromotionCombinationRule.nonCombinable;
        })) {
      throw const PromotionEvaluationException(
        PromotionEvaluationError.conflict,
      );
    }

    final totals = <FxCurrency, BigInt>{};
    final lineTotals = <FxCurrency, BigInt>{};
    final deliveryTotals = <FxCurrency, BigInt>{};
    for (final line in applied) {
      final next =
          (totals[line.currency] ?? BigInt.zero) + line.customerDiscountMinor;
      _checkOutput(next);
      totals[line.currency] = next;
      if (line.isDeliveryDiscount) {
        final deliveryNext =
            (deliveryTotals[line.currency] ?? BigInt.zero) +
            line.customerDiscountMinor;
        _checkOutput(deliveryNext);
        deliveryTotals[line.currency] = deliveryNext;
      } else {
        final orderNext =
            (lineTotals[line.currency] ?? BigInt.zero) +
            line.customerDiscountMinor;
        _checkOutput(orderNext);
        lineTotals[line.currency] = orderNext;
      }
    }

    for (final entry in lineTotals.entries) {
      final payable = orderTotals[entry.key];
      if (payable == null || entry.value > payable) {
        throw const PromotionEvaluationException(
          PromotionEvaluationError.discountExceedsPayableBasis,
        );
      }
    }

    final deliveryAfter = <FxCurrency, BigInt>{};
    if (deliveryTotals.isNotEmpty) {
      final quote = input.deliveryFeeQuote;
      if (quote == null ||
          deliveryTotals.entries.any(
            (entry) =>
                entry.key != quote.currency ||
                entry.value > BigInt.from(quote.totalMinor),
          )) {
        throw const PromotionEvaluationException(
          PromotionEvaluationError.discountExceedsPayableBasis,
        );
      }
      deliveryAfter[quote.currency] =
          BigInt.from(quote.totalMinor) -
          (deliveryTotals[quote.currency] ?? BigInt.zero);
    }

    BigInt? reportTotal;
    final reportFxIds = <int>[];
    final reportCurrency = input.reportCurrency;
    if (reportCurrency != null) {
      reportTotal = BigInt.zero;
      for (final entry in totals.entries) {
        if (entry.key == reportCurrency) {
          reportTotal = (reportTotal ?? BigInt.zero) + entry.value;
        } else {
          final converted = _convertMinor(
            sourceMinor: entry.value,
            sourceCurrency: entry.key,
            targetCurrency: reportCurrency,
            atUtc: input.atUtc,
            fxVersions: input.fxVersions,
          );
          reportTotal = (reportTotal ?? BigInt.zero) + converted.minor;
          reportFxIds.add(converted.versionId);
        }
      }
      _checkOutput(reportTotal ?? BigInt.zero);
    }

    return PromotionEvaluationResult(
      applied: applied,
      skipped: skipped,
      totalCustomerDiscountsByCurrency: totals,
      deliveryFeeAfterByCurrency: deliveryAfter,
      deliveryFeeVersionId: input.deliveryFeeQuote?.deliveryFeeVersionId,
      deliveryFeeFxRateVersionId: input.deliveryFeeQuote?.fxRateVersionId,
      reportCurrency: reportCurrency,
      reportCustomerDiscountMinor: reportTotal,
      reportFxRateVersionIds: reportFxIds.toSet().toList()..sort(),
    );
  }

  /// Shared non-cart eligibility gate used by customer offer discovery and
  /// quote evaluation. It deliberately does not evaluate order minimums,
  /// product quantities, delivery charges, or monetary effects.
  static PromotionEvaluationSkipReason? customerContextSkipReason({
    required PromotionDefinitionVersion version,
    required DateTime atUtc,
    required String? regionKey,
    required Set<String> customerSegmentKeys,
    required Map<String, PromotionFirstOrderEvidence> firstOrderEvidenceByKey,
  }) {
    if (!version.enabled || version.state != PromotionState.approved) {
      return PromotionEvaluationSkipReason.disabled;
    }
    if (!_containsTime(version, atUtc)) {
      return PromotionEvaluationSkipReason.outsideEffectiveWindow;
    }
    if (version.regionKey != null && version.regionKey != regionKey) {
      return PromotionEvaluationSkipReason.regionMismatch;
    }
    return customerPolicySkipReason(
      version: version,
      customerSegmentKeys: customerSegmentKeys,
      firstOrderEvidenceByKey: firstOrderEvidenceByKey,
    );
  }

  static PromotionEvaluationSkipReason? customerPolicySkipReason({
    required PromotionDefinitionVersion version,
    required Set<String> customerSegmentKeys,
    required Map<String, PromotionFirstOrderEvidence> firstOrderEvidenceByKey,
  }) {
    if (version.customerSegmentKeys.isNotEmpty) {
      final matchedSegments = version.customerSegmentKeys
          .where(customerSegmentKeys.contains)
          .length;
      final segmentsMatch = switch (version.customerSegmentMatchMode) {
        PromotionSegmentMatchMode.any => matchedSegments > 0,
        PromotionSegmentMatchMode.all =>
          matchedSegments == version.customerSegmentKeys.length,
      };
      if (!segmentsMatch) {
        return PromotionEvaluationSkipReason.customerSegmentMismatch;
      }
    }
    final firstOrderKey = version.firstOrderEligibilityKey;
    if (firstOrderKey != null) {
      final evidence =
          firstOrderEvidenceByKey[firstOrderKey] ??
          PromotionFirstOrderEvidence.unknown;
      if (evidence == PromotionFirstOrderEvidence.ineligible) {
        return PromotionEvaluationSkipReason.firstOrderIneligible;
      }
      if (evidence == PromotionFirstOrderEvidence.unknown) {
        return PromotionEvaluationSkipReason.firstOrderUnknown;
      }
    }
    return null;
  }

  static ({PromotionEvaluationSkipReason? reason, List<int> fxVersionIds})
  _eligibility(
    PromotionDefinitionVersion version,
    PromotionEvaluationInput input,
    Map<FxCurrency, BigInt> orderTotals,
  ) {
    if (!version.enabled || version.state != PromotionState.approved) {
      return (
        reason: PromotionEvaluationSkipReason.disabled,
        fxVersionIds: const [],
      );
    }
    if (!_containsTime(version, input.atUtc)) {
      return (
        reason: PromotionEvaluationSkipReason.outsideEffectiveWindow,
        fxVersionIds: const [],
      );
    }
    if (_matchingLines(version, input.lines).isEmpty) {
      return (
        reason: PromotionEvaluationSkipReason.scopeMismatch,
        fxVersionIds: const [],
      );
    }
    if (version.regionKey != null && version.regionKey != input.regionKey) {
      return (
        reason: PromotionEvaluationSkipReason.regionMismatch,
        fxVersionIds: const [],
      );
    }
    final minimumFxIds = <int>[];
    if (version.minimumOrderMinor != null) {
      final convertedTotal = _orderTotalInCurrency(
        orderTotals,
        version.minimumOrderCurrency!,
        input,
      );
      minimumFxIds.addAll(convertedTotal.fxVersionIds);
      if (convertedTotal.minor < version.minimumOrderMinor!) {
        return (
          reason: PromotionEvaluationSkipReason.minimumNotMet,
          fxVersionIds: List.unmodifiable(minimumFxIds.toSet()),
        );
      }
    }
    final customerPolicyReason = customerPolicySkipReason(
      version: version,
      customerSegmentKeys: input.customerSegmentKeys,
      firstOrderEvidenceByKey: input.firstOrderEvidenceByKey,
    );
    if (customerPolicyReason != null) {
      return (
        reason: customerPolicyReason,
        fxVersionIds: List.unmodifiable(minimumFxIds.toSet()),
      );
    }
    return (
      reason: null,
      fxVersionIds: List.unmodifiable(minimumFxIds.toSet()),
    );
  }

  static ({BigInt minor, List<int> fxVersionIds}) _orderTotalInCurrency(
    Map<FxCurrency, BigInt> totals,
    FxCurrency targetCurrency,
    PromotionEvaluationInput input,
  ) {
    var result = BigInt.zero;
    final fxVersionIds = <int>[];
    for (final entry in totals.entries) {
      if (entry.key == targetCurrency) {
        result += entry.value;
      } else {
        final converted = _convertMinor(
          sourceMinor: entry.value,
          sourceCurrency: entry.key,
          targetCurrency: targetCurrency,
          atUtc: input.atUtc,
          fxVersions: input.fxVersions,
        );
        result += converted.minor;
        fxVersionIds.add(converted.versionId);
      }
      _checkOutput(result);
    }
    return (
      minor: result,
      fxVersionIds: List.unmodifiable(fxVersionIds.toSet()),
    );
  }

  static PromotionAppliedResult _withAdditionalFx(
    PromotionAppliedResult source,
    List<int> fxVersionIds,
  ) => PromotionAppliedResult(
    promotionDefinitionId: source.promotionDefinitionId,
    promotionVersionId: source.promotionVersionId,
    kind: source.kind,
    customerDiscountMinor: source.customerDiscountMinor,
    currency: source.currency,
    fundingSource: source.fundingSource,
    fundingStoreId: source.fundingStoreId,
    basisLineKeys: source.basisLineKeys,
    basisLines: source.basisLines,
    fxRateVersionIds: {...source.fxRateVersionIds, ...fxVersionIds}.toList()
      ..sort(),
    isDeliveryDiscount: source.isDeliveryDiscount,
    deliveryFeeVersionId: source.deliveryFeeVersionId,
    deliveryFeeFxRateVersionId: source.deliveryFeeFxRateVersionId,
    bonusItems: source.bonusItems,
  );

  static bool _containsTime(
    PromotionDefinitionVersion version,
    DateTime atUtc,
  ) {
    final afterStart = version.includeStart
        ? !atUtc.isBefore(version.startsAtUtc)
        : atUtc.isAfter(version.startsAtUtc);
    if (!afterStart) return false;
    final end = version.endsAtUtc;
    if (end == null) return true;
    final includeEnd = version.includeEnd;
    if (includeEnd == null) {
      throw const PromotionEvaluationException(
        PromotionEvaluationError.invalidInput,
      );
    }
    return includeEnd ? !atUtc.isAfter(end) : atUtc.isBefore(end);
  }

  static List<PromotionEvaluationLineInput> _matchingLines(
    PromotionDefinitionVersion version,
    List<PromotionEvaluationLineInput> lines,
  ) => lines
      .where(
        (line) => switch (version.scopeKind) {
          PromotionScopeKind.product => line.productId == version.scopeRefId,
          PromotionScopeKind.store => line.storeId == version.scopeRefId,
          PromotionScopeKind.branch => line.branchId == version.scopeRefId,
        },
      )
      .toList(growable: false);

  static List<PromotionAppliedResult> _percentageLines(
    PromotionDefinitionVersion version,
    List<PromotionEvaluationLineInput> lines,
  ) {
    final grouped = <FxCurrency, List<PromotionEvaluationLineInput>>{};
    for (final line in lines) {
      grouped.putIfAbsent(line.currency, () => []).add(line);
    }
    final applied = <PromotionAppliedResult>[];
    for (final entry in grouped.entries) {
      final basis = _sumLineTotals(entry.value);
      final discount = _roundRatio(
        basis * version.valueNumerator!,
        version.valueDenominator!,
        version.valueRoundingMode!,
      );
      if (discount > basis) {
        throw const PromotionEvaluationException(
          PromotionEvaluationError.discountExceedsPayableBasis,
        );
      }
      applied.add(
        _applied(
          version: version,
          discount: discount,
          currency: entry.key,
          lines: entry.value,
          isDeliveryDiscount: false,
          fxVersionIds: const [],
        ),
      );
    }
    return applied;
  }

  static List<PromotionAppliedResult> _fixedLines(
    PromotionDefinitionVersion version,
    List<PromotionEvaluationLineInput> lines,
    PromotionEvaluationInput input,
  ) {
    final grouped = <FxCurrency, List<PromotionEvaluationLineInput>>{};
    for (final line in lines) {
      grouped.putIfAbsent(line.currency, () => []).add(line);
    }
    if (version.fixedDiscountMultiplicity ==
        PromotionFixedDiscountMultiplicity.perCart) {
      if (grouped.length != 1) {
        throw const PromotionEvaluationException(
          PromotionEvaluationError.currencyMismatch,
        );
      }
      final entry = grouped.entries.single;
      final converted = version.valueCurrency == entry.key
          ? (minor: version.valueNumerator!, versionId: 0)
          : _convertMinor(
              sourceMinor: version.valueNumerator!,
              sourceCurrency: version.valueCurrency!,
              targetCurrency: entry.key,
              atUtc: input.atUtc,
              fxVersions: input.fxVersions,
            );
      final basis = _sumLineTotals(entry.value);
      final discount = converted.minor > basis ? basis : converted.minor;
      return [
        _applied(
          version: version,
          discount: discount,
          currency: entry.key,
          lines: entry.value,
          isDeliveryDiscount: false,
          fxVersionIds: converted.versionId == 0
              ? const []
              : [converted.versionId],
        ),
      ];
    }

    final applied = <PromotionAppliedResult>[];
    for (final entry in grouped.entries) {
      var discount = BigInt.zero;
      final fxIds = <int>{};
      for (final line in entry.value) {
        final converted = version.valueCurrency == line.currency
            ? (minor: version.valueNumerator!, versionId: 0)
            : _convertMinor(
                sourceMinor: version.valueNumerator!,
                sourceCurrency: version.valueCurrency!,
                targetCurrency: line.currency,
                atUtc: input.atUtc,
                fxVersions: input.fxVersions,
              );
        if (converted.versionId != 0) fxIds.add(converted.versionId);
        final unitDiscount = converted.minor > line.unitPriceMinor
            ? line.unitPriceMinor
            : converted.minor;
        discount += unitDiscount * BigInt.from(line.quantity);
        _checkOutput(discount);
      }
      applied.add(
        _applied(
          version: version,
          discount: discount,
          currency: entry.key,
          lines: entry.value,
          isDeliveryDiscount: false,
          fxVersionIds: fxIds.toList()..sort(),
        ),
      );
    }
    return applied;
  }

  static List<PromotionAppliedResult>? _buyXGetYLines(
    PromotionDefinitionVersion version,
    PromotionEvaluationInput input,
    List<PromotionEvaluationLineInput> scopedLines,
    int? remainingUsageCap,
  ) {
    final buyQuantity = version.buyQuantity!;
    final getQuantity = version.getQuantity!;
    final groups = <(int, int?), List<PromotionEvaluationLineInput>>{};
    for (final line in scopedLines.where(
      (line) => line.productId == version.buyProductId,
    )) {
      groups.putIfAbsent((line.storeId, line.branchId), () => []).add(line);
    }
    if (groups.isEmpty) return null;

    var remainingCap = remainingUsageCap == null
        ? BigInt.from(_maxSignedBigInt.toInt())
        : BigInt.from(remainingUsageCap);
    final applied = <PromotionAppliedResult>[];
    for (final group in groups.entries) {
      final buyUnits = group.value.fold(
        BigInt.zero,
        (total, line) => total + BigInt.from(line.quantity),
      );
      final completeGroups = buyUnits ~/ BigInt.from(buyQuantity);
      final repeats = completeGroups < remainingCap
          ? completeGroups
          : remainingCap;
      if (repeats <= BigInt.zero) continue;
      remainingCap -= repeats;

      final branchId = group.key.$2;
      final matchingPrices = branchId == null
          ? const <PromotionEvaluationBonusPriceInput>[]
          : input.bonusItemPrices
                .where(
                  (item) =>
                      item.productId == version.getProductId &&
                      item.storeId == group.key.$1 &&
                      item.branchId == branchId,
                )
                .toList();
      if (matchingPrices.length > 1) {
        throw const PromotionEvaluationException(
          PromotionEvaluationError.invalidInput,
        );
      }
      final price = matchingPrices.firstOrNull;
      if (price == null) {
        throw const PromotionEvaluationException(
          PromotionEvaluationError.missingBonusProductPrice,
        );
      }
      final bonusQuantity = repeats * BigInt.from(getQuantity);
      var remainingBuyUnits = repeats * BigInt.from(buyQuantity);
      final qualifyingBuyLines = <PromotionEvaluationLineInput>[];
      for (final line in group.value) {
        if (remainingBuyUnits == BigInt.zero) break;
        final taken = BigInt.from(line.quantity) < remainingBuyUnits
            ? BigInt.from(line.quantity)
            : remainingBuyUnits;
        qualifyingBuyLines.add(
          PromotionEvaluationLineInput(
            lineKey: line.lineKey,
            productId: line.productId,
            storeId: line.storeId,
            branchId: line.branchId,
            quantity: taken.toInt(),
            unitPriceMinor: line.unitPriceMinor,
            currency: line.currency,
          ),
        );
        remainingBuyUnits -= taken;
      }
      final fxIds = <int>{};
      final perUnitBenefit = switch (version.benefitKind!) {
        PromotionBenefitKind.free => price.unitPriceMinor,
        PromotionBenefitKind.percentage => _roundRatio(
          price.unitPriceMinor * version.benefitNumerator!,
          version.benefitDenominator!,
          version.benefitRoundingMode!,
        ),
        PromotionBenefitKind.fixed => _fixedBenefitForUnit(
          version,
          price.currency,
          input,
          fxIds,
        ),
      };
      final unitDiscount = perUnitBenefit > price.unitPriceMinor
          ? price.unitPriceMinor
          : perUnitBenefit;
      final totalDiscount = unitDiscount * bonusQuantity;
      _checkOutput(totalDiscount);
      applied.add(
        _applied(
          version: version,
          discount: totalDiscount,
          currency: price.currency,
          lines: qualifyingBuyLines,
          isDeliveryDiscount: false,
          fxVersionIds: fxIds.toList()..sort(),
          bonusItems: [
            PromotionBonusItem(
              productId: price.productId,
              storeId: price.storeId,
              branchId: price.branchId,
              quantity: bonusQuantity,
              unitPriceMinor: price.unitPriceMinor,
              currency: price.currency,
            ),
          ],
        ),
      );
    }
    return applied.isEmpty ? null : applied;
  }

  static BigInt _fixedBenefitForUnit(
    PromotionDefinitionVersion version,
    FxCurrency targetCurrency,
    PromotionEvaluationInput input,
    Set<int> fxIds,
  ) {
    if (version.benefitCurrency == targetCurrency) {
      return version.benefitNumerator!;
    }
    final converted = _convertMinor(
      sourceMinor: version.benefitNumerator!,
      sourceCurrency: version.benefitCurrency!,
      targetCurrency: targetCurrency,
      atUtc: input.atUtc,
      fxVersions: input.fxVersions,
    );
    fxIds.add(converted.versionId);
    return converted.minor;
  }

  static PromotionAppliedResult _deliveryPercentageLine(
    PromotionDefinitionVersion version,
    DeliveryFeeQuote quote,
    List<PromotionEvaluationLineInput> scopedLines,
  ) {
    if (quote.totalMinor < 0) {
      throw const PromotionEvaluationException(
        PromotionEvaluationError.invalidInput,
      );
    }
    final basis = BigInt.from(quote.totalMinor);
    final discount = _roundRatio(
      basis * version.valueNumerator!,
      version.valueDenominator!,
      version.valueRoundingMode!,
    );
    if (discount > basis) {
      throw const PromotionEvaluationException(
        PromotionEvaluationError.discountExceedsPayableBasis,
      );
    }
    return _applied(
      version: version,
      discount: discount,
      currency: quote.currency,
      lines: scopedLines,
      isDeliveryDiscount: true,
      fxVersionIds: const [],
      deliveryFeeQuote: quote,
    );
  }

  static PromotionAppliedResult _deliveryFixedLine(
    PromotionDefinitionVersion version,
    DeliveryFeeQuote quote,
    List<PromotionEvaluationLineInput> scopedLines,
    PromotionEvaluationInput input,
  ) {
    if (quote.totalMinor < 0) {
      throw const PromotionEvaluationException(
        PromotionEvaluationError.invalidInput,
      );
    }
    final fixedMinor = version.valueNumerator!;
    final output = version.valueCurrency == quote.currency
        ? (minor: fixedMinor, versionId: 0)
        : _convertMinor(
            sourceMinor: fixedMinor,
            sourceCurrency: version.valueCurrency!,
            targetCurrency: quote.currency,
            atUtc: input.atUtc,
            fxVersions: input.fxVersions,
          );
    final fee = BigInt.from(quote.totalMinor);
    if (output.minor > fee) {
      throw const PromotionEvaluationException(
        PromotionEvaluationError.discountExceedsPayableBasis,
      );
    }
    return _applied(
      version: version,
      discount: output.minor,
      currency: quote.currency,
      lines: scopedLines,
      isDeliveryDiscount: true,
      fxVersionIds: output.versionId == 0 ? const [] : [output.versionId],
      deliveryFeeQuote: quote,
    );
  }

  static PromotionAppliedResult _freeDeliveryLine(
    PromotionDefinitionVersion version,
    DeliveryFeeQuote quote,
    List<PromotionEvaluationLineInput> lines,
  ) {
    if (quote.totalMinor < 0) {
      throw const PromotionEvaluationException(
        PromotionEvaluationError.invalidInput,
      );
    }
    return _applied(
      version: version,
      discount: BigInt.from(quote.totalMinor),
      currency: quote.currency,
      lines: lines,
      isDeliveryDiscount: true,
      fxVersionIds: const [],
      deliveryFeeQuote: quote,
    );
  }

  static PromotionAppliedResult _applied({
    required PromotionDefinitionVersion version,
    required BigInt discount,
    required FxCurrency currency,
    required List<PromotionEvaluationLineInput> lines,
    required bool isDeliveryDiscount,
    required List<int> fxVersionIds,
    DeliveryFeeQuote? deliveryFeeQuote,
    List<PromotionBonusItem> bonusItems = const [],
  }) => PromotionAppliedResult(
    promotionDefinitionId: version.promotionDefinitionId,
    promotionVersionId: version.promotionVersionId,
    kind: version.kind,
    customerDiscountMinor: discount,
    currency: currency,
    fundingSource: version.fundingSource,
    fundingStoreId: version.fundingStoreId,
    basisLineKeys: lines.map((line) => line.lineKey).toList(growable: false),
    basisLines: lines,
    fxRateVersionIds: fxVersionIds,
    isDeliveryDiscount: isDeliveryDiscount,
    deliveryFeeVersionId: deliveryFeeQuote?.deliveryFeeVersionId,
    deliveryFeeFxRateVersionId: deliveryFeeQuote?.fxRateVersionId,
    bonusItems: bonusItems,
  );

  static Map<FxCurrency, BigInt> _orderTotalsByCurrency(
    List<PromotionEvaluationLineInput> lines,
  ) {
    final totals = <FxCurrency, BigInt>{};
    for (final line in lines) {
      final amount = line.unitPriceMinor * BigInt.from(line.quantity);
      _checkOutput(amount);
      final total = (totals[line.currency] ?? BigInt.zero) + amount;
      _checkOutput(total);
      totals[line.currency] = total;
    }
    return totals;
  }

  static BigInt _sumLineTotals(List<PromotionEvaluationLineInput> lines) {
    var total = BigInt.zero;
    for (final line in lines) {
      total += line.unitPriceMinor * BigInt.from(line.quantity);
      _checkOutput(total);
    }
    return total;
  }

  static BigInt _roundRatio(
    BigInt numerator,
    BigInt denominator,
    FxRoundingMode mode,
  ) {
    if (denominator <= BigInt.zero || numerator < BigInt.zero) {
      throw const PromotionEvaluationException(
        PromotionEvaluationError.invalidInput,
      );
    }
    final quotient = numerator ~/ denominator;
    final remainder = numerator.remainder(denominator);
    if (remainder == BigInt.zero) return quotient;
    final toward = quotient;
    final away = quotient + BigInt.one;
    return switch (mode) {
      FxRoundingMode.towardZero => toward,
      FxRoundingMode.awayFromZero => away,
      FxRoundingMode.floor => toward,
      FxRoundingMode.ceiling => away,
      FxRoundingMode.halfUp =>
        remainder * BigInt.two >= denominator ? away : toward,
      FxRoundingMode.halfEven =>
        remainder * BigInt.two > denominator ||
                (remainder * BigInt.two == denominator && quotient.isOdd)
            ? away
            : toward,
    };
  }

  static ({BigInt minor, int versionId}) _convertMinor({
    required BigInt sourceMinor,
    required FxCurrency sourceCurrency,
    required FxCurrency targetCurrency,
    required DateTime atUtc,
    required List<FxRateVersion> fxVersions,
  }) {
    if (sourceCurrency == targetCurrency)
      return (minor: sourceMinor, versionId: 0);
    final matches = fxVersions
        .where(
          (version) =>
              version.policy.sourceCurrency == sourceCurrency &&
              version.policy.targetCurrency == targetCurrency,
        )
        .toList(growable: false);
    if (matches.isEmpty) {
      throw const PromotionEvaluationException(
        PromotionEvaluationError.missingFxVersion,
      );
    }
    if (matches.length > 1) {
      throw const PromotionEvaluationException(
        PromotionEvaluationError.conflict,
      );
    }
    final fx = matches.single;
    if (fx.state != 'approved' || fx.effectiveFrom.isAfter(atUtc)) {
      throw const PromotionEvaluationException(
        PromotionEvaluationError.invalidFxVersion,
      );
    }
    _checkOutput(sourceMinor);
    try {
      final target = FxMoneyConverter.convertMinor(
        sourceMinor: sourceMinor.toInt(),
        policy: fx.policy,
      );
      return (minor: BigInt.from(target), versionId: fx.fxRateVersionId);
    } on FxMoneyException {
      throw const PromotionEvaluationException(
        PromotionEvaluationError.invalidFxVersion,
      );
    }
  }

  static void _validateInput(PromotionEvaluationInput input) {
    if (!input.atUtc.isUtc ||
        input.lines.any(
          (line) =>
              line.lineKey.trim().isEmpty ||
              line.productId <= 0 ||
              line.storeId <= 0 ||
              (line.branchId != null && line.branchId! <= 0) ||
              line.quantity <= 0 ||
              line.unitPriceMinor < BigInt.zero ||
              line.unitPriceMinor > _maxSignedBigInt,
        ) ||
        input.lines.map((line) => line.lineKey).toSet().length !=
            input.lines.length ||
        input.customerSegmentKeys.any((key) => key.trim().isEmpty) ||
        input.remainingUsageCapByPromotionVersionId.entries.any(
          (entry) => entry.key <= 0 || entry.value < 0,
        ) ||
        input.bonusItemPrices.any(
          (price) =>
              price.productId <= 0 ||
              price.storeId <= 0 ||
              price.branchId <= 0 ||
              price.unitPriceMinor <= BigInt.zero ||
              price.unitPriceMinor > _maxSignedBigInt,
        ) ||
        input.bonusItemPrices
                .map(
                  (price) =>
                      '${price.productId}/${price.storeId}/${price.branchId}',
                )
                .toSet()
                .length !=
            input.bonusItemPrices.length ||
        (input.deliveryFeeQuote != null &&
            input.deliveryFeeQuote!.totalMinor < 0)) {
      throw const PromotionEvaluationException(
        PromotionEvaluationError.invalidInput,
      );
    }
  }

  static void _validateDefinition(PromotionDefinitionVersion version) {
    if (version.promotionDefinitionId <= 0 ||
        version.promotionVersionId <= 0 ||
        version.scopeRefId <= 0 ||
        version.startsAtUtc.isUtc != true ||
        (version.endsAtUtc != null && !version.endsAtUtc!.isUtc) ||
        (version.endsAtUtc != null &&
            (version.endsAtUtc!.isBefore(version.startsAtUtc) ||
                (version.endsAtUtc == version.startsAtUtc &&
                    !(version.includeStart && version.includeEnd == true)))) ||
        (version.endsAtUtc == null && version.includeEnd != null) ||
        (version.endsAtUtc != null && version.includeEnd == null) ||
        (version.firstOrderEligibilityKey != null &&
            version.firstOrderEligibilityKey!.trim().isEmpty) ||
        (version.regionKey != null && version.regionKey!.trim().isEmpty) ||
        version.customerSegmentKeys.any((key) => key.trim().isEmpty) ||
        (version.minimumOrderMinor == null) !=
            (version.minimumOrderCurrency == null) ||
        (version.minimumOrderMinor != null &&
            (version.minimumOrderMinor! < BigInt.zero ||
                version.minimumOrderMinor! > _maxSignedBigInt)) ||
        (version.fundingSource == PromotionFundingSource.platform &&
            version.fundingStoreId != null) ||
        (version.fundingSource == PromotionFundingSource.store &&
            (version.fundingStoreId == null || version.fundingStoreId! <= 0))) {
      throw const PromotionEvaluationException(
        PromotionEvaluationError.invalidInput,
      );
    }
    if (version.kind == PromotionKind.discount ||
        version.kind == PromotionKind.discountedDelivery) {
      if (!_validValue(
            version.valueKind,
            version.valueNumerator,
            version.valueDenominator,
            version.valueCurrency,
            version.valueRoundingMode,
          ) ||
          version.buyProductId != null ||
          version.buyQuantity != null ||
          version.getProductId != null ||
          version.getQuantity != null ||
          version.benefitKind != null ||
          version.benefitNumerator != null ||
          version.benefitDenominator != null ||
          version.benefitCurrency != null ||
          version.benefitRoundingMode != null) {
        throw const PromotionEvaluationException(
          PromotionEvaluationError.invalidInput,
        );
      }
    } else if (version.kind == PromotionKind.freeDelivery) {
      if (version.valueKind != null ||
          version.valueNumerator != null ||
          version.valueDenominator != null ||
          version.valueCurrency != null ||
          version.valueRoundingMode != null ||
          version.buyProductId != null ||
          version.buyQuantity != null ||
          version.getProductId != null ||
          version.getQuantity != null ||
          version.benefitKind != null ||
          version.benefitNumerator != null ||
          version.benefitDenominator != null ||
          version.benefitCurrency != null ||
          version.benefitRoundingMode != null) {
        throw const PromotionEvaluationException(
          PromotionEvaluationError.invalidInput,
        );
      }
    } else {
      final benefitValid = version.benefitKind == PromotionBenefitKind.free
          ? version.benefitNumerator == null &&
                version.benefitDenominator == null &&
                version.benefitCurrency == null &&
                version.benefitRoundingMode == null
          : _validValue(
              version.benefitKind == PromotionBenefitKind.percentage
                  ? PromotionValueKind.percentage
                  : version.benefitKind == PromotionBenefitKind.fixed
                  ? PromotionValueKind.fixed
                  : null,
              version.benefitNumerator,
              version.benefitDenominator,
              version.benefitCurrency,
              version.benefitRoundingMode,
            );
      if (version.valueKind != null ||
          version.valueNumerator != null ||
          version.valueDenominator != null ||
          version.valueCurrency != null ||
          version.valueRoundingMode != null ||
          version.buyProductId == null ||
          version.buyProductId! <= 0 ||
          version.buyQuantity == null ||
          version.buyQuantity! <= 0 ||
          version.getProductId == null ||
          version.getProductId! <= 0 ||
          version.getQuantity == null ||
          version.getQuantity! <= 0 ||
          !benefitValid) {
        throw const PromotionEvaluationException(
          PromotionEvaluationError.invalidInput,
        );
      }
    }
  }

  static bool _validValue(
    PromotionValueKind? kind,
    BigInt? numerator,
    BigInt? denominator,
    FxCurrency? currency,
    FxRoundingMode? roundingMode,
  ) =>
      kind != null &&
      numerator != null &&
      numerator >= BigInt.zero &&
      numerator <= _maxSignedBigInt &&
      denominator != null &&
      denominator > BigInt.zero &&
      denominator <= _maxSignedBigInt &&
      roundingMode != null &&
      (kind == PromotionValueKind.percentage
          ? currency == null
          : currency != null && denominator == BigInt.one);

  static void _checkOutput(BigInt value) {
    if (value < BigInt.zero || value > _maxSignedBigInt) {
      throw const PromotionEvaluationException(
        PromotionEvaluationError.outputOutOfRange,
      );
    }
  }
}
