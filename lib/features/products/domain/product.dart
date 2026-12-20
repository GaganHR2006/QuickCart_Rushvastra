/// Product gallery image backed by `public.product_images`.
class ProductImage {
  const ProductImage({
    required this.id,
    required this.productId,
    this.variantId,
    required this.imageUrl,
    this.altText,
    this.sortOrder = 0,
    this.isPrimary = false,
  });

  final String id;
  final String productId;
  final String? variantId;
  final String imageUrl;
  final String? altText;
  final int sortOrder;
  final bool isPrimary;

  factory ProductImage.fromMap(
    Map<String, dynamic> map, {
    String Function(String rawUrl)? resolveUrl,
  }) {
    final raw = (map['image_url'] as String?) ?? '';
    return ProductImage(
      id: map['id'] as String,
      productId: map['product_id'] as String,
      variantId: map['variant_id'] as String?,
      imageUrl: resolveUrl != null ? resolveUrl(raw) : raw,
      altText: map['alt_text'] as String?,
      sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
      isPrimary: (map['is_primary'] as bool?) ?? false,
    );
  }
}

/// Product SKU variant backed by `public.product_variants`.
class ProductVariant {
  const ProductVariant({
    required this.id,
    required this.productId,
    required this.sku,
    required this.title,
    this.size,
    this.color,
    required this.pricePaise,
    this.mrpPaise,
    this.isActive = true,
  });

  final String id;
  final String productId;
  final String sku;
  final String title;
  final String? size;
  final String? color;
  final int pricePaise;
  final int? mrpPaise;
  final bool isActive;

  int get discountPercent {
    final mrp = mrpPaise;
    if (mrp == null || mrp <= pricePaise || mrp <= 0) return 0;
    return (((mrp - pricePaise) * 100) / mrp).round();
  }

  factory ProductVariant.fromMap(Map<String, dynamic> map) {
    return ProductVariant(
      id: map['id'] as String,
      productId: map['product_id'] as String,
      sku: map['sku'] as String,
      title: map['title'] as String,
      size: map['size'] as String?,
      color: map['color'] as String?,
      pricePaise: (map['price_paise'] as num).toInt(),
      mrpPaise: (map['mrp_paise'] as num?)?.toInt(),
      isActive: (map['is_active'] as bool?) ?? true,
    );
  }
}

/// Store returned by `public.get_serviceable_stores(p_lat, p_lng)`.
class ServiceableStore {
  const ServiceableStore({
    required this.storeId,
    required this.name,
    required this.slug,
    required this.city,
    required this.deliveryRadiusMeters,
    required this.distanceMeters,
  });

  final String storeId;
  final String name;
  final String slug;
  final String city;
  final int deliveryRadiusMeters;
  final double distanceMeters;

  int get estimatedMinutes {
    final km = distanceMeters / 1000.0;
    return (12 + (km * 3).round()).clamp(10, 45);
  }

  factory ServiceableStore.fromMap(Map<String, dynamic> map) {
    return ServiceableStore(
      storeId: map['store_id'] as String,
      name: map['name'] as String,
      slug: map['slug'] as String,
      city: map['city'] as String,
      deliveryRadiusMeters: (map['delivery_radius_meters'] as num).toInt(),
      distanceMeters: (map['distance_meters'] as num).toDouble(),
    );
  }
}

/// UI-safe availability state for a variant (never exposes raw stock counts).
class VariantAvailability {
  const VariantAvailability({
    required this.variantId,
    required this.isInStock,
    this.fulfillingStoreId,
    this.fulfillingStoreName,
    this.storePricePaise,
  });

  final String variantId;
  final bool isInStock;
  final String? fulfillingStoreId;
  final String? fulfillingStoreName;
  final int? storePricePaise;
}

/// Master product entity backed by `public.products` and its relations.
class Product {
  const Product({
    required this.id,
    required this.categoryId,
    this.categoryName,
    required this.name,
    required this.slug,
    this.brand,
    this.description,
    this.attributes = const {},
    required this.basePricePaise,
    this.isActive = true,
    this.createdAt,
    this.images = const [],
    this.variants = const [],
  });

  final String id;
  final String categoryId;
  final String? categoryName;
  final String name;
  final String slug;
  final String? brand;
  final String? description;
  final Map<String, dynamic> attributes;
  final int basePricePaise;
  final bool isActive;
  final DateTime? createdAt;
  final List<ProductImage> images;
  final List<ProductVariant> variants;

  bool get isPopular => attributes['popular'] == 'true';

  List<ProductVariant> get activeVariants =>
      variants.where((v) => v.isActive).toList();

  ProductVariant? get defaultVariant => activeVariants.firstOrNull;

  int get displayPricePaise => defaultVariant?.pricePaise ?? basePricePaise;

  int? get displayMrpPaise => defaultVariant?.mrpPaise;

  String? get primaryImageUrl {
    if (images.isEmpty) return null;
    final sorted = [...images]
      ..sort((a, b) {
        if (a.isPrimary != b.isPrimary) return a.isPrimary ? -1 : 1;
        return a.sortOrder.compareTo(b.sortOrder);
      });
    return sorted.first.imageUrl;
  }

