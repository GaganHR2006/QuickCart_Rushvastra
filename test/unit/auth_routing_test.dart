import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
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
  group('resolveAuthRedirect (auth & onboarding guards)', () {
    test('unauthenticated user redirects to /login except from /login or /otp',
        () {
      expect(
        resolveAuthRedirect(
          location: AppRoutes.home,
          isAuthenticated: false,
          isOnboardingLoading: false,
          hasCompletedName: false,
          hasAddresses: false,
        ),
        AppRoutes.login,
      );
      expect(
        resolveAuthRedirect(
          location: AppRoutes.otp,
          isAuthenticated: false,
          isOnboardingLoading: false,
          hasCompletedName: false,
          hasAddresses: false,
        ),
        isNull,
      );
    });

    test('authenticated user while loading stays on /splash', () {
      expect(
        resolveAuthRedirect(
          location: AppRoutes.login,
          isAuthenticated: true,
          isOnboardingLoading: true,
          hasCompletedName: false,
          hasAddresses: false,
        ),
        AppRoutes.splash,
      );
    });

    test('authenticated user without fullName redirects to /onboarding/name',
        () {
      expect(
        resolveAuthRedirect(
          location: AppRoutes.home,
          isAuthenticated: true,
          isOnboardingLoading: false,
          hasCompletedName: false,
          hasAddresses: true,
        ),
        AppRoutes.onboardingName,
      );
    });

    test('authenticated user with name but no addresses redirects to /onboarding/address',
        () {
      expect(
        resolveAuthRedirect(
          location: AppRoutes.home,
          isAuthenticated: true,
          isOnboardingLoading: false,
          hasCompletedName: true,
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
          hasCompletedName: true,
          hasAddresses: true,
        ),
        AppRoutes.home,
      );
    });
  });

  group('Profile & Address models, ErrorMapper, and Providers', () {
    test('ErrorMapper maps 23505 phone collision to ConflictFailure without linking',
        () {
      const pgError = PostgrestException(
        message: 'duplicate key value violates unique constraint "profiles_phone_key"',
        code: '23505',
      );
      final mapped = ErrorMapper.map(pgError);
      expect(mapped, isA<ConflictFailure>());
      expect(mapped.message, contains('not linked automatically'));
    });

    test('Profile.fromMap and Address.fromMap parse cleanly', () {
      final profile = Profile.fromMap({
        'id': 'u1',
        'role': 'customer',
        'full_name': 'Aarav Sharma',
        'phone': '+919876543210',
      });
      expect(profile.hasCompletedName, isTrue);

      final address = Address.fromMap({
        'id': 'a1',
        'user_id': 'u1',
        'label': 'Home',
        'recipient_name': 'Aarav Sharma',
        'phone': '+919876543210',
        'house_details': 'Flat 101',
        'street': '12th Main',
        'locality': 'Indiranagar',
        'city': 'Bengaluru',
        'state': 'Karnataka',
        'postal_code': '560038',
        'is_default': true,
      });
      expect(address.isDefault, isTrue);
      expect(address.formattedSummary, contains('Indiranagar'));
    });

    test('currentProfileProvider & addressesProvider use mocked repositories',
        () async {
      final mockAuthRepo = MockAuthRepository();
      final mockProfileRepo = MockProfileRepository();
      final mockAddressRepo = MockAddressRepository();

      when(() => mockAuthRepo.authStateChanges)
          .thenAnswer((_) => const Stream.empty());
      when(() => mockAuthRepo.currentUser).thenReturn(FakeUser());
      when(() => mockProfileRepo.fetchCurrentProfile()).thenAnswer(
        (_) async => const Profile(
          id: 'user-123',
          role: 'customer',
          fullName: 'Test User',
        ),
      );
      when(() => mockAddressRepo.fetchAddresses()).thenAnswer(
        (_) async => const [
          Address(
            id: 'addr-1',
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
            isDefault: true,
          ),
        ],
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepo),
          profileRepositoryProvider.overrideWithValue(mockProfileRepo),
          addressRepositoryProvider.overrideWithValue(mockAddressRepo),
        ],
      );
      addTearDown(container.dispose);

      final profile = await container.read(currentProfileProvider.future);
      final addresses = await container.read(addressesProvider.future);

      expect(profile?.fullName, 'Test User');
      expect(addresses.length, 1);
      expect(container.read(defaultAddressProvider)?.id, 'addr-1');
    });
  });
}
