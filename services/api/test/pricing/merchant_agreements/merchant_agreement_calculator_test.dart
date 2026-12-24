import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:delivery_marketplace_api/pricing/merchant_agreements/merchant_agreement_calculator.dart';
import 'package:delivery_marketplace_api/pricing/merchant_agreements/merchant_agreement_models.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:test/test.dart';

void main() {
  group('MerchantAgreementCalculator', () {
    test('converts invoice to agreement currency before exact percentage', () {
      final agreement = _version(
        id: 31,
        scope: MerchantAgreementScope.branch,
        branchId: 42,
        kind: MerchantAgreementKind.percentageOfInvoice,
        numerator: 1,
        denominator: 10,
        currency: FxCurrency.LBP,
        fxRateVersionId: 73,
        invoiceBasisKey: 'fixture.invoice.reference.v1',
      );

      final quote = _calculate(
        [agreement],
        input: _input(
          invoiceMinor: BigInt.from(1001),
          invoiceCurrency: FxCurrency.USD,
          invoiceBasisKey: 'fixture.invoice.reference.v1',
        ),
        fxVersion: _fxVersion(
          id: 73,
          source: FxCurrency.USD,
          target: FxCurrency.LBP,
          numerator: 15000,
          denominator: 1,
        ),
      );

      expect(quote.agreementVersionId, 31);
      expect(quote.storeId, 41);
      expect(quote.branchId, 42);
      expect(quote.scope, MerchantAgreementScope.branch);
      expect(quote.kind, MerchantAgreementKind.percentageOfInvoice);
      expect(quote.invoiceBasisKey, 'fixture.invoice.reference.v1');
      expect(quote.invoiceMinor, BigInt.from(1001));
      expect(quote.resultMinor, BigInt.from(15015));
      expect(quote.agreementCurrency, FxCurrency.LBP);
      expect(quote.fxRateVersionId, 73);
      expect(quote.appliedFxRateVersionId, 73);
    });

    test('computes same-currency percentage exactly without FX', () {
      final quote = _calculate(
        [
          _version(
            id: 32,
            scope: MerchantAgreementScope.store,
            branchId: null,
            kind: MerchantAgreementKind.percentageOfInvoice,
            numerator: 1,
            denominator: 3,
            currency: FxCurrency.USD,
            fxRateVersionId: null,
            invoiceBasisKey: 'fixture.invoice.net.v2',
          ),
        ],
        input: _input(
          branchId: null,
          invoiceMinor: BigInt.from(1001),
          invoiceCurrency: FxCurrency.USD,
          invoiceBasisKey: 'fixture.invoice.net.v2',
        ),
        fxVersion: null,
      );

      expect(quote.resultMinor, BigInt.from(334));
      expect(quote.agreementCurrency, FxCurrency.USD);
      expect(quote.fxRateVersionId, isNull);
      expect(quote.appliedFxRateVersionId, isNull);
    });

    test('keeps configured FX identity without applying conversion when currencies match', () {
      final quote = _calculate(
        [
          _version(
            id: 36,
            scope: MerchantAgreementScope.store,
            branchId: null,
            kind: MerchantAgreementKind.percentageOfInvoice,
            numerator: 1,
            denominator: 4,
            currency: FxCurrency.USD,
            fxRateVersionId: 73,
            invoiceBasisKey: 'fixture.invoice.reference.v1',
          ),
        ],
        input: _input(
          branchId: null,
          invoiceMinor: BigInt.from(200),
          invoiceCurrency: FxCurrency.USD,
        ),
        fxVersion: _fxVersion(
          id: 73,
          source: FxCurrency.LBP,
          target: FxCurrency.USD,
          numerator: 1,
          denominator: 15000,
        ),
      );

      expect(quote.resultMinor, BigInt.from(50));
      expect(quote.fxRateVersionId, 73);
      expect(quote.appliedFxRateVersionId, isNull);
    });

    test('applies explicit fee rounding at positive half ties', () {
      final halfUp = _calculate(
        [
          _version(
            id: 34,
            scope: MerchantAgreementScope.store,
            branchId: null,
            kind: MerchantAgreementKind.percentageOfInvoice,
            numerator: 1,
            denominator: 2,
            currency: FxCurrency.LBP,
            fxRateVersionId: null,
            invoiceBasisKey: 'fixture.invoice.reference.v1',
            roundingMode: FxRoundingMode.halfUp,
          ),
        ],
        input: _input(
          branchId: null,
          invoiceMinor: BigInt.from(5),
          invoiceCurrency: FxCurrency.LBP,
          invoiceBasisKey: 'fixture.invoice.reference.v1',
        ),
      );
      final halfEven = _calculate(
        [
          _version(
            id: 35,
            scope: MerchantAgreementScope.store,
            branchId: null,
            kind: MerchantAgreementKind.percentageOfInvoice,
            numerator: 1,
            denominator: 2,
            currency: FxCurrency.LBP,
            fxRateVersionId: null,
            invoiceBasisKey: 'fixture.invoice.reference.v1',
            roundingMode: FxRoundingMode.halfEven,
          ),
        ],
        input: _input(
          branchId: null,
          invoiceMinor: BigInt.from(5),
          invoiceCurrency: FxCurrency.LBP,
          invoiceBasisKey: 'fixture.invoice.reference.v1',
        ),
      );

      expect(halfUp.resultMinor, BigInt.from(3));
      expect(halfEven.resultMinor, BigInt.from(2));
    });

    test(
      'fixed-per-order stays in agreement currency without invoice basis or FX',
      () {
        final quote = _calculate(
          [
            _version(
              id: 33,
              scope: MerchantAgreementScope.store,
              branchId: null,
              kind: MerchantAgreementKind.fixedPerOrder,
              numerator: 12345,
              denominator: 1,
              currency: FxCurrency.LBP,
              fxRateVersionId: null,
              invoiceBasisKey: null,
            ),
          ],
          input: _input(
            branchId: null,
            invoiceMinor: BigInt.from(777),
            invoiceCurrency: FxCurrency.USD,
            invoiceBasisKey: null,
          ),
          fxVersion: null,
        );

        expect(quote.kind, MerchantAgreementKind.fixedPerOrder);
        expect(quote.resultMinor, BigInt.from(12345));
        expect(quote.agreementCurrency, FxCurrency.LBP);
        expect(quote.fxRateVersionId, isNull);
        expect(quote.appliedFxRateVersionId, isNull);

        expect(
          () => _calculate(
            [
              _version(
                id: 37,
                scope: MerchantAgreementScope.store,
                branchId: null,
                kind: MerchantAgreementKind.fixedPerOrder,
                numerator: 12345,
                denominator: 1,
                currency: FxCurrency.LBP,
                fxRateVersionId: 73,
                invoiceBasisKey: null,
              ),
            ],
            input: _input(
              branchId: null,
              invoiceCurrency: FxCurrency.USD,
              invoiceBasisKey: null,
            ),
            fxVersion: _fxVersion(
              id: 73,
              source: FxCurrency.USD,
              target: FxCurrency.LBP,
              numerator: 15000,
              denominator: 1,
            ),
          ),
          throwsA(_calculationError(MerchantAgreementError.invalidPolicy)),
        );
      },
    );

    test('selects explicit lowest and highest priority policies across store and branch', () {
      final storeLowPriority = _version(
        id: 40,
        scope: MerchantAgreementScope.store,
        branchId: null,
        kind: MerchantAgreementKind.fixedPerOrder,
        numerator: 10,
        denominator: 1,
        currency: FxCurrency.LBP,
        fxRateVersionId: null,
        invoiceBasisKey: null,
        priority: 2,
        selectionPolicy: MerchantAgreementSelectionPolicy.lowestPriorityWins,
      );
      final branchHighPriority = _version(
        id: 41,
        scope: MerchantAgreementScope.branch,
        branchId: 42,
        kind: MerchantAgreementKind.fixedPerOrder,
        numerator: 20,
        denominator: 1,
        currency: FxCurrency.LBP,
        fxRateVersionId: null,
        invoiceBasisKey: null,
        priority: 1,
        selectionPolicy: MerchantAgreementSelectionPolicy.lowestPriorityWins,
      );
      final lowest = _calculate([
        storeLowPriority,
        branchHighPriority,
      ], input: _input(invoiceCurrency: FxCurrency.LBP, invoiceBasisKey: null));
      expect(lowest.agreementVersionId, 41);
      expect(lowest.scope, MerchantAgreementScope.branch);
      expect(lowest.resultMinor, BigInt.from(20));

      final highest = _calculate([
        _version(
          id: 42,
          scope: MerchantAgreementScope.store,
          branchId: null,
          kind: MerchantAgreementKind.fixedPerOrder,
          numerator: 30,
          denominator: 1,
          currency: FxCurrency.LBP,
          fxRateVersionId: null,
          invoiceBasisKey: null,
          priority: 2,
          selectionPolicy: MerchantAgreementSelectionPolicy.highestPriorityWins,
        ),
        _version(
          id: 43,
          scope: MerchantAgreementScope.branch,
          branchId: 42,
          kind: MerchantAgreementKind.fixedPerOrder,
          numerator: 40,
          denominator: 1,
          currency: FxCurrency.LBP,
          fxRateVersionId: null,
          invoiceBasisKey: null,
          priority: 1,
          selectionPolicy: MerchantAgreementSelectionPolicy.highestPriorityWins,
        ),
      ], input: _input(invoiceCurrency: FxCurrency.LBP, invoiceBasisKey: null));
      expect(highest.agreementVersionId, 42);
      expect(highest.scope, MerchantAgreementScope.store);
      expect(highest.resultMinor, BigInt.from(30));
    });

    test('applies explicit interval start and end inclusivity', () {
      final start = DateTime.utc(2030, 1, 1);
      final end = DateTime.utc(2030, 2, 1);
      final inclusive = _version(
        id: 50,
        scope: MerchantAgreementScope.store,
        branchId: null,
        kind: MerchantAgreementKind.fixedPerOrder,
        numerator: 5,
        denominator: 1,
        currency: FxCurrency.LBP,
        fxRateVersionId: null,
        invoiceBasisKey: null,
        effectiveFromUtc: start,
        includeEffectiveFrom: true,
        effectiveUntilUtc: end,
        includeEffectiveUntil: true,
      );
      expect(
        _calculate(
          [inclusive],
          input: _input(
            branchId: null,
            invoiceCurrency: FxCurrency.LBP,
            invoiceBasisKey: null,
            occurredAtUtc: start,
          ),
        ).resultMinor,
        BigInt.from(5),
      );
      expect(
        _calculate(
          [inclusive],
          input: _input(
            branchId: null,
            invoiceCurrency: FxCurrency.LBP,
            invoiceBasisKey: null,
            occurredAtUtc: end,
          ),
        ).resultMinor,
        BigInt.from(5),
      );

      final exclusive = _version(
        id: 51,
        scope: MerchantAgreementScope.store,
        branchId: null,
        kind: MerchantAgreementKind.fixedPerOrder,
        numerator: 5,
        denominator: 1,
        currency: FxCurrency.LBP,
        fxRateVersionId: null,
        invoiceBasisKey: null,
        effectiveFromUtc: start,
        includeEffectiveFrom: false,
        effectiveUntilUtc: end,
        includeEffectiveUntil: false,
      );
      for (final instant in [start, end]) {
        expect(
          () => _calculate(
            [exclusive],
            input: _input(
              branchId: null,
              invoiceCurrency: FxCurrency.LBP,
              invoiceBasisKey: null,
              occurredAtUtc: instant,
            ),
          ),
          throwsA(
            _calculationError(MerchantAgreementError.configurationMissing),
          ),
        );
      }
    });

    test('reports no configuration and invoice basis mismatch explicitly', () {
      final agreement = _version(
        id: 60,
        scope: MerchantAgreementScope.store,
        branchId: null,
        kind: MerchantAgreementKind.percentageOfInvoice,
        numerator: 1,
        denominator: 5,
        currency: FxCurrency.USD,
        fxRateVersionId: null,
        invoiceBasisKey: 'invoice.net.v3',
      );
      expect(
        () => _calculate([], input: _input(branchId: null)),
        throwsA(_calculationError(MerchantAgreementError.configurationMissing)),
      );
      expect(
        () => _calculate(
          [agreement],
          input: _input(
            branchId: null,
            invoiceCurrency: FxCurrency.USD,
            invoiceBasisKey: 'invoice.gross.v3',
          ),
        ),
        throwsA(_calculationError(MerchantAgreementError.basisMismatch)),
      );
    });

    test(
      'rejects ambiguous priorities, policy mismatch, and invalid FX links',
      () {
        final lowest = _version(
          id: 70,
          scope: MerchantAgreementScope.store,
          branchId: null,
          kind: MerchantAgreementKind.fixedPerOrder,
          numerator: 1,
          denominator: 1,
          currency: FxCurrency.LBP,
          fxRateVersionId: null,
          invoiceBasisKey: null,
          priority: 1,
        );
        final duplicatePriority = _version(
          id: 71,
          scope: MerchantAgreementScope.branch,
          branchId: 42,
          kind: MerchantAgreementKind.fixedPerOrder,
          numerator: 2,
          denominator: 1,
          currency: FxCurrency.LBP,
          fxRateVersionId: null,
          invoiceBasisKey: null,
          priority: 1,
        );
        expect(
          () => _calculate([lowest, duplicatePriority], input: _input()),
          throwsA(_calculationError(MerchantAgreementError.conflict)),
        );
        expect(
          () => _calculate([
            lowest,
            _version(
              id: 72,
              scope: MerchantAgreementScope.branch,
              branchId: 42,
              kind: MerchantAgreementKind.fixedPerOrder,
              numerator: 2,
              denominator: 1,
              currency: FxCurrency.LBP,
              fxRateVersionId: null,
              invoiceBasisKey: null,
              priority: 2,
              selectionPolicy:
                  MerchantAgreementSelectionPolicy.highestPriorityWins,
            ),
          ], input: _input()),
          throwsA(_calculationError(MerchantAgreementError.conflict)),
        );

        final percentage = _version(
          id: 73,
          scope: MerchantAgreementScope.store,
          branchId: null,
          kind: MerchantAgreementKind.percentageOfInvoice,
          numerator: 1,
          denominator: 2,
          currency: FxCurrency.LBP,
          fxRateVersionId: 74,
          invoiceBasisKey: 'invoice.net.v1',
        );
        expect(
          () => _calculate(
            [percentage],
            input: _input(
              branchId: null,
              invoiceCurrency: FxCurrency.USD,
              invoiceBasisKey: 'invoice.net.v1',
            ),
            fxVersion: null,
          ),
          throwsA(_calculationError(MerchantAgreementError.invalidFxVersion)),
        );
        expect(
          () => _calculate(
            [percentage],
            input: _input(
              branchId: null,
              invoiceCurrency: FxCurrency.USD,
              invoiceBasisKey: 'invoice.net.v1',
            ),
            fxVersion: _fxVersion(
              id: 74,
              source: FxCurrency.LBP,
              target: FxCurrency.USD,
              numerator: 1,
              denominator: 15000,
            ),
          ),
          throwsA(_calculationError(MerchantAgreementError.invalidFxVersion)),
        );
      },
    );
  });
}

