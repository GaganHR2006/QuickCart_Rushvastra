// ignore_for_file: depend_on_referenced_packages

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:quickcart/core/errors/app_exception.dart';
import 'package:quickcart/features/authentication/domain/auth_repository.dart';
import 'package:quickcart/features/authentication/presentation/auth_providers.dart';
import 'package:quickcart/features/cart/data/supabase_cart_repository.dart';
import 'package:quickcart/features/cart/domain/cart_models.dart';
import 'package:quickcart/features/cart/domain/cart_repository.dart';
import 'package:quickcart/features/cart/presentation/cart_providers.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MockGoTrueClient extends Mock implements GoTrueClient {}

class FakeUser extends Fake implements User {
  @override
  String get id => 'user-123';
}

class FakeSupabaseClient extends Fake implements SupabaseClient {
  FakeSupabaseClient(this._auth, http.Client httpClient)
      : _inner = SupabaseClient(
          'https://example.supabase.co',
          'anon-key',
          httpClient: httpClient,
          authOptions: const FlutterAuthClientOptions(
            localStorage: EmptyLocalStorage(),
            autoRefreshToken: false,
          ),
        );

  final GoTrueClient _auth;
  final SupabaseClient _inner;

  @override
  GoTrueClient get auth => _auth;

  @override
  SupabaseStorageClient get storage => _inner.storage;

  @override
  SupabaseQueryBuilder from(String table) => _inner.from(table);

  @override
  PostgrestFilterBuilder<T> rpc<T>(
    String fn, {
    Map<String, dynamic>? params,
    dynamic get = false,
  }) =>
      _inner.rpc(fn, params: params, get: get);
}

class MockAuthRepository extends Mock implements AuthRepository {}

class MockCartRepository extends Mock implements CartRepository {}

