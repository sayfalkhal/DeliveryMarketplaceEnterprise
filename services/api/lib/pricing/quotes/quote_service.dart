import 'dart:convert';

import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_calculator.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_converter.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_models.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_repository.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/evaluation/promotion_evaluator.dart';
import 'package:delivery_marketplace_api/promotions/evaluation/promotion_evaluator_models.dart';
import 'package:delivery_marketplace_api/promotions/funding/promotion_funding_attributor.dart';
import 'package:postgres/postgres.dart' show Session;

final class QuoteService {
  QuoteService({
    required QuoteRepository repository,
    required QuoteContextProvider contextProvider,
    required QuoteSourceProvider sourceProvider,
    required QuotePointsBalanceProvider pointsBalanceProvider,
    QuoteCustomLinePriceSourceProvider? customLinePriceSource,
  }) : _repository = repository,
       _contextProvider = contextProvider,
       _sourceProvider = sourceProvider,
       _pointsBalanceProvider = pointsBalanceProvider,
       _customLinePriceSource = customLinePriceSource;

  final QuoteRepository _repository;
  final QuoteContextProvider _contextProvider;
  final QuoteSourceProvider _sourceProvider;
  final QuotePointsBalanceProvider _pointsBalanceProvider;
  final QuoteCustomLinePriceSourceProvider? _customLinePriceSource;

  Future<List<String>> listAvailableRegions() async =>
      _contextProvider.listAvailableRegions();

  Future<QuoteSnapshot> createQuote({
    required int customerAccountId,
    required QuoteRequest request,
  }) async {
    _validateCustomer(customerAccountId);
    _validateRequest(request);
    final context = await _context(customerAccountId, request);
    late final _CalculatedQuote calculated;
    try {
      calculated = await _calculate(customerAccountId, request, context);
    } on QuotePricingException catch (error) {
      if (error.code == QuoteError.conflict &&
          request.customLineIds.isNotEmpty) {
        throw const QuoteSourceUnavailableException();
      }
      rethrow;
    }
    return _repository.createSnapshot(
      customerAccountId: customerAccountId,
      repriceOfQuoteId: null,
      request: request,
      publicSnapshot: calculated.publicSnapshot,
      privateSnapshot: calculated.privateSnapshot,
      sourceVersions: calculated.sourceVersions,
    );
  }

  Future<QuoteSnapshot> getQuote({
    required int customerAccountId,
    required int quoteId,
  }) async {
    _validateOwnerAndId(customerAccountId, quoteId);
    final quote = await _repository.findOwned(
      customerAccountId: customerAccountId,
      quoteId: quoteId,
    );
    if (quote == null) throw const QuoteNotFoundException();
    return quote;
  }

  Future<QuoteValidationResult> validateQuote({
    required int customerAccountId,
    required int quoteId,
  }) async {
    final stored = await getQuote(
      customerAccountId: customerAccountId,
      quoteId: quoteId,
    );
    final context = await _context(customerAccountId, stored.request);
    late final _CalculatedQuote current;
    try {
      current = await _calculate(customerAccountId, stored.request, context);
    } on QuotePricingException catch (error) {
      if (error.code != QuoteError.conflict ||
          stored.request.customLineIds.isEmpty) {
        rethrow;
      }
      return const QuoteValidationResult(
        status: QuoteValidationStatus.stale,
        repriceRequired: true,
        changedPublicVersionRefs: ['pricingRequestRevision'],
      );
    }
    final changedRefs = _changedVersionRefs(
      stored.publicSnapshot.publicVersionRefs,
      current.publicSnapshot.publicVersionRefs,
    );
    final publicPricingChanged = !_sameJson(
      stored.publicSnapshot.toJson(),
      current.publicSnapshot.toJson(),
    );
    final anySourceChanged = !_sameJson(
      stored.sourceVersions,
      current.sourceVersions,
    );
    if (publicPricingChanged || anySourceChanged) {
      changedRefs.add('quotePricing');
    }
    return QuoteValidationResult(
      status: changedRefs.isEmpty
          ? QuoteValidationStatus.current
          : QuoteValidationStatus.stale,
      repriceRequired: changedRefs.isNotEmpty,
      changedPublicVersionRefs: List.unmodifiable(changedRefs),
    );
  }

