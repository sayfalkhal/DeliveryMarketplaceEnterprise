import 'customer_cart.dart';
import 'customer_cart_repository.dart';

class CustomerCustomCartService {
  CustomerCustomCartService({required CustomerCartRepository repository})
    : _repository = repository;

  final CustomerCartRepository _repository;

  Future<CustomerCart> add({
    required int customerAccountId,
    required int expectedVersion,
    required String sourceStoreName,
    String? itemDescription,
    String? imageId,
    required int quantity,
    required String customerNote,
  }) {
    _validateCustomer(customerAccountId);
    _validateVersion(expectedVersion);
    final input = CustomerCustomCartLineInput(
      sourceStoreName: sourceStoreName,
      description: itemDescription,
      imageId: imageId,
      quantity: quantity,
      customerNote: customerNote,
    );
    _validateInput(input);
    return _repository.addCustomLine(
      customerAccountId: customerAccountId,
      expectedVersion: expectedVersion,
      input: input,
    );
  }

  Future<CustomerCart> update({
    required int customerAccountId,
    required int expectedVersion,
    required int customLineId,
    required String sourceStoreName,
    required String? itemDescription,
    required String? imageId,
    required int quantity,
    required String customerNote,
  }) {
    _validateCustomer(customerAccountId);
    _validateVersion(expectedVersion);
    if (customLineId <= 0) throw const CustomerCartValidationException();
    final input = CustomerCustomCartLineInput(
      sourceStoreName: sourceStoreName,
      description: itemDescription,
      imageId: imageId,
      quantity: quantity,
      customerNote: customerNote,
    );
    _validateInput(input);
    return _repository.updateCustomLine(
      customerAccountId: customerAccountId,
      expectedVersion: expectedVersion,
      customLineId: customLineId,
      input: input,
    );
  }

  Future<CustomerCart> remove({
    required int customerAccountId,
    required int expectedVersion,
    required int customLineId,
  }) {
    _validateCustomer(customerAccountId);
    _validateVersion(expectedVersion);
    if (customLineId <= 0) throw const CustomerCartValidationException();
    return _repository.removeCustomLine(
      customerAccountId: customerAccountId,
      expectedVersion: expectedVersion,
      customLineId: customLineId,
    );
  }

  static void _validateCustomer(int customerAccountId) {
    if (customerAccountId <= 0) {
      throw const CustomerCartValidationException();
    }
  }

  static void _validateVersion(int expectedVersion) {
    if (expectedVersion < 0) throw const CustomerCartValidationException();
  }

  static void _validateInput(CustomerCustomCartLineInput input) {
    if (input.sourceStoreName.trim().isEmpty ||
        input.sourceStoreName.length > 160 ||
        (input.description != null &&
            (input.description!.trim().isEmpty ||
                input.description!.length > 2000)) ||
        (input.imageId != null &&
            !RegExp(r'^[0-9a-f]{32}$').hasMatch(input.imageId!)) ||
        (input.description == null && input.imageId == null) ||
        input.quantity < 1 ||
        input.quantity > 99 ||
        input.customerNote.length > 500) {
      throw const CustomerCartValidationException();
    }
  }
}