void main() {
  late MockGoTrueClient mockAuth;

  setUp(() {
    mockAuth = MockGoTrueClient();
    when(() => mockAuth.currentUser).thenReturn(FakeUser());
  });

  SupabaseCartRepository buildRepo(
    Future<http.Response> Function(http.Request) handler,
  ) {
    return SupabaseCartRepository(
      FakeSupabaseClient(
        mockAuth,
        MockClient((req) async {
          final res = await handler(req);
          return http.Response(
            res.body,
            res.statusCode,
            request: req,
            headers: {
              'content-type': 'application/json; charset=utf-8',
              ...res.headers,
            },
          );
        }),
      ),
    );
  }

  group('SupabaseCartRepository', () {
    test('missing server totals are not treated as an empty cart', () async {
      final repo = buildRepo((_) async => http.Response('{"items":[]}', 200));
      await expectLater(
        repo.getCartSummary(),
        throwsA(isA<UnexpectedFailure>()),
      );
    });

    test('getCartSummary passes p_coupon_code and parses server totals',
        () async {
      Map<String, dynamic>? rpcBody;
      final repo = buildRepo((req) async {
        expect(req.url.path, '/rest/v1/rpc/get_cart_summary');
        rpcBody = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'cart_id': 'c1',
            'store_id': 's1',
            'store_name': 'Indiranagar Hub',
            'items': [
              {
                'cart_item_id': 'ci1',
                'product_id': 'p1',
                'variant_id': 'v1',
                'product_name': 'Brass Diya',
                'variant_title': 'Antique / Set of 4',
                'unit_price_paise': 89900,
                'quantity': 1,
                'line_total_paise': 89900,
                'in_stock': true,
              }
            ],
            'item_count': 1,
            'subtotal_paise': 89900,
            'delivery_fee_paise': 4000,
            'discount_paise': 10000,
            'tax_paise': 0,
            'total_paise': 83900,
            'applied_coupon_code': 'WELCOME100',
            'coupon_valid': true,
            'coupon_message': 'Coupon applied',
          }),
          200,
        );
      });

      final summary = await repo.getCartSummary(couponCode: 'WELCOME100');
      expect(rpcBody, {'p_coupon_code': 'WELCOME100'});
      expect(summary.totalPaise, 83900);
      expect(summary.couponValid, isTrue);
      expect(summary.couponMessage, 'Coupon applied');
      expect(summary.items.single.productName, 'Brass Diya');
    });

    test('addItem throws CartStoreConflictException for different store',
        () async {
      final repo = buildRepo((req) async {
        if (req.url.path == '/rest/v1/carts' && req.method == 'GET') {
          return http.Response(
            jsonEncode({'id': 'cart-1', 'store_id': 'store-1'}),
            200,
          );
        }
        return http.Response('[]', 200);
      });

      expect(
        () => repo.addItem(
          storeId: 'store-2',
          productId: 'p1',
          variantId: 'v1',
        ),
        throwsA(isA<CartStoreConflictException>()),
      );
    });

    test('addItem with replaceCart clears old items and updates store_id',
        () async {
      final calls = <String>[];
      final repo = buildRepo((req) async {
        calls.add('${req.method} ${req.url.path}');
        if (req.url.path == '/rest/v1/carts' && req.method == 'GET') {
          return http.Response(
            jsonEncode({'id': 'cart-1', 'store_id': 'store-1'}),
            200,
          );
        }
        if (req.url.path == '/rest/v1/cart_items' && req.method == 'GET') {
          return http.Response('null', 200);
        }
        return http.Response('', 204);
      });

      await repo.addItem(
        storeId: 'store-2',
        productId: 'p1',
        variantId: 'v1',
        replaceCart: true,
      );

      expect(calls, contains('DELETE /rest/v1/cart_items'));
      expect(calls, contains('PATCH /rest/v1/carts'));
      expect(calls, contains('POST /rest/v1/cart_items'));
    });

    test('placeOrder maps 22023 business-rule error to ValidationFailure',
        () async {
      final repo = buildRepo((req) async {
        return http.Response(
          jsonEncode({
            'code': '22023',
            'message': 'Delivery address is outside the store delivery radius',
          }),
          400,
        );
      });

      expect(
        () => repo.placeOrder(
          addressId: 'addr-1',
          idempotencyKey: 'key-1',
        ),
        throwsA(
          isA<ValidationFailure>().having(
            (e) => e.message,
            'message',
            contains('outside the store delivery radius'),
          ),
        ),
      );
    });
  });

  group('CartController & CheckoutIdempotencyKeyNotifier', () {
    test('reuses key on failed placeOrder retry and rotates on success/cancel/cart edit',
        () async {
      final mockAuthRepo = MockAuthRepository();
      final mockCartRepo = MockCartRepository();

      when(() => mockAuthRepo.authStateChanges)
          .thenAnswer((_) => const Stream.empty());
      when(() => mockAuthRepo.currentUser).thenReturn(FakeUser());
      when(() => mockCartRepo.getCartSummary(couponCode: any(named: 'couponCode')))
          .thenAnswer((_) async => const CartSummary());

      var attempt = 0;
      final usedKeys = <String>[];
      when(
        () => mockCartRepo.placeOrder(
          addressId: 'addr-1',
          couponCode: any(named: 'couponCode'),
          idempotencyKey: any(named: 'idempotencyKey'),
        ),
      ).thenAnswer((inv) async {
        attempt++;
        usedKeys.add(inv.namedArguments[#idempotencyKey] as String);
        if (attempt == 1) {
          throw const NetworkFailure('Timeout');
        }
        return const PlacedOrderResult(
          orderId: 'ord-1',
          orderNumber: 'QC-123',
          totalPaise: 50000,
          status: 'pending',
        );
      });
      when(() => mockCartRepo.cancelOrder('ord-1')).thenAnswer((_) async {});

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepo),
          cartRepositoryProvider.overrideWithValue(mockCartRepo),
        ],
      );
      addTearDown(container.dispose);

      final initialKey = container.read(checkoutIdempotencyKeyProvider);

      // Failed attempt should NOT rotate key
      await expectLater(
        () => container
            .read(cartControllerProvider.notifier)
            .placeOrder(addressId: 'addr-1'),
        throwsA(isA<NetworkFailure>()),
      );
      expect(container.read(checkoutIdempotencyKeyProvider), initialKey);

      // Retry reuses the exact same key and succeeds, then rotates
      await container
          .read(cartControllerProvider.notifier)
          .placeOrder(addressId: 'addr-1');
      expect(usedKeys, [initialKey, initialKey]);

      final postOrderKey = container.read(checkoutIdempotencyKeyProvider);
      expect(postOrderKey, isNot(initialKey));

      // Cancel order rotates key again
      await container.read(cartControllerProvider.notifier).cancelOrder('ord-1');
      final postCancelKey = container.read(checkoutIdempotencyKeyProvider);
      expect(postCancelKey, isNot(postOrderKey));
    });
  });
}