  /// Evaluates whether at least one active variant satisfies the active filters.
  List<ProductVariant> matchingVariants(CatalogFilter filter) {
    return activeVariants.where((v) {
      if (filter.minPricePaise != null && v.pricePaise < filter.minPricePaise!) {
        return false;
      }
      if (filter.maxPricePaise != null && v.pricePaise > filter.maxPricePaise!) {
        return false;
      }
      if (filter.size != null &&
          filter.size!.isNotEmpty &&
          v.size?.toLowerCase() != filter.size!.toLowerCase()) {
        return false;
      }
      if (filter.color != null &&
          filter.color!.isNotEmpty &&
          v.color?.toLowerCase() != filter.color!.toLowerCase()) {
        return false;
      }
      return true;
    }).toList();
  }

  int minMatchingPricePaise(CatalogFilter filter) {
    final matches = matchingVariants(filter);
    if (matches.isEmpty) return displayPricePaise;
    return matches.map((v) => v.pricePaise).reduce((a, b) => a < b ? a : b);
  }

  factory Product.fromMap(
    Map<String, dynamic> map, {
    String Function(String rawUrl)? resolveImageUrl,
  }) {
    final rawCategory = map['categories'];
    String? catName;
    if (rawCategory is Map<String, dynamic>) {
      catName = rawCategory['name'] as String?;
    }

    final rawImages = (map['product_images'] as List<dynamic>?) ?? const [];
    final parsedImages = rawImages
        .whereType<Map<String, dynamic>>()
        .map((m) => ProductImage.fromMap(m, resolveUrl: resolveImageUrl))
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final rawVariants = (map['product_variants'] as List<dynamic>?) ?? const [];
    final parsedVariants = rawVariants
        .whereType<Map<String, dynamic>>()
        .map(ProductVariant.fromMap)
        .toList();

    final rawAttrs = map['attributes'];
    final attrs = rawAttrs is Map<String, dynamic>
        ? rawAttrs
        : const <String, dynamic>{};

    return Product(
      id: map['id'] as String,
      categoryId: map['category_id'] as String,
      categoryName: catName,
      name: map['name'] as String,
      slug: map['slug'] as String,
      brand: map['brand'] as String?,
      description: map['description'] as String?,
      attributes: attrs,
      basePricePaise: (map['base_price_paise'] as num).toInt(),
      isActive: (map['is_active'] as bool?) ?? true,
      createdAt: map['created_at'] is String
          ? DateTime.tryParse(map['created_at'] as String)
          : null,
      images: parsedImages,
      variants: parsedVariants,
    );
  }
}

enum CatalogSort {
  newest('Newest'),
  priceLowToHigh('Price: Low to High'),
  priceHighToLow('Price: High to Low'),
  popularity('Popularity');

  const CatalogSort(this.label);
  final String label;
}

/// Filter and sort criteria for product listing queries.
class CatalogFilter {
  const CatalogFilter({
    this.categoryId,
    this.minPricePaise,
    this.maxPricePaise,
    this.size,
    this.color,
    this.onlyAvailable = false,
    this.sort = CatalogSort.newest,
    this.limit = 50,
  });

  final String? categoryId;
  final int? minPricePaise;
  final int? maxPricePaise;
  final String? size;
  final String? color;
  final bool onlyAvailable;
  final CatalogSort sort;
  final int limit;

  bool get hasActiveFilters =>
      categoryId != null ||
      minPricePaise != null ||
      maxPricePaise != null ||
      (size != null && size!.isNotEmpty) ||
      (color != null && color!.isNotEmpty) ||
      onlyAvailable;

  CatalogFilter copyWith({
    String? categoryId,
    bool clearCategoryId = false,
    int? minPricePaise,
    bool clearMinPrice = false,
    int? maxPricePaise,
    bool clearMaxPrice = false,
    String? size,
    bool clearSize = false,
    String? color,
    bool clearColor = false,
    bool? onlyAvailable,
    CatalogSort? sort,
    int? limit,
  }) {
    return CatalogFilter(
      categoryId: clearCategoryId ? null : (categoryId ?? this.categoryId),
      minPricePaise:
          clearMinPrice ? null : (minPricePaise ?? this.minPricePaise),
      maxPricePaise:
          clearMaxPrice ? null : (maxPricePaise ?? this.maxPricePaise),
      size: clearSize ? null : (size ?? this.size),
      color: clearColor ? null : (color ?? this.color),
      onlyAvailable: onlyAvailable ?? this.onlyAvailable,
      sort: sort ?? this.sort,
      limit: limit ?? this.limit,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CatalogFilter &&
          runtimeType == other.runtimeType &&
          categoryId == other.categoryId &&
          minPricePaise == other.minPricePaise &&
          maxPricePaise == other.maxPricePaise &&
          size == other.size &&
          color == other.color &&
          onlyAvailable == other.onlyAvailable &&
          sort == other.sort &&
          limit == other.limit;

  @override
  int get hashCode => Object.hash(
        categoryId,
        minPricePaise,
        maxPricePaise,
        size,
        color,
        onlyAvailable,
        sort,
        limit,
      );
}

/// Formats integer INR paise (e.g. `89900` -> `₹899`).
String formatInrPaise(int paise) {
  final rupees = (paise / 100).round();
  final digits = rupees.toString();
  if (digits.length <= 3) return '₹$digits';
  final lastThree = digits.substring(digits.length - 3);
  final rest = digits.substring(0, digits.length - 3);
  final formattedRest = rest.replaceAllMapped(
    RegExp(r'\B(?=(\d{2})+(?!\d))'),
    (_) => ',',
  );
  return '₹$formattedRest,$lastThree';
}
