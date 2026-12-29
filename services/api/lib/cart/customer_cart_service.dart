import 'customer_cart.dart';
import 'customer_cart_repository.dart';

class CustomerCartService {
  CustomerCartService(this._repository);

  final CustomerCartRepository _repository;

  Future<CustomerCart> read(int customerAccountId) {
    _validateCustomer(customerAccountId);
    return _repository.read(customerAccountId);
  }

  Future<CustomerCart> add({
    required int customerAccountId,
    required int expectedVersion,
    required CustomerCartLineInput input,
  }) {
    _validateCustomer(customerAccountId);
    _validateVersion(expectedVersion);
    _validateLine(input);
    return _repository.add(
      customerAccountId: customerAccountId,
      expectedVersion: expectedVersion,
      input: CustomerCartLineInput(
        storeId: input.storeId,
        branchId: input.branchId,
        productId: input.productId,
        quantity: input.quantity,
        customerNote: input.customerNote.trim(),
      ),
    );
  }

  Future<CustomerCart> update({
    required int customerAccountId,
    required int expectedVersion,
    required int cartLineId,
    required int quantity,
    required String customerNote,
  }) {
    _validateCustomer(customerAccountId);
    _validateVersion(expectedVersion);
    if (cartLineId <= 0 ||
        quantity < 1 ||
        quantity > 99 ||
        customerNote.length > 500) {
      throw const CustomerCartValidationException();
    }
    return _repository.update(
      customerAccountId: customerAccountId,
      expectedVersion: expectedVersion,
      cartLineId: cartLineId,
      quantity: quantity,
      customerNote: customerNote.trim(),
    );
  }

  Future<CustomerCart> remove({
    required int customerAccountId,
    required int expectedVersion,
    required int cartLineId,
  }) {
    _validateCustomer(customerAccountId);
    _validateVersion(expectedVersion);
    if (cartLineId <= 0) throw const CustomerCartValidationException();
    return _repository.remove(
      customerAccountId: customerAccountId,
      expectedVersion: expectedVersion,
      cartLineId: cartLineId,
    );
  }

  static void _validateCustomer(int id) {
    if (id <= 0) throw const CustomerCartValidationException();
  }

  static void _validateVersion(int version) {
    if (version < 0) throw const CustomerCartValidationException();
  }

  static void _validateLine(CustomerCartLineInput input) {
    if (input.storeId <= 0 ||
        input.branchId <= 0 ||
        input.productId <= 0 ||
        input.quantity < 1 ||
        input.quantity > 99 ||
        input.customerNote.trim().length > 500) {
      throw const CustomerCartValidationException();
    }
  }
}
