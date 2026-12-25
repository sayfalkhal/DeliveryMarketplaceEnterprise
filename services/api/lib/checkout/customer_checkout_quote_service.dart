import 'package:delivery_marketplace_api/cart/customer_cart.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_models.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_service.dart';

import 'customer_checkout_repository.dart';
import 'checkout_policy_settings.dart';

final class CustomerCheckoutQuoteService {
  CustomerCheckoutQuoteService({
    required CustomerCheckoutRepository repository,
    required QuoteService quoteService,
    CheckoutPolicySettingsReader? policySettings,
  }) : _repository = repository,
       _quoteService = quoteService,
       _policySettings = policySettings;

  final CustomerCheckoutRepository _repository;
  final QuoteService _quoteService;
  final CheckoutPolicySettingsReader? _policySettings;

  Future<Map<String, Object?>> readOptions() async {
    final policyOptions = await _policySettings?.readCustomerOptions();
    return {
      'supportedReportCurrencies': ['USD', 'LBP'],
      ...?policyOptions?.toJson(),
      if (policyOptions == null) ...{
        'settingsRevision': 0,
        'paymentMethods': <String>[],
        'paymentCurrencies': <String>[],
        'deliveryTimingModes': <String>[],
        'deliverySchedule': const {
          'timezone': 'Asia/Beirut',
          'windows': <Object?>[],
        },
        'customItemPricingPolicy': 'block_confirmation',
        'confirmationAvailable': false,
      },
    };
  }

  Future<QuoteSnapshot> createQuote({
    required int customerAccountId,
    required int expectedCartVersion,
    required int customerAddressId,
    required FxCurrency reportCurrency,
    required bool optionalCustomerFeeAccepted,
    String? couponCode,
  }) async {
    final checkout = await _repository.loadOwnedCart(
      customerAccountId: customerAccountId,
      customerAddressId: customerAddressId,
    );
    _requireExpectedVersion(checkout.cart.version, expectedCartVersion);
    _rejectUnknownCustomPrices(checkout.cart);
    if (checkout.cart.lines.isEmpty) {
      throw const CustomerCheckoutEmptyCartException();
    }
    final request = QuoteRequest(
      customerAddressId: checkout.address.addressId,
      lines: [
        for (final line in checkout.cart.lines)
          QuoteLineRequest(
            storeId: line.storeId,
            branchId: line.branchId,
            productId: line.productId,
            quantity: line.quantity,
          ),
      ],
      reportCurrency: reportCurrency,
      optionalCustomerFeeAccepted: optionalCustomerFeeAccepted,
      couponCode: couponCode,
    );
    final quote = await _quoteService.createQuote(
      customerAccountId: customerAccountId,
      request: request,
    );
    await _repository.recordQuoteContext(
      quoteId: quote.quoteId,
      customerAccountId: customerAccountId,
      customerCartVersion: checkout.cart.version,
      customerAddressId: checkout.address.addressId,
    );
    return quote;
  }

  Future<QuoteValidationResult> validateQuote({
    required int customerAccountId,
    required int quoteId,
    required int expectedCartVersion,
    required int customerAddressId,
  }) async {
    final checkout = await _repository.loadOwnedCart(
      customerAccountId: customerAccountId,
      customerAddressId: customerAddressId,
    );
    _requireExpectedVersion(checkout.cart.version, expectedCartVersion);
    _rejectUnknownCustomPrices(checkout.cart);
    final quoteContext = await _repository.findQuoteContext(
      quoteId: quoteId,
      customerAccountId: customerAccountId,
    );
    if (quoteContext == null ||
        quoteContext.customerCartVersion != expectedCartVersion ||
        quoteContext.customerAddressId != checkout.address.addressId) {
      throw const CustomerCheckoutQuoteContextMismatchException();
    }
    final stored = await _quoteService.getQuote(
      customerAccountId: customerAccountId,
      quoteId: quoteId,
    );
    if (!_quoteMatchesCart(
      stored.request,
      customerAddressId: checkout.address.addressId,
      cart: checkout.cart,
    )) {
      throw const CustomerCheckoutQuoteMismatchException();
    }
    return _quoteService.validateQuote(
      customerAccountId: customerAccountId,
      quoteId: quoteId,
    );
  }

  static void _requireExpectedVersion(int actualVersion, int expectedVersion) {
    if (expectedVersion < 0) throw const CustomerCheckoutInputException();
    if (actualVersion != expectedVersion) {
      throw const CustomerCartConflictException();
    }
  }

  static void _rejectUnknownCustomPrices(CustomerCart cart) {
    if (cart.customLines.isNotEmpty) {
      throw const CustomerCheckoutUnknownCustomPriceException();
    }
  }

  static bool _quoteMatchesCart(
    QuoteRequest request, {
    required int customerAddressId,
    required CustomerCart cart,
  }) {
    if (request.customerAddressId != customerAddressId ||
        request.lines.length != cart.lines.length) {
      return false;
    }
    final expected = {
      for (final line in cart.lines)
        (line.storeId, line.branchId, line.productId): line.quantity,
    };
    final supplied = {
      for (final line in request.lines)
        (line.storeId, line.branchId, line.productId): line.quantity,
    };
    if (expected.length != supplied.length) return false;
    return expected.entries.every(
      (entry) => supplied[entry.key] == entry.value,
    );
  }
}

final class CustomerCheckoutUnknownCustomPriceException implements Exception {
  const CustomerCheckoutUnknownCustomPriceException();
}

final class CustomerCheckoutEmptyCartException implements Exception {
  const CustomerCheckoutEmptyCartException();
}

final class CustomerCheckoutQuoteMismatchException implements Exception {
  const CustomerCheckoutQuoteMismatchException();
}

final class CustomerCheckoutQuoteContextMismatchException implements Exception {
  const CustomerCheckoutQuoteContextMismatchException();
}
