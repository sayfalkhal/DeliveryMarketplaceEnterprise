import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/features/customer_checkout/customer_checkout_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('malformed options list items raise ApiProtocolException', () {
    expect(
      () => CustomerCheckoutOptions.fromJson(
        _options(supportedReportCurrencies: ['USD', 7]),
      ),
      throwsA(isA<ApiProtocolException>()),
    );
  });

  test(
    'disabled groups stay unavailable and configured groups stay explicit',
    () {
      final disabled = CustomerCheckoutOptions.fromJson(_options());
      expect(disabled.settingsRevision, 0);
      expect(disabled.paymentMethods, isEmpty);
      expect(disabled.paymentCurrencies, isEmpty);
      expect(disabled.deliveryTimingModes, isEmpty);
      expect(disabled.confirmationAvailable, isFalse);

      final configured = CustomerCheckoutOptions.fromJson(
        _options(
          paymentMethods: ['cash_on_delivery'],
          paymentCurrencies: ['USD', 'LBP'],
          deliveryTimingModes: ['immediate', 'scheduled'],
          settingsRevision: 7,
          windows: const [
            {'weekday': 1, 'startLocal': '09:00', 'endLocal': '12:00'},
            {'weekday': 5, 'startLocal': '14:00', 'endLocal': '17:30'},
          ],
          minimumLeadMinutes: 45,
          maximumBookingDays: 14,
          customItemPricingPolicy: 'pending_pricing',
        ),
      );
      expect(configured.paymentMethods, ['cash_on_delivery']);
      expect(configured.paymentCurrencies, ['USD', 'LBP']);
      expect(configured.deliveryTimingModes, ['immediate', 'scheduled']);
      expect(configured.windows, hasLength(2));
      expect(configured.timezone, 'Asia/Beirut');
      expect(configured.minimumLeadMinutes, 45);
      expect(configured.maximumBookingDays, 14);
      expect(configured.customItemPricingPolicy, 'pending_pricing');
      expect(configured.confirmationAvailable, isFalse);
    },
  );

  test(
    'malformed temporal, payment, revision and policy values fail closed',
    () {
      final invalidValues = [
        _options(settingsRevision: -1),
        _options(paymentMethods: ['card']),
        _options(paymentCurrencies: ['EUR']),
        _options(
          deliveryTimingModes: ['scheduled'],
          windows: const [
            {'weekday': 8, 'startLocal': '09:00', 'endLocal': '12:00'},
          ],
        ),
        _options(
          deliveryTimingModes: ['scheduled'],
          windows: const [
            {'weekday': 1, 'startLocal': '09:00', 'endLocal': '24:00'},
          ],
        ),
        _options(
          deliveryTimingModes: ['scheduled'],
          windows: const [
            {'weekday': 1, 'startLocal': '09:00', 'endLocal': '12:00'},
            {'weekday': 1, 'startLocal': '11:00', 'endLocal': '14:00'},
          ],
          minimumLeadMinutes: 15,
          maximumBookingDays: 10,
        ),
        _options(customItemPricingPolicy: 'unapproved'),
      ];
      for (final value in invalidValues) {
        expect(
          () => CustomerCheckoutOptions.fromJson(value),
          throwsA(isA<ApiProtocolException>()),
        );
      }
    },
  );

  test(
    'trusted quote parses coupon discount and rejects malformed coupons',
    () {
      final quote = CustomerCheckoutQuote.fromJson({
        'quoteId': 501,
        'createdAtUtc': '2026-12-29T05:00:00Z',
        'quote': {
          'currency': 'USD',
          'itemLines': const [],
          'itemSubtotalMinor': '1500',
          'deliveryFeeMinor': '500',
          'discountMinor': '300',
          'totalMinor': '1700',
          'coupon': {
            'code': 'FIXTURE10',
            'couponId': 77,
            'promotionVersionId': 78,
            'customerDiscountMinor': '300',
            'currency': 'USD',
          },
        },
      });

      expect(quote.coupon?.code, 'FIXTURE10');
      expect(quote.coupon?.couponId, 77);
      expect(quote.coupon?.promotionVersionId, 78);
      expect(quote.coupon?.customerDiscountMinor, BigInt.from(300));
      expect(quote.coupon?.currency, 'USD');
      expect(
        () => CustomerCheckoutQuote.fromJson({
          'quoteId': 501,
          'createdAtUtc': '2026-12-29T05:00:00Z',
          'quote': {
            'currency': 'USD',
            'itemLines': const [],
            'itemSubtotalMinor': '1500',
            'deliveryFeeMinor': '500',
            'discountMinor': '300',
            'totalMinor': '1700',
            'coupon': {
              'code': 'FIXTURE10',
              'couponId': 77,
              'promotionVersionId': 78,
              'customerDiscountMinor': '300',
              'currency': 'LBP',
            },
          },
        }),
        throwsA(isA<ApiProtocolException>()),
      );
    },
  );
}

Map<String, Object?> _options({
  Object supportedReportCurrencies = const ['USD', 'LBP'],
  List<String> paymentMethods = const [],
  List<String> paymentCurrencies = const [],
  List<String> deliveryTimingModes = const [],
  bool confirmationAvailable = false,
  int settingsRevision = 0,
  String timezone = 'Asia/Beirut',
  List<Map<String, Object?>> windows = const [],
  int? minimumLeadMinutes,
  int? maximumBookingDays,
  String customItemPricingPolicy = 'block_confirmation',
}) => {
  'supportedReportCurrencies': supportedReportCurrencies,
  'paymentMethods': paymentMethods,
  'paymentCurrencies': paymentCurrencies,
  'deliveryTimingModes': deliveryTimingModes,
  'confirmationAvailable': confirmationAvailable,
  'settingsRevision': settingsRevision,
  'deliverySchedule': {
    'timezone': timezone,
    'windows': windows,
    'minimumLeadMinutes': minimumLeadMinutes,
    'maximumBookingDays': maximumBookingDays,
  },
  'customItemPricingPolicy': customItemPricingPolicy,
};
