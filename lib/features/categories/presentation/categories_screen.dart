import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../products/domain/product.dart';
import '../../products/presentation/catalog_providers.dart';
import '../../products/presentation/widgets/product_card.dart';

/// Category & filterable product catalogue screen.
class CategoriesScreen extends ConsumerStatefulWidget {
  const CategoriesScreen({super.key, this.initialCategoryId});

  final String? initialCategoryId;

  @override
  ConsumerState<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends ConsumerState<CategoriesScreen> {
  late CatalogFilter _filter;

  @override
  void initState() {
    super.initState();
    _filter = CatalogFilter(categoryId: widget.initialCategoryId);
  }

  Future<void> _openFilterSheet(List<Product> currentProducts) async {
    final sizes = <String>{
      for (final p in currentProducts)
        for (final v in p.activeVariants)
          if (v.size != null && v.size!.isNotEmpty) v.size!,
    }.toList()
      ..sort();

    final colors = <String>{
      for (final p in currentProducts)
        for (final v in p.activeVariants)
          if (v.color != null && v.color!.isNotEmpty) v.color!,
    }.toList()
      ..sort();

    final minController = TextEditingController(
      text: _filter.minPricePaise != null
          ? (_filter.minPricePaise! ~/ 100).toString()
          : '',
    );
    final maxController = TextEditingController(
      text: _filter.maxPricePaise != null
          ? (_filter.maxPricePaise! ~/ 100).toString()
          : '',
    );

    String? selectedSize = _filter.size;
    String? selectedColor = _filter.color;
    bool onlyAvailable = _filter.onlyAvailable;

    final updated = await showModalBottomSheet<CatalogFilter>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.md,
                MediaQuery.of(ctx).viewInsets.bottom + AppSpacing.md,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Filter Products',
                          style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () {
                            Navigator.of(ctx).pop(
                              CatalogFilter(
                                categoryId: _filter.categoryId,
                                sort: _filter.sort,
                              ),
                            );
                          },
                          child: const Text('Clear all'),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: minController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Min Price (₹)',
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: TextField(
                            controller: maxController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Max Price (₹)',
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (sizes.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        'Size',
                        style: Theme.of(ctx).textTheme.labelLarge,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Wrap(
                        spacing: 8,
                        children: sizes
                            .map(
                              (s) => ChoiceChip(
                                label: Text(s),
                                selected: selectedSize == s,
                                onSelected: (sel) => setModalState(
                                  () => selectedSize = sel ? s : null,
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                    if (colors.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        'Colour',
                        style: Theme.of(ctx).textTheme.labelLarge,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Wrap(
                        spacing: 8,
                        children: colors
                            .map(
                              (c) => ChoiceChip(
                                label: Text(c),
                                selected: selectedColor == c,
                                onSelected: (sel) => setModalState(
                                  () => selectedColor = sel ? c : null,
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.sm),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('In stock at nearby store'),
                      value: onlyAvailable,
                      onChanged: (val) =>
                          setModalState(() => onlyAvailable = val),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    ElevatedButton(
                      onPressed: () {
                        final minRupees =
                            int.tryParse(minController.text.trim());
                        final maxRupees =
                            int.tryParse(maxController.text.trim());
                        Navigator.of(ctx).pop(
                          _filter.copyWith(
                            minPricePaise:
                                minRupees != null ? minRupees * 100 : null,
                            clearMinPrice: minRupees == null,
                            maxPricePaise:
                                maxRupees != null ? maxRupees * 100 : null,
                            clearMaxPrice: maxRupees == null,
                            size: selectedSize,
                            clearSize: selectedSize == null,
                            color: selectedColor,
                            clearColor: selectedColor == null,
                            onlyAvailable: onlyAvailable,
                          ),
                        );
                      },
                      child: const Text('Apply Filters'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    minController.dispose();
    maxController.dispose();

    if (updated != null && mounted) {
      setState(() => _filter = updated);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categoriesAsync = ref.watch(categoriesProvider);
    final productsAsync = ref.watch(filteredProductsProvider(_filter));
    final currentProducts = productsAsync.value ?? const <Product>[];
    final productIds = currentProducts.map((p) => p.id).toList()..sort();
    final inStockMap = productIds.isEmpty
        ? const <String, bool>{}
        : (ref.watch(productsInStockMapProvider(productIds.join(','))).value ??
            const <String, bool>{});

    return Scaffold(
      appBar: AppBar(
        title: const Text('Catalogue'),
        actions: [
          IconButton(
            tooltip: 'Search products',
            onPressed: () => context.push(AppRoutes.search),
            icon: const Icon(Icons.search),
          ),
        ],
      ),
      body: Column(
        children: [
          categoriesAsync.when(
            loading: () => const LinearProgressIndicator(),
            error: (_, _) => const SizedBox.shrink(),
            data: (categories) => SizedBox(
              height: 48,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                scrollDirection: Axis.horizontal,
                itemCount: categories.length + 1,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return ChoiceChip(
                      label: const Text('All'),
                      selected: _filter.categoryId == null,
                      onSelected: (_) => setState(
                        () => _filter = _filter.copyWith(clearCategoryId: true),
                      ),
                    );
                  }
                  final cat = categories[index - 1];
                  return ChoiceChip(
                    label: Text(cat.name),
                    selected: _filter.categoryId == cat.id,
                    onSelected: (_) => setState(
                      () => _filter = _filter.copyWith(categoryId: cat.id),
                    ),
                  );
                },
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              children: [
                OutlinedButton.icon(
                  key: const Key('catalog_filter_button'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  onPressed: () => _openFilterSheet(currentProducts),
                  icon: const Icon(Icons.tune, size: 18),
                  label: Text(
                    _filter.hasActiveFilters ? 'Filters • Active' : 'Filters',
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: DropdownButtonFormField<CatalogSort>(
                    initialValue: _filter.sort,
                    decoration: const InputDecoration(
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    items: CatalogSort.values
                        .map(
                          (s) => DropdownMenuItem(
                            value: s,
                            child: Text(s.label),
                          ),
                        )
                        .toList(),
                    onChanged: (sort) {
                      if (sort != null) {
                        setState(() => _filter = _filter.copyWith(sort: sort));
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: productsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(error.toString(), textAlign: TextAlign.center),
                      const SizedBox(height: AppSpacing.md),
                      ElevatedButton(
                        onPressed: () =>
                            ref.invalidate(filteredProductsProvider(_filter)),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
              data: (products) {
                if (products.isEmpty) {
                  return const Center(
                    child: Text('No products match your selected filters.'),
                  );
                }
                return GridView.builder(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  itemCount: products.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.66,
                  ),
                  itemBuilder: (context, index) {
                    final product = products[index];
                    return ProductCard(
                      product: product,
                      isInStock: inStockMap[product.id] ?? false,
                      onTap: () =>
                          context.push(AppRoutes.productDetailPath(product.id)),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
