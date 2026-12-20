import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/supabase_providers.dart';
import '../../addresses/presentation/address_providers.dart';
import '../../categories/domain/category.dart';
import '../data/supabase_catalog_repository.dart';
import '../domain/catalog_repository.dart';
import '../domain/product.dart';

final catalogRepositoryProvider = Provider<CatalogRepository>((ref) {
  return SupabaseCatalogRepository(ref.watch(supabaseClientProvider));
});

/// Active categories sorted by display order.
final categoriesProvider = FutureProvider<List<Category>>((ref) async {
  return ref.watch(catalogRepositoryProvider).fetchCategories();
});

/// Serviceable stores for the customer's current default address.
///
/// Throws if the default address is missing coordinates or if the RPC fails,
/// and returns an empty list when no stores cover the address.
final serviceableStoresProvider =
    FutureProvider<List<ServiceableStore>>((ref) async {
  final defaultAddress = ref.watch(defaultAddressProvider);
  if (defaultAddress == null ||
      defaultAddress.latitude == null ||
      defaultAddress.longitude == null) {
    return const [];
  }
  return ref.watch(catalogRepositoryProvider).getServiceableStores(
        latitude: defaultAddress.latitude!,
        longitude: defaultAddress.longitude!,
      );
}, retry: (_, _) => null);

/// Popular products (`attributes->>'popular' = 'true'`).
final popularProductsProvider = FutureProvider<List<Product>>((ref) async {
  return ref.watch(catalogRepositoryProvider).fetchPopularProducts(limit: 10);
});

/// Products filtered by [CatalogFilter].
final filteredProductsProvider =
    FutureProvider.family<List<Product>, CatalogFilter>((ref, filter) async {
  final stores = ref.watch(serviceableStoresProvider).value;
  final storeIds = stores?.map((s) => s.storeId).toList();
  return ref.watch(catalogRepositoryProvider).fetchProducts(
        filter: filter,
        serviceableStoreIds: storeIds,
      );
});

/// Single product detail by ID.
final productDetailProvider =
    FutureProvider.family<Product?, String>((ref, productId) async {
  return ref.watch(catalogRepositoryProvider).fetchProductDetail(productId);
});

/// Availability map (`variantId -> VariantAvailability`) for a product at
/// the customer's serviceable stores.
final productAvailabilityProvider = FutureProvider.family<
    Map<String, VariantAvailability>, String>((ref, productId) async {
  final storesAsync = ref.watch(serviceableStoresProvider);
  if (storesAsync.hasError) {
    throw storesAsync.error!;
  }
  final stores = storesAsync.value ?? const [];
  if (stores.isEmpty) {
    return const {};
  }
  return ref.watch(catalogRepositoryProvider).fetchProductAvailability(
        productId: productId,
        serviceableStores: stores,
      );
});

/// Stock availability map (`productId -> isInStock`) keyed by comma-separated
/// sorted product IDs (value-equal family key to avoid rebuild loops).
final productsInStockMapProvider =
    FutureProvider.family<Map<String, bool>, String>((ref, idsKey) async {
  if (idsKey.isEmpty) return const {};
  final ids = idsKey.split(',');
  final stores = ref.watch(serviceableStoresProvider).value ?? const [];
  return ref.watch(catalogRepositoryProvider).fetchProductsInStockMap(
        productIds: ids,
        serviceableStores: stores,
      );
});

/// Search query text & results provider.
final searchResultsProvider =
    FutureProvider.family<List<Product>, String>((ref, query) async {
  if (query.trim().isEmpty) return const [];
  return ref.watch(catalogRepositoryProvider).searchProducts(query);
});
