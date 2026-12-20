import '../../categories/domain/category.dart';
import 'product.dart';

/// Repository contract for Phase 3 catalogue, search, and store availability.
abstract class CatalogRepository {
  Future<List<Category>> fetchCategories();

  Future<List<Product>> fetchProducts({
    CatalogFilter filter = const CatalogFilter(),
    List<String>? serviceableStoreIds,
  });

  Future<List<Product>> fetchPopularProducts({int limit = 10});

  Future<Product?> fetchProductDetail(String productId);

  Future<List<Product>> searchProducts(String query, {int limit = 20});

  Future<List<ServiceableStore>> getServiceableStores({
    required double latitude,
    required double longitude,
  });

  Future<Map<String, VariantAvailability>> fetchProductAvailability({
    required String productId,
    required List<ServiceableStore> serviceableStores,
  });

  Future<Map<String, bool>> fetchProductsInStockMap({
    required List<String> productIds,
    required List<ServiceableStore> serviceableStores,
  });
}
