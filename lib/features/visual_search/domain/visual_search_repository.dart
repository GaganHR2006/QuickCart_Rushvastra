import 'dart:typed_data';

import '../domain/visual_search_models.dart';

/// Repository contract for Phase 4 Visual Search MVP.
abstract class VisualSearchRepository {
  Future<VisualSearchSubmission> submitVisualSearchRequest({
    required Uint8List jpegBytes,
    required VisualSearchAnswers answers,
    String? requestId,
  });
}
