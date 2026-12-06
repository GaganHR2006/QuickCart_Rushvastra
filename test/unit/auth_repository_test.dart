import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:quickcart/core/errors/app_exception.dart';
import 'package:quickcart/features/authentication/data/google_sign_in_service.dart';
import 'package:quickcart/features/authentication/data/supabase_auth_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MockGoTrueClient extends Mock implements GoTrueClient {}

class MockGoogleSignInService extends Mock implements GoogleSignInService {}

class FakeAuthResponse extends Fake implements AuthResponse {}

void main() {
  late MockGoTrueClient mockAuth;
  late MockGoogleSignInService mockGoogle;
  late SupabaseAuthRepository repository;

  setUpAll(() {
    registerFallbackValue(OtpType.sms);
    registerFallbackValue(OAuthProvider.google);
  });

  setUp(() {
    mockAuth = MockGoTrueClient();
    mockGoogle = MockGoogleSignInService();
    repository = SupabaseAuthRepository(mockAuth, mockGoogle);
  });

  group('SupabaseAuthRepository', () {
    test('sendPhoneOtp delegates to GoTrueClient.signInWithOtp', () async {
      when(() => mockAuth.signInWithOtp(phone: '+919876543210'))
          .thenAnswer((_) async {});

      await repository.sendPhoneOtp('+919876543210');

      verify(() => mockAuth.signInWithOtp(phone: '+919876543210')).called(1);
    });

    test('verifyPhoneOtp delegates to GoTrueClient.verifyOTP', () async {
      when(
        () => mockAuth.verifyOTP(
          phone: '+919876543210',
          token: '123456',
          type: OtpType.sms,
        ),
      ).thenAnswer((_) async => FakeAuthResponse());

      await repository.verifyPhoneOtp(
        e164Phone: '+919876543210',
        token: '123456',
      );

      verify(
        () => mockAuth.verifyOTP(
          phone: '+919876543210',
          token: '123456',
          type: OtpType.sms,
        ),
      ).called(1);
    });

    test('verifyPhoneOtp maps invalid OTP AuthException to AuthFailure',
        () async {
      when(
        () => mockAuth.verifyOTP(
          phone: '+919876543210',
          token: '000000',
          type: OtpType.sms,
        ),
      ).thenThrow(const AuthException('Token has expired or is invalid'));

      expect(
        () => repository.verifyPhoneOtp(
          e164Phone: '+919876543210',
          token: '000000',
        ),
        throwsA(isA<AuthFailure>()),
      );
    });

    test('signInWithGoogle exchanges native ID token with Supabase', () async {
      when(() => mockGoogle.authenticateForIdToken())
          .thenAnswer((_) async => 'mock-id-token');
      when(
        () => mockAuth.signInWithIdToken(
          provider: OAuthProvider.google,
          idToken: 'mock-id-token',
        ),
      ).thenAnswer((_) async => FakeAuthResponse());

      await repository.signInWithGoogle();

      verify(() => mockGoogle.authenticateForIdToken()).called(1);
      verify(
        () => mockAuth.signInWithIdToken(
          provider: OAuthProvider.google,
          idToken: 'mock-id-token',
        ),
      ).called(1);
    });

    test('signInWithGoogle maps canceled GoogleSignInException to CancelledFailure',
        () async {
      when(() => mockGoogle.authenticateForIdToken()).thenThrow(
        const GoogleSignInException(
          code: GoogleSignInExceptionCode.canceled,
          description: 'User cancelled',
        ),
      );

      expect(
        () => repository.signInWithGoogle(),
        throwsA(isA<CancelledFailure>()),
      );
    });

    test('signOut clears both GoogleSignInService and GoTrueClient', () async {
      when(() => mockGoogle.signOut()).thenAnswer((_) async {});
      when(() => mockAuth.signOut()).thenAnswer((_) async {});

      await repository.signOut();

      verify(() => mockGoogle.signOut()).called(1);
      verify(() => mockAuth.signOut()).called(1);
    });
  });
}
