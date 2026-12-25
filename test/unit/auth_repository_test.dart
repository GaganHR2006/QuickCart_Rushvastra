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

class FakeUser extends Fake implements User {
  @override
  String get id => 'user-123';
}

class FakeSession extends Fake implements Session {
  @override
  User get user => FakeUser();
}

void main() {
  late MockGoTrueClient mockAuth;
  late MockGoogleSignInService mockGoogle;
  late SupabaseAuthRepository repository;

  setUpAll(() {
    registerFallbackValue(OtpType.sms);
    registerFallbackValue(OAuthProvider.google);
    registerFallbackValue(SignOutScope.local);
  });

  setUp(() {
    mockAuth = MockGoTrueClient();
    mockGoogle = MockGoogleSignInService();
    when(() => mockAuth.currentSession).thenReturn(null);
    when(() => mockAuth.currentUser).thenReturn(null);
    repository = SupabaseAuthRepository(mockAuth, mockGoogle);
  });

  group('SupabaseAuthRepository & ErrorMapper', () {
    test('sendPhoneOtp delegates to GoTrueClient.signInWithOtp', () async {
      when(() => mockAuth.signInWithOtp(phone: '+919876543210'))
          .thenAnswer((_) async {});

      await repository.sendPhoneOtp('+919876543210');

      verify(() => mockAuth.signInWithOtp(phone: '+919876543210')).called(1);
    });

    test('a certificate date error gives clock guidance without retrying',
        () async {
      when(() => mockAuth.signInWithOtp(phone: '+919876543210')).thenThrow(
        AuthRetryableFetchException(
          message: 'HandshakeException: CERTIFICATE_VERIFY_FAILED: '
              'certificate is not yet valid (internal detail)',
        ),
      );

      await expectLater(
        repository.sendPhoneOtp('+919876543210'),
        throwsA(
          isA<NetworkFailure>()
              .having((e) => e.message, 'guidance', contains('date and time'))
              .having((e) => e.message, 'privacy', isNot(contains('internal'))),
        ),
      );
      verify(() => mockAuth.signInWithOtp(phone: '+919876543210')).called(1);
    });

    test('unrelated TLS failures do not suggest a clock issue', () {
      final error = AuthRetryableFetchException(
        message: 'CERTIFICATE_VERIFY_FAILED: unable to get local issuer',
      );
      expect(ErrorMapper.map(error).message, isNot(contains('date and time')));
    });

    test('an SMS provider failure stays private and does not retry', () async {
      when(() => mockAuth.signInWithOtp(phone: '+919876543210')).thenThrow(
        const AuthException(
          'Invalid token for provider, recipient +919876543210',
          code: 'sms_send_failed',
        ),
      );

      await expectLater(
        repository.sendPhoneOtp('+919876543210'),
        throwsA(
          isA<AuthFailure>().having(
            (error) => error.message,
            'safe message',
            'We couldn’t send your verification SMS. Please try again later.',
          ),
        ),
      );
      verify(() => mockAuth.signInWithOtp(phone: '+919876543210')).called(1);
    });

    test('phone errors are recognized without English server messages', () {
      AppException mapped(String code) =>
          ErrorMapper.map(AuthException('Server detail', code: code));

      expect(mapped('otp_expired'), isA<InvalidOtpFailure>());
      expect(mapped('phone_provider_disabled').message, contains('unavailable'));
      for (final code in ['over_sms_send_rate_limit', 'over_request_rate_limit']) {
        expect(mapped(code).message, contains('Too many attempts'));
      }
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

    test('verifyPhoneOtp maps invalid OTP AuthException to InvalidOtpFailure',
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
        throwsA(isA<InvalidOtpFailure>()),
      );
    });

    test('ErrorMapper never exposes raw Supabase AuthException messages', () {
      final mapped = ErrorMapper.map(
        const AuthException('internal jwt secret mismatch detail'),
      );
      expect(mapped, isA<AuthFailure>());
      expect(mapped.message, isNot(contains('jwt secret')));
      expect(
        mapped.message,
        'Authentication could not be completed. Please try again.',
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

    test('signOut clears both GoogleSignInService and GoTrueClient using SignOutScope.local',
        () async {
      when(() => mockGoogle.signOut()).thenAnswer((_) async {});
      when(() => mockAuth.signOut(scope: SignOutScope.local))
          .thenAnswer((_) async {});

      final result = await repository.signOut();

      expect(result.hasWarnings, isFalse);
      expect(result.isLocallySignedOut, isTrue);
      verify(() => mockGoogle.signOut()).called(1);
      verify(() => mockAuth.signOut(scope: SignOutScope.local)).called(1);
      verifyNever(() => mockAuth.signOut(scope: SignOutScope.global));
    });

    test('signOut still attempts Supabase local signOut when Google signOut throws',
        () async {
      when(() => mockGoogle.signOut()).thenThrow(Exception('Google SDK error'));
      when(() => mockAuth.signOut(scope: SignOutScope.local))
          .thenAnswer((_) async {});

      final result = await repository.signOut();

      expect(result.googleError, isNotNull);
      expect(result.localError, isNull);
      expect(result.hasWarnings, isTrue);
      expect(result.isLocallySignedOut, isTrue);
      verify(() => mockAuth.signOut(scope: SignOutScope.local)).called(1);
    });

    test('signOut captures localError when SignOutScope.local throws', () async {
      when(() => mockGoogle.signOut()).thenAnswer((_) async {});
      when(() => mockAuth.signOut(scope: SignOutScope.local))
          .thenThrow(Exception('Storage failure'));

      final result = await repository.signOut();

      expect(result.localError, isNotNull);
      expect(result.hasWarnings, isTrue);
      expect(result.isLocallySignedOut, isFalse);
    });

    test('signOut sets localError if session or user remains non-null', () async {
      when(() => mockGoogle.signOut()).thenAnswer((_) async {});
      when(() => mockAuth.signOut(scope: SignOutScope.local))
          .thenAnswer((_) async {});
      when(() => mockAuth.currentSession).thenReturn(FakeSession());
      when(() => mockAuth.currentUser).thenReturn(FakeUser());

      final result = await repository.signOut();

      expect(result.localError, isNotNull);
      expect(result.hasWarnings, isTrue);
      expect(result.isLocallySignedOut, isFalse);
    });
  });
}
