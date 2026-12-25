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
  });

  final int quoteId;
  final int customerAccountId;
  final int customerCartVersion;
  final int customerAddressId;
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
  }) async {
    if (quoteId <= 0 ||
        customerAccountId <= 0 ||
        customerCartVersion < 0 ||
        customerAddressId <= 0) {
      throw const CustomerCheckoutInputException();
    }
    await _connection.execute(
      Sql.named('''
        INSERT INTO customer_checkout_quote_context
          (quote_id, customer_account_id, customer_cart_version,
           customer_address_id)
        VALUES (@quoteId, @customerAccountId, @customerCartVersion,
                @customerAddressId)
      '''),
      parameters: {
        'quoteId': quoteId,
        'customerAccountId': customerAccountId,
        'customerCartVersion': customerCartVersion,
        'customerAddressId': customerAddressId,
      },
    );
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
               customer_address_id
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
    );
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
