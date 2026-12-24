import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/evaluation/promotion_evaluator_models.dart';
import 'package:test/test.dart';

void main() {
  test('evaluation input freezes explicit context and tri-state first-order evidence', () {
    final line = PromotionEvaluationLineInput(
      lineKey: 'fixture-line-1',
      productId: 21,
      storeId: 41,
      branchId: 43,
      quantity: 2,
      unitPriceMinor: BigInt.from(900),
      currency: FxCurrency.USD,
    );
    final lines = <PromotionEvaluationLineInput>[line];
    final segments = <String>{};
    final firstOrder = <String, PromotionFirstOrderEvidence>{
      'fixture-first-order-policy': PromotionFirstOrderEvidence.unknown,
    };
    const deliveryFeeQuote = DeliveryFeeQuote(
      deliveryFeeVersionId: 6,
      fxRateVersionId: 7,
      currency: FxCurrency.USD,
      items: [],
      totalMinor: 350,
    );
    final input = PromotionEvaluationInput(
      atUtc: DateTime.utc(2026, 12, 23, 12),
      lines: lines,
      regionKey: 'fixture-zone-north',
      customerSegmentKeys: segments,
      firstOrderEvidenceByKey: firstOrder,
      deliveryFeeQuote: deliveryFeeQuote,
      fxVersions: const [],
      reportCurrency: null,
    );
    lines.clear();
    segments.add('fixture-late-segment');
    firstOrder.clear();

    expect(input.lines, [line]);
    expect(input.customerSegmentKeys, isEmpty);
    expect(
      input.firstOrderEvidenceByKey['fixture-first-order-policy'],
      PromotionFirstOrderEvidence.unknown,
    );
    expect(input.deliveryFeeQuote, deliveryFeeQuote);
  });

  test('applied and aggregate results serialize exact amounts and separate funding', () {
    final max = BigInt.parse('9223372036854775807');
    final applied = PromotionAppliedResult(
      promotionDefinitionId: 51,
      promotionVersionId: 52,
      kind: PromotionKind.discount,
      customerDiscountMinor: max,
      currency: FxCurrency.LBP,
      fundingSource: PromotionFundingSource.store,
      fundingStoreId: 41,
      basisLineKeys: const ['fixture-line-a', 'fixture-line-b'],
      basisLines: [
        PromotionEvaluationLineInput(
          lineKey: 'fixture-line-a',
          productId: 201,
          storeId: 41,
          branchId: null,
          quantity: 1,
          unitPriceMinor: BigInt.from(100),
          currency: FxCurrency.LBP,
        ),
        PromotionEvaluationLineInput(
          lineKey: 'fixture-line-b',
          productId: 202,
          storeId: 41,
          branchId: null,
          quantity: 1,
          unitPriceMinor: BigInt.from(200),
          currency: FxCurrency.LBP,
        ),
      ],
      fxRateVersionIds: const [71],
      isDeliveryDiscount: false,
      deliveryFeeVersionId: null,
      deliveryFeeFxRateVersionId: null,
    );
    final result = PromotionEvaluationResult(
      applied: [applied],
      skipped: const [],
      totalCustomerDiscountsByCurrency: {FxCurrency.LBP: max},
      deliveryFeeAfterByCurrency: {FxCurrency.USD: BigInt.zero},
      deliveryFeeVersionId: 6,
      deliveryFeeFxRateVersionId: 7,
      reportCurrency: null,
      reportCustomerDiscountMinor: null,
      reportFxRateVersionIds: const [],
    );

    expect(applied.toJson()['customerDiscountMinor'], '9223372036854775807');
    expect(applied.toJson()['currency'], 'LBP');
    expect(applied.toJson()['fundingSource'], 'store');
    expect(applied.toJson()['fundingStoreId'], 41);
    expect(applied.toJson()['basisLineKeys'], [
      'fixture-line-a',
      'fixture-line-b',
    ]);
    expect(
      (applied.toJson()['basisLines'] as List).first['unitPriceMinor'],
      '100',
    );
    expect(result.toJson()['totalCustomerDiscountsByCurrency'], {
      'LBP': '9223372036854775807',
    });
    expect(result.toJson()['deliveryFeeAfterByCurrency'], {'USD': '0'});
    expect(result.toJson()['deliveryFeeVersionId'], 6);
    expect(result.toJson()['deliveryFeeFxRateVersionId'], 7);
  });
}
