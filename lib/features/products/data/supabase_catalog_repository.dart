import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/app_exception.dart';
import '../../categories/domain/category.dart';
import '../domain/catalog_repository.dart';
import '../domain/product.dart';

/// Supabase-backed implementation of [CatalogRepository].
class SupabaseCatalogRepository implements CatalogRepository {
  SupabaseCatalogRepository(this._client);

  final SupabaseClient _client;

  static const String _productSelect =
      'id, category_id, name, slug, brand, description, attributes, '
      'base_price_paise, is_active, created_at, '
      'categories(name), '
      'product_images(id, product_id, variant_id, image_url, alt_text, sort_order, is_primary), '
      'product_variants(id, product_id, sku, title, size, color, price_paise, mrp_paise, is_active)';

  String _resolveImageUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty ||
        trimmed.startsWith('http://') ||
        trimmed.startsWith('https://')) {
      return trimmed;
    }
    final normalized = trimmed.startsWith('product-images/')
        ? trimmed.substring('product-images/'.length)
        : trimmed;
    return _client.storage.from('product-images').getPublicUrl(normalized);
  }

  List<Product> _mapProducts(List<dynamic> rows) {
    return rows
        .whereType<Map<String, dynamic>>()
        .map((row) => Product.fromMap(row, resolveImageUrl: _resolveImageUrl))
        .toList();
  }

  @override
  Future<List<Category>> fetchCategories() async {
    try {
      final rows = await _client
          .from('categories')
          .select('id, parent_id, name, slug, description, image_url, sort_order, is_active')
          .eq('is_active', true)
          .order('sort_order', ascending: true)
          .order('name', ascending: true);
      return (rows as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(Category.fromMap)
          .toList();
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  @override
  Future<List<Product>> fetchProducts({
    CatalogFilter filter = const CatalogFilter(),
    List<String>? serviceableStoreIds,
  }) async {
    try {
      var query = _client
          .from('products')
          .select(_productSelect)
          .eq('is_active', true);

      if (filter.categoryId != null && filter.categoryId!.isNotEmpty) {
        query = query.eq('category_id', filter.categoryId!);
      }

      final rows = await query
          .order('created_at', ascending: false)
          .limit(filter.limit);

      var products = _mapProducts(rows as List<dynamic>)
          .where((p) => p.matchingVariants(filter).isNotEmpty)
          .toList();

      if (filter.onlyAvailable && serviceableStoreIds != null) {
        if (serviceableStoreIds.isEmpty) {
          return const [];
        }
        final matchingVariantIds = products
            .expand((p) => p.matchingVariants(filter))
            .map((v) => v.id)
            .toSet()
            .toList();
        if (matchingVariantIds.isEmpty) {
          return const [];
        }
        final invRows = await _client
            .from('inventory')
            .select('variant_id, stock_quantity, reserved_quantity')
            .inFilter('store_id', serviceableStoreIds)
            .inFilter('variant_id', matchingVariantIds)
            .eq('is_available', true);

        final availableVariantIds = <String>{};
        for (final row in (invRows as List<dynamic>).whereType<Map<String, dynamic>>()) {
          final stock = (row['stock_quantity'] as num?)?.toInt() ?? 0;
          final reserved = (row['reserved_quantity'] as num?)?.toInt() ?? 0;
          if (stock - reserved > 0) {
            availableVariantIds.add(row['variant_id'] as String);
          }
        }

        products = products
            .where(
              (p) => p
                  .matchingVariants(filter)
                  .any((v) => availableVariantIds.contains(v.id)),
            )
            .toList();
      }

      switch (filter.sort) {
        case CatalogSort.priceLowToHigh:
          products.sort(
            (a, b) => a
                .minMatchingPricePaise(filter)
                .compareTo(b.minMatchingPricePaise(filter)),
          );
        case CatalogSort.priceHighToLow:
          products.sort(
            (a, b) => b
                .minMatchingPricePaise(filter)
                .compareTo(a.minMatchingPricePaise(filter)),
          );
        case CatalogSort.popularity:
          products.sort((a, b) {
            if (a.isPopular != b.isPopular) return a.isPopular ? -1 : 1;
            final aTime = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            final bTime = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            return bTime.compareTo(aTime);
          });
        case CatalogSort.newest:
          products.sort((a, b) {
            final aTime = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            final bTime = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            return bTime.compareTo(aTime);
          });
      }

      return products;
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  @override
  Future<List<Product>> fetchPopularProducts({int limit = 10}) async {
    try {
      final rows = await _client
          .from('products')
          .select(_productSelect)
          .eq('is_active', true)
          .eq('attributes->>popular', 'true')
          .order('created_at', ascending: false)
          .limit(limit);
      return _mapProducts(rows as List<dynamic>);
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  @override
  Future<Product?> fetchProductDetail(String productId) async {
    try {
      final row = await _client
          .from('products')
          .select(_productSelect)
          .eq('id', productId)
          .eq('is_active', true)
          .maybeSingle();
      if (row == null) return null;
      return Product.fromMap(row, resolveImageUrl: _resolveImageUrl);
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  @override
  Future<List<Product>> searchProducts(String query, {int limit = 20}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    try {
      final rpcResult = await _client.rpc(
        'search_catalog_products',
        params: {'p_query': trimmed, 'p_limit': limit},
      );

      final rankedRows = (rpcResult as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .toList();
      if (rankedRows.isEmpty) return const [];

      final orderedIds = rankedRows
          .map((r) => r['product_id'] as String)
          .toList();

      final rows = await _client
          .from('products')
          .select(_productSelect)
          .eq('is_active', true)
          .inFilter('id', orderedIds);

      final byId = <String, Product>{
        for (final p in _mapProducts(rows as List<dynamic>)) p.id: p,
      };
      return [
        for (final id in orderedIds)
          if (byId.containsKey(id)) byId[id]!,
      ];
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  @override
  Future<List<ServiceableStore>> getServiceableStores({
    required double latitude,
    required double longitude,
  }) async {
    try {
      final rows = await _client.rpc(
        'get_serviceable_stores',
        params: {'p_lat': latitude, 'p_lng': longitude},
      );
      return (rows as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(ServiceableStore.fromMap)
          .toList()
        ..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  @override
  Future<Map<String, VariantAvailability>> fetchProductAvailability({
    required String productId,
    required List<ServiceableStore> serviceableStores,
  }) async {
    if (serviceableStores.isEmpty) {
      return const {};
    }

    try {
      final storeIds = serviceableStores.map((s) => s.storeId).toList();
      final rows = await _client
          .from('inventory')
          .select(
            'store_id, variant_id, stock_quantity, reserved_quantity, '
            'store_price_paise, is_available',
          )
          .eq('product_id', productId)
          .inFilter('store_id', storeIds)
          .eq('is_available', true);

      final availableByStoreAndVariant =
          <String, Map<String, Map<String, dynamic>>>{};
      for (final row in (rows as List<dynamic>).whereType<Map<String, dynamic>>()) {
        final stock = (row['stock_quantity'] as num?)?.toInt() ?? 0;
        final reserved = (row['reserved_quantity'] as num?)?.toInt() ?? 0;
        if (stock - reserved <= 0) continue;

        final storeId = row['store_id'] as String;
        final variantId = row['variant_id'] as String;
        availableByStoreAndVariant
            .putIfAbsent(variantId, () => {})[storeId] = row;
      }

      final result = <String, VariantAvailability>{};
      for (final entry in availableByStoreAndVariant.entries) {
        final variantId = entry.key;
        final byStore = entry.value;
        // Pick the nearest serviceable store that stocks this variant.
        for (final store in serviceableStores) {
          final inv = byStore[store.storeId];
          if (inv != null) {
            result[variantId] = VariantAvailability(
              variantId: variantId,
              isInStock: true,
              fulfillingStoreId: store.storeId,
              fulfillingStoreName: store.name,
              storePricePaise: (inv['store_price_paise'] as num?)?.toInt(),
            );
            break;
          }
        }
      }
      return result;
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  @override
  Future<Map<String, bool>> fetchProductsInStockMap({
    required List<String> productIds,
    required List<ServiceableStore> serviceableStores,
  }) async {
    if (productIds.isEmpty || serviceableStores.isEmpty) {
      return {for (final id in productIds) id: false};
    }

    try {
      final storeIds = serviceableStores.map((s) => s.storeId).toList();
      final rows = await _client
          .from('inventory')
          .select('product_id, stock_quantity, reserved_quantity')
          .inFilter('product_id', productIds)
          .inFilter('store_id', storeIds)
          .eq('is_available', true);

      final inStock = <String, bool>{for (final id in productIds) id: false};
      for (final row in (rows as List<dynamic>).whereType<Map<String, dynamic>>()) {
        final stock = (row['stock_quantity'] as num?)?.toInt() ?? 0;
        final reserved = (row['reserved_quantity'] as num?)?.toInt() ?? 0;
        if (stock - reserved > 0) {
          inStock[row['product_id'] as String] = true;
        }
      }
      return inStock;
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }
}
