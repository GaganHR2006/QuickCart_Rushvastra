import 'package:supabase_flutter/supabase_flutter.dart';

/// Contract for customer authentication operations.
abstract class AuthRepository {
  Stream<AuthState> get authStateChanges;
  User? get currentUser;
  Session? get currentSession;

  Future<void> sendPhoneOtp(String e164Phone);
  Future<void> verifyPhoneOtp({
    required String e164Phone,
    required String token,
  });
  Future<void> signInWithGoogle();
  Future<void> signOut();
}
