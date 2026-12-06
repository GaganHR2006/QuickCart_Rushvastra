import 'profile.dart';

/// Contract for reading and updating the signed-in customer's profile.
abstract class ProfileRepository {
  Future<Profile?> fetchCurrentProfile();

  /// Updates only `full_name` and optionally `avatar_url` (per column grants).
  Future<Profile> updateProfile({
    required String fullName,
    String? avatarUrl,
  });
}
