import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/supabase_providers.dart';
import '../../products/domain/product.dart';
import '../../products/presentation/catalog_providers.dart';
import '../data/image_picker_service.dart';
import '../data/supabase_visual_search_repository.dart';
import '../data/visual_search_image_processor.dart';
import '../domain/visual_search_models.dart';
import '../domain/visual_search_repository.dart';

final imagePickerServiceProvider = Provider<ImagePickerService>((ref) {
  return ImagePickerService();
});

final visualSearchImageProcessorProvider =
    Provider<VisualSearchImageProcessor>((ref) {
  return const VisualSearchImageProcessor();
});

final visualSearchRepositoryProvider = Provider<VisualSearchRepository>((ref) {
  return SupabaseVisualSearchRepository(ref.watch(supabaseClientProvider));
});

/// Holds the active photo, category/filter answers, and search results so
/// upload/network failures never discard the user's filter answers.
class VisualSearchFlowState {
  const VisualSearchFlowState({
    this.imageBytes,
    this.answers = const VisualSearchAnswers(),
    this.lastSubmission,
    this.results = const AsyncData<List<Product>?>(null),
  });

  final Uint8List? imageBytes;
  final VisualSearchAnswers answers;
  final VisualSearchSubmission? lastSubmission;
  final AsyncValue<List<Product>?> results;

  VisualSearchFlowState copyWith({
    Uint8List? imageBytes,
    bool clearImage = false,
    VisualSearchAnswers? answers,
    VisualSearchSubmission? lastSubmission,
    bool clearSubmission = false,
    AsyncValue<List<Product>?>? results,
  }) {
    return VisualSearchFlowState(
      imageBytes: clearImage ? null : (imageBytes ?? this.imageBytes),
      answers: answers ?? this.answers,
      lastSubmission:
          clearSubmission ? null : (lastSubmission ?? this.lastSubmission),
      results: results ?? this.results,
    );
  }
}

class VisualSearchController extends Notifier<VisualSearchFlowState> {
  @override
  VisualSearchFlowState build() => const VisualSearchFlowState();

  void startWithPhoto(Uint8List cleanJpegBytes) {
    state = VisualSearchFlowState(
      imageBytes: cleanJpegBytes,
      answers: const VisualSearchAnswers(),
      results: const AsyncData<List<Product>?>(null),
    );
  }

  void updateAnswers(VisualSearchAnswers answers) {
    state = state.copyWith(answers: answers);
  }

  Future<bool> submitAndFindMatches() async {
    final bytes = state.imageBytes;
    if (bytes == null) return false;

    state = state.copyWith(results: const AsyncLoading());

    try {
      // Upload photo + record customer_requests if not already uploaded for
      // this photo/filter combination, or retry if previous upload failed.
      final submission = await ref
          .read(visualSearchRepositoryProvider)
          .submitVisualSearchRequest(
            jpegBytes: bytes,
            answers: state.answers,
          );

      final stores = await ref.read(serviceableStoresProvider.future);
      final storeIds = stores.map((s) => s.storeId).toList();

      final products = await ref.read(catalogRepositoryProvider).fetchProducts(
            filter: state.answers.toCatalogFilter(),
            serviceableStoreIds: storeIds,
          );

      state = state.copyWith(
        lastSubmission: submission,
        results: AsyncData<List<Product>?>(products),
      );
      return true;
    } catch (error, stackTrace) {
      // Preserve imageBytes and answers so Retry works without re-entry.
      state = state.copyWith(
        results: AsyncError<List<Product>?>(error, stackTrace),
      );
      return false;
    }
  }

  void reset() {
    state = const VisualSearchFlowState();
  }
}

final visualSearchControllerProvider =
    NotifierProvider<VisualSearchController, VisualSearchFlowState>(
  VisualSearchController.new,
);
