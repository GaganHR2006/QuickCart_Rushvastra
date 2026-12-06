import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/supabase_providers.dart';
import '../data/google_sign_in_service.dart';
import '../data/supabase_auth_repository.dart';
import '../domain/auth_repository.dart';

final googleSignInServiceProvider = Provider<GoogleSignInService>((ref) {
  return GoogleSignInService();
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  final googleService = ref.watch(googleSignInServiceProvider);
  return SupabaseAuthRepository(client.auth, googleService);
});

/// Emits Supabase [AuthState] changes for session persistence and routing.
final authStateProvider = StreamProvider<AuthState>((ref) {
  final repo = ref.watch(authRepositoryProvider);
  return repo.authStateChanges;
});

/// Current authenticated [User], or `null` when signed out.
final currentUserProvider = Provider<User?>((ref) {
  ref.watch(authStateProvider);
  return ref.watch(authRepositoryProvider).currentUser;
});

/// Holds a short, user-readable notice on `/login` (e.g., expired session or
/// Google sign-out warning).
class AuthNoticeController extends Notifier<String?> {
  @override
  String? build() {
    ref.listen(authStateProvider, (_, next) {
      final authState = next.value;
      if (authState?.event == AuthChangeEvent.signedOut &&
          authState?.signOutReason == SignOutReason.sessionExpired) {
        state = 'Your session expired. Please sign in again.';
      }
    });
    return null;
  }

  void setNotice(String? message) {
    state = message;
  }

  void clear() {
    state = null;
  }
}

final authNoticeProvider =
    NotifierProvider<AuthNoticeController, String?>(AuthNoticeController.new);

/// Manages authentication actions (OTP send/verify, Google sign-in, logout).
class AuthController extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  Future<bool> sendPhoneOtp(String e164Phone) async {
    ref.read(authNoticeProvider.notifier).clear();
    state = const AsyncLoading();
    final result = await AsyncValue.guard(
      () => ref.read(authRepositoryProvider).sendPhoneOtp(e164Phone),
    );
    state = result;
    return !result.hasError;
  }

  Future<bool> verifyPhoneOtp({
    required String e164Phone,
    required String token,
  }) async {
    ref.read(authNoticeProvider.notifier).clear();
    state = const AsyncLoading();
    final result = await AsyncValue.guard(
      () => ref
          .read(authRepositoryProvider)
          .verifyPhoneOtp(e164Phone: e164Phone, token: token),
    );
    state = result;
    return !result.hasError;
  }

  Future<bool> signInWithGoogle() async {
    ref.read(authNoticeProvider.notifier).clear();
    state = const AsyncLoading();
    final result = await AsyncValue.guard(
      () => ref.read(authRepositoryProvider).signInWithGoogle(),
    );
    state = result;
    return !result.hasError;
  }

  Future<void> signOut() async {
    state = const AsyncLoading();
    try {
      final result = await ref.read(authRepositoryProvider).signOut();
      if (!result.isLocallySignedOut) {
        state = AsyncError(result.localError!, StackTrace.current);
        return;
      }
      if (result.googleError != null) {
        ref.read(authNoticeProvider.notifier).setNotice(
              'Signed out of QuickCart. Google account session could not be cleared.',
            );
      }
      state = const AsyncData(null);
    } catch (error, stackTrace) {
      state = AsyncError(error, stackTrace);
    }
  }

  void clearError() {
    if (state.hasError) {
      state = const AsyncData(null);
    }
  }
}

final authControllerProvider =
    NotifierProvider<AuthController, AsyncValue<void>>(AuthController.new);