Matcher _calculationError(MerchantAgreementError code) =>
    isA<MerchantAgreementCalculationException>().having(
      (error) => error.code,
      'code',
      code,
    );

MerchantAgreementQuote _calculate(
  List<MerchantAgreementVersion> candidates, {
  required MerchantAgreementQuoteInput input,
  FxRateVersion? fxVersion,
}) => MerchantAgreementCalculator.calculate(
  candidates: candidates,
  input: input,
  fxVersion: fxVersion,
);

MerchantAgreementQuoteInput _input({
  int storeId = 41,
  int? branchId = 42,
  DateTime? occurredAtUtc,
  BigInt? invoiceMinor,
  FxCurrency invoiceCurrency = FxCurrency.USD,
  String? invoiceBasisKey = 'fixture.invoice.reference.v1',
}) => MerchantAgreementQuoteInput(
  storeId: storeId,
  branchId: branchId,
  occurredAtUtc: occurredAtUtc ?? DateTime.utc(2030, 1, 15),
  invoiceMinor: invoiceMinor ?? BigInt.from(1000),
  invoiceCurrency: invoiceCurrency,
  invoiceBasisKey: invoiceBasisKey,
);

MerchantAgreementVersion _version({
  required int id,
  required MerchantAgreementScope scope,
  required int? branchId,
  required MerchantAgreementKind kind,
  required int numerator,
  required int denominator,
  required FxCurrency currency,
  required int? fxRateVersionId,
  required String? invoiceBasisKey,
  int? priority,
  MerchantAgreementSelectionPolicy selectionPolicy =
      MerchantAgreementSelectionPolicy.lowestPriorityWins,
  DateTime? effectiveFromUtc,
  bool includeEffectiveFrom = true,
  DateTime? effectiveUntilUtc,
  bool? includeEffectiveUntil,
  MerchantAgreementState state = MerchantAgreementState.approved,
  FxRoundingMode roundingMode = FxRoundingMode.halfUp,
}) => MerchantAgreementVersion(
  agreementVersionId: id,
  storeId: 41,
  branchId: branchId,
  scope: scope,
  kind: kind,
  amountNumerator: BigInt.from(numerator),
  amountDenominator: BigInt.from(denominator),
  currency: currency,
  roundingMode: roundingMode,
  fxRateVersionId: fxRateVersionId,
  priority: priority,
  selectionPolicy: selectionPolicy,
  invoiceBasisKey: invoiceBasisKey,
  effectiveFromUtc: effectiveFromUtc ?? DateTime.utc(2030, 1, 1),
  includeEffectiveFrom: includeEffectiveFrom,
  effectiveUntilUtc: effectiveUntilUtc,
  includeEffectiveUntil: includeEffectiveUntil,
  state: state,
  approvalId: 100 + id,
  createdByAccountId: 9,
  createdAtUtc: DateTime.utc(2029, 12, 1),
);

FxRateVersion _fxVersion({
  int id = 73,
  required FxCurrency source,
  required FxCurrency target,
  required int numerator,
  required int denominator,
  String state = 'approved',
  DateTime? effectiveFrom,
}) => FxRateVersion(
  fxRateVersionId: id,
  policy: FxMoneyPolicy(
    sourceCurrency: source,
    targetCurrency: target,
    rateNumerator: BigInt.from(numerator),
    rateDenominator: BigInt.from(denominator),
    marginNumerator: BigInt.zero,
    marginDenominator: BigInt.one,
    roundingMode: FxRoundingMode.halfUp,
  ),
  effectiveFrom: effectiveFrom ?? DateTime.utc(2029, 12, 1),
  state: state,
  approvalId: 8,
  createdByAccountId: 9,
  createdAt: DateTime.utc(2029, 11, 1),
);
