import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../products/presentation/catalog_providers.dart';
import '../domain/visual_search_models.dart';
import 'visual_search_providers.dart';

/// Phase 4 question flow: Category -> Budget, Size, Colour, Optional Note.
class VisualSearchQuestionsScreen extends ConsumerStatefulWidget {
  const VisualSearchQuestionsScreen({super.key});

  @override
  ConsumerState<VisualSearchQuestionsScreen> createState() =>
      _VisualSearchQuestionsScreenState();
}

class _VisualSearchQuestionsScreenState
    extends ConsumerState<VisualSearchQuestionsScreen> {
  late final TextEditingController _noteController;

  static const _budgetOptions = <_BudgetPreset>[
    _BudgetPreset(label: 'Any budget', minPaise: null, maxPaise: null),
    _BudgetPreset(label: 'Under ₹500', minPaise: null, maxPaise: 50000),
    _BudgetPreset(label: '₹500 – ₹1,500', minPaise: 50000, maxPaise: 150000),
    _BudgetPreset(label: '₹1,500 – ₹3,000', minPaise: 150000, maxPaise: 300000),
    _BudgetPreset(label: 'Above ₹3,000', minPaise: 300000, maxPaise: null),
  ];

  @override
  void initState() {
    super.initState();
    final initialNote =
        ref.read(visualSearchControllerProvider).answers.note ?? '';
    _noteController = TextEditingController(text: initialNote);
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  void _submit() {
    final controller = ref.read(visualSearchControllerProvider.notifier);
    final current = ref.read(visualSearchControllerProvider).answers;
    controller.updateAnswers(
      current.copyWith(
        note: _noteController.text,
        clearNote: _noteController.text.trim().isEmpty,
      ),
    );
    controller.submitAndFindMatches();
    context.push(AppRoutes.visualSearchResults);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(visualSearchControllerProvider);
    final answers = state.answers;
    final categoriesAsync = ref.watch(categoriesProvider);
    final sizes = sizeOptionsForCategorySlug(answers.categorySlug);
    final colors = colorOptionsForCategorySlug(answers.categorySlug);

    return Scaffold(
      appBar: AppBar(title: const Text('Filter Your Match')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (state.imageBytes != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppTheme.radius),
                  child: SizedBox(
                    height: 160,
                    child: Image.memory(
                      state.imageBytes!,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              Text(
                '1. Choose category',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: AppSpacing.sm),
              categoriesAsync.when(
                loading: () => const LinearProgressIndicator(),
                error: (_, _) => OutlinedButton.icon(
                  onPressed: () => ref.invalidate(categoriesProvider),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry categories'),
                ),
                data: (categories) => Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: categories.map((cat) {
                    final selected = answers.categoryId == cat.id;
                    return ChoiceChip(
                      label: Text(cat.name),
                      selected: selected,
                      onSelected: (isSel) {
                        ref
                            .read(visualSearchControllerProvider.notifier)
                            .updateAnswers(
                              isSel
                                  ? answers.copyWith(
                                      categoryId: cat.id,
                                      categorySlug: cat.slug,
                                      categoryName: cat.name,
                                      clearSize: true,
                                      clearColor: true,
                                    )
                                  : answers.copyWith(
                                      clearCategory: true,
                                      clearSize: true,
                                      clearColor: true,
                                    ),
                            );
                      },
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                '2. Budget range',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _budgetOptions.map((preset) {
                  final selected = answers.minPricePaise == preset.minPaise &&
                      answers.maxPricePaise == preset.maxPaise;
                  return ChoiceChip(
                    label: Text(preset.label),
                    selected: selected,
                    onSelected: (_) {
                      ref
                          .read(visualSearchControllerProvider.notifier)
                          .updateAnswers(
                            answers.copyWith(
                              minPricePaise: preset.minPaise,
                              clearMinPrice: preset.minPaise == null,
                              maxPricePaise: preset.maxPaise,
                              clearMaxPrice: preset.maxPaise == null,
                            ),
                          );
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                '3. Size',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: sizes.map((size) {
                  final selected = answers.size == size;
                  return ChoiceChip(
                    label: Text(size),
                    selected: selected,
                    onSelected: (isSel) {
                      ref
                          .read(visualSearchControllerProvider.notifier)
                          .updateAnswers(
                            answers.copyWith(
                              size: isSel ? size : null,
                              clearSize: !isSel,
                            ),
                          );
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                '4. Colour',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: colors.map((color) {
                  final selected = answers.color == color;
                  return ChoiceChip(
                    label: Text(color),
                    selected: selected,
                    onSelected: (isSel) {
                      ref
                          .read(visualSearchControllerProvider.notifier)
                          .updateAnswers(
                            answers.copyWith(
                              color: isSel ? color : null,
                              clearColor: !isSel,
                            ),
                          );
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                '5. Optional note',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                key: const Key('visual_search_note_field'),
                controller: _noteController,
                maxLength: 120,
                decoration: const InputDecoration(
                  hintText: 'e.g. Cotton fabric or festive gift wrapping',
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              ElevatedButton(
                key: const Key('visual_search_submit_button'),
                onPressed: state.imageBytes == null ? null : _submit,
                child: const Text('Find matching products'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BudgetPreset {
  const _BudgetPreset({
    required this.label,
    required this.minPaise,
    required this.maxPaise,
  });

  final String label;
  final int? minPaise;
  final int? maxPaise;
}
