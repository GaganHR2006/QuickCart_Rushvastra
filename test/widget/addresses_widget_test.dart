import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:quickcart/core/errors/app_exception.dart';
import 'package:quickcart/features/addresses/domain/address.dart';
import 'package:quickcart/features/addresses/domain/address_repository.dart';
import 'package:quickcart/features/addresses/presentation/address_form_screen.dart';
import 'package:quickcart/features/addresses/presentation/address_providers.dart';
import 'package:quickcart/features/addresses/presentation/addresses_screen.dart';
import 'package:quickcart/features/authentication/domain/auth_repository.dart';
import 'package:quickcart/features/authentication/presentation/auth_providers.dart';
import 'package:quickcart/features/home/presentation/home_screen.dart';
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

class FakeAddressDraft extends Fake implements AddressDraft {}

void main() {
  late MockAuthRepository mockAuthRepo;
  late MockProfileRepository mockProfileRepo;
  late MockAddressRepository mockAddressRepo;

  setUpAll(() {
    registerFallbackValue(FakeAddressDraft());
  });

  setUp(() {
    mockAuthRepo = MockAuthRepository();
    mockProfileRepo = MockProfileRepository();
    mockAddressRepo = MockAddressRepository();

    when(() => mockAuthRepo.authStateChanges)
        .thenAnswer((_) => const Stream.empty());
    when(() => mockAuthRepo.currentUser).thenReturn(FakeUser());
    when(() => mockProfileRepo.fetchCurrentProfile()).thenAnswer(
      (_) async => const Profile(
        id: 'user-123',
        role: 'customer',
        fullName: 'Aarav',
      ),
    );
  });

  Future<void> fillAndSaveAddress(WidgetTester tester) async {
    await tester.enterText(
      find.byKey(const Key('address_recipient_field')),
      'Aarav',
    );
    await tester.enterText(
      find.byKey(const Key('address_phone_field')),
      '9876543210',
    );
    await tester.enterText(
      find.byKey(const Key('address_house_field')),
      'Flat 101',
    );
    await tester.enterText(
      find.byKey(const Key('address_street_field')),
      '12th Main',
    );
    await tester.enterText(
      find.byKey(const Key('address_locality_field')),
      'Indiranagar',
    );
    await tester.enterText(
      find.byKey(const Key('address_city_field')),
      'Bengaluru',
    );
    await tester.enterText(
      find.byKey(const Key('address_state_field')),
      'Karnataka',
    );
    await tester.enterText(
      find.byKey(const Key('address_postal_field')),
      '560038',
    );
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('address_save_button')));
    await tester.pumpAndSettle();
  }

  testWidgets('First address creation sets isDefault = true in onboarding & normal form',
      (tester) async {
    when(() => mockAddressRepo.fetchAddresses()).thenAnswer((_) async => []);
    when(() => mockAddressRepo.addAddress(any())).thenAnswer(
      (_) async => const Address(
        id: 'addr-1',
        userId: 'user-123',
        label: 'Home',
        recipientName: 'Aarav',
        phone: '+919876543210',
        houseDetails: 'Flat 101',
        street: '12th Main',
        locality: 'Indiranagar',
        city: 'Bengaluru',
        state: 'Karnataka',
        postalCode: '560038',
        isDefault: true,
      ),
    );

    // Onboarding form
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepo),
          addressRepositoryProvider.overrideWithValue(mockAddressRepo),
        ],
        child: const MaterialApp(
          home: AddressFormScreen(isOnboarding: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await fillAndSaveAddress(tester);

    final onboardingDraft = verify(() => mockAddressRepo.addAddress(captureAny()))
        .captured
        .single as AddressDraft;
    expect(onboardingDraft.isDefault, isTrue);

    // Normal form when saved addresses list is empty
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepo),
          addressRepositoryProvider.overrideWithValue(mockAddressRepo),
        ],
        child: const MaterialApp(
          home: AddressFormScreen(isOnboarding: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await fillAndSaveAddress(tester);

    final normalDraft = verify(() => mockAddressRepo.addAddress(captureAny()))
        .captured
        .single as AddressDraft;
    expect(normalDraft.isDefault, isTrue);
  });

  testWidgets('Deleting default address shows no-default state on AddressesScreen and HomeScreen',
      (tester) async {
    var addresses = [
      const Address(
        id: 'addr-1',
        userId: 'user-123',
        label: 'Home',
        recipientName: 'Aarav',
        phone: '+919876543210',
        houseDetails: 'Flat 101',
        street: '12th Main',
        locality: 'Indiranagar',
        city: 'Bengaluru',
        state: 'Karnataka',
        postalCode: '560038',
        isDefault: true,
      ),
      const Address(
        id: 'addr-2',
        userId: 'user-123',
        label: 'Work',
        recipientName: 'Aarav',
        phone: '+919876543210',
        houseDetails: 'Floor 3',
        street: '80 Feet Rd',
        locality: 'Koramangala',
        city: 'Bengaluru',
        state: 'Karnataka',
        postalCode: '560034',
        isDefault: false,
      ),
    ];

    when(() => mockAddressRepo.fetchAddresses())
        .thenAnswer((_) async => addresses);
    when(() => mockAddressRepo.deleteAddress('addr-1')).thenAnswer((_) async {
      addresses = [addresses[1]]; // Remain non-default; no silent relabel
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepo),
          addressRepositoryProvider.overrideWithValue(mockAddressRepo),
        ],
        child: const MaterialApp(home: AddressesScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('addresses_no_default_banner')),
      findsOneWidget,
    );
    expect(
      find.text('Choose a default address for deliveries.'),
      findsOneWidget,
    );

    // HomeScreen also displays no-default state (use same override count)
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('home_scope'),
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepo),
          profileRepositoryProvider.overrideWithValue(mockProfileRepo),
          addressRepositoryProvider.overrideWithValue(mockAddressRepo),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('home_no_default_text')), findsOneWidget);
    expect(find.text('Choose a Default Address'), findsOneWidget);
  });

  testWidgets('setDefaultAddress failure shows error and refreshes addressesProvider',
      (tester) async {
    var fetchCount = 0;
    when(() => mockAddressRepo.fetchAddresses()).thenAnswer((_) async {
      fetchCount += 1;
      return const [
        Address(
          id: 'addr-1',
          userId: 'user-123',
          label: 'Home',
          recipientName: 'Aarav',
          phone: '+919876543210',
          houseDetails: 'Flat 101',
          street: '12th Main',
          locality: 'Indiranagar',
          city: 'Bengaluru',
          state: 'Karnataka',
          postalCode: '560038',
          isDefault: false,
        ),
      ];
    });
    when(() => mockAddressRepo.setDefaultAddress('addr-1'))
        .thenThrow(const NetworkFailure('Failed to update default address.'));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepo),
          addressRepositoryProvider.overrideWithValue(mockAddressRepo),
        ],
        child: const MaterialApp(home: AddressesScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(fetchCount, 1);

    await tester.tap(find.byKey(const Key('set_default_addr-1')));
    await tester.pumpAndSettle();

    expect(find.text('Failed to update default address.'), findsOneWidget);
    expect(fetchCount, 2); // Refreshed after failure
  });
}
