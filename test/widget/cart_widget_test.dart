import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:quickcart/core/errors/app_exception.dart';
import 'package:quickcart/core/routing/app_routes.dart';
import 'package:quickcart/features/addresses/domain/address.dart';
import 'package:quickcart/features/addresses/presentation/address_providers.dart';
import 'package:quickcart/features/authentication/domain/auth_repository.dart';
import 'package:quickcart/features/authentication/presentation/auth_providers.dart';
import 'package:quickcart/features/cart/domain/cart_models.dart';
import 'package:quickcart/features/cart/domain/cart_repository.dart';
import 'package:quickcart/features/cart/presentation/cart_providers.dart';
import 'package:quickcart/features/cart/presentation/cart_screen.dart';
import 'package:quickcart/features/categories/domain/category.dart';
import 'package:quickcart/features/home/presentation/home_screen.dart';
import 'package:quickcart/features/orders/presentation/order_summary_screen.dart';
import 'package:quickcart/features/products/domain/catalog_repository.dart';
import 'package:quickcart/features/products/domain/product.dart';
import 'package:quickcart/features/products/presentation/catalog_providers.dart';
import 'package:quickcart/features/products/presentation/product_detail_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

class MockCartRepository extends Mock implements CartRepository {}

class MockCatalogRepository extends Mock implements CatalogRepository {}

class FakeUser extends Fake implements User {
  @override
  String get id => 'user-1';
}