  /// Revalidates a quote using the caller's transaction session. Every
  /// current-source read is performed through [session], so the confirmation
  /// transaction's row/table locks cover the check through commit.
  Future<QuoteValidationResult> validateQuoteInTransaction({
    required Session session,
    required int customerAccountId,
    required int quoteId,
  }) async {
    _validateOwnerAndId(customerAccountId, quoteId);
    final stored = await QuoteRepository(session)
        .findOwned(customerAccountId: customerAccountId, quoteId: quoteId);
    if (stored == null) throw const QuoteNotFoundException();
    final context = await _context(
      customerAccountId,
      stored.request,
      session: session,
    );
    late final _CalculatedQuote current;
    try {
      current = await _calculate(
        customerAccountId,
        stored.request,
        context,
        session: session,
      );
    } on QuotePricingException catch (error) {
      if (error.code != QuoteError.conflict ||
          stored.request.customLineIds.isEmpty) {
        rethrow;
      }
      return const QuoteValidationResult(
        status: QuoteValidationStatus.stale,
        repriceRequired: true,
        changedPublicVersionRefs: ['pricingRequestRevision'],
      );
    }
    final changedRefs = _changedVersionRefs(
      stored.publicSnapshot.publicVersionRefs,
      current.publicSnapshot.publicVersionRefs,
    );
    if (!_sameJson(
          stored.publicSnapshot.toJson(),
          current.publicSnapshot.toJson(),
        ) ||
        !_sameJson(stored.sourceVersions, current.sourceVersions)) {
      changedRefs.add('quotePricing');
    }
    return QuoteValidationResult(
      status: changedRefs.isEmpty
          ? QuoteValidationStatus.current
          : QuoteValidationStatus.stale,
      repriceRequired: changedRefs.isNotEmpty,
      changedPublicVersionRefs: List.unmodifiable(changedRefs),
    );
  }

  Future<QuoteRepriceResult> repriceQuote({
    required int customerAccountId,
    required int quoteId,
  }) async {
    final prior = await getQuote(
      customerAccountId: customerAccountId,
      quoteId: quoteId,
    );
    final context = await _context(customerAccountId, prior.request);
    final calculated = await _calculate(
      customerAccountId,
      prior.request,
      context,
    );
    final current = await _repository.createSnapshot(
      customerAccountId: customerAccountId,
      repriceOfQuoteId: prior.quoteId,
      request: prior.request,
      publicSnapshot: calculated.publicSnapshot,
      privateSnapshot: calculated.privateSnapshot,
      sourceVersions: calculated.sourceVersions,
    );
    final oldCurrency = prior.publicSnapshot.currency;
    final newCurrency = current.publicSnapshot.currency;
    final comparable = oldCurrency == newCurrency;
    return QuoteRepriceResult(
      quote: current,
      comparisonStatus: comparable
          ? QuoteCurrencyComparison.comparable
          : QuoteCurrencyComparison.incomparable,
      priorCurrency: oldCurrency,
      newCurrency: newCurrency,
      deltaByCurrency: comparable
          ? {
              oldCurrency.name:
                  (current.publicSnapshot.totalMinor -
                          prior.publicSnapshot.totalMinor)
                      .toString(),
            }
          : const {},
    );
  }

  Future<QuoteTrustedContext> _context(
    int customerAccountId,
    QuoteRequest request, {
    Session? session,
  }) async {
    final context = session == null
        ? await _contextProvider.resolve(
            customerAccountId: customerAccountId,
            request: request,
          )
        : await (_contextProvider is TransactionalQuoteContextProvider
              ? (_contextProvider as TransactionalQuoteContextProvider)
                    .resolveInTransaction(
                      session: session,
                      customerAccountId: customerAccountId,
                      request: request,
                    )
              : throw const QuoteContextUnavailableException());
    if (!context.atUtc.isUtc || context.regionKey.trim().isEmpty) {
      throw const QuoteContextUnavailableException();
    }
    return context;
  }

