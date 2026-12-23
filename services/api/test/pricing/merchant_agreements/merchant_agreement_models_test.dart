import 'package:delivery_marketplace_api/pricing/merchant_agreements/merchant_agreement_models.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:test/test.dart';

void main() {
  group('MerchantAgreementVersion JSON', () {
    test('preserves exact percentage terms and branch scope', () {
      final version = MerchantAgreementVersion(
        agreementVersionId: 31,
        storeId: 41,
        branchId: 42,
        scope: MerchantAgreementScope.branch,
        kind: MerchantAgreementKind.percentageOfInvoice,
        amountNumerator: BigInt.one,
        amountDenominator: BigInt.from(8),
        currency: FxCurrency.USD,
        roundingMode: FxRoundingMode.halfEven,
        fxRateVersionId: 73,
        priority: 2,
        selectionPolicy: MerchantAgreementSelectionPolicy.lowestPriorityWins,
        invoiceBasisKey: 'fixture.invoice.basis.v1',
        effectiveFromUtc: DateTime.utc(2030, 1, 1),
        includeEffectiveFrom: true,
        effectiveUntilUtc: DateTime.utc(2030, 2, 1),
        includeEffectiveUntil: false,
        state: MerchantAgreementState.approved,
        approvalId: 81,
        createdByAccountId: 9,
        createdAtUtc: DateTime.utc(2029, 12, 1),
      );

      final json = version.toJson();

      expect(json['agreementVersionId'], 31);
      expect(json['storeId'], 41);
      expect(json['branchId'], 42);
      expect(json['scope'], 'branch');
      expect(json['kind'], 'percentageOfInvoice');
      expect(json['amountNumerator'], '1');
      expect(json['amountDenominator'], '8');
      expect(json['currency'], 'USD');
      expect(json['roundingMode'], 'halfEven');
      expect(json['fxRateVersionId'], 73);
      expect(json['priority'], 2);
      expect(json['selectionPolicy'], 'lowestPriorityWins');
      expect(json['invoiceBasisKey'], 'fixture.invoice.basis.v1');
      expect(json['includeEffectiveFrom'], isTrue);
      expect(json['includeEffectiveUntil'], isFalse);
      expect(json['state'], 'approved');
      expect(json['approvalId'], 81);
      expect(json.containsKey('merchantAccountId'), isFalse);
      expect(json.containsKey('accountId'), isFalse);
      expect(
        json.keys.any((key) => key.toLowerCase().contains('ledger')),
        isFalse,
      );
    });

    test('preserves fixed-per-order amount without an invoice basis', () {
      final version = MerchantAgreementVersion(
        agreementVersionId: 32,
        storeId: 41,
        branchId: null,
        scope: MerchantAgreementScope.store,
        kind: MerchantAgreementKind.fixedPerOrder,
        amountNumerator: BigInt.parse('9223372036854775807'),
        amountDenominator: BigInt.one,
        currency: FxCurrency.LBP,
        roundingMode: FxRoundingMode.towardZero,
        fxRateVersionId: null,
        priority: null,
        selectionPolicy: MerchantAgreementSelectionPolicy.highestPriorityWins,
        invoiceBasisKey: null,
        effectiveFromUtc: DateTime.utc(2030, 1, 1),
        includeEffectiveFrom: false,
        effectiveUntilUtc: null,
        includeEffectiveUntil: null,
        state: MerchantAgreementState.draft,
        approvalId: null,
        createdByAccountId: 9,
        createdAtUtc: DateTime.utc(2029, 12, 1),
      );

      final json = version.toJson();

      expect(json['amountNumerator'], '9223372036854775807');
      expect(json['amountDenominator'], '1');
      expect(json['currency'], 'LBP');
      expect(json['fxRateVersionId'], isNull);
      expect(json['invoiceBasisKey'], isNull);
      expect(json['effectiveUntilUtc'], isNull);
      expect(json['includeEffectiveUntil'], isNull);
      expect(json['includeEffectiveFrom'], isFalse);
    });
  });

  group('MerchantSubscriptionVersion JSON', () {
    test(
      'represents inactive subscription without inventing a fee or cadence',
      () {
        final version = MerchantSubscriptionVersion(
          subscriptionVersionId: 51,
          storeId: 41,
          feeMinor: null,
          feeCurrency: null,
          status: MerchantSubscriptionStatus.inactive,
          effectiveFromUtc: DateTime.utc(2030, 1, 1),
          includeEffectiveFrom: true,
          effectiveUntilUtc: null,
          includeEffectiveUntil: null,
          state: MerchantAgreementState.approved,
          approvalId: 91,
          createdByAccountId: 9,
          createdAtUtc: DateTime.utc(2029, 12, 1),
        );

        final json = version.toJson();

        expect(json['storeId'], 41);
        expect(json['feeMinor'], isNull);
        expect(json['feeCurrency'], isNull);
        expect(json['status'], 'inactive');
        expect(json['state'], 'approved');
        expect(
          json.keys.any((key) => key.toLowerCase().contains('cadence')),
          isFalse,
        );
        expect(
          json.keys.any((key) => key.toLowerCase().contains('billing')),
          isFalse,
        );
        expect(
          json.keys.any((key) => key.toLowerCase().contains('ledger')),
          isFalse,
        );
      },
    );

    test('preserves exact active fee and currency', () {
      final version = MerchantSubscriptionVersion(
        subscriptionVersionId: 52,
        storeId: 41,
        feeMinor: BigInt.parse('9223372036854775807'),
        feeCurrency: FxCurrency.USD,
        status: MerchantSubscriptionStatus.active,
        effectiveFromUtc: DateTime.utc(2030, 1, 1),
        includeEffectiveFrom: true,
        effectiveUntilUtc: DateTime.utc(2031, 1, 1),
        includeEffectiveUntil: true,
        state: MerchantAgreementState.pending,
        approvalId: 92,
        createdByAccountId: 9,
        createdAtUtc: DateTime.utc(2029, 12, 1),
      );

      final json = version.toJson();

      expect(json['feeMinor'], '9223372036854775807');
      expect(json['feeCurrency'], 'USD');
      expect(json['status'], 'active');
      expect(json['state'], 'pending');
      expect(json['approvalId'], 92);
    });
  });

  test(
    'quote output names selected agreement without creating ledger data',
    () {
      final quote = MerchantAgreementQuote(
        agreementVersionId: 31,
        storeId: 41,
        branchId: 42,
        scope: MerchantAgreementScope.branch,
        kind: MerchantAgreementKind.percentageOfInvoice,
        invoiceBasisKey: 'fixture.invoice.basis.v1',
        invoiceMinor: BigInt.parse('9223372036854775807'),
        invoiceCurrency: FxCurrency.USD,
        resultMinor: BigInt.parse('1152921504606846975'),
        agreementCurrency: FxCurrency.LBP,
        fxRateVersionId: null,
        appliedFxRateVersionId: null,
        occurredAtUtc: DateTime.utc(2030, 1, 2),
      );

      final json = quote.toJson();

      expect(json['agreementVersionId'], 31);
      expect(json['storeId'], 41);
      expect(json['branchId'], 42);
      expect(json['scope'], 'branch');
      expect(json['invoiceMinor'], '9223372036854775807');
      expect(json['invoiceCurrency'], 'USD');
      expect(json['resultMinor'], '1152921504606846975');
      expect(json['agreementCurrency'], 'LBP');
      expect(json['appliedFxRateVersionId'], isNull);
      expect(
        json.keys.any((key) => key.toLowerCase().contains('ledger')),
        isFalse,
      );
      expect(
        json.keys.any((key) => key.toLowerCase().contains('orderid')),
        isFalse,
      );
    },
  );
}
