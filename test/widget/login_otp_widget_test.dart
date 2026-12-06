import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:quickcart/app.dart';
import 'package:quickcart/core/errors/app_exception.dart';
import 'package:quickcart/features/addresses/domain/address.dart';
import 'package:quickcart/features/addresses/domain/address_repository.dart';
import 'package:quickcart/features/addresses/presentation/address_providers.dart';
import 'package:quickcart/features/authentication/domain/auth_repository.dart';
import 'package:quickcart/features/authentication/presentation/auth_providers.dart';
import 'package:quickcart/features/authentication/presentation/login_screen.dart';
import 'package:quickcart/features/authentication/presentation/otp_verification_screen.dart';
import 'package:quickcart/features/profile/domain/profile.dart';
import 'package:quickcart/features/profile/domain/profile_repository.dart';
import 'package:quickcart/features/profile/presentation/profile_providers.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

class MockProfileRepository extends Mock implements ProfileRepository {}

class MockAddressRepository extends Mock implements AddressRepository {}

class FakeUser extends Fake implements User {
  @override
  String get id => 'user-123';
}

class FakeSession extends Fake implements Session {
  @override
  User get user => FakeUser();
}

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

    await tester.tap(find.byKey(const Key('login_send_otp_button')));
    await tester.pumpAndSettle();
    expect(find.text('Mobile number is required.'), findsOneWidget);
    verifyNever(() => mockAuthRepo.sendPhoneOtp(any()));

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

  testWidgets('Successful OTP verification navigates from /otp to /home',
      (tester) async {
    var streamSubscribed = false;
    final authStream = StreamController<AuthState>.broadcast(
      onListen: () => streamSubscribed = true,
    );
    User? currentUser;

    final mockProfileRepo = MockProfileRepository();
    final mockAddressRepo = MockAddressRepository();

    when(() => mockAuthRepo.authStateChanges)
        .thenAnswer((_) => authStream.stream);
    when(() => mockAuthRepo.currentUser).thenAnswer((_) => currentUser);
    when(() => mockAuthRepo.sendPhoneOtp('+919876543210'))
        .thenAnswer((_) async {});
    when(
      () => mockAuthRepo.verifyPhoneOtp(
        e164Phone: '+919876543210',
        token: '123456',
      ),
    ).thenAnswer((_) async {
      expect(streamSubscribed, isTrue);
      currentUser = FakeUser();
      authStream.add(AuthState(AuthChangeEvent.signedIn, FakeSession()));
    });

    when(() => mockProfileRepo.fetchCurrentProfile()).thenAnswer(
      (_) async => const Profile(
        id: 'user-123',
        role: 'customer',
        fullName: 'Aarav Sharma',
      ),
    );
    when(() => mockAddressRepo.fetchAddresses()).thenAnswer(
      (_) async => const [
        Address(
          id: 'addr-1',
          userId: 'user-123',
          label: 'Home',
          recipientName: 'Aarav Sharma',
          phone: '+919876543210',
          houseDetails: 'Flat 101',
          street: '12th Main',
          locality: 'Indiranagar',
          city: 'Bengaluru',
          state: 'Karnataka',
          postalCode: '560038',
          isDefault: true,
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepo),
          profileRepositoryProvider.overrideWithValue(mockProfileRepo),
          addressRepositoryProvider.overrideWithValue(mockAddressRepo),
        ],
        child: const QuickCartApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Starts at /login with auth-state stream subscribed
    expect(streamSubscribed, isTrue);
    expect(find.byKey(const Key('login_phone_field')), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('login_phone_field')),
      '9876543210',
    );
    await tester.tap(find.byKey(const Key('login_send_otp_button')));
    await tester.pumpAndSettle();

    verify(() => mockAuthRepo.sendPhoneOtp('+919876543210')).called(1);

    // Navigated to /otp
    expect(find.byKey(const Key('otp_code_field')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('otp_code_field')), '123456');
    await tester.tap(find.byKey(const Key('otp_verify_button')));
    await tester.pumpAndSettle();

    verify(
      () => mockAuthRepo.verifyPhoneOtp(
        e164Phone: '+919876543210',
        token: '123456',
      ),
    ).called(1);
    verify(() => mockProfileRepo.fetchCurrentProfile())
        .called(greaterThanOrEqualTo(1));
    verify(() => mockAddressRepo.fetchAddresses())
        .called(greaterThanOrEqualTo(1));

    // Navigated to /home with fetched profile and default address
    expect(find.text('Welcome, Aarav Sharma'), findsOneWidget);
    expect(
      find.text(
        'Home: Flat 101, 12th Main, Indiranagar, Bengaluru, Karnataka - 560038',
      ),
      findsOneWidget,
    );

    await authStream.close();
  });
}
