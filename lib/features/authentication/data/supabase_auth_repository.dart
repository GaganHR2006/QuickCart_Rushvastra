import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/app_exception.dart';
import '../domain/auth_repository.dart';
import 'google_sign_in_service.dart';

/// Supabase-backed implementation of [AuthRepository].
///
/// Never logs OTPs, tokens, or phone numbers.
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this._auth, this._googleSignInService);

  final GoTrueClient _auth;
  final GoogleSignInService _googleSignInService;

  @override
  Stream<AuthState> get authStateChanges => _auth.onAuthStateChange;

  @override
  User? get currentUser => _auth.currentUser;

  @override
  Session? get currentSession => _auth.currentSession;

  @override
  Future<void> sendPhoneOtp(String e164Phone) async {
    try {
      await _auth.signInWithOtp(phone: e164Phone);
    } catch (error) {
      throw ErrorMapper.map(error);
    }
  }

  @override
  Future<void> verifyPhoneOtp({
    required String e164Phone,
    required String token,
  }) async {
    try {
      await _auth.verifyOTP(
        phone: e164Phone,
        token: token,
        type: OtpType.sms,
      );
    } catch (error) {
      throw ErrorMapper.map(error);
    }
  }

  @override
  Future<void> signInWithGoogle() async {
    try {
      final idToken = await _googleSignInService.authenticateForIdToken();
      await _auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
      );
    } catch (error) {
      throw ErrorMapper.map(error);
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _googleSignInService.signOut();
      await _auth.signOut();
    } catch (error) {
      throw ErrorMapper.map(error);
    }
  }
}
