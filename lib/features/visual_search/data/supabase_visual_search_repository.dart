import 'dart:math';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/app_exception.dart';
import '../domain/visual_search_models.dart';
import '../domain/visual_search_repository.dart';

/// Supabase-backed [VisualSearchRepository].
///
/// Uploads stripped JPEGs to `visual-search-queries/<auth.uid()>/<request_id>.jpg`
/// and inserts `customer_requests` using only the Phase 1 granted columns:
/// `(user_id, storage_path, filters)`.
class SupabaseVisualSearchRepository implements VisualSearchRepository {
  SupabaseVisualSearchRepository(this._client);

  final SupabaseClient _client;
  static const String bucketId = 'visual-search-queries';

  static String _generateUuidV4() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final h = bytes.map(hex).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-'
        '${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20, 32)}';
  }

  @override
  Future<VisualSearchSubmission> submitVisualSearchRequest({
    required Uint8List jpegBytes,
    required VisualSearchAnswers answers,
    String? requestId,
  }) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw const AuthFailure('Please sign in to use visual search.');
    }

    final resolvedRequestId = requestId ?? _generateUuidV4();
    final storagePath = '$userId/$resolvedRequestId.jpg';

    try {
      await _client.storage.from(bucketId).uploadBinary(
            storagePath,
            jpegBytes,
            fileOptions: const FileOptions(
              contentType: 'image/jpeg',
              upsert: false,
            ),
          );

      await _client.from('customer_requests').insert({
        'user_id': userId,
        'storage_path': storagePath,
        'filters': answers.toFiltersJson(),
      });

      return VisualSearchSubmission(
        requestId: resolvedRequestId,
        storagePath: storagePath,
        imageBytes: jpegBytes,
        answers: answers,
      );
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }
}
