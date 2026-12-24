import 'customer_address.dart';
import 'customer_address_repository.dart';

class CustomerAddressService {
  CustomerAddressService(this._repository);

  final CustomerAddressRepository _repository;

  Future<List<CustomerAddress>> listOwn(int customerAccountId) {
    _validateCustomerId(customerAccountId);
    return _repository.listOwned(customerAccountId);
  }

  Future<List<String>> listAvailableRegions(int customerAccountId) {
    _validateCustomerId(customerAccountId);
    return _repository.listAvailableRegions();
  }

  Future<CustomerAddress> createOwn({
    required int customerAccountId,
    required CustomerAddressInput input,
  }) async {
    _validateCustomerId(customerAccountId);
    _validateInput(input);
    await _validateRegion(input.deliveryRegionKey);
    return _repository.createOwned(
      customerAccountId: customerAccountId,
      input: _normalized(input),
    );
  }

  Future<CustomerAddress> updateOwn({
    required int customerAccountId,
    required int addressId,
    required CustomerAddressInput input,
  }) async {
    _validateCustomerId(customerAccountId);
    if (addressId <= 0) throw const CustomerAddressValidationException();
    _validateInput(input);
    await _validateRegion(input.deliveryRegionKey);
    final address = await _repository.updateOwned(
      customerAccountId: customerAccountId,
      addressId: addressId,
      input: _normalized(input),
    );
    if (address == null) throw const CustomerAddressNotFoundException();
    return address;
  }

  Future<void> deleteOwn({
    required int customerAccountId,
    required int addressId,
  }) async {
    _validateCustomerId(customerAccountId);
    if (addressId <= 0) throw const CustomerAddressValidationException();
    final deleted = await _repository.deleteOwned(
      customerAccountId: customerAccountId,
      addressId: addressId,
    );
    if (!deleted) throw const CustomerAddressNotFoundException();
  }

  static void _validateCustomerId(int customerAccountId) {
    if (customerAccountId <= 0) {
      throw const CustomerAddressValidationException();
    }
  }

  static void _validateInput(CustomerAddressInput input) {
    final label = input.label.trim();
    final addressText = input.addressText.trim();
    final hasLatitude = input.latitude != null;
    final hasLongitude = input.longitude != null;
    if (label.isEmpty ||
        label.length > 40 ||
        addressText.isEmpty ||
        addressText.length > 500 ||
        input.deliveryRegionKey.trim().isEmpty ||
        input.deliveryRegionKey.trim().length > 120 ||
        hasLatitude != hasLongitude ||
        (input.locationSource == CustomerAddressLocationSource.device &&
            !hasLatitude) ||
        (hasLatitude &&
            (!input.latitude!.isFinite ||
                input.latitude! < -90 ||
                input.latitude! > 90 ||
                !input.longitude!.isFinite ||
                input.longitude! < -180 ||
                input.longitude! > 180))) {
      throw const CustomerAddressValidationException();
    }
  }

  static CustomerAddressInput _normalized(CustomerAddressInput input) =>
      CustomerAddressInput(
        label: input.label.trim(),
        addressText: input.addressText.trim(),
        deliveryRegionKey: input.deliveryRegionKey.trim(),
        latitude: input.latitude,
        longitude: input.longitude,
        locationSource: input.locationSource,
      );

  Future<void> _validateRegion(String deliveryRegionKey) async {
    final regions = await _repository.listAvailableRegions();
    if (!regions.contains(deliveryRegionKey)) {
      throw const CustomerAddressValidationException();
    }
  }
}