  Future<_CalculatedQuote> _calculate(
    int customerAccountId,
    QuoteRequest request,
    QuoteTrustedContext context, {
    Session? session,
  }) async {
    final loyaltyPointsBalance = session == null
        ? await _pointsBalanceProvider.balanceForCustomer(customerAccountId)
        : await (_pointsBalanceProvider
                  is TransactionalQuotePointsBalanceProvider
              ? (_pointsBalanceProvider
                        as TransactionalQuotePointsBalanceProvider)
                    .balanceForCustomerInTransaction(
                      session: session,
                      customerAccountId: customerAccountId,
                    )
              : throw const QuoteSourceUnavailableException());
    if (loyaltyPointsBalance < BigInt.zero) {
      throw const QuoteSourceUnavailableException();
    }
    final sources = session == null
        ? await _sourceProvider.load(request: request, context: context)
        : await (_sourceProvider is TransactionalQuoteSourceProvider
              ? (_sourceProvider as TransactionalQuoteSourceProvider)
                    .loadInTransaction(
                      session: session,
                      request: request,
                      context: context,
                    )
              : throw const QuoteSourceUnavailableException());
    QuoteCustomLinePriceBundle? customPrices;
    if (request.customLineIds.isNotEmpty) {
      final customPriceSource = _customLinePriceSource;
      if (customPriceSource == null) {
        throw const QuoteSourceUnavailableException();
      }
      customPrices = session == null
          ? await customPriceSource.load(
              customerAccountId: customerAccountId,
              request: request,
            )
          : await (customPriceSource
                    is TransactionalQuoteCustomLinePriceSourceProvider
                ? (customPriceSource
                          as TransactionalQuoteCustomLinePriceSourceProvider)
                      .loadInTransaction(
                        session: session,
                        customerAccountId: customerAccountId,
                        request: request,
                      )
                : throw const QuoteSourceUnavailableException());
      final requestedCustomIds = request.customLineIds.toSet();
      if (customPrices.pricingRequestId != request.pricingRequestId ||
          customPrices.pricingRequestRevision !=
              request.pricingRequestRevision ||
          customPrices.lines.length != requestedCustomIds.length ||
          customPrices.lines.map((line) => line.customLineId).toSet().length !=
              requestedCustomIds.length ||
          !customPrices.lines.every(
            (line) => requestedCustomIds.contains(line.customLineId),
          )) {
        throw const QuotePricingException(QuoteError.conflict);
      }
    }
    final pricedByKey = <(int, int, int), QuotePricedLine>{};
    for (final line in sources.pricedLines) {
      final key = (line.storeId, line.branchId, line.productId);
      if (pricedByKey.containsKey(key)) {
        throw const QuoteSourceUnavailableException();
      }
      pricedByKey[key] = line;
    }
    final requestKeys = request.lines
        .map((line) => (line.storeId, line.branchId, line.productId))
        .toSet();
    if (pricedByKey.length != requestKeys.length ||
        !requestKeys.every(pricedByKey.containsKey)) {
      throw const QuotePricingException(QuoteError.unavailableLine);
    }
    for (final requested in request.lines) {
      final priced =
          pricedByKey[(
            requested.storeId,
            requested.branchId,
            requested.productId,
          )];
      if (priced == null || priced.quantity != requested.quantity) {
        throw const QuoteSourceUnavailableException();
      }
    }
    final orderedLines = [
      for (final requestLine in request.lines)
        pricedByKey[(
          requestLine.storeId,
          requestLine.branchId,
          requestLine.productId,
        )]!,
    ];

    final deliveryPolicy = sources.deliveryFeePolicy;
    final deliveryFx = sources.deliveryFeeFxVersion;
    if (deliveryPolicy == null) {
      throw const QuotePricingException(QuoteError.missingDeliveryFeePolicy);
    }
    if (deliveryFx == null) {
      throw const QuotePricingException(QuoteError.missingFxVersion);
    }
    late final DeliveryFeeQuote deliveryQuote;
    try {
      deliveryQuote = DeliveryFeeCalculator.calculate(
        policy: deliveryPolicy,
        input: DeliveryFeeQuoteInput(
          quantitiesByUnit: context.feeQuantities,
          regionKey: context.regionKey,
          occurredAtUtc: context.atUtc,
          optionalCustomerFeeAccepted: request.optionalCustomerFeeAccepted,
        ),
        fxRateVersion: deliveryFx,
      );
    } on DeliveryFeeCalculationException catch (error) {
      throw QuotePricingException(
        error.code == DeliveryFeeError.missingEnabledInput
            ? QuoteError.missingDeliveryQuantity
            : error.code == DeliveryFeeError.invalidFxVersion
            ? QuoteError.missingFxVersion
            : QuoteError.sourceUnavailable,
      );
    }

    final promotionLines = <PromotionEvaluationLineInput>[];
    var itemSubtotal = BigInt.zero;
    final publicItemLines = <Map<String, Object?>>[];
    final usedFxIds = <int>{deliveryFx.fxRateVersionId};
    for (final line in orderedLines) {
      if (line.quantity <= 0 ||
          line.originalUnitPriceMinor < BigInt.zero ||
          line.effectiveUnitPriceMinor < BigInt.zero ||
          line.effectiveUnitPriceMinor > line.originalUnitPriceMinor ||
          line.nameAr.trim().isEmpty ||
          line.nameEn.trim().isEmpty) {
        throw const QuoteSourceUnavailableException();
      }
      final sourceSubtotal =
          line.effectiveUnitPriceMinor * BigInt.from(line.quantity);
      _checkSignedOutput(sourceSubtotal);
      final conversion = _convert(
        sourceMinor: sourceSubtotal,
        sourceCurrency: line.currency,
        targetCurrency: request.reportCurrency,
        atUtc: context.atUtc,
        versions: sources.fxVersions,
      );
      itemSubtotal += conversion.minor;
      _checkSignedOutput(itemSubtotal);
      if (conversion.versionId != null) usedFxIds.add(conversion.versionId!);
      promotionLines.add(
        PromotionEvaluationLineInput(
          lineKey: '${line.storeId}:${line.branchId}:${line.productId}',
          productId: line.productId,
          storeId: line.storeId,
          branchId: line.branchId,
          quantity: line.quantity,
          unitPriceMinor: line.effectiveUnitPriceMinor,
          currency: line.currency,
        ),
      );
      publicItemLines.add({
        'storeId': line.storeId,
        'branchId': line.branchId,
        'productId': line.productId,
        'nameAr': line.nameAr,
        'nameEn': line.nameEn,
        'quantity': line.quantity,
        'originalUnitPriceMinor': line.originalUnitPriceMinor.toString(),
        'effectiveUnitPriceMinor': line.effectiveUnitPriceMinor.toString(),
        'sourceCurrency': line.currency.name,
        'lineSubtotalMinor': conversion.minor.toString(),
        'currency': request.reportCurrency.name,
        'priceFingerprint': line.priceFingerprint,
        'fxRateVersionId': conversion.versionId,
      });
    }

    final customLineVersions = <Map<String, Object?>>[];
    for (final line in customPrices?.lines ?? const <QuotePricedCustomLine>[]) {
      if (line.customLineId <= 0 ||
          line.quantity <= 0 ||
          line.unitPriceMinor <= BigInt.zero ||
          line.priceRevision <= 0 ||
          line.sourceStoreName.trim().isEmpty ||
          line.description?.trim().isEmpty == true) {
        throw const QuoteSourceUnavailableException();
      }
      final sourceSubtotal = line.unitPriceMinor * BigInt.from(line.quantity);
      _checkSignedOutput(sourceSubtotal);
      final conversion = _convert(
        sourceMinor: sourceSubtotal,
        sourceCurrency: line.currency,
        targetCurrency: request.reportCurrency,
        atUtc: context.atUtc,
        versions: sources.fxVersions,
      );
      itemSubtotal += conversion.minor;
      _checkSignedOutput(itemSubtotal);
      if (conversion.versionId != null) usedFxIds.add(conversion.versionId!);
      customLineVersions.add({
        'customLineId': line.customLineId,
        'priceRevision': line.priceRevision,
      });
      publicItemLines.add({
        'lineType': 'custom',
        'customLineId': line.customLineId,
        'storeName': line.sourceStoreName,
        'description': line.description,
        'imageId': line.imageId,
        'quantity': line.quantity,
        'unitPriceMinor': line.unitPriceMinor.toString(),
        'sourceCurrency': line.currency.name,
        'lineSubtotalMinor': conversion.minor.toString(),
        'currency': request.reportCurrency.name,
        'priceRevision': line.priceRevision,
        'fxRateVersionId': conversion.versionId,
      });
    }

    final feeConversion = _convert(
      sourceMinor: BigInt.from(deliveryQuote.totalMinor),
      sourceCurrency: deliveryQuote.currency,
      targetCurrency: request.reportCurrency,
      atUtc: context.atUtc,
      versions: sources.fxVersions,
    );
    if (feeConversion.versionId != null)
      usedFxIds.add(feeConversion.versionId!);

    late final PromotionEvaluationResult evaluation;
    try {
      evaluation = PromotionEvaluator.evaluate(
        definitions: sources.promotions,
        input: PromotionEvaluationInput(
          atUtc: context.atUtc,
          lines: promotionLines,
          regionKey: context.regionKey,
          customerSegmentKeys: context.customerSegmentKeys,
          firstOrderEvidenceByKey: context.firstOrderEvidenceByKey,
          deliveryFeeQuote: deliveryQuote,
          fxVersions: [
            ...sources.fxVersions,
            if (!sources.fxVersions.any(
              (version) =>
                  version.fxRateVersionId == deliveryFx.fxRateVersionId,
            ))
              deliveryFx,
          ],
          reportCurrency: request.reportCurrency,
          bonusItemPrices: sources.bonusItemPrices,
        ),
      );
    } on PromotionEvaluationException {
      throw const QuotePricingException(QuoteError.promotionEvaluationFailed);
    }
    usedFxIds.addAll(evaluation.reportFxRateVersionIds);
    final discount = evaluation.reportCustomerDiscountMinor;
    if (discount == null || discount < BigInt.zero) {
      throw const QuotePricingException(QuoteError.currencyMismatch);
    }
    final total = itemSubtotal + feeConversion.minor - discount;
    _checkSignedOutput(total);
    if (total < BigInt.zero) {
      throw const QuotePricingException(QuoteError.totalOutOfRange);
    }

    final funding = <Map<String, Object?>>[];
    try {
      for (final applied in evaluation.applied) {
        final commissionRequired =
            applied.isDeliveryDiscount &&
            applied.fundingSource == PromotionFundingSource.merchantCommission;
        final appliedScopes = applied.basisLines
            .map((line) => (line.storeId, line.branchId))
            .toSet();
        final attributed = PromotionFundingAttributor.attribute(
          applied: applied,
          atUtc: context.atUtc,
          commissionRequested: commissionRequired,
          commissionScopes: commissionRequired
              ? sources.commissionScopes
                    .where(
                      (scope) => appliedScopes.contains((
                        scope.storeId,
                        scope.branchId,
                      )),
                    )
                    .toList(growable: false)
              : const [],
          commissionResolutions: commissionRequired
              ? sources.commissionResolutions
                    .where(
                      (resolution) => appliedScopes.contains((
                        resolution.storeId,
                        resolution.branchId,
                      )),
                    )
                    .toList(growable: false)
              : const [],
          deliveryFeeQuote: applied.isDeliveryDiscount ? deliveryQuote : null,
          supplementalSources:
              sources.fundingSupplementsByPromotionVersionId[applied
                  .promotionVersionId] ??
              const [],
        );
        funding.add(attributed.toJson());
      }
    } on PromotionFundingException {
      throw const QuotePricingException(QuoteError.fundingUnavailable);
    }

    final publicPromotions = evaluation.applied
        .map((applied) {
          final firstOrderKey = sources.promotions
              .where(
                (definition) =>
                    definition.promotionVersionId == applied.promotionVersionId,
              )
              .map((definition) => definition.firstOrderEligibilityKey)
              .firstOrNull;
          return <String, Object?>{
            'promotionVersionId': applied.promotionVersionId,
            if (firstOrderKey != null)
              'firstOrderEligibilityKey': firstOrderKey,
            'kind': applied.kind.name,
            'customerDiscountMinor': applied.customerDiscountMinor.toString(),
            'currency': applied.currency.name,
            'isDeliveryDiscount': applied.isDeliveryDiscount,
            'bonusItems': applied.bonusItems
                .map((item) => item.toJson())
                .toList(),
          };
        })
        .toList(growable: false);
    final publicRefs = <String, Object?>{
      ...sources.publicVersionRefs,
      if (customPrices != null) ...{
        'pricingRequestId': customPrices.pricingRequestId,
        'pricingRequestRevision': customPrices.pricingRequestRevision,
        'customLinePriceRevisions': customLineVersions,
      },
      'deliveryFeeVersionId': deliveryQuote.deliveryFeeVersionId,
      'deliveryFeeFxRateVersionId': deliveryQuote.fxRateVersionId,
      'fxRateVersionIds': usedFxIds.toList()..sort(),
      'promotionVersionIds':
          evaluation.applied
              .map((item) => item.promotionVersionId)
              .toSet()
              .toList()
            ..sort(),
      'loyaltyPointsBalance': loyaltyPointsBalance.toString(),
    };
    final publicSnapshot = QuotePublicSnapshot(
      currency: request.reportCurrency,
      itemLines: publicItemLines,
      deliveryFeeLines: deliveryQuote.items
          .map(
            (item) => <String, Object?>{
              'component': item.component.name,
              'unitKey': item.unitKey,
              'amountMinor': item.targetMinor.toString(),
              'currency': item.targetCurrency.name,
            },
          )
          .toList(growable: false),
      promotions: publicPromotions,
      itemSubtotalMinor: itemSubtotal,
      deliveryFeeMinor: feeConversion.minor,
      discountMinor: discount,
      totalMinor: total,
      loyaltyPointsBalance: loyaltyPointsBalance,
      publicVersionRefs: publicRefs,
    );
    final versions = <String, Object?>{
      ...sources.sourceVersions,
      if (customPrices != null) ...{
        'pricingRequestId': customPrices.pricingRequestId,
        'pricingRequestRevision': customPrices.pricingRequestRevision,
        'customLinePriceRevisions': customLineVersions,
      },
      'loyaltyPointsBalance': loyaltyPointsBalance.toString(),
      'trustedContext': {
        'regionKey': context.regionKey,
        'feeQuantities': {
          for (final entry in context.feeQuantities.entries)
            entry.key: {
              'numerator': entry.value.numerator.toString(),
              'denominator': entry.value.denominator.toString(),
            },
        },
        'customerSegmentKeys': context.customerSegmentKeys.toList()..sort(),
        'firstOrderEvidenceByKey': {
          for (final entry in context.firstOrderEvidenceByKey.entries)
            entry.key: entry.value.name,
        },
        'invoiceBasisByStoreBranch': {
          for (final entry in context.invoiceBasisByStoreBranch.entries)
            entry.key: {
              'storeId': entry.value.storeId,
              'branchId': entry.value.branchId,
              'invoiceBasisKey': entry.value.invoiceBasisKey,
              'invoiceMinor': entry.value.invoiceMinor.toString(),
              'currency': entry.value.currency.name,
            },
        },
      },
    };
    return _CalculatedQuote(
      publicSnapshot: publicSnapshot,
      sourceVersions: _toJsonSafe(versions) as Map<String, Object?>,
      privateSnapshot: _toJsonSafe({
        ...sources.privateSnapshot,
        'trustedContext': {
          'atUtc': context.atUtc.toIso8601String(),
          'regionKey': context.regionKey,
          'feeQuantities': {
            for (final entry in context.feeQuantities.entries)
              entry.key: {
                'numerator': entry.value.numerator.toString(),
                'denominator': entry.value.denominator.toString(),
              },
          },
          'customerSegmentKeys': context.customerSegmentKeys.toList()..sort(),
          'firstOrderEvidenceByKey': {
            for (final entry in context.firstOrderEvidenceByKey.entries)
              entry.key: entry.value.name,
          },
          'invoiceBasisByStoreBranch': {
            for (final entry in context.invoiceBasisByStoreBranch.entries)
              entry.key: {
                'storeId': entry.value.storeId,
                'branchId': entry.value.branchId,
                'invoiceBasisKey': entry.value.invoiceBasisKey,
                'invoiceMinor': entry.value.invoiceMinor.toString(),
                'currency': entry.value.currency.name,
              },
          },
        },
        'promotionFunding': funding,
      }) as Map<String, Object?>,
    );
  }

