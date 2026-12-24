import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_repository.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_repository.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:delivery_marketplace_api/pricing/merchant_agreements/merchant_agreement_calculator.dart';
import 'package:delivery_marketplace_api/pricing/merchant_agreements/merchant_agreement_models.dart';
import 'package:delivery_marketplace_api/pricing/merchant_agreements/merchant_agreement_repository.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_models.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/evaluation/promotion_evaluator_models.dart';
import 'package:delivery_marketplace_api/promotions/funding/promotion_funding_attributor.dart';
import 'package:postgres/postgres.dart';

/// Loads only server-owned catalog and approved pricing records.
///
/// Context-dependent facts (destination region, distance quantities, customer
/// segments, first-order evidence, and invoice basis) remain the responsibility
/// of [QuoteContextProvider]; this class never derives them from request JSON.
final class PostgresQuoteSourceProvider implements QuoteSourceProvider {
  PostgresQuoteSourceProvider(Connection connection)
    : _connection = connection,
      _fees = DeliveryFeeRepository(connection),
      _fx = FxRateRepository(connection),
      _agreements = MerchantAgreementRepository(connection);

  final Connection _connection;
  final DeliveryFeeRepository _fees;
  final FxRateRepository _fx;
  final MerchantAgreementRepository _agreements;

  @override
  Future<QuoteSourceBundle> load({
    required QuoteRequest request,
    required QuoteTrustedContext context,
  }) async {
    final pricedLines = await _loadLines(request);
    final feePolicy = await _loadFeePolicy(context);
    final fxVersions = await _loadFxVersions(context.atUtc);
    final promotions = await _loadPromotions(context.atUtc);
    final bonusPrices = await _loadBonusPrices(request, promotions);
    final commission = await _loadCommissionInputs(
      request,
      context,
      fxVersions,
    );

    final feeFx = await _fx.findById(feePolicy.fxRateVersionId);
    if (feeFx == null ||
        feeFx.state != 'approved' ||
        feeFx.policy.targetCurrency != feePolicy.currency ||
        feeFx.policy.sourceCurrency == feePolicy.currency ||
        feeFx.effectiveFrom.isAfter(context.atUtc)) {
      throw const QuoteSourceUnavailableException();
    }
    final ids = <String, Object?>{
      'catalogPrices': {
        for (final line in pricedLines)
          '${line.storeId}:${line.branchId}:${line.productId}':
              line.priceFingerprint,
      },
      'deliveryFeeVersionId': feePolicy.deliveryFeeVersionId,
      'deliveryFeeFxRateVersionId': feeFx.fxRateVersionId,
      'fxRateVersionIds':
          fxVersions.map((version) => version.fxRateVersionId).toList()..sort(),
      'promotionVersionIds':
          promotions.map((version) => version.promotionVersionId).toList()
            ..sort(),
      'merchantAgreementVersionIds':
          commission.$1
              .map((resolution) => resolution.quote?.agreementVersionId)
              .whereType<int>()
              .toSet()
              .toList()
            ..sort(),
    };
    return QuoteSourceBundle(
      pricedLines: pricedLines,
      deliveryFeePolicy: feePolicy,
      deliveryFeeFxVersion: feeFx,
      fxVersions: fxVersions,
      promotions: promotions,
      bonusItemPrices: bonusPrices,
      commissionScopes: commission.$2,
      commissionResolutions: commission.$1,
      sourceVersions: ids,
      publicVersionRefs: {
        'catalogPrices': ids['catalogPrices'],
        'deliveryFeeVersionId': feePolicy.deliveryFeeVersionId,
        'deliveryFeeFxRateVersionId': feeFx.fxRateVersionId,
        'fxRateVersionIds': ids['fxRateVersionIds'],
        'promotionVersionIds': ids['promotionVersionIds'],
      },
      privateSnapshot: {
        'sourceVersions': ids,
        'deliveryFeePolicy': feePolicy.toJson(),
        'deliveryFeeFxVersion': feeFx.toJson(),
        'merchantCommissionResolutions': commission.$1
            .map(
              (resolution) => {
                'status': resolution.status.name,
                'storeId': resolution.storeId,
                'branchId': resolution.branchId,
                'quote': resolution.quote?.toJson(),
                'fundingFxVersion': resolution.fundingFxVersion?.toJson(),
              },
            )
            .toList(growable: false),
      },
    );
  }