void main() {
  late MockAuthRepository mockAuthRepo;
  late MockCartRepository mockCartRepo;
  late MockCatalogRepository mockCatalogRepo;

  const demoAddress = Address(
    id: 'addr-1',
    userId: 'user-1',
    label: 'Home',
    recipientName: 'Demo User',
    phone: '+919876543210',
    houseDetails: '10',
    street: 'MG Road',
    locality: 'MG Road',
    city: 'Bengaluru',
    state: 'KA',
    postalCode: '560001',
    latitude: 12.9756,
    longitude: 77.6066,
    isDefault: true,
  );

  const populatedCart = CartSummary(
    cartId: 'cart-1',
    storeId: 'store-1',
    storeName: 'Indiranagar Hub',
    items: [
      CartItem(
        cartItemId: 'ci-1',
        productId: 'p-1',
        variantId: 'v-1',
        productName: 'Brass Lotus Diya Set',
        variantTitle: 'Antique Brass / Set of 4',
        unitPricePaise: 89900,
        quantity: 1,
        lineTotalPaise: 89900,
        inStock: true,
      ),
    ],
    itemCount: 1,
    subtotalPaise: 89900,
    deliveryFeePaise: 4000,
    discountPaise: 0,
    taxPaise: 0,
    totalPaise: 93900,
  );

  setUpAll(() {
    registerFallbackValue(const CatalogFilter());
  });

  setUp(() {
    mockAuthRepo = MockAuthRepository();
    mockCartRepo = MockCartRepository();
    mockCatalogRepo = MockCatalogRepository();

    when(() => mockAuthRepo.authStateChanges)
        .thenAnswer((_) => const Stream.empty());
    when(() => mockAuthRepo.currentUser).thenReturn(FakeUser());
  });

  testWidgets('CartScreen shows error + Retry (never empty state) on fetch failure',
      (tester) async {
    var fail = true;
    when(() => mockCartRepo.getCartSummary(couponCode: any(named: 'couponCode')))
        .thenAnswer((_) async {
      if (fail) throw const NetworkFailure('Cart fetch failed');
      return const CartSummary();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepo),
          cartRepositoryProvider.overrideWithValue(mockCartRepo),
          addressesProvider.overrideWith((_) async => const [demoAddress]),
        ],
        child: const MaterialApp(home: CartScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('cart_error_state')), findsOneWidget);
    expect(find.byKey(const Key('cart_empty_state')), findsNothing);

    fail = false;
    await tester.tap(find.byKey(const Key('cart_retry_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('cart_empty_state')), findsOneWidget);
    expect(find.text('Your cart is empty'), findsOneWidget);
  });

  testWidgets(
      'CartScreen applies coupon, displays server coupon_message, and places order to OrderSummaryScreen',
      (tester) async {
    when(() => mockCartRepo.getCartSummary(couponCode: null))
        .thenAnswer((_) async => populatedCart);
    when(() => mockCartRepo.getCartSummary(couponCode: 'WELCOME100'))
        .thenAnswer(
      (_) async => const CartSummary(
        cartId: 'cart-1',
        storeId: 'store-1',
        storeName: 'Indiranagar Hub',
        items: [
          CartItem(
            cartItemId: 'ci-1',
            productId: 'p-1',
            variantId: 'v-1',
            productName: 'Brass Lotus Diya Set',
            variantTitle: 'Antique Brass / Set of 4',
            unitPricePaise: 89900,
            quantity: 1,
            lineTotalPaise: 89900,
            inStock: true,
          ),
        ],
        itemCount: 1,
        subtotalPaise: 89900,
        deliveryFeePaise: 4000,
        discountPaise: 10000,
        taxPaise: 0,
        totalPaise: 83900,
        appliedCouponCode: 'WELCOME100',
        couponValid: true,
        couponMessage: 'Coupon applied',
      ),
    );
    when(
      () => mockCartRepo.placeOrder(
        addressId: 'addr-1',
        couponCode: 'WELCOME100',
        idempotencyKey: any(named: 'idempotencyKey'),
      ),
    ).thenAnswer(
      (_) async => const PlacedOrderResult(
        orderId: 'ord-1',
        orderNumber: 'QC-20261221-ABC123',
        totalPaise: 83900,
        status: 'pending',
      ),
    );
    when(() => mockCartRepo.cancelOrder('ord-1')).thenAnswer((_) async {});

    final router = GoRouter(
      initialLocation: AppRoutes.cart,
      routes: [
        GoRoute(
          path: AppRoutes.cart,
          builder: (_, _) => const CartScreen(),
        ),
        GoRoute(
          path: AppRoutes.orderSummary,
          builder: (_, state) =>
              OrderSummaryScreen(order: state.extra! as PlacedOrderResult),
        ),
        GoRoute(
          path: AppRoutes.home,
          builder: (_, _) => const Scaffold(body: Text('Home')),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepo),
          cartRepositoryProvider.overrideWithValue(mockCartRepo),
          addressesProvider.overrideWith((_) async => const [demoAddress]),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('cart_coupon_field')),
      'WELCOME100',
    );
    await tester.tap(find.byKey(const Key('cart_apply_coupon_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('cart_coupon_message')), findsOneWidget);
    expect(find.text('Coupon applied'), findsOneWidget);
    expect(find.text('Place Order · ₹839'), findsOneWidget);

    await tester.tap(find.byKey(const Key('cart_place_order_button')));
    await tester.pumpAndSettle();

    expect(find.text('Order Placed'), findsOneWidget);
    expect(find.text('Order #QC-20261221-ABC123'), findsOneWidget);

    await tester.tap(find.byKey(const Key('order_summary_cancel_button')));
    await tester.pumpAndSettle();

    verify(() => mockCartRepo.cancelOrder('ord-1')).called(1);
    expect(find.text('Order Cancelled'), findsOneWidget);
  });

  testWidgets(
      'ProductDetailScreen prompts to start new cart on one-store conflict',
      (tester) async {
    const product = Product(
      id: 'prod-diya',
      categoryId: 'cat-festival',
      categoryName: 'Festival',
      name: 'Brass Lotus Diya Set',
      slug: 'brass-lotus-diya-set',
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
      ],
    );

    when(() => mockCatalogRepo.fetchProductDetail('prod-diya'))
        .thenAnswer((_) async => product);
    when(
      () => mockCatalogRepo.getServiceableStores(
        latitude: any(named: 'latitude'),
        longitude: any(named: 'longitude'),
      ),
    ).thenAnswer(
      (_) async => const [
        ServiceableStore(
          storeId: 'store-2',
          name: 'Koramangala Hub',
          slug: 'koramangala',
          city: 'Bengaluru',
          deliveryRadiusMeters: 5000,
          distanceMeters: 400,
        ),
      ],
    );
    when(
      () => mockCatalogRepo.fetchProductAvailability(
        productId: 'prod-diya',
        serviceableStores: any(named: 'serviceableStores'),
      ),
    ).thenAnswer(
      (_) async => const {
        'var-s4': VariantAvailability(
          variantId: 'var-s4',
          isInStock: true,
          fulfillingStoreId: 'store-2',
          fulfillingStoreName: 'Koramangala Hub',
        ),
      },
    );

    when(
      () => mockCartRepo.addItem(
        storeId: 'store-2',
        productId: 'prod-diya',
        variantId: 'var-s4',
        quantity: 1,
        replaceCart: false,
      ),
    ).thenThrow(
      const CartStoreConflictException(
        existingStoreId: 'store-1',
        requestedStoreId: 'store-2',
      ),
    );
    when(
      () => mockCartRepo.addItem(
        storeId: 'store-2',
        productId: 'prod-diya',
        variantId: 'var-s4',
        quantity: 1,
        replaceCart: true,
      ),
    ).thenAnswer((_) async {});
    when(() => mockCartRepo.getCartSummary(couponCode: any(named: 'couponCode')))
        .thenAnswer((_) async => populatedCart);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepo),
          catalogRepositoryProvider.overrideWithValue(mockCatalogRepo),
          cartRepositoryProvider.overrideWithValue(mockCartRepo),
          addressesProvider.overrideWith((_) async => const [demoAddress]),
        ],
        child: const MaterialApp(
          home: ProductDetailScreen(productId: 'prod-diya'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('product_detail_add_to_cart_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const Key('cart_store_conflict_dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('cart_start_new_button')));
    await tester.pumpAndSettle();

    verify(
      () => mockCartRepo.addItem(
        storeId: 'store-2',
        productId: 'prod-diya',
        variantId: 'var-s4',
        quantity: 1,
        replaceCart: true,
      ),
    ).called(1);
  });

  testWidgets('HomeScreen Cart tab displays item-count badge', (tester) async {
    when(() => mockCartRepo.getCartSummary(couponCode: any(named: 'couponCode')))
        .thenAnswer((_) async => populatedCart);
    when(() => mockCatalogRepo.fetchCategories())
        .thenAnswer((_) async => const <Category>[]);
    when(() => mockCatalogRepo.fetchPopularProducts(limit: any(named: 'limit')))
        .thenAnswer((_) async => const <Product>[]);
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
          cartRepositoryProvider.overrideWithValue(mockCartRepo),
          catalogRepositoryProvider.overrideWithValue(mockCatalogRepo),
          addressesProvider.overrideWith((_) async => const [demoAddress]),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('cart_tab_badge')), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
  });
}
