import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/app_exception.dart';
import '../domain/auth_repository.dart';
import 'google_sign_in_service.dart';

/// Supabase-backed implementation of [AuthRepository].
///
/// Normal logout uses [SignOutScope.local] so other devices' sessions are not
/// invalidated. Never logs OTPs, tokens, or phone numbers.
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
  Future<SignOutResult> signOut() async {
    AppException? googleError;
    AppException? localError;

    try {
      await _googleSignInService.signOut();
    } catch (error) {
      googleError = ErrorMapper.map(error);
    }

    try {
      await _auth.signOut(scope: SignOutScope.local);
    } catch (error) {
      localError = ErrorMapper.map(error);
    }

    if (localError == null &&
        (_auth.currentSession != null || _auth.currentUser != null)) {
      localError = const AuthFailure(
        'Could not clear your local session on this device. Please try again.',
      );
    }

    return SignOutResult(
      googleError: googleError,
      localError: localError,
    );
  }
}
