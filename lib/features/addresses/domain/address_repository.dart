import 'address.dart';

/// Contract for managing customer saved addresses.
abstract class AddressRepository {
  Future<List<Address>> fetchAddresses();
  Future<Address> addAddress(AddressDraft draft);
  Future<Address> updateAddress({
    required String addressId,
    required AddressDraft draft,
  });
  Future<void> deleteAddress(String addressId);
  Future<void> setDefaultAddress(String addressId);
}
