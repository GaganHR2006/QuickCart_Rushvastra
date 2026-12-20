import 'dart:typed_data';

import '../../products/domain/product.dart';

/// User-selected category and filter answers for Phase 4 Visual Search MVP.
class VisualSearchAnswers {
  const VisualSearchAnswers({
    this.categoryId,
    this.categorySlug,
    this.categoryName,
    this.minPricePaise,
    this.maxPricePaise,
    this.size,
    this.color,
    this.note,
  });

  final String? categoryId;
  final String? categorySlug;
  final String? categoryName;
  final int? minPricePaise;
  final int? maxPricePaise;
  final String? size;
  final String? color;
  final String? note;

  VisualSearchAnswers copyWith({
    String? categoryId,
    String? categorySlug,
    String? categoryName,
    bool clearCategory = false,
    int? minPricePaise,
    bool clearMinPrice = false,
    int? maxPricePaise,
    bool clearMaxPrice = false,
    String? size,
    bool clearSize = false,
    String? color,
    bool clearColor = false,
    String? note,
    bool clearNote = false,
  }) {
    return VisualSearchAnswers(
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      categorySlug: clearCategory ? null : (categorySlug ?? this.categorySlug),
      categoryName: clearCategory ? null : (categoryName ?? this.categoryName),
      minPricePaise:
          clearMinPrice ? null : (minPricePaise ?? this.minPricePaise),
      maxPricePaise:
          clearMaxPrice ? null : (maxPricePaise ?? this.maxPricePaise),
      size: clearSize ? null : (size ?? this.size),
      color: clearColor ? null : (color ?? this.color),
      note: clearNote ? null : (note ?? this.note),
    );
  }

  /// JSONB payload stored in `public.customer_requests.filters`.
  Map<String, dynamic> toFiltersJson() {
    final trimmedNote = note?.trim();
    return {
      if (categoryId != null) 'category_id': categoryId,
      if (categorySlug != null) 'category_slug': categorySlug,
      if (minPricePaise != null) 'min_price_paise': minPricePaise,
      if (maxPricePaise != null) 'max_price_paise': maxPricePaise,
      if (size != null && size!.isNotEmpty) 'size': size,
      if (color != null && color!.isNotEmpty) 'color': color,
      if (trimmedNote != null && trimmedNote.isNotEmpty) 'note': trimmedNote,
    };
  }

  CatalogFilter toCatalogFilter() {
    return CatalogFilter(
      categoryId: categoryId,
      minPricePaise: minPricePaise,
      maxPricePaise: maxPricePaise,
      size: size,
      color: color,
      onlyAvailable: true,
      sort: CatalogSort.popularity,
      limit: 50,
    );
  }
}

/// Result returned after uploading the JPEG and recording `customer_requests`.
class VisualSearchSubmission {
  const VisualSearchSubmission({
    required this.requestId,
    required this.storagePath,
    required this.imageBytes,
    required this.answers,
  });

  final String requestId;
  final String storagePath;
  final Uint8List imageBytes;
  final VisualSearchAnswers answers;
}

/// Category-appropriate size options matching `seed.sql` variants.
List<String> sizeOptionsForCategorySlug(String? slug) {
  return switch (slug) {
    't-shirts' ||
    'shirts' ||
    'kurtas-ethnic' ||
    'denim-trousers' =>
      const ['S', 'M', 'L', 'XL'],
    'footwear-accessories' => const ['UK 7', 'UK 8', 'UK 9', 'UK 10', 'One Size'],
    'gifts' => const ['Standard', 'Deluxe', 'Gift Box'],
    'festival' => const ['Set of 4', 'Set of 8', 'Gift Box'],
    _ => const ['S', 'M', 'L', 'XL', 'One Size'],
  };
}

/// Category-appropriate colour options matching `seed.sql` variants.
List<String> colorOptionsForCategorySlug(String? slug) {
  return switch (slug) {
    'gifts' => const ['Burgundy Ribbon', 'Gold Ribbon', 'Ivory & Gold'],
    'festival' => const ['Antique Brass', 'Rose Gold', 'Matte Copper'],
    'footwear-accessories' => const ['Classic Tan', 'Ivory', 'Black'],
    _ => const ['Midnight Black', 'Ivory White', 'Charcoal Grey'],
  };
}