  Future<List<QuotePricedLine>> _loadLines(QuoteRequest request) async {
    final result = <QuotePricedLine>[];
    for (final line in request.lines) {
      final rows = await _connection.execute(
        Sql.named('''
          SELECT product.name_ar, product.name_en, price.currency,
                 price.original_minor::TEXT, price.discounted_minor::TEXT,
                 price.updated_at
          FROM stores store
          JOIN store_branches branch ON branch.store_id = store.store_id
          JOIN branch_items item ON item.branch_id = branch.branch_id
          JOIN catalog_products product ON product.product_id = item.product_id
          JOIN branch_item_prices price
            ON price.branch_id = item.branch_id AND price.product_id = item.product_id
          WHERE store.store_id = @storeId AND branch.branch_id = @branchId
            AND item.product_id = @productId AND store.status = 'open'
            AND store.is_visible AND branch.is_visible AND item.is_available
            AND product.is_visible
          ORDER BY price.currency
        '''),
        parameters: {
          'storeId': line.storeId,
          'branchId': line.branchId,
          'productId': line.productId,
        },
      );
      if (rows.isEmpty)
        throw const QuotePricingException(QuoteError.unavailableLine);
      final requestedCurrencyRows = rows
          .where((row) => row[2] == request.reportCurrency.name)
          .toList();
      final chosen = requestedCurrencyRows.length == 1
          ? requestedCurrencyRows.single
          : requestedCurrencyRows.isEmpty && rows.length == 1
          ? rows.single
          : null;
      if (chosen == null)
        throw const QuotePricingException(QuoteError.currencyMismatch);
      final original = BigInt.parse(chosen[3] as String);
      final discounted = chosen[4] == null
          ? original
          : BigInt.parse(chosen[4] as String);
      final updatedAt = (chosen[5] as DateTime).toUtc().toIso8601String();
      result.add(
        QuotePricedLine(
          storeId: line.storeId,
          branchId: line.branchId,
          productId: line.productId,
          nameAr: chosen[0] as String,
          nameEn: chosen[1] as String,
          quantity: line.quantity,
          originalUnitPriceMinor: original,
          effectiveUnitPriceMinor: discounted,
          currency: FxCurrency.values.byName(chosen[2] as String),
          priceFingerprint:
              '${line.storeId}:${line.branchId}:${line.productId}:$updatedAt:${chosen[2]}:$original:$discounted',
        ),
      );
    }
    return result;
  }

