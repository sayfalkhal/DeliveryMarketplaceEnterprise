import 'package:delivery_marketplace_api/cart/customer_cart.dart';
import 'package:delivery_marketplace_api/cart/customer_cart_repository.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address_repository.dart';
import 'package:postgres/postgres.dart';

final class CustomerCheckoutCartContext {
  const CustomerCheckoutCartContext({
    required this.cart,
    required this.address,
  });

  final CustomerCart cart;
  final CustomerAddress address;
}

final class CustomerCheckoutQuoteContextRecord {
  const CustomerCheckoutQuoteContextRecord({
    required this.quoteId,
    required this.customerAccountId,
    required this.customerCartVersion,
    required this.customerAddressId,
    required this.checkoutSettingsRevision,
    required this.customerAddressUpdatedAt,
    required this.pricingRequestId,
    required this.pricingRequestRevision,
  });

  final int quoteId;
  final int customerAccountId;
  final int customerCartVersion;
  final int customerAddressId;
  final int checkoutSettingsRevision;
  final DateTime customerAddressUpdatedAt;
  final int? pricingRequestId;
  final int? pricingRequestRevision;
}

/// Composes only server-owned cart and address records for checkout adapters.
final class CustomerCheckoutRepository {
  CustomerCheckoutRepository({
    required Connection connection,
    required CustomerCartRepository cartRepository,
    required CustomerAddressRepository addressRepository,
  }) : _connection = connection,
       _cartRepository = cartRepository,
       _addressRepository = addressRepository;

  final Connection _connection;
  final CustomerCartRepository _cartRepository;
  final CustomerAddressRepository _addressRepository;

  Future<void> recordQuoteContext({
    required int quoteId,
    required int customerAccountId,
    required int customerCartVersion,
    required int customerAddressId,
    required int checkoutSettingsRevision,
    int? pricingRequestId,
    int? pricingRequestRevision,
  }) async {
    if (quoteId <= 0 ||
        customerAccountId <= 0 ||
        customerCartVersion < 0 ||
        customerAddressId <= 0 ||
        checkoutSettingsRevision < 0 ||
        ((pricingRequestId == null) != (pricingRequestRevision == null)) ||
        (pricingRequestId != null && pricingRequestId <= 0) ||
        (pricingRequestRevision != null && pricingRequestRevision < 0)) {
      throw const CustomerCheckoutInputException();
    }
    final inserted = await _connection.execute(
      Sql.named('''
        INSERT INTO customer_checkout_quote_context
          (quote_id, customer_account_id, customer_cart_version,
           customer_address_id, pricing_request_id, pricing_request_revision,
           checkout_settings_revision, customer_address_updated_at)
        SELECT @quoteId, @customerAccountId, @customerCartVersion,
               address.address_id, @pricingRequestId, @pricingRequestRevision,
               @settingsRevision, address.updated_at
        FROM customer_addresses address
        WHERE address.address_id=@customerAddressId
          AND address.customer_account_id=@customerAccountId
        RETURNING quote_id
      '''),
      parameters: {
        'quoteId': quoteId,
        'customerAccountId': customerAccountId,
        'customerCartVersion': customerCartVersion,
        'customerAddressId': customerAddressId,
        'settingsRevision': checkoutSettingsRevision,
        'pricingRequestId': pricingRequestId,
        'pricingRequestRevision': pricingRequestRevision,
      },
    );
    if (inserted.isEmpty) throw const CustomerCheckoutInputException();
  }

  Future<CustomerCheckoutQuoteContextRecord?> findQuoteContext({
    required int quoteId,
    required int customerAccountId,
  }) async {
    if (quoteId <= 0 || customerAccountId <= 0) {
      throw const CustomerCheckoutInputException();
    }
    final rows = await _connection.execute(
      Sql.named('''
        SELECT quote_id, customer_account_id, customer_cart_version,
               customer_address_id, pricing_request_id,
               pricing_request_revision, checkout_settings_revision,
               customer_address_updated_at
        FROM customer_checkout_quote_context
        WHERE quote_id=@quoteId AND customer_account_id=@customerAccountId
      '''),
      parameters: {'quoteId': quoteId, 'customerAccountId': customerAccountId},
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return CustomerCheckoutQuoteContextRecord(
      quoteId: row[0] as int,
      customerAccountId: row[1] as int,
      customerCartVersion: row[2] as int,
      customerAddressId: row[3] as int,
      checkoutSettingsRevision: row[6] as int,
      customerAddressUpdatedAt: (row[7] as DateTime).toUtc(),
      pricingRequestId: row[4] as int?,
      pricingRequestRevision: row[5] as int?,
    );
  }

  /// Confirms that the customer's current custom lines have one complete,
  /// current staff pricing request before creating a B05 quote.
  Future<bool> hasCurrentPricedCustomRequest({
    required int customerAccountId,
    required int requestId,
    required int revision,
    required int cartVersion,
    required int addressId,
    required String reportCurrency,
    required List<int> customLineIds,
    required int checkoutSettingsRevision,
  }) async {
    final requestRows = await _connection.execute(
      Sql.named('''
        SELECT revision, customer_cart_version, customer_address_id,
               report_currency, status, settings_revision
        FROM customer_checkout_pricing_requests
        WHERE pricing_request_id=@requestId AND customer_account_id=@customer
      '''),
      parameters: {'requestId': requestId, 'customer': customerAccountId},
    );
    if (requestRows.isEmpty) return false;
    final request = requestRows.single;
    if (request[0] != revision ||
        request[1] != cartVersion ||
        request[2] != addressId ||
        request[3] != reportCurrency ||
        request[4] != 'priced_waiting_for_customer_quote') {
      return false;
    }
    if (request[5] != checkoutSettingsRevision) return false;
    final itemRows = await _connection.execute(
      Sql.named('''
        SELECT custom_line_id, status, unit_price_minor, currency
        FROM customer_checkout_pricing_request_items
        WHERE pricing_request_id=@requestId
        ORDER BY custom_line_id
      '''),
      parameters: {'requestId': requestId},
    );
    if (itemRows.length != customLineIds.length) return false;
    final pricedIds = <int>{};
    for (final item in itemRows) {
      if (item[1] != 'priced' || item[2] is! int || (item[2] as int) <= 0) {
        return false;
      }
      pricedIds.add(item[0] as int);
    }
    return pricedIds.length == customLineIds.length &&
        pricedIds.containsAll(customLineIds);
  }

  Future<CustomerCheckoutCartContext> loadOwnedCart({
    required int customerAccountId,
    required int customerAddressId,
  }) async {
    if (customerAccountId <= 0 || customerAddressId <= 0) {
      throw const CustomerCheckoutInputException();
    }
    final addresses = await _addressRepository.listOwned(customerAccountId);
    CustomerAddress? address;
    for (final candidate in addresses) {
      if (candidate.addressId == customerAddressId) {
        address = candidate;
        break;
      }
    }
    if (address == null) throw const CustomerAddressNotFoundException();
    final cart = await _cartRepository.read(customerAccountId);
    return CustomerCheckoutCartContext(cart: cart, address: address);
  }
}

final class CustomerCheckoutInputException implements Exception {
  const CustomerCheckoutInputException();
}
