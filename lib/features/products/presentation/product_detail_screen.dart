import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../cart/presentation/cart_providers.dart';
import '../domain/product.dart';
import 'catalog_providers.dart';

/// Phase 3 Product Detail screen matching the approved Stitch layout.
///
/// Shows image gallery, price & MRP, size/colour variant selectors,
/// store-level In stock / Out of stock status (never raw stock counts),
/// fulfilling store name, and product description.
class ProductDetailScreen extends ConsumerStatefulWidget {
  const ProductDetailScreen({super.key, required this.productId});

  final String productId;

  @override
  ConsumerState<ProductDetailScreen> createState() =>
      _ProductDetailScreenState();
}

class _ProductDetailScreenState extends ConsumerState<ProductDetailScreen> {
  final PageController _pageController = PageController();
  int _imagePage = 0;
  String? _selectedVariantId;
  bool _wishlisted = false;
  bool _addingToCart = false;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _handleAddToCart({
    required String storeId,
    required String productId,
    required String variantId,
  }) async {
    setState(() => _addingToCart = true);
    try {
      await ref.read(cartControllerProvider.notifier).addItem(
            storeId: storeId,
            productId: productId,
            variantId: variantId,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          persist: false,
          content: const Text('Added to cart'),
          action: SnackBarAction(
            label: 'View Cart',
            onPressed: () => context.push(AppRoutes.cart),
          ),
        ),
      );
    } on CartStoreConflictException {
      if (!mounted) return;
      final replace = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const Key('cart_store_conflict_dialog'),
          title: const Text('Start a new cart?'),
          content: const Text(
            'Your cart already contains items from another store. '
            'Starting a new cart will replace those items.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              key: const Key('cart_start_new_button'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Start New Cart'),
            ),
          ],
        ),
      );
      if (replace == true && mounted) {
        await ref.read(cartControllerProvider.notifier).addItem(
              storeId: storeId,
              productId: productId,
              variantId: variantId,
              replaceCart: true,
            );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            persist: false,
            content: const Text('Started a new cart and added item'),
            action: SnackBarAction(
              label: 'View Cart',
              onPressed: () => context.push(AppRoutes.cart),
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    } finally {
      if (mounted) {
        setState(() => _addingToCart = false);
      }
    }
  }

  ProductVariant? _resolveSelectedVariant(Product product) {
    final variants = product.activeVariants;
    if (variants.isEmpty) return null;
    if (_selectedVariantId != null) {
      final match = variants.where((v) => v.id == _selectedVariantId).firstOrNull;
      if (match != null) return match;
    }
    return variants.first;
  }

  @override
  Widget build(BuildContext context) {
    final productAsync = ref.watch(productDetailProvider(widget.productId));
    final availabilityAsync =
        ref.watch(productAvailabilityProvider(widget.productId));

    return productAsync.when(
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(error.toString(), textAlign: TextAlign.center),
                const SizedBox(height: AppSpacing.md),
                ElevatedButton(
                  onPressed: () =>
                      ref.invalidate(productDetailProvider(widget.productId)),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ),
      data: (product) {
        if (product == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('Product not found.')),
          );
        }

        final selectedVariant = _resolveSelectedVariant(product);
        final variants = product.activeVariants;
        final sizes = {
          for (final v in variants)
            if (v.size != null && v.size!.isNotEmpty) v.size!,
        }.toList();
        final colors = {
          for (final v in variants)
            if (v.color != null && v.color!.isNotEmpty) v.color!,
        }.toList();

        final availabilityMap =
            availabilityAsync.value ?? const <String, VariantAvailability>{};
        final selectedAvailability = selectedVariant != null
            ? availabilityMap[selectedVariant.id]
            : null;

        final effectivePrice = selectedAvailability?.storePricePaise ??
            selectedVariant?.pricePaise ??
            product.basePricePaise;
        final mrp = selectedVariant?.mrpPaise;
        final discountPercent = selectedVariant?.discountPercent ?? 0;
        final isInStock = selectedAvailability?.isInStock ?? false;

        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              onPressed: () => context.pop(),
              icon: const Icon(Icons.arrow_back),
            ),
            actions: [
              IconButton(
                tooltip: 'Wishlist',
                onPressed: () => setState(() => _wishlisted = !_wishlisted),
                icon: Icon(
                  _wishlisted ? Icons.favorite : Icons.favorite_border,
                  color: _wishlisted ? AppColors.primary : AppColors.text,
                ),
              ),
            ],
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              0,
              AppSpacing.md,
              AppSpacing.xl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ImageCarousel(
                  images: product.images,
                  pageController: _pageController,
                  currentPage: _imagePage,
                  onPageChanged: (i) => setState(() => _imagePage = i),
                ),
                const SizedBox(height: AppSpacing.md),
                if (product.categoryName != null) ...[
                  Text(
                    product.categoryName!.toUpperCase(),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.0,
                        ),
                  ),
                  const SizedBox(height: 4),
                ],
                Text(
                  product.name,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.text,
                      ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Text(
                      formatInrPaise(effectivePrice),
                      key: const Key('product_detail_price'),
                      style:
                          Theme.of(context).textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: AppColors.text,
                              ),
                    ),
                    if (mrp != null && mrp > effectivePrice) ...[
                      const SizedBox(width: AppSpacing.sm),
                      Text(
                        formatInrPaise(mrp),
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              color: AppColors.mutedText,
                              decoration: TextDecoration.lineThrough,
                            ),
                      ),
                    ],
                    if (discountPercent > 0) ...[
                      const SizedBox(width: AppSpacing.sm),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFDE68A),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '$discountPercent% OFF',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.text,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (sizes.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    children: [
                      Text(
                        'Select size',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const Spacer(),
                      if (selectedVariant?.size != null)
                        Text(
                          selectedVariant!.size!,
                          style: const TextStyle(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: sizes.map((size) {
                      final matchingVariant = variants.firstWhere(
                        (v) =>
                            v.size == size &&
                            (selectedVariant?.color == null ||
                                v.color == selectedVariant?.color),
                        orElse: () =>
                            variants.firstWhere((v) => v.size == size),
                      );
                      final selected = selectedVariant?.size == size;
                      return ChoiceChip(
                        label: Text(size),
                        selected: selected,
                        selectedColor: AppColors.primary,
                        labelStyle: TextStyle(
                          color: selected ? Colors.white : AppColors.text,
                          fontWeight: FontWeight.w600,
                        ),
                        onSelected: (_) => setState(
                          () => _selectedVariantId = matchingVariant.id,
                        ),
                      );
                    }).toList(),
                  ),
                ],
                if (colors.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    children: [
                      Text(
                        'Select colour',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const Spacer(),
                      if (selectedVariant?.color != null)
                        Text(
                          selectedVariant!.color!,
                          style: const TextStyle(
                            color: AppColors.mutedText,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: colors.map((color) {
                      final matchingVariant = variants.firstWhere(
                        (v) =>
                            v.color == color &&
                            (selectedVariant?.size == null ||
                                v.size == selectedVariant?.size),
                        orElse: () =>
                            variants.firstWhere((v) => v.color == color),
                      );
                      final selected = selectedVariant?.color == color;
                      return ChoiceChip(
                        label: Text(color),
                        selected: selected,
                        selectedColor: AppColors.softSurface,
                        side: BorderSide(
                          color: selected ? AppColors.primary : AppColors.border,
                          width: selected ? 1.5 : 1,
                        ),
                        onSelected: (_) => setState(
                          () => _selectedVariantId = matchingVariant.id,
                        ),
                      );
                    }).toList(),
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
                _AvailabilityCard(
                  availabilityAsync: availabilityAsync,
                  selectedAvailability: selectedAvailability,
                  onRetry: () => ref.invalidate(
                    productAvailabilityProvider(widget.productId),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Product details',
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          product.description ??
                              'Curated QuickCart product ready for quick local delivery.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        if (product.brand != null &&
                            product.brand!.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            'Brand: ${product.brand}',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: AppColors.mutedText),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: SafeArea(
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: 12,
              ),
              decoration: const BoxDecoration(
                color: AppColors.surface,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: [
                  Icon(
                    isInStock
                        ? Icons.check_circle_outline
                        : Icons.info_outline,
                    color: isInStock
                        ? AppColors.inStockText
                        : AppColors.outOfStockText,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isInStock
                              ? 'Available at nearby store'
                              : 'Currently out of stock',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        if (selectedAvailability?.fulfillingStoreName != null)
                          Text(
                            selectedAvailability!.fulfillingStoreName!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.mutedText,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  ElevatedButton(
                    key: const Key('product_detail_add_to_cart_button'),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(132, 44),
                    ),
                    onPressed: (_addingToCart ||
                            !isInStock ||
                            selectedVariant == null ||
                            selectedAvailability?.fulfillingStoreId == null)
                        ? null
                        : () => _handleAddToCart(
                              storeId: selectedAvailability!.fulfillingStoreId!,
                              productId: product.id,
                              variantId: selectedVariant.id,
                            ),
                    child: _addingToCart
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Add to Cart'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ImageCarousel extends StatelessWidget {
  const _ImageCarousel({
    required this.images,
    required this.pageController,
    required this.currentPage,
    required this.onPageChanged,
  });

  final List<ProductImage> images;
  final PageController pageController;
  final int currentPage;
  final ValueChanged<int> onPageChanged;

  @override
  Widget build(BuildContext context) {
    final count = images.isEmpty ? 1 : images.length;
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.radius),
          child: Container(
            height: 280,
            width: double.infinity,
            color: AppColors.softSurface,
            child: images.isEmpty
                ? const Center(
                    child: Icon(
                      Icons.inventory_2_outlined,
                      size: 64,
                      color: AppColors.mutedText,
                    ),
                  )
                : PageView.builder(
                    controller: pageController,
                    itemCount: count,
                    onPageChanged: onPageChanged,
                    itemBuilder: (_, index) {
                      final img = images[index];
                      return img.imageUrl.isNotEmpty
                          ? Image.network(
                              img.imageUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const Center(
                                child: Icon(
                                  Icons.inventory_2_outlined,
                                  size: 64,
                                  color: AppColors.mutedText,
                                ),
                              ),
                            )
                          : const Center(
                              child: Icon(
                                Icons.inventory_2_outlined,
                                size: 64,
                                color: AppColors.mutedText,
                              ),
                            );
                    },
                  ),
          ),
        ),
        if (count > 1) ...[
          const SizedBox(height: AppSpacing.sm),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(count, (i) {
              final active = i == currentPage;
              return Container(
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: active ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: active ? AppColors.primary : AppColors.border,
                  borderRadius: BorderRadius.circular(999),
                ),
              );
            }),
          ),
        ],
      ],
    );
  }
}

class _AvailabilityCard extends StatelessWidget {
  const _AvailabilityCard({
    required this.availabilityAsync,
    required this.selectedAvailability,
    required this.onRetry,
  });

  final AsyncValue<Map<String, VariantAvailability>> availabilityAsync;
  final VariantAvailability? selectedAvailability;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return availabilityAsync.when(
      loading: () => const Card(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: AppSpacing.sm),
              Text('Checking store availability...'),
            ],
          ),
        ),
      ),
      error: (_, _) => Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              const Expanded(
                child: Text('Could not check availability at nearby stores.'),
              ),
              TextButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ),
        ),
      ),
      data: (_) {
        final inStock = selectedAvailability?.isInStock ?? false;
        final storeName = selectedAvailability?.fulfillingStoreName;
        return Card(
          key: const Key('product_detail_availability_card'),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: inStock
                        ? AppColors.inStockBackground
                        : AppColors.outOfStockBackground,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    inStock ? 'In stock' : 'Out of stock',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      color: inStock
                          ? AppColors.inStockText
                          : AppColors.outOfStockText,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  inStock && storeName != null
                      ? 'Fulfilled by: $storeName'
                      : 'Unavailable for your selected delivery address',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
