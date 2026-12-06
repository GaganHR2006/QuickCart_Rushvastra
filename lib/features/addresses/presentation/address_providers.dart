import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/supabase_providers.dart';
import '../../authentication/presentation/auth_providers.dart';
import '../data/location_service.dart';
import '../data/supabase_address_repository.dart';
import '../domain/address.dart';
import '../domain/address_repository.dart';

final locationServiceProvider = Provider<LocationService>((ref) {
  return const LocationService();
});

final addressRepositoryProvider = Provider<AddressRepository>((ref) {
  return SupabaseAddressRepository(ref.watch(supabaseClientProvider));
});

final addressesProvider = FutureProvider<List<Address>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return const [];
  return ref.watch(addressRepositoryProvider).fetchAddresses();
});

final defaultAddressProvider = Provider<Address?>((ref) {
  final addresses = ref.watch(addressesProvider).value;
  if (addresses == null || addresses.isEmpty) return null;
  return addresses.where((a) => a.isDefault).firstOrNull ?? addresses.first;
});
