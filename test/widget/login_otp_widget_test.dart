import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:quickcart/core/errors/app_exception.dart';
import 'package:quickcart/features/authentication/domain/auth_repository.dart';
import 'package:quickcart/features/authentication/presentation/auth_providers.dart';
import 'package:quickcart/features/authentication/presentation/login_screen.dart';
import 'package:quickcart/features/authentication/presentation/otp_verification_screen.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

void main() {
  late MockAuthRepository mockAuthRepo;

  setUp(() {
    mockAuthRepo = MockAuthRepository();
    when(() => mockAuthRepo.authStateChanges)
        .thenAnswer((_) => const Stream.empty());
    when(() => mockAuthRepo.currentUser).thenReturn(null);
  });

  testWidgets('LoginScreen validates phone and invokes Google sign-in',
      (tester) async {
    when(() => mockAuthRepo.signInWithGoogle()).thenAnswer((_) async {});

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepo),
        ],
        child: const MaterialApp(home: LoginScreen()),
      ),
    );

    // Invalid empty phone shows validation error
    await tester.tap(find.byKey(const Key('login_send_otp_button')));
    await tester.pumpAndSettle();
    expect(find.text('Mobile number is required.'), findsOneWidget);
    verifyNever(() => mockAuthRepo.sendPhoneOtp(any()));

    // Tap Google button invokes signInWithGoogle
    await tester.tap(find.byKey(const Key('login_google_button')));
    await tester.pumpAndSettle();
    verify(() => mockAuthRepo.signInWithGoogle()).called(1);
  });

  testWidgets('OtpVerificationScreen verifies OTP and shows error on failure',
      (tester) async {
    when(
      () => mockAuthRepo.verifyPhoneOtp(
        e164Phone: '+919876543210',
        token: '123456',
      ),
    ).thenThrow(
      const AuthFailure(
        'Invalid or expired OTP. Please check the code and try again.',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepo),
        ],
        child: const MaterialApp(
          home: OtpVerificationScreen(
            e164Phone: '+919876543210',
            cooldownSeconds: 0,
          ),
        ),
      ),
    );

    await tester.enterText(find.byKey(const Key('otp_code_field')), '123456');
    await tester.tap(find.byKey(const Key('otp_verify_button')));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Invalid or expired OTP. Please check the code and try again.',
      ),
      findsOneWidget,
    );
  });
}
