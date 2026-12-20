import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../visual_search/presentation/visual_search_sheet.dart';
import '../domain/product.dart';
import 'catalog_providers.dart';
import 'widgets/product_card.dart';

/// Product search screen powered by `public.search_catalog_products`.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  static const int _minQueryLength = 2;
  static const Duration _debounceDuration = Duration(milliseconds: 300);

  final _controller = TextEditingController();
  Timer? _debounce;
  String _submittedQuery = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _runSearch(String raw) {
    _debounce?.cancel();
    final trimmed = raw.trim();
    if (trimmed.length < _minQueryLength) {
      if (_submittedQuery.isNotEmpty) {
        setState(() => _submittedQuery = '');
      } else {
        setState(() {});
      }
      return;
    }
    setState(() => _submittedQuery = trimmed);
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.length < _minQueryLength) {
      setState(() => _submittedQuery = '');
      return;
    }
    setState(() {});
    _debounce = Timer(_debounceDuration, () {
      if (!mounted) return;
      setState(() => _submittedQuery = trimmed);
    });
  }

  @override
  Widget build(BuildContext context) {
    final resultsAsync = _submittedQuery.isEmpty
        ? const AsyncData<List<Product>>([])
        : ref.watch(searchResultsProvider(_submittedQuery));

    final products = resultsAsync.value ?? const <Product>[];
    final ids = products.map((p) => p.id).toList()..sort();
    final inStockMap = ids.isEmpty
        ? const <String, bool>{}
        : (ref.watch(productsInStockMapProvider(ids.join(','))).value ??
            const <String, bool>{});

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: AppSpacing.md),
          child: TextField(
            key: const Key('search_input_field'),
            controller: _controller,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: _runSearch,
            onChanged: _onQueryChanged,
            decoration: InputDecoration(
              hintText: 'Search gifts, diyas, kurtas...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_controller.text.isNotEmpty)
                    IconButton(
                      tooltip: 'Clear search',
                      onPressed: () {
                        _controller.clear();
                        _runSearch('');
                      },
                      icon: const Icon(Icons.close),
                    ),
                  IconButton(
                    key: const Key('search_camera_button'),
                    tooltip: 'Visual search',
                    onPressed: () => showVisualSearchSourceSheet(context, ref),
                    icon: const Icon(
                      Icons.camera_alt_outlined,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: _submittedQuery.length < _minQueryLength
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Text(
                  (_debounce?.isActive ?? false)
                      ? 'Searching...'
                      : _controller.text.trim().length == 1
                          ? 'Type at least 2 characters to search.'
                          : 'Search by product name, brand, or festive category.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.mutedText),
                ),
              ),
            )
          : resultsAsync.when(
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
                        onPressed: () => ref.invalidate(
                          searchResultsProvider(_submittedQuery),
                        ),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
              data: (items) {
                if (items.isEmpty) {
                  return Center(
                    child: Text('No products found for "$_submittedQuery".'),
                  );
                }
                return GridView.builder(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  itemCount: items.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.66,
                  ),
                  itemBuilder: (context, index) {
                    final product = items[index];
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
    );
  }
}
