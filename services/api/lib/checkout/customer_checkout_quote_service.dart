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

  Future<Map<String, Object?>> readOptions({
    bool confirmationAvailable = false,
  }) async {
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
      'confirmationAvailable': confirmationAvailable,
    };
  }

  Future<QuoteSnapshot> createQuote({
    required int customerAccountId,
    required int expectedCartVersion,
    required int customerAddressId,
    required FxCurrency reportCurrency,
    required bool optionalCustomerFeeAccepted,
    String? couponCode,
    int? pricingRequestId,
    int? pricingRequestRevision,
  }) async {
    final policyOptions = await _policySettings?.readCustomerOptions();
    final checkout = await _repository.loadOwnedCart(
      customerAccountId: customerAccountId,
      customerAddressId: customerAddressId,
    );
    _requireExpectedVersion(checkout.cart.version, expectedCartVersion);
    final customLineIds =
        checkout.cart.customLines
            .map((line) => line.customLineId)
            .toList(growable: false)
          ..sort();
    if (customLineIds.isEmpty) {
      if (pricingRequestId != null || pricingRequestRevision != null) {
        throw const CustomerCheckoutInputException();
      }
    } else {
      if (pricingRequestId == null ||
          pricingRequestRevision == null ||
          policyOptions == null ||
          policyOptions.customItemPricingPolicy !=
              CheckoutCustomItemPricingPolicy.pending_pricing ||
          !await _repository.hasCurrentPricedCustomRequest(
            customerAccountId: customerAccountId,
            requestId: pricingRequestId,
            revision: pricingRequestRevision,
            cartVersion: checkout.cart.version,
            addressId: checkout.address.addressId,
            reportCurrency: reportCurrency.name,
            customLineIds: customLineIds,
            checkoutSettingsRevision: policyOptions.settingsRevision,
          )) {
        throw const CustomerCheckoutUnknownCustomPriceException();
      }
    }
    if (checkout.cart.lines.isEmpty && checkout.cart.customLines.isEmpty) {
      throw const CustomerCheckoutEmptyCartException();
    }
    final request = QuoteRequest(
      customLineIds: customLineIds,
      pricingRequestId: pricingRequestId,
      pricingRequestRevision: pricingRequestRevision,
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
      checkoutSettingsRevision: policyOptions?.settingsRevision ?? 0,
      pricingRequestId: pricingRequestId,
      pricingRequestRevision: pricingRequestRevision,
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
    final quoteContext = await _repository.findQuoteContext(
      quoteId: quoteId,
      customerAccountId: customerAccountId,
    );
    final policyOptions = await _policySettings?.readCustomerOptions();
    if (quoteContext == null ||
        quoteContext.customerCartVersion != expectedCartVersion ||
        quoteContext.customerAddressId != checkout.address.addressId ||
        (policyOptions != null &&
            policyOptions.settingsRevision !=
                quoteContext.checkoutSettingsRevision)) {
      throw const CustomerCheckoutQuoteContextMismatchException();
    }
    final stored = await _quoteService.getQuote(
      customerAccountId: customerAccountId,
      quoteId: quoteId,
    );
    final customLineIds =
        checkout.cart.customLines
            .map((line) => line.customLineId)
            .toList(growable: false)
          ..sort();
    if (customLineIds.isNotEmpty &&
        (policyOptions == null ||
            policyOptions.customItemPricingPolicy !=
                CheckoutCustomItemPricingPolicy.pending_pricing)) {
      throw const CustomerCheckoutQuoteContextMismatchException();
    }
    if (stored.request.pricingRequestId != quoteContext.pricingRequestId ||
        stored.request.pricingRequestRevision !=
            quoteContext.pricingRequestRevision ||
        (customLineIds.isEmpty && quoteContext.pricingRequestId != null) ||
        (customLineIds.isNotEmpty &&
            (quoteContext.pricingRequestId == null ||
                quoteContext.pricingRequestRevision == null ||
                !await _repository.hasCurrentPricedCustomRequest(
                  customerAccountId: customerAccountId,
                  requestId: quoteContext.pricingRequestId!,
                  revision: quoteContext.pricingRequestRevision!,
                  cartVersion: checkout.cart.version,
                  addressId: checkout.address.addressId,
                  reportCurrency: stored.request.reportCurrency.name,
                  customLineIds: customLineIds,
                  checkoutSettingsRevision:
                      quoteContext.checkoutSettingsRevision,
                )))) {
      throw const CustomerCheckoutQuoteContextMismatchException();
    }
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

  static bool _quoteMatchesCart(
    QuoteRequest request, {
    required int customerAddressId,
    required CustomerCart cart,
  }) {
    final customIds =
        cart.customLines
            .map((line) => line.customLineId)
            .toList(growable: false)
          ..sort();
    if (request.customerAddressId != customerAddressId ||
        request.lines.length != cart.lines.length ||
        request.customLineIds.length != customIds.length ||
        request.customLineIds.toSet().length != customIds.length ||
        !request.customLineIds.toSet().containsAll(customIds) ||
        ((customIds.isEmpty) != (request.pricingRequestId == null)) ||
        ((customIds.isEmpty) != (request.pricingRequestRevision == null))) {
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
