import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../products/domain/product.dart';
import '../../products/presentation/widgets/product_card.dart';
import 'visual_search_providers.dart';

/// Displays in-stock products matching the user's Phase 4 filter answers,
/// alongside the user's uploaded photo. Never claims visual similarity.
class VisualSearchResultsScreen extends ConsumerWidget {
  const VisualSearchResultsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(visualSearchControllerProvider);
    final answers = state.answers;

    final chips = <String>[
      if (answers.categoryName != null) answers.categoryName!,
      if (answers.size != null) 'Size: ${answers.size}',
      if (answers.color != null) answers.color!,
      if (answers.minPricePaise != null || answers.maxPricePaise != null)
        _formatBudgetLabel(answers.minPricePaise, answers.maxPricePaise),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Matches for your filters')),
      body: SafeArea(
        child: Column(
          children: [
            if (state.imageBytes != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  0,
                  AppSpacing.md,
                  AppSpacing.sm,
                ),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.memory(
                            state.imageBytes!,
                            width: 64,
                            height: 64,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Your reference photo',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                chips.isEmpty
                                    ? 'All categories · In-stock items'
                                    : chips.join(' · '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: AppColors.mutedText),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () => context.pop(),
                          child: const Text('Adjust filters'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Expanded(
              child: state.results.when(
                loading: () => const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: AppSpacing.md),
                      Text('Uploading photo and checking store stock...'),
                    ],
                  ),
                ),
                error: (error, _) => Center(
                  key: const Key('visual_search_error_state'),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.error_outline,
                          size: 40,
                          color: AppColors.outOfStockText,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          error.toString(),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        ElevatedButton(
                          key: const Key('visual_search_retry_button'),
                          onPressed: () => ref
                              .read(visualSearchControllerProvider.notifier)
                              .submitAndFindMatches(),
                          child: const Text('Retry'),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextButton(
                          onPressed: () => context.pop(),
                          child: const Text('Adjust filters'),
                        ),
                      ],
                    ),
                  ),
                ),
                data: (products) {
                  if (products == null || products.isEmpty) {
                    return Center(
                      key: const Key('visual_search_empty_state'),
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.search_off_outlined,
                              size: 44,
                              color: AppColors.mutedText,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            const Text(
                              'Nothing matched, adjust your filters',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            OutlinedButton(
                              onPressed: () => context.pop(),
                              child: const Text('Adjust filters'),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  return GridView.builder(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    itemCount: products.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 0.66,
                    ),
                    itemBuilder: (context, index) {
                      final product = products[index];
                      return ProductCard(
                        product: product,
                        isInStock: true,
                        onTap: () => context.push(
                          AppRoutes.productDetailPath(product.id),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _formatBudgetLabel(int? minPaise, int? maxPaise) {
    if (minPaise == null && maxPaise != null) {
      return 'Under ${formatInrPaise(maxPaise)}';
    }
    if (minPaise != null && maxPaise == null) {
      return 'Above ${formatInrPaise(minPaise)}';
    }
    if (minPaise != null && maxPaise != null) {
      return '${formatInrPaise(minPaise)}–${formatInrPaise(maxPaise)}';
    }
    return '';
  }
}
