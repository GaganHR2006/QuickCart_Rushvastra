import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/app_exception.dart';
import '../domain/profile.dart';
import '../domain/profile_repository.dart';

/// Supabase-backed implementation of [ProfileRepository].
///
/// Respects Phase 1 column-level grants: never inserts `profiles` from client
/// and only updates `full_name` and `avatar_url`.
class SupabaseProfileRepository implements ProfileRepository {
  SupabaseProfileRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<Profile?> fetchCurrentProfile() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return null;

    try {
      final data = await _client
          .from('profiles')
          .select('id, role, full_name, phone, email, avatar_url')
          .eq('id', userId)
          .maybeSingle();

      if (data == null) return null;
      return Profile.fromMap(data);
    } catch (error) {
      throw ErrorMapper.map(error);
    }
  }

  @override
  Future<Profile> updateProfile({
    required String fullName,
    String? avatarUrl,
  }) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw const AuthFailure('You must be signed in to update your profile.');
    }

    try {
      final payload = <String, dynamic>{
        'full_name': fullName.trim(),
        'avatar_url': ?avatarUrl,
      };

      final data = await _client
          .from('profiles')
          .update(payload)
          .eq('id', userId)
          .select('id, role, full_name, phone, email, avatar_url')
          .single();

      return Profile.fromMap(data);
    } catch (error) {
      throw ErrorMapper.map(error);
    }
  }
}
