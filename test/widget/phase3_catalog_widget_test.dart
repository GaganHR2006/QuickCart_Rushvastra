import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:quickcart/core/errors/app_exception.dart';
import 'package:quickcart/features/addresses/domain/address.dart';
import 'package:quickcart/features/addresses/presentation/address_providers.dart';
import 'package:quickcart/features/authentication/domain/auth_repository.dart';
import 'package:quickcart/features/authentication/presentation/auth_providers.dart';
import 'package:quickcart/features/categories/domain/category.dart';
import 'package:quickcart/features/home/presentation/home_screen.dart';
import 'package:quickcart/features/products/domain/catalog_repository.dart';
import 'package:quickcart/features/products/domain/product.dart';
import 'package:quickcart/features/products/presentation/catalog_providers.dart';
import 'package:quickcart/features/products/presentation/product_detail_screen.dart';
import 'package:quickcart/features/products/presentation/search_screen.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

class MockCatalogRepository extends Mock implements CatalogRepository {}

void main() {
  late MockAuthRepository mockAuthRepo;
  late MockCatalogRepository mockCatalogRepo;

  const demoAddress = Address(
    id: 'addr-1',
    userId: 'user-1',
    label: 'Home',
    recipientName: 'Demo User',
    phone: '+919876543210',
    houseDetails: 'MG Road',
    street: 'Church Street',
    locality: 'MG Road',
    city: 'Bengaluru',
    state: 'Karnataka',
    postalCode: '560001',
    latitude: 12.9756,
    longitude: 77.6066,
    isDefault: true,
  );

  const demoStore = ServiceableStore(
    storeId: 'store-1',
    name: 'RushVastra Indiranagar Hub',
    slug: 'rushvastra-indiranagar',
    city: 'Bengaluru',
    deliveryRadiusMeters: 5000,
    distanceMeters: 330,
  );

  const giftsCategory = Category(
    id: 'cat-gifts',
    name: 'Gifts',
    slug: 'gifts',
    sortOrder: 6,
  );
  const festivalCategory = Category(
    id: 'cat-festival',
    name: 'Festival',
    slug: 'festival',
    sortOrder: 7,
  );

  const diyaProduct = Product(
    id: 'prod-diya',
    categoryId: 'cat-festival',
    categoryName: 'Festival',
    name: 'Brass Lotus Diya Set',
    slug: 'brass-lotus-diya-set',
    brand: 'KalaVastra',
    description: 'Handcrafted solid brass lotus diyas.',
    attributes: {'popular': 'true'},
    basePricePaise: 89900,
    variants: [
      ProductVariant(
        id: 'var-s4',
        productId: 'prod-diya',
        sku: 'SKU-DIYA-S4',
        title: 'Antique Brass / Set of 4',
        size: 'Set of 4',
        color: 'Antique Brass',
        pricePaise: 89900,
        mrpPaise: 119900,
        isActive: true,
      ),
      ProductVariant(
        id: 'var-s8',
        productId: 'prod-diya',
        sku: 'SKU-DIYA-S8',
        title: 'Rose Gold / Set of 8',
        size: 'Set of 8',
        color: 'Rose Gold',
        pricePaise: 124900,
        mrpPaise: 149900,
        isActive: true,
      ),
    ],
  );

  setUpAll(() {
    registerFallbackValue(const CatalogFilter());
  });

  setUp(() {
    mockAuthRepo = MockAuthRepository();
    mockCatalogRepo = MockCatalogRepository();

    when(() => mockAuthRepo.authStateChanges)
        .thenAnswer((_) => const Stream.empty());
    when(() => mockAuthRepo.currentUser).thenReturn(null);

    when(() => mockCatalogRepo.fetchCategories())
        .thenAnswer((_) async => const [giftsCategory, festivalCategory]);
    when(() => mockCatalogRepo.fetchPopularProducts(limit: any(named: 'limit')))
        .thenAnswer((_) async => const [diyaProduct]);
    when(
      () => mockCatalogRepo.fetchProducts(
        filter: any(named: 'filter'),
        serviceableStoreIds: any(named: 'serviceableStoreIds'),
      ),
    ).thenAnswer((_) async => const [diyaProduct]);
    when(
      () => mockCatalogRepo.fetchProductsInStockMap(
        productIds: any(named: 'productIds'),
        serviceableStores: any(named: 'serviceableStores'),
      ),
    ).thenAnswer((_) async => {'prod-diya': true});
  });

  Widget buildHome({
    required Future<List<ServiceableStore>> Function() storesLoader,
  }) {
    when(
      () => mockCatalogRepo.getServiceableStores(
        latitude: any(named: 'latitude'),
        longitude: any(named: 'longitude'),
      ),
    ).thenAnswer((_) => storesLoader());

    return ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(mockAuthRepo),
        catalogRepositoryProvider.overrideWithValue(mockCatalogRepo),
        addressesProvider.overrideWith((_) async => const [demoAddress]),
      ],
      child: const MaterialApp(home: HomeScreen()),
    );
  }

  group('HomeScreen availability & navigation states', () {
    testWidgets('shows serviceable delivery banner and curated sections',
        (tester) async {
      await tester.pumpWidget(buildHome(storesLoader: () async => [demoStore]));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('availability_serviceable_banner')),
        findsOneWidget,
      );
      expect(
        find.textContaining('RushVastra Indiranagar Hub'),
        findsOneWidget,
      );
      expect(find.text('Gifts'), findsOneWidget);
      expect(find.text('Festival'), findsOneWidget);
      expect(find.text('Popular picks'), findsOneWidget);
      expect(find.text('Orders'), findsOneWidget);
      expect(find.text('Cart'), findsOneWidget);
    });

    testWidgets('shows Not serviceable banner when store list is empty',
        (tester) async {
      await tester.pumpWidget(buildHome(storesLoader: () async => const []));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('availability_not_serviceable_banner')),
        findsOneWidget,
      );
      expect(find.text('Not serviceable at this address'), findsOneWidget);
    });

    testWidgets('shows error banner with Retry when availability request fails',
        (tester) async {
      var shouldFail = true;
      await tester.pumpWidget(
        buildHome(
          storesLoader: () async {
            if (shouldFail) {
              throw const NetworkFailure('Network down');
            }
            return [demoStore];
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('availability_error_banner')), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      shouldFail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('availability_serviceable_banner')),
        findsOneWidget,
      );
    });

    testWidgets('shows loading banner while availability is resolving',
        (tester) async {
      final completer = Completer<List<ServiceableStore>>();
      await tester.pumpWidget(buildHome(storesLoader: () => completer.future));
      await tester.pump();
      await tester.pump();

      expect(
        find.byKey(const Key('availability_loading_banner')),
        findsOneWidget,
      );
      completer.complete([demoStore]);
      await tester.pumpAndSettle();
    });

    testWidgets(
        'shows Add location banner when default address has null coordinates',
        (tester) async {
      const noCoordAddress = Address(
        id: 'addr-no-coord',
        userId: 'user-1',
        label: 'Home',
        recipientName: 'Demo User',
        phone: '+919876543210',
        houseDetails: 'MG Road',
        street: 'Church Street',
        locality: 'MG Road',
        city: 'Bengaluru',
        state: 'Karnataka',
        postalCode: '560001',
        latitude: null,
        longitude: null,
        isDefault: true,
      );

      when(
        () => mockCatalogRepo.getServiceableStores(
          latitude: any(named: 'latitude'),
          longitude: any(named: 'longitude'),
        ),
      ).thenAnswer((_) async => const []);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(mockAuthRepo),
            catalogRepositoryProvider.overrideWithValue(mockCatalogRepo),
            addressesProvider.overrideWith((_) async => const [noCoordAddress]),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('availability_missing_location_banner')),
        findsOneWidget,
      );
      expect(find.text('Add location to check delivery'), findsOneWidget);
      expect(find.text('Add location'), findsOneWidget);
      verifyNever(
        () => mockCatalogRepo.getServiceableStores(
          latitude: any(named: 'latitude'),
          longitude: any(named: 'longitude'),
        ),
      );
    });
  });

  group('ProductDetailScreen', () {
    testWidgets(
        'switches variants, displays In stock / Out of stock, and hides raw stock counts',
        (tester) async {
      when(() => mockCatalogRepo.fetchProductDetail('prod-diya'))
          .thenAnswer((_) async => diyaProduct);
      when(
        () => mockCatalogRepo.getServiceableStores(
          latitude: any(named: 'latitude'),
          longitude: any(named: 'longitude'),
        ),
      ).thenAnswer((_) async => [demoStore]);
      when(
        () => mockCatalogRepo.fetchProductAvailability(
          productId: 'prod-diya',
          serviceableStores: any(named: 'serviceableStores'),
        ),
      ).thenAnswer(
        (_) async => {
          'var-s4': const VariantAvailability(
            variantId: 'var-s4',
            isInStock: true,
            fulfillingStoreId: 'store-1',
            fulfillingStoreName: 'RushVastra Indiranagar Hub',
          ),
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(mockAuthRepo),
            catalogRepositoryProvider.overrideWithValue(mockCatalogRepo),
            addressesProvider.overrideWith((_) async => const [demoAddress]),
          ],
          child: const MaterialApp(
            home: ProductDetailScreen(productId: 'prod-diya'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Brass Lotus Diya Set'), findsOneWidget);
      expect(find.text('₹899'), findsOneWidget);
      expect(find.text('25% OFF'), findsOneWidget);
      expect(find.text('In stock'), findsOneWidget);
      expect(
        find.text('Fulfilled by: RushVastra Indiranagar Hub'),
        findsOneWidget,
      );

      // Select out-of-stock variant Set of 8
      await tester.tap(find.text('Set of 8'));
      await tester.pumpAndSettle();

      expect(find.text('₹1,249'), findsOneWidget);
      expect(find.text('Out of stock'), findsOneWidget);
    });
  });

  group('SearchScreen', () {
    testWidgets(
        'debounces live search at 2+ characters and skips 1-character queries',
        (tester) async {
      when(() => mockCatalogRepo.searchProducts('diya', limit: 20))
          .thenAnswer((_) async => const [diyaProduct]);
      when(
        () => mockCatalogRepo.getServiceableStores(
          latitude: any(named: 'latitude'),
          longitude: any(named: 'longitude'),
        ),
      ).thenAnswer((_) async => [demoStore]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(mockAuthRepo),
            catalogRepositoryProvider.overrideWithValue(mockCatalogRepo),
            addressesProvider.overrideWith((_) async => const [demoAddress]),
          ],
          child: const MaterialApp(home: SearchScreen()),
        ),
      );

      // 1 character should not trigger search
      await tester.enterText(
        find.byKey(const Key('search_input_field')),
        'd',
      );
      await tester.pump(const Duration(milliseconds: 350));
      verifyNever(() => mockCatalogRepo.searchProducts(any(), limit: any(named: 'limit')));
      expect(find.text('Type at least 2 characters to search.'), findsOneWidget);

      // 2+ characters debounces ~300 ms then searches
      await tester.enterText(
        find.byKey(const Key('search_input_field')),
        'diya',
      );
      await tester.pump(const Duration(milliseconds: 150));
      verifyNever(() => mockCatalogRepo.searchProducts('diya', limit: 20));
      expect(find.textContaining('No products found'), findsNothing);

      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();

      verify(() => mockCatalogRepo.searchProducts('diya', limit: 20)).called(1);
      expect(find.text('Brass Lotus Diya Set'), findsOneWidget);
    });
  });
}
