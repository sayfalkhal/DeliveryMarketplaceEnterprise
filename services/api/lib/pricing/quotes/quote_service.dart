import 'dart:convert';

import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_calculator.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_converter.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_models.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_repository.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_service.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_repository.dart';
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
    PromotionCouponService? couponService,
  }) : _repository = repository,
       _contextProvider = contextProvider,
       _sourceProvider = sourceProvider,
       _pointsBalanceProvider = pointsBalanceProvider,
       _customLinePriceSource = customLinePriceSource,
       _couponService = couponService;

  final QuoteRepository _repository;
  final QuoteContextProvider _contextProvider;
  final QuoteSourceProvider _sourceProvider;
  final QuotePointsBalanceProvider _pointsBalanceProvider;
  final QuoteCustomLinePriceSourceProvider? _customLinePriceSource;
  final PromotionCouponService? _couponService;

  Future<List<String>> listAvailableRegions() async =>
      _contextProvider.listAvailableRegions();

  Future<QuoteSnapshot> createQuote({
    required int customerAccountId,
    required QuoteRequest request,
    TrustedPurchasePricingInput? trustedPurchasePricing,
  }) async {
    _validateCustomer(customerAccountId);
    _validateRequest(request);
    final context = await _context(customerAccountId, request);
    final parent = await _purchaseParent(
      customerAccountId,
      request,
      trustedPurchasePricing,
    );
    late final _CalculatedQuote calculated;
    try {
      calculated = await _calculate(
        customerAccountId,
        request,
        context,
        trustedPurchasePricing: trustedPurchasePricing,
        preservedParentQuote: parent,
      );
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
    TrustedPurchasePricingInput? trustedPurchasePricing,
  }) async {
    final stored = await getQuote(
      customerAccountId: customerAccountId,
      quoteId: quoteId,
    );
    final context = await _context(customerAccountId, stored.request);
    final trustedResult = _validateStoredPurchaseEvidence(
      stored,
      trustedPurchasePricing,
    );
    if (trustedResult != null) return trustedResult;
    final parent = await _purchaseParent(
      customerAccountId,
      stored.request,
      trustedPurchasePricing,
    );
    late final _CalculatedQuote current;
    try {
      current = await _calculate(
        customerAccountId,
        stored.request,
        context,
        trustedPurchasePricing: trustedPurchasePricing,
        preservedParentQuote: parent,
      );
    } on QuotePricingException catch (error) {
      if (error.code == QuoteError.invalidCoupon) {
        return const QuoteValidationResult(
          status: QuoteValidationStatus.stale,
          repriceRequired: true,
          changedPublicVersionRefs: ['coupon'],
        );
      }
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
    TrustedPurchasePricingInput? trustedPurchasePricing,
  }) async {
    _validateOwnerAndId(customerAccountId, quoteId);
    final stored = await QuoteRepository(session)
        .findOwned(customerAccountId: customerAccountId, quoteId: quoteId);
    if (stored == null) throw const QuoteNotFoundException();
    final trustedResult = _validateStoredPurchaseEvidence(
      stored,
      trustedPurchasePricing,
    );
    if (trustedResult != null) return trustedResult;
    final parent = await _purchaseParent(
      customerAccountId,
      stored.request,
      trustedPurchasePricing,
      session: session,
    );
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
        trustedPurchasePricing: trustedPurchasePricing,
        preservedParentQuote: parent,
      );
    } on QuotePricingException catch (error) {
      if (error.code == QuoteError.invalidCoupon) {
        return const QuoteValidationResult(
          status: QuoteValidationStatus.stale,
          repriceRequired: true,
          changedPublicVersionRefs: ['coupon'],
        );
      }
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

  /// Recalculates a quote inside the order transaction and returns the
  /// trusted coupon reservation terms. The caller must first validate the
  /// quote in that same transaction and reserve the use before commit.
  Future<QuoteCouponReservationDraft?> couponReservationDraftInTransaction({
    required Session session,
    required int customerAccountId,
    required int quoteId,
  }) async {
    final stored = await QuoteRepository(session)
        .findOwned(customerAccountId: customerAccountId, quoteId: quoteId);
    if (stored == null) throw const QuoteNotFoundException();
    if (stored.privateSnapshot['trustedPurchasePricing'] != null) {
      throw const QuoteConflictException();
    }
    if (stored.request.couponCode?.trim().isNotEmpty != true) return null;
    final context = await _context(
      customerAccountId,
      stored.request,
      session: session,
    );
    final current = await _calculate(
      customerAccountId,
      stored.request,
      context,
      session: session,
    );
    if (!_sameJson(
          stored.publicSnapshot.toJson(),
          current.publicSnapshot.toJson(),
        ) ||
        !_sameJson(stored.sourceVersions, current.sourceVersions)) {
      throw const QuoteConflictException();
    }
    return current.couponReservationDraft;
  }

  Future<QuoteRepriceResult> repriceQuote({
    required int customerAccountId,
    required int quoteId,
    TrustedPurchasePricingInput? trustedPurchasePricing,
  }) async {
    final prior = await getQuote(
      customerAccountId: customerAccountId,
      quoteId: quoteId,
    );
    final context = await _context(customerAccountId, prior.request);
    final trustedResult = _validateStoredPurchaseEvidence(
      prior,
      trustedPurchasePricing,
    );
    if (trustedResult != null) throw const QuoteConflictException();
    final parent = await _purchaseParent(
      customerAccountId,
      prior.request,
      trustedPurchasePricing,
    );
    final calculated = await _calculate(
      customerAccountId,
      prior.request,
      context,
      trustedPurchasePricing: trustedPurchasePricing,
      preservedParentQuote: parent,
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

  Future<QuoteSnapshot?> _purchaseParent(
    int customerAccountId,
    QuoteRequest request,
    TrustedPurchasePricingInput? trusted, {
    Session? session,
  }) async {
    if (trusted == null) return null;
    if (trusted.parentQuoteId <= 0) {
      throw const QuoteValidationException('trustedPurchasePricing');
    }
    final repository = session == null ? _repository : QuoteRepository(session);
    final parent = await repository.findOwned(
      customerAccountId: customerAccountId,
      quoteId: trusted.parentQuoteId,
    );
    if (parent == null ||
        parent.privateSnapshot['trustedPurchasePricing'] != null ||
        parent.request.reportCurrency != request.reportCurrency ||
        parent.request.customerAddressId != request.customerAddressId ||
        parent.request.pricingRequestId != request.pricingRequestId ||
        parent.request.pricingRequestRevision !=
            request.pricingRequestRevision ||
        parent.request.couponCode != request.couponCode ||
        parent.request.loyaltyRedemptionRequested !=
            request.loyaltyRedemptionRequested ||
        parent.request.optionalCustomerFeeAccepted !=
            request.optionalCustomerFeeAccepted ||
        parent.request.customLineIds.toSet().length !=
            request.customLineIds.toSet().length ||
        !parent.request.customLineIds.toSet().containsAll(
          request.customLineIds,
        )) {
      throw const QuoteConflictException();
    }
    return parent;
  }

  QuoteValidationResult? _validateStoredPurchaseEvidence(
    QuoteSnapshot stored,
    TrustedPurchasePricingInput? supplied,
  ) {
    final raw = stored.privateSnapshot['trustedPurchasePricing'];
    if (raw == null && supplied == null) return null;
    if (raw == null || supplied == null || raw is! Map) {
      return const QuoteValidationResult(
        status: QuoteValidationStatus.stale,
        repriceRequired: true,
        changedPublicVersionRefs: ['quotePricing'],
      );
    }
    try {
      final persisted = TrustedPurchasePricingInput.fromJson(
        Map<String, Object?>.from(raw),
      );
      if (!_sameJson(persisted.toJson(), supplied.toJson())) {
        return const QuoteValidationResult(
          status: QuoteValidationStatus.stale,
          repriceRequired: true,
          changedPublicVersionRefs: ['quotePricing'],
        );
      }
    } on Object {
      return const QuoteValidationResult(
        status: QuoteValidationStatus.stale,
        repriceRequired: true,
        changedPublicVersionRefs: ['quotePricing'],
      );
    }
    return null;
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

  QuoteCustomLinePriceBundle _preservedCustomPrices(
    QuoteSnapshot parent,
    QuoteRequest request,
  ) {
    final parentIds = parent.request.customLineIds.toSet();
    final requestedIds = request.customLineIds.toSet();
    if (parent.request.pricingRequestId != request.pricingRequestId ||
        parent.request.pricingRequestRevision !=
            request.pricingRequestRevision ||
        parentIds.length != requestedIds.length ||
        !parentIds.containsAll(requestedIds)) {
      throw const QuoteConflictException();
    }
    final rawRevisions = parent.privateSnapshot['customLinePriceRevisions'];
    if (rawRevisions is! List || rawRevisions.any((value) => value is! Map)) {
      throw const QuoteSourceUnavailableException();
    }
    final revisions = <int, int>{};
    for (final raw in rawRevisions) {
      final revision = Map<String, Object?>.from(raw as Map);
      final id = revision['customLineId'];
      final priceRevision = revision['priceRevision'];
      if (id is! int ||
          priceRevision is! int ||
          id <= 0 ||
          priceRevision <= 0 ||
          revisions.containsKey(id)) {
        throw const QuoteSourceUnavailableException();
      }
      revisions[id] = priceRevision;
    }
    final lines = parent.publicSnapshot.itemLines
        .where((line) => line['lineType'] == 'custom')
        .map((raw) {
          final id = raw['customLineId'];
          final revision = raw['priceRevision'];
          final quantity = raw['quantity'];
          final amount = raw['unitPriceMinor'];
          final currencyName = raw['sourceCurrency'];
          if (id is! int ||
              revision is! int ||
              quantity is! int ||
              amount is! String ||
              currencyName is! String ||
              raw['storeName'] is! String ||
              (raw['description'] != null && raw['description'] is! String) ||
              (raw['imageId'] != null && raw['imageId'] is! String) ||
              revisions[id] != revision) {
            throw const QuoteSourceUnavailableException();
          }
          final unitPriceMinor = BigInt.tryParse(amount);
          final currencies = FxCurrency.values.where(
            (value) => value.name == currencyName,
          );
          if (unitPriceMinor == null ||
              unitPriceMinor <= BigInt.zero ||
              quantity <= 0 ||
              currencies.length != 1) {
            throw const QuoteSourceUnavailableException();
          }
          return QuotePricedCustomLine(
            customLineId: id,
            sourceStoreName: raw['storeName'] as String,
            description: raw['description'] as String?,
            imageId: raw['imageId'] as String?,
            quantity: quantity,
            unitPriceMinor: unitPriceMinor,
            currency: currencies.single,
            priceRevision: revision,
          );
        })
        .toList(growable: false);
    if (revisions.keys.toSet().length != requestedIds.length ||
        !revisions.keys.toSet().containsAll(requestedIds) ||
        lines.map((line) => line.customLineId).toSet().length !=
            requestedIds.length) {
      throw const QuoteSourceUnavailableException();
    }
    return QuoteCustomLinePriceBundle(
      pricingRequestId: request.pricingRequestId!,
      pricingRequestRevision: request.pricingRequestRevision!,
      lines: lines,
    );
  }

  Future<_CalculatedQuote> _calculate(
    int customerAccountId,
    QuoteRequest request,
    QuoteTrustedContext context, {
    Session? session,
    TrustedPurchasePricingInput? trustedPurchasePricing,
    QuoteSnapshot? preservedParentQuote,
  }) async {
    final couponService = _couponService;
    final requestedCouponCode = request.couponCode?.trim();
    if (preservedParentQuote == null &&
        requestedCouponCode?.isNotEmpty == true &&
        couponService == null) {
      throw const QuotePricingException(QuoteError.invalidCoupon);
    }
    final loyaltyPointsBalance = preservedParentQuote != null
        ? preservedParentQuote.publicSnapshot.loyaltyPointsBalance
        : session == null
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
    final couponVersionIds =
        preservedParentQuote != null || couponService == null
        ? const <int>{}
        : await couponService.couponPromotionVersionIds(session: session);
    PromotionCouponCheckoutResolution? couponResolution;
    if (preservedParentQuote == null &&
        requestedCouponCode?.isNotEmpty == true) {
      if (couponService == null) {
        throw const QuotePricingException(QuoteError.invalidCoupon);
      }
      try {
        couponResolution = await couponService.resolveForCheckout(
          code: requestedCouponCode!,
          atUtc: context.atUtc,
          session: session,
        );
      } on PromotionCouponNotFoundException {
        throw const QuotePricingException(QuoteError.invalidCoupon);
      } on PromotionCouponNotEligibleException {
        throw const QuotePricingException(QuoteError.invalidCoupon);
      } on PromotionCouponExhaustedException {
        throw const QuotePricingException(QuoteError.invalidCoupon);
      } on PromotionCouponPromotionInactiveException {
        throw const QuotePricingException(QuoteError.invalidCoupon);
      }
      if (!sources.promotions.any(
        (promotion) =>
            promotion.promotionVersionId ==
            couponResolution!.promotion.promotionVersionId,
      )) {
        throw const QuotePricingException(QuoteError.invalidCoupon);
      }
    }
    final activePromotions = sources.promotions
        .where(
          (promotion) =>
              !couponVersionIds.contains(promotion.promotionVersionId) ||
              promotion.promotionVersionId ==
                  couponResolution?.promotion.promotionVersionId,
        )
        .toList(growable: false);
    QuoteCustomLinePriceBundle? customPrices;
    if (request.customLineIds.isNotEmpty) {
      if (preservedParentQuote != null) {
        customPrices = _preservedCustomPrices(preservedParentQuote, request);
      } else {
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
      }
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
    final catalogLines = [
      for (final requestLine in request.lines)
        pricedByKey[(
          requestLine.storeId,
          requestLine.branchId,
          requestLine.productId,
        )]!,
    ];
    final orderedLines = _applyTrustedPurchaseSegments(
      request,
      catalogLines,
      trustedPurchasePricing,
    );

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
          lineKey: line.trustedSourceLineKey == null
              ? '${line.storeId}:${line.branchId}:${line.productId}'
              : '${line.trustedDeliveryUnitId}:${line.trustedSourceLineKey}:${line.trustedActualRevision}',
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

    PromotionEvaluationResult? evaluation;
    if (preservedParentQuote == null) {
      try {
        evaluation = PromotionEvaluator.evaluate(
          definitions: activePromotions,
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
    }
    if (evaluation != null) usedFxIds.addAll(evaluation.reportFxRateVersionIds);
    Map<String, Object?>? publicCoupon =
        preservedParentQuote?.publicSnapshot.coupon;
    QuoteCouponReservationDraft? couponReservationDraft;
    if (couponResolution != null) {
      final couponApplied = evaluation!.applied
          .where(
            (item) =>
                item.promotionVersionId ==
                couponResolution!.promotion.promotionVersionId,
          )
          .toList(growable: false);
      if (couponApplied.isEmpty) {
        throw const QuotePricingException(QuoteError.invalidCoupon);
      }
      final discountByCurrency = <String, BigInt>{};
      var reportCouponDiscount = BigInt.zero;
      for (final applied in couponApplied) {
        discountByCurrency[applied.currency.name] =
            (discountByCurrency[applied.currency.name] ?? BigInt.zero) +
            applied.customerDiscountMinor;
        final converted = _convert(
          sourceMinor: applied.customerDiscountMinor,
          sourceCurrency: applied.currency,
          targetCurrency: request.reportCurrency,
          atUtc: context.atUtc,
          versions: sources.fxVersions,
        );
        reportCouponDiscount += converted.minor;
        _checkSignedOutput(reportCouponDiscount);
        if (converted.versionId != null) usedFxIds.add(converted.versionId!);
      }
      publicCoupon = {
        'code': couponResolution.coupon.code,
        'couponId': couponResolution.coupon.couponId,
        'promotionVersionId': couponResolution.promotion.promotionVersionId,
        'customerDiscountMinor': reportCouponDiscount.toString(),
        'currency': request.reportCurrency.name,
      };
      couponReservationDraft = QuoteCouponReservationDraft(
        code: couponResolution.coupon.code,
        couponId: couponResolution.coupon.couponId,
        promotionVersionId: couponResolution.promotion.promotionVersionId,
        atUtc: context.atUtc,
        discountByCurrency: {
          for (final entry in discountByCurrency.entries)
            entry.key: entry.value.toString(),
        },
      );
    }
    final discount =
        preservedParentQuote?.publicSnapshot.discountMinor ??
        evaluation?.reportCustomerDiscountMinor;
    if (discount == null || discount < BigInt.zero) {
      throw const QuotePricingException(QuoteError.currencyMismatch);
    }
    final total = itemSubtotal + feeConversion.minor - discount;
    _checkSignedOutput(total);
    if (total < BigInt.zero) {
      throw const QuotePricingException(QuoteError.totalOutOfRange);
    }

    final funding = <Map<String, Object?>>[];
    if (preservedParentQuote != null) {
      final parentFunding =
          preservedParentQuote.privateSnapshot['promotionFunding'];
      if (parentFunding is! List || parentFunding.any((item) => item is! Map)) {
        throw const QuoteSourceUnavailableException();
      }
      funding.addAll(
        parentFunding.map((item) => Map<String, Object?>.from(item as Map)),
      );
    } else {
      try {
        for (final applied in evaluation!.applied) {
          final commissionRequired =
              applied.isDeliveryDiscount &&
              applied.fundingSource ==
                  PromotionFundingSource.merchantCommission;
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
    }

    final publicPromotions =
        preservedParentQuote?.publicSnapshot.promotions ??
        evaluation!.applied
            .map((applied) {
              final firstOrderKey = activePromotions
                  .where(
                    (definition) =>
                        definition.promotionVersionId ==
                        applied.promotionVersionId,
                  )
                  .map((definition) => definition.firstOrderEligibilityKey)
                  .firstOrNull;
              return <String, Object?>{
                'promotionVersionId': applied.promotionVersionId,
                if (firstOrderKey != null)
                  'firstOrderEligibilityKey': firstOrderKey,
                'kind': applied.kind.name,
                'customerDiscountMinor': applied.customerDiscountMinor
                    .toString(),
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
          preservedParentQuote != null
                ? List<int>.from(
                    (preservedParentQuote
                                .publicSnapshot
                                .publicVersionRefs['promotionVersionIds']
                            as List?) ??
                        const <int>[],
                  )
                : evaluation!.applied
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
      coupon: publicCoupon,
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
        if (preservedParentQuote != null &&
            preservedParentQuote.privateSnapshot['coupon'] is Map)
          'coupon': preservedParentQuote.privateSnapshot['coupon'],
        if (couponResolution != null)
          'coupon': {
            'couponId': couponResolution.coupon.couponId,
            'promotionVersionId': couponResolution.promotion.promotionVersionId,
            'code': couponResolution.coupon.code,
          },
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
        if (trustedPurchasePricing != null)
          'trustedPurchasePricing': trustedPurchasePricing.toJson(),
        if (preservedParentQuote != null)
          'preservedParentQuoteId': preservedParentQuote.quoteId,
      }) as Map<String, Object?>,
      couponReservationDraft: couponReservationDraft,
    );
  }

  List<QuotePricedLine> _applyTrustedPurchaseSegments(
    QuoteRequest request,
    List<QuotePricedLine> catalogLines,
    TrustedPurchasePricingInput? trusted,
  ) {
    if (trusted == null) return catalogLines;
    if (trusted.parentQuoteId <= 0) {
      throw const QuoteValidationException('trustedPurchasePricing');
    }
    if (trusted.segments.isEmpty) return catalogLines;
    final byKey = <(int, int, int), List<TrustedPurchasePriceSegment>>{};
    final evidenceKeys = <String>{};
    for (final segment in trusted.segments) {
      if (segment.storeId <= 0 ||
          segment.branchId <= 0 ||
          segment.productId <= 0 ||
          segment.quantity <= 0 ||
          segment.unitPriceMinor <= BigInt.zero ||
          segment.actualRevision <= 0 ||
          segment.deliveryUnitId <= 0 ||
          !RegExp(r'^catalog:[1-9][0-9]*$').hasMatch(segment.sourceLineKey)) {
        throw const QuoteValidationException('trustedPurchasePricing');
      }
      final evidenceKey =
          '${segment.deliveryUnitId}:${segment.sourceLineKey}:${segment.actualRevision}';
      if (!evidenceKeys.add(evidenceKey)) {
        throw const QuoteValidationException('trustedPurchasePricing');
      }
      byKey
          .putIfAbsent((
            segment.storeId,
            segment.branchId,
            segment.productId,
          ), () => <TrustedPurchasePriceSegment>[])
          .add(segment);
    }
    final requestByKey = {
      for (final line in request.lines)
        (line.storeId, line.branchId, line.productId): line.quantity,
    };
    if (byKey.keys.any((key) => !requestByKey.containsKey(key))) {
      throw const QuoteValidationException('trustedPurchasePricing');
    }
    for (final entry in byKey.entries) {
      final coveredQuantity = entry.value.fold<int>(
        0,
        (total, segment) => total + segment.quantity,
      );
      if (coveredQuantity > requestByKey[entry.key]!) {
        throw const QuoteValidationException('trustedPurchasePricing');
      }
    }
    return [
      for (final catalog in catalogLines)
        if (byKey[(catalog.storeId, catalog.branchId, catalog.productId)]
            case final segments?) ...[
          for (final segment in segments)
            QuotePricedLine(
              storeId: catalog.storeId,
              branchId: catalog.branchId,
              productId: catalog.productId,
              nameAr: catalog.nameAr,
              nameEn: catalog.nameEn,
              quantity: segment.quantity,
              originalUnitPriceMinor: segment.unitPriceMinor,
              effectiveUnitPriceMinor: segment.unitPriceMinor,
              currency: segment.currency,
              priceFingerprint: catalog.priceFingerprint,
              trustedSourceLineKey: segment.sourceLineKey,
              trustedActualRevision: segment.actualRevision,
              trustedDeliveryUnitId: segment.deliveryUnitId,
            ),
          if (catalog.quantity >
              segments.fold<int>(
                0,
                (total, segment) => total + segment.quantity,
              ))
            QuotePricedLine(
              storeId: catalog.storeId,
              branchId: catalog.branchId,
              productId: catalog.productId,
              nameAr: catalog.nameAr,
              nameEn: catalog.nameEn,
              quantity:
                  catalog.quantity -
                  segments.fold<int>(
                    0,
                    (total, segment) => total + segment.quantity,
                  ),
              originalUnitPriceMinor: catalog.originalUnitPriceMinor,
              effectiveUnitPriceMinor: catalog.effectiveUnitPriceMinor,
              currency: catalog.currency,
              priceFingerprint: catalog.priceFingerprint,
            ),
        ] else
          catalog,
    ];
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
    required this.couponReservationDraft,
  });

  final QuotePublicSnapshot publicSnapshot;
  final Map<String, Object?> privateSnapshot;
  final Map<String, Object?> sourceVersions;
  final QuoteCouponReservationDraft? couponReservationDraft;
}
