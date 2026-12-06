import 'package:google_sign_in/google_sign_in.dart';

import '../../../core/config/app_config.dart';
import '../../../core/errors/app_exception.dart';

/// Thin wrapper around `google_sign_in` v7.2+ for native ID-token retrieval.
class GoogleSignInService {
  GoogleSignInService({GoogleSignIn? googleSignIn})
      : _googleSignIn = googleSignIn ?? GoogleSignIn.instance;

  final GoogleSignIn _googleSignIn;
  bool _initialized = false;

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    if (AppConfig.googleWebClientId.isEmpty) {
      throw const AuthFailure(
        'Google sign-in is not configured yet (missing GOOGLE_WEB_CLIENT_ID).',
      );
    }
    await _googleSignIn.initialize(
      clientId: AppConfig.googleIosClientId.isEmpty
          ? null
          : AppConfig.googleIosClientId,
      serverClientId: AppConfig.googleWebClientId,
    );
    _initialized = true;
  }

  /// Launches the native Google Sign-In sheet and returns the Google ID token.
  Future<String> authenticateForIdToken() async {
    await _ensureInitialized();
    final account = await _googleSignIn.authenticate();
    final idToken = account.authentication.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw const AuthFailure(
        'Google sign-in did not return an ID token. '
        'Verify GOOGLE_WEB_CLIENT_ID configuration.',
      );
    }
    return idToken;
  }

  Future<void> signOut() async {
    if (!_initialized) return;
    await _googleSignIn.signOut();
  }
}