  ({BigInt minor, int? versionId}) _convert({
    required BigInt sourceMinor,
    required FxCurrency sourceCurrency,
    required FxCurrency targetCurrency,
    required DateTime atUtc,
    required List<FxRateVersion> versions,
  }) {
    _checkSignedOutput(sourceMinor);
    if (sourceCurrency == targetCurrency) {
      return (minor: sourceMinor, versionId: null);
    }
    final applicable =
        versions
            .where(
              (version) =>
                  version.state == 'approved' &&
                  version.policy.sourceCurrency == sourceCurrency &&
                  version.policy.targetCurrency == targetCurrency &&
                  !version.effectiveFrom.isAfter(atUtc),
            )
            .toList()
          ..sort((left, right) {
            final byTime = right.effectiveFrom.compareTo(left.effectiveFrom);
            return byTime == 0
                ? right.fxRateVersionId.compareTo(left.fxRateVersionId)
                : byTime;
          });
    if (applicable.isEmpty) {
      throw const QuotePricingException(QuoteError.missingFxVersion);
    }
    try {
      return (
        minor: BigInt.from(
          FxMoneyConverter.convertMinor(
            sourceMinor: sourceMinor.toInt(),
            policy: applicable.first.policy,
          ),
        ),
        versionId: applicable.first.fxRateVersionId,
      );
    } on FxMoneyException {
      throw const QuotePricingException(QuoteError.missingFxVersion);
    }
  }

