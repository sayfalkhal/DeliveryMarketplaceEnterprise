import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/features/customer_checkout/customer_checkout_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('malformed options list items raise ApiProtocolException', () {
    expect(
      () => CustomerCheckoutOptions.fromJson({
        'supportedReportCurrencies': ['USD', 7],
        'paymentMethods': [],
        'deliveryTimingModes': [],
        'confirmationAvailable': false,
      }),
      throwsA(isA<ApiProtocolException>()),
    );
  });
}
