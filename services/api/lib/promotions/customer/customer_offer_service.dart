import 'package:delivery_marketplace_api/promotions/customer/customer_offer_models.dart';
import 'package:delivery_marketplace_api/promotions/customer/customer_offer_repository.dart';
import 'package:delivery_marketplace_api/promotions/customer/customer_promotion_context.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/evaluation/promotion_evaluator.dart';

final class CustomerOfferService {
  CustomerOfferService({
    required CustomerOfferRepository repository,
    required CustomerPromotionContextProvider promotionContextProvider,
    DateTime Function()? utcNow,
  }) : _repository = repository,
       _promotionContextProvider = promotionContextProvider,
       _utcNow = utcNow ?? DateTime.now;

  final CustomerOfferRepository _repository;
  final CustomerPromotionContextProvider _promotionContextProvider;
  final DateTime Function() _utcNow;

  Future<List<CustomerOffer>> list({
    required int customerAccountId,
    required int customerAddressId,
  }) async {
    if (customerAccountId <= 0 || customerAddressId <= 0) {
      throw const CustomerOfferValidationException();
    }
    final region = await _repository.ownedVisibleRegion(
      customerAccountId: customerAccountId,
      customerAddressId: customerAddressId,
    );
    if (region == null) {
      throw const CustomerOfferContextUnavailableException();
    }
    final atUtc = _utcNow().toUtc();
    final definitions = await _repository.effectiveDefinitions(atUtc);
    final segmentKeys = await _promotionContextProvider.segmentKeysForCustomer(
      customerAccountId,
    );
    final firstOrderKeys = definitions
        .map((version) => version.firstOrderEligibilityKey)
        .whereType<String>()
        .toSet();
    final firstOrderEvidence = await _promotionContextProvider
        .firstOrderEvidenceForCustomer(customerAccountId, firstOrderKeys);
    final offers = <CustomerOffer>[];
    for (final version in definitions) {
      if (PromotionEvaluator.customerContextSkipReason(
            version: version,
            atUtc: atUtc,
            regionKey: region,
            customerSegmentKeys: segmentKeys,
            firstOrderEvidenceByKey: firstOrderEvidence,
          ) !=
          null) {
        continue;
      }
      final scopeTarget = await _repository.visibleCatalogScope(
        version,
        region,
      );
      if (scopeTarget == null) continue;
      final buyXGetYTargets = version.kind == PromotionKind.buyXGetY
          ? await _repository.visibleBuyXGetYTargets(
              version: version,
              regionKey: region,
            )
          : null;
      if (version.kind == PromotionKind.buyXGetY && buyXGetYTargets == null) {
        continue;
      }
      final requiresQuoteCheck =
          version.minimumOrderMinor != null ||
          version.kind == PromotionKind.buyXGetY ||
          version.kind == PromotionKind.freeDelivery ||
          version.kind == PromotionKind.discountedDelivery;
      final conditions = <CustomerOfferCondition>[];
      if (version.minimumOrderMinor != null &&
          version.minimumOrderCurrency != null) {
        conditions.add(
          CustomerOfferMinimumOrderCondition(
            minimumOrderMinor: version.minimumOrderMinor!.toString(),
            currency: version.minimumOrderCurrency!.name,
          ),
        );
      }
      if (version.kind == PromotionKind.buyXGetY &&
          version.buyQuantity != null &&
          version.getQuantity != null) {
        conditions.add(
          CustomerOfferBuyXGetYCondition(
            buyQuantity: version.buyQuantity!,
            getQuantity: version.getQuantity!,
          ),
        );
      }
      if (version.kind == PromotionKind.freeDelivery ||
          version.kind == PromotionKind.discountedDelivery) {
        conditions.add(CustomerOfferDeliveryCondition(kind: version.kind.name));
      }
      offers.add(
        CustomerOffer(
          promotionVersionId: version.promotionVersionId,
          name: version.name,
          scopeKind: version.scopeKind.name,
          scopeTarget: scopeTarget,
          buyXGetYTargets: buyXGetYTargets,
          fixedDiscountMultiplicity:
              version.kind == PromotionKind.discount &&
                  version.valueKind == PromotionValueKind.fixed
              ? version.fixedDiscountMultiplicity.name
              : null,
          startsAt: version.startsAtUtc,
          endsAt: version.endsAtUtc,
          applicability: requiresQuoteCheck ? 'check_at_quote' : 'available',
          conditions: conditions,
          benefit: _benefit(version),
        ),
      );
    }
    return List.unmodifiable(offers);
  }

  CustomerOfferBenefit _benefit(PromotionDefinitionVersion version) {
    switch (version.kind) {
      case PromotionKind.discount:
        return switch (version.valueKind!) {
          PromotionValueKind.percentage => CustomerOfferPercentageBenefit(
            numerator: version.valueNumerator!.toString(),
            denominator: version.valueDenominator!.toString(),
          ),
          PromotionValueKind.fixed => CustomerOfferFixedBenefit(
            amountMinor: version.valueNumerator!.toString(),
            currency: version.valueCurrency!.name,
          ),
        };
      case PromotionKind.buyXGetY:
        return CustomerOfferBuyXGetYBenefit(
          buyQuantity: version.buyQuantity!,
          getQuantity: version.getQuantity!,
          benefitKind: version.benefitKind!.name,
          amountMinor: version.benefitKind == PromotionBenefitKind.fixed
              ? version.benefitNumerator?.toString()
              : null,
          numerator: version.benefitKind == PromotionBenefitKind.percentage
              ? version.benefitNumerator?.toString()
              : null,
          denominator: version.benefitKind == PromotionBenefitKind.percentage
              ? version.benefitDenominator?.toString()
              : null,
          currency: version.benefitCurrency?.name,
        );
      case PromotionKind.freeDelivery:
        return const CustomerOfferFreeDeliveryBenefit();
      case PromotionKind.discountedDelivery:
        return CustomerOfferDiscountedDeliveryBenefit(
          valueKind: version.valueKind!.name,
          amountMinor: version.valueKind == PromotionValueKind.fixed
              ? version.valueNumerator!.toString()
              : null,
          numerator: version.valueKind == PromotionValueKind.percentage
              ? version.valueNumerator!.toString()
              : null,
          denominator: version.valueKind == PromotionValueKind.percentage
              ? version.valueDenominator!.toString()
              : null,
          currency: version.valueCurrency?.name,
        );
    }
  }
}
