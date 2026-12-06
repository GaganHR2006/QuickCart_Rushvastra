import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/app_exception.dart';

/// Outcome of [AuthRepository.signOut], capturing Google and local
/// sign-out errors independently.
class SignOutResult {
  const SignOutResult({
    this.googleError,
    this.localError,
  });

  final AppException? googleError;
  final AppException? localError;

  bool get hasWarnings =>
      googleError != null || localError != null;

  bool get isLocallySignedOut => localError == null;
}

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
  Future<SignOutResult> signOut();
}
