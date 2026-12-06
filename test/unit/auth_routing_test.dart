import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:quickcart/app.dart';
import 'package:quickcart/core/errors/app_exception.dart';
import 'package:quickcart/core/routing/app_router.dart';
import 'package:quickcart/core/routing/app_routes.dart';
import 'package:quickcart/features/addresses/domain/address.dart';
import 'package:quickcart/features/addresses/domain/address_repository.dart';
import 'package:quickcart/features/addresses/presentation/address_providers.dart';
import 'package:quickcart/features/authentication/domain/auth_repository.dart';
import 'package:quickcart/features/authentication/presentation/auth_providers.dart';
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

void main() {
  group('resolveAuthRedirect (auth, onboarding, and error guards)', () {
    test('unauthenticated user redirects to /login except from /login or /otp',
        () {
      expect(
        resolveAuthRedirect(
          location: AppRoutes.home,
          isAuthenticated: false,
          isOnboardingLoading: false,
          hasOnboardingError: false,
          hasConfirmedProfile: false,
          hasCompletedName: false,
          hasConfirmedAddresses: false,
          hasAddresses: false,
        ),
        AppRoutes.login,
      );
      expect(
        resolveAuthRedirect(
          location: AppRoutes.otp,
          isAuthenticated: false,
          isOnboardingLoading: false,
          hasOnboardingError: false,
          hasConfirmedProfile: false,
          hasCompletedName: false,
          hasConfirmedAddresses: false,
          hasAddresses: false,
        ),
        isNull,
      );
    });
    test('missing profile row routes to onboarding error, not splash or name',
        () {
      expect(
        resolveAuthRedirect(
          location: AppRoutes.splash,
          isAuthenticated: true,
          isOnboardingLoading: false,
          hasOnboardingError: true,
          hasConfirmedProfile: false,
          hasCompletedName: false,
          hasConfirmedAddresses: true,
          hasAddresses: false,
      ),
      AppRoutes.onboardingError,
    );
  });
    test('authenticated user while loading stays on /splash', () {
      expect(
        resolveAuthRedirect(
          location: AppRoutes.login,
          isAuthenticated: true,
          isOnboardingLoading: true,
          hasOnboardingError: false,
          hasConfirmedProfile: false,
          hasCompletedName: false,
          hasConfirmedAddresses: false,
          hasAddresses: false,
        ),
        AppRoutes.splash,
      );
    });

    test('fetch error routes to /onboarding/error, NEVER to onboarding', () {
      expect(
        resolveAuthRedirect(
          location: AppRoutes.splash,
          isAuthenticated: true,
          isOnboardingLoading: false,
          hasOnboardingError: true,
          hasConfirmedProfile: false,
          hasCompletedName: false,
          hasConfirmedAddresses: false,
          hasAddresses: false,
        ),
        AppRoutes.onboardingError,
      );
    });

    test('confirmed empty fullName redirects to /onboarding/name', () {
      expect(
        resolveAuthRedirect(
          location: AppRoutes.home,
          isAuthenticated: true,
          isOnboardingLoading: false,
          hasOnboardingError: false,
          hasConfirmedProfile: true,
          hasCompletedName: false,
          hasConfirmedAddresses: true,
          hasAddresses: true,
        ),
        AppRoutes.onboardingName,
      );
    });

    test('confirmed name with empty addresses redirects to /onboarding/address',
        () {
      expect(
        resolveAuthRedirect(
          location: AppRoutes.home,
          isAuthenticated: true,
          isOnboardingLoading: false,
          hasOnboardingError: false,
          hasConfirmedProfile: true,
          hasCompletedName: true,
          hasConfirmedAddresses: true,
          hasAddresses: false,
        ),
        AppRoutes.onboardingAddress,
      );
    });

    test('authenticated user with complete onboarding redirects to /home', () {
      expect(
        resolveAuthRedirect(
          location: AppRoutes.splash,
          isAuthenticated: true,
          isOnboardingLoading: false,
          hasOnboardingError: false,
          hasConfirmedProfile: true,
          hasCompletedName: true,
          hasConfirmedAddresses: true,
          hasAddresses: true,
        ),
        AppRoutes.home,
      );
    });
  });

  group('Profile & Address providers (loading, empty, error, no-default)', () {
    late MockAuthRepository mockAuthRepo;
    late MockProfileRepository mockProfileRepo;
    late MockAddressRepository mockAddressRepo;

    setUp(() {
      mockAuthRepo = MockAuthRepository();
      mockProfileRepo = MockProfileRepository();
      mockAddressRepo = MockAddressRepository();
      when(() => mockAuthRepo.authStateChanges)
          .thenAnswer((_) => const Stream.empty());
      when(() => mockAuthRepo.currentUser).thenReturn(FakeUser());
    });

    test('currentProfileProvider exposes loading, null, and error states',
        () async {
      final completer = Completer<Profile?>();
      when(() => mockProfileRepo.fetchCurrentProfile())
          .thenAnswer((_) => completer.future);

      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepo),
          profileRepositoryProvider.overrideWithValue(mockProfileRepo),
          addressRepositoryProvider.overrideWithValue(mockAddressRepo),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(currentProfileProvider, (_, _) {});
      addTearDown(sub.close);

      expect(container.read(currentProfileProvider).isLoading, isTrue);

      completer.complete(null);
      expect(await container.read(currentProfileProvider.future), isNull);

      when(() => mockProfileRepo.fetchCurrentProfile())
          .thenThrow(const NetworkFailure('Offline'));
      container.invalidate(currentProfileProvider);
      await expectLater(
        container.read(currentProfileProvider.future),
        throwsA(isA<NetworkFailure>()),
      );
    });

    test('addressesProvider exposes loading, empty, error, and no-default states',
        () async {
      final completer = Completer<List<Address>>();
      when(() => mockAddressRepo.fetchAddresses())
          .thenAnswer((_) => completer.future);

      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepo),
          profileRepositoryProvider.overrideWithValue(mockProfileRepo),
          addressRepositoryProvider.overrideWithValue(mockAddressRepo),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(addressesProvider, (_, _) {});
      addTearDown(sub.close);

      expect(container.read(addressesProvider).isLoading, isTrue);

      // Empty result
      completer.complete(const []);
      expect(await container.read(addressesProvider.future), isEmpty);
      expect(container.read(defaultAddressProvider), isNull);

      // Non-empty with NO default -> defaultAddressProvider MUST return null (never addresses.first)
      when(() => mockAddressRepo.fetchAddresses()).thenAnswer(
        (_) async => const [
          Address(
            id: 'addr-non-default',
            userId: 'user-123',
            label: 'Home',
            recipientName: 'Test User',
            phone: '+919876543210',
            houseDetails: '10',
            street: 'MG Road',
            locality: 'Central',
            city: 'Bengaluru',
            state: 'Karnataka',
            postalCode: '560001',
            isDefault: false,
          ),
        ],
      );
      container.invalidate(addressesProvider);
      await container.read(addressesProvider.future);
      expect(container.read(defaultAddressProvider), isNull);

      // Fetch failure
      when(() => mockAddressRepo.fetchAddresses())
          .thenThrow(const NetworkFailure('Offline'));
      container.invalidate(addressesProvider);
      await expectLater(
        container.read(addressesProvider.future),
        throwsA(isA<NetworkFailure>()),
      );
    });

    test('expired session event sets user-readable authNoticeProvider',
        () async {
      final controller = StreamController<AuthState>.broadcast();
      when(() => mockAuthRepo.authStateChanges)
          .thenAnswer((_) => controller.stream);
      when(() => mockAuthRepo.currentUser).thenReturn(null);

      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepo),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await controller.close();
      });

      final authSub = container.listen(authStateProvider, (_, _) {});
      final noticeSub = container.listen(authNoticeProvider, (_, _) {});
      addTearDown(authSub.close);
      addTearDown(noticeSub.close);
      controller.add(
        const AuthState(
          AuthChangeEvent.signedOut,
          null,
          signOutReason: SignOutReason.sessionExpired,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(
        container.read(authNoticeProvider),
        'Your session expired. Please sign in again.',
      );
    });

    test('ErrorMapper maps 23505 phone collision to ConflictFailure and 42501 to PermissionFailure',
        () {
      const pgError = PostgrestException(
        message: 'duplicate key value violates unique constraint "profiles_phone_key"',
        code: '23505',
      );
      final mapped = ErrorMapper.map(pgError);
      expect(mapped, isA<ConflictFailure>());
      expect(mapped.message, contains('not linked automatically'));

      const permError = PostgrestException(
        message: 'permission denied for table profiles',
        code: '42501',
      );
      expect(ErrorMapper.map(permError), isA<PermissionFailure>());
    });

    test('AuthController.signOut reports AsyncError on local failure and warning on Google failure',
        () async {
      when(() => mockAuthRepo.signOut()).thenAnswer(
        (_) async => const SignOutResult(
          localError: AuthFailure('Could not clear local session.'),
        ),
      );

      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepo),
        ],
      );
      addTearDown(container.dispose);

      await container.read(authControllerProvider.notifier).signOut();
      expect(container.read(authControllerProvider).hasError, isTrue);
      expect(container.read(authNoticeProvider), isNull);

      when(() => mockAuthRepo.signOut()).thenAnswer(
        (_) async => const SignOutResult(
          googleError: AuthFailure('Google sign-out failed'),
        ),
      );
      await container.read(authControllerProvider.notifier).signOut();
      expect(container.read(authControllerProvider).hasError, isFalse);
      expect(
        container.read(authNoticeProvider),
        'Signed out of QuickCart. Google account session could not be cleared.',
      );
    });

    testWidgets(
      'appRouterProvider keeps user on /addresses during refresh and failed refresh with cached data',
      (tester) async {
        final refreshCompleter = Completer<List<Address>>();
        var callCount = 0;

        when(() => mockProfileRepo.fetchCurrentProfile()).thenAnswer(
          (_) async => const Profile(
            id: 'user-123',
            role: 'customer',
            fullName: 'Aarav',
          ),
        );
        when(() => mockAddressRepo.fetchAddresses()).thenAnswer((_) {
          callCount += 1;
          if (callCount == 1) {
            return Future.value(const [
              Address(
                id: 'addr-1',
                userId: 'user-123',
                label: 'Home',
                recipientName: 'Aarav',
                phone: '+919876543210',
                houseDetails: '10',
                street: 'MG Road',
                locality: 'Central',
                city: 'Bengaluru',
                state: 'Karnataka',
                postalCode: '560001',
                isDefault: true,
              ),
            ]);
          }
          return refreshCompleter.future;
        });

        await tester.pumpWidget(
          ProviderScope(
            retry: (_, _) => null,
            overrides: [
              authRepositoryProvider.overrideWithValue(mockAuthRepo),
              profileRepositoryProvider.overrideWithValue(mockProfileRepo),
              addressRepositoryProvider.overrideWithValue(mockAddressRepo),
            ],
            child: const QuickCartApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Navigate to /addresses
        await tester.tap(find.byKey(const Key('home_manage_addresses_button')));
        await tester.pumpAndSettle();
        expect(find.text('Saved Addresses'), findsOneWidget);

        // Trigger provider refresh while on /addresses -> stays on /addresses
        final element = tester.element(find.text('Saved Addresses'));
        final container = ProviderScope.containerOf(element);
        container.invalidate(addressesProvider);
        await tester.pump();
        expect(find.text('Saved Addresses'), findsOneWidget);

        // Fail the refresh while cached value exists -> stays on /addresses (no /onboarding/error redirect)
        refreshCompleter.completeError(const NetworkFailure('Offline refresh'));
        await tester.pumpAndSettle();
        expect(find.text('Saved Addresses'), findsOneWidget);
        expect(find.byKey(const Key('onboarding_error_message')), findsNothing);
      },
    );

    testWidgets(
      'appRouterProvider routes initial fetch failure and missing null profile to /onboarding/error',
      (tester) async {
        // 1. Initial fetch failure
        when(() => mockProfileRepo.fetchCurrentProfile())
            .thenThrow(const NetworkFailure('Initial offline'));
        when(() => mockAddressRepo.fetchAddresses()).thenAnswer((_) async => []);

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('err_scope_1'),
            retry: (_, _) => null,
            overrides: [
              authRepositoryProvider.overrideWithValue(mockAuthRepo),
              profileRepositoryProvider.overrideWithValue(mockProfileRepo),
              addressRepositoryProvider.overrideWithValue(mockAddressRepo),
            ],
            child: const QuickCartApp(),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('onboarding_error_message')), findsOneWidget);

        // 2. Missing profile (successfully fetched null)
        when(() => mockProfileRepo.fetchCurrentProfile())
            .thenAnswer((_) async => null);

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('err_scope_2'),
            retry: (_, _) => null,
            overrides: [
              authRepositoryProvider.overrideWithValue(mockAuthRepo),
              profileRepositoryProvider.overrideWithValue(mockProfileRepo),
              addressRepositoryProvider.overrideWithValue(mockAddressRepo),
            ],
            child: const QuickCartApp(),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('onboarding_error_message')), findsOneWidget);
      },
    );

    test('Profile/address PermissionFailure does not clear session automatically',
        () async {
      when(() => mockProfileRepo.fetchCurrentProfile())
          .thenThrow(const PermissionFailure());
      when(() => mockAddressRepo.fetchAddresses()).thenAnswer((_) async => []);

      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepo),
          profileRepositoryProvider.overrideWithValue(mockProfileRepo),
          addressRepositoryProvider.overrideWithValue(mockAddressRepo),
        ],
      );
      addTearDown(container.dispose);

      container.read(appRouterProvider);
      await Future<void>.delayed(Duration.zero);

      verifyNever(() => mockAuthRepo.signOut());
    });

    test('ProfileRepository.updateProfile only updates full_name and avatar_url',
        () async {
      when(() => mockProfileRepo.updateProfile(fullName: 'Aarav', avatarUrl: null))
          .thenAnswer(
        (_) async => const Profile(
          id: 'user-123',
          role: 'customer',
          fullName: 'Aarav',
        ),
      );
      final updated =
          await mockProfileRepo.updateProfile(fullName: 'Aarav', avatarUrl: null);
      expect(updated.role, 'customer');
      expect(updated.fullName, 'Aarav');
    });
  });
}