  List<String> _changedVersionRefs(
    Map<String, Object?> previous,
    Map<String, Object?> current,
  ) {
    final keys = <String>{...previous.keys, ...current.keys}.toList()..sort();
    return [
      for (final key in keys)
        if (!_sameJson(previous[key], current[key])) key,
    ];
  }

  bool _sameJson(Object? left, Object? right) =>
      _canonicalJson(left) == _canonicalJson(right);

  String _canonicalJson(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((key) => key.toString()).toList()..sort();
      return '{${keys.map((key) => '${jsonEncode(key)}:${_canonicalJson(value[key])}').join(',')}}';
    }
    if (value is List) {
      return '[${value.map(_canonicalJson).join(',')}]';
    }
    return jsonEncode(value);
  }

  Object? _toJsonSafe(Object? value) {
    if (value is BigInt) return value.toString();
    if (value is Map) {
      return {
        for (final entry in value.entries)
          entry.key.toString(): _toJsonSafe(entry.value),
      };
    }
    if (value is Iterable) return value.map(_toJsonSafe).toList();
    return value;
  }

  void _validateRequest(QuoteRequest request) {
    if (request.lines.isEmpty && request.customLineIds.isEmpty) {
      throw const QuoteValidationException('lines');
    }
    if (request.customLineIds.any((id) => id <= 0) ||
        request.customLineIds.toSet().length != request.customLineIds.length) {
      throw const QuoteValidationException('customLineIds');
    }
    if (request.customLineIds.isEmpty) {
      if (request.pricingRequestId != null ||
          request.pricingRequestRevision != null) {
        throw const QuoteValidationException('pricingRequest');
      }
    } else if (request.pricingRequestId == null ||
        request.pricingRequestId! <= 0 ||
        request.pricingRequestRevision == null ||
        request.pricingRequestRevision! <= 0) {
      throw const QuoteValidationException('pricingRequest');
    }
    if (request.customerAddressId == null || request.customerAddressId! <= 0) {
      throw const QuoteValidationException('customerAddressId');
    }
    if (request.couponCode?.trim().isNotEmpty == true) {
      throw const QuoteUnsupportedIntentException('coupon');
    }
    if (request.loyaltyRedemptionRequested) {
      throw const QuoteUnsupportedIntentException('loyalty');
    }
    final seen = <(int, int, int)>{};
    for (final line in request.lines) {
      if (line.storeId <= 0 ||
          line.branchId <= 0 ||
          line.productId <= 0 ||
          line.quantity <= 0 ||
          !seen.add((line.storeId, line.branchId, line.productId))) {
        throw const QuoteValidationException('lines');
      }
    }
  }

  void _validateCustomer(int customerAccountId) {
    if (customerAccountId <= 0) {
      throw const QuoteValidationException('customerAccountId');
    }
  }

  void _validateOwnerAndId(int customerAccountId, int quoteId) {
    _validateCustomer(customerAccountId);
    if (quoteId <= 0) throw const QuoteValidationException('quoteId');
  }

  void _checkSignedOutput(BigInt value) {
    if (value < _minSignedBigInt || value > _maxSignedBigInt) {
      throw const QuotePricingException(QuoteError.totalOutOfRange);
    }
  }

  static final _minSignedBigInt = BigInt.parse('-9223372036854775808');
  static final _maxSignedBigInt = BigInt.parse('9223372036854775807');
}

final class _CalculatedQuote {
  const _CalculatedQuote({
    required this.publicSnapshot,
    required this.privateSnapshot,
    required this.sourceVersions,
  });

  final QuotePublicSnapshot publicSnapshot;
  final Map<String, Object?> privateSnapshot;
  final Map<String, Object?> sourceVersions;
}