  Future<DeliveryFeePolicyVersion> _loadFeePolicy(
    QuoteTrustedContext context,
  ) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT delivery_fee_version_id
        FROM delivery_fee_versions
        WHERE region_key = @regionKey AND state = 'approved'
          AND effective_from <= @atUtc
        ORDER BY effective_from DESC, delivery_fee_version_id DESC
        LIMIT 1
      '''),
      parameters: {'regionKey': context.regionKey, 'atUtc': context.atUtc},
    );
    if (rows.isEmpty)
      throw const QuotePricingException(QuoteError.missingDeliveryFeePolicy);
    final version = await _fees.findById(rows.single[0] as int);
    if (version == null) throw const QuoteSourceUnavailableException();
    return version;
  }

  Future<List<FxRateVersion>> _loadFxVersions(DateTime atUtc) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT DISTINCT ON (source_currency, target_currency)
               fx_rate_version_id
        FROM fx_rate_versions
        WHERE state = 'approved' AND effective_from <= @atUtc
        ORDER BY source_currency, target_currency, effective_from DESC,
                 fx_rate_version_id DESC
      '''),
      parameters: {'atUtc': atUtc},
    );
    final versions = <FxRateVersion>[];
    for (final row in rows) {
      final version = await _fx.findById(row[0] as int);
      if (version == null) throw const QuoteSourceUnavailableException();
      versions.add(version);
    }
    return versions;
  }

  Future<List<PromotionDefinitionVersion>> _loadPromotions(
    DateTime atUtc,
  ) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT promotion_definition_id, promotion_version_id, version_number,
               name, kind, scope_kind, scope_ref_id, value_kind, value_numerator,
               value_denominator, value_currency, value_rounding_mode,
               buy_product_id, buy_quantity, get_product_id, get_quantity,
               benefit_kind, benefit_numerator, benefit_denominator,
               benefit_currency, benefit_rounding_mode, enabled,
               first_order_eligibility_key, region_key, customer_segment_keys,
               minimum_order_minor, minimum_order_currency, starts_at,
               include_start, ends_at, include_end, funding_source,
               funding_store_id, combination_rule, state, approval_id,
               created_by_account_id, created_at, customer_segment_match_mode,
               fixed_discount_multiplicity
        FROM promotion_definition_versions
        WHERE state = 'approved' AND enabled
          AND (starts_at < @atUtc OR (starts_at = @atUtc AND include_start))
          AND (ends_at IS NULL OR ends_at > @atUtc OR
               (ends_at = @atUtc AND include_end))
        ORDER BY promotion_definition_id, version_number
      '''),
      parameters: {'atUtc': atUtc},
    );
    return rows
        .map((row) => PromotionDefinitionVersion.fromRow(row.toList()))
        .toList(growable: false);
  }

  Future<List<PromotionEvaluationBonusPriceInput>> _loadBonusPrices(
    QuoteRequest request,
    List<PromotionDefinitionVersion> promotions,
  ) async {
    final result = <(int, int, int), PromotionEvaluationBonusPriceInput>{};
    final scopes = request.lines
        .map((line) => (line.storeId, line.branchId))
        .toSet();
    for (final promotion in promotions.where(
      (item) => item.kind == PromotionKind.buyXGetY,
    )) {
      final eligibleScopes = switch (promotion.scopeKind) {
        PromotionScopeKind.store => scopes.where(
          (scope) => scope.$1 == promotion.scopeRefId,
        ),
        PromotionScopeKind.branch => scopes.where(
          (scope) => scope.$2 == promotion.scopeRefId,
        ),
        PromotionScopeKind.product => scopes.where(
          (scope) => request.lines.any(
            (line) =>
                line.storeId == scope.$1 &&
                line.branchId == scope.$2 &&
                line.productId == promotion.buyProductId,
          ),
        ),
      };
      for (final scope in eligibleScopes) {
        final rows = await _connection.execute(
          Sql.named('''
            SELECT price.currency, price.original_minor::TEXT,
                   price.discounted_minor::TEXT
            FROM stores store
            JOIN store_branches branch ON branch.store_id = store.store_id
            JOIN branch_items item ON item.branch_id = branch.branch_id
            JOIN catalog_products product ON product.product_id = item.product_id
            JOIN branch_item_prices price
              ON price.branch_id = item.branch_id AND price.product_id = item.product_id
            WHERE store.store_id = @storeId AND branch.branch_id = @branchId
              AND item.product_id = @productId AND store.status = 'open'
              AND store.is_visible AND branch.is_visible AND item.is_available
              AND product.is_visible
            ORDER BY price.currency
          '''),
          parameters: {
            'storeId': scope.$1,
            'branchId': scope.$2,
            'productId': promotion.getProductId,
          },
        );
        if (rows.isEmpty) continue;
        final exact = rows
            .where((row) => row[0] == request.reportCurrency.name)
            .toList();
        final chosen = exact.length == 1
            ? exact.single
            : exact.isEmpty && rows.length == 1
            ? rows.single
            : null;
        if (chosen == null) continue;
        final key = (promotion.getProductId!, scope.$1, scope.$2);
        result.putIfAbsent(
          key,
          () => PromotionEvaluationBonusPriceInput(
            productId: promotion.getProductId!,
            storeId: scope.$1,
            branchId: scope.$2,
            unitPriceMinor: BigInt.parse((chosen[2] ?? chosen[1]) as String),
            currency: FxCurrency.values.byName(chosen[0] as String),
          ),
        );
      }
    }
    return result.values.toList(growable: false);
  }

  Future<
    (
      List<PromotionMerchantCommissionResolution>,
      List<PromotionMerchantStoreBranchScope>,
    )
  >
  _loadCommissionInputs(
    QuoteRequest request,
    QuoteTrustedContext context,
    List<FxRateVersion> fxVersions,
  ) async {
    final scopes = request.lines
        .map((line) => (line.storeId, line.branchId))
        .toSet();
    final resolutions = <PromotionMerchantCommissionResolution>[];
    final publicScopes = <PromotionMerchantStoreBranchScope>[];
    for (final scope in scopes) {
      final candidates = await _agreements.applicableAgreements(
        storeId: scope.$1,
        branchId: scope.$2,
        occurredAtUtc: context.atUtc,
      );
      publicScopes.add(
        PromotionMerchantStoreBranchScope(
          storeId: scope.$1,
          branchId: scope.$2,
        ),
      );
      if (candidates.isEmpty) {
        resolutions.add(
          PromotionMerchantCommissionResolution(
            status: PromotionCommissionStatus.noApplicableAgreement,
            storeId: scope.$1,
            branchId: scope.$2,
            quote: null,
          ),
        );
        continue;
      }
      final selected = MerchantAgreementCalculator.selectVersion(candidates);
      final basis =
          context.invoiceBasisByStoreBranch['${scope.$1}:${scope.$2}'];
      if (selected.kind == MerchantAgreementKind.percentageOfInvoice &&
          basis == null) {
        resolutions.add(
          PromotionMerchantCommissionResolution(
            status: PromotionCommissionStatus.unknown,
            storeId: scope.$1,
            branchId: scope.$2,
            quote: null,
          ),
        );
        continue;
      }
      final fx = selected.fxRateVersionId == null
          ? null
          : fxVersions
                .where(
                  (version) =>
                      version.fxRateVersionId == selected.fxRateVersionId,
                )
                .firstOrNull;
      if (selected.fxRateVersionId != null && fx == null) {
        resolutions.add(
          PromotionMerchantCommissionResolution(
            status: PromotionCommissionStatus.unknown,
            storeId: scope.$1,
            branchId: scope.$2,
            quote: null,
          ),
        );
        continue;
      }
      final input =
          basis ??
          QuoteInvoiceBasis(
            storeId: scope.$1,
            branchId: scope.$2,
            invoiceBasisKey: selected.invoiceBasisKey ?? '',
            invoiceMinor: BigInt.zero,
            currency: selected.currency,
          );
      try {
        final quote = MerchantAgreementCalculator.calculate(
          candidates: candidates,
          input: MerchantAgreementQuoteInput(
            storeId: scope.$1,
            branchId: scope.$2,
            occurredAtUtc: context.atUtc,
            invoiceMinor: input.invoiceMinor,
            invoiceCurrency: input.currency,
            invoiceBasisKey: input.invoiceBasisKey,
          ),
          fxVersion: fx,
        );
        resolutions.add(
          PromotionMerchantCommissionResolution(
            status: PromotionCommissionStatus.quoted,
            storeId: scope.$1,
            branchId: scope.$2,
            quote: quote,
            fundingFxVersion: fx,
          ),
        );
      } on MerchantAgreementCalculationException {
        resolutions.add(
          PromotionMerchantCommissionResolution(
            status: PromotionCommissionStatus.unknown,
            storeId: scope.$1,
            branchId: scope.$2,
            quote: null,
          ),
        );
      }
    }
    return (resolutions, publicScopes);
  }
}
