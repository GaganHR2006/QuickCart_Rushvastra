import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/supabase_providers.dart';
import '../../addresses/presentation/address_providers.dart';
import '../../authentication/presentation/auth_providers.dart';
import '../../products/presentation/catalog_providers.dart';
import '../data/supabase_cart_repository.dart';
import '../domain/cart_models.dart';
import '../domain/cart_repository.dart';

final cartRepositoryProvider = Provider<CartRepository>((ref) {
  return SupabaseCartRepository(ref.watch(supabaseClientProvider));
});

String _newIdempotencyKey() {
  final rng = Random.secure();
  final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  String hex(int b) => b.toRadixString(16).padLeft(2, '0');
  final h = bytes.map(hex).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-'
      '${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20, 32)}';
}

/// Manages the typed/applied coupon code passed to `get_cart_summary` and `place_order`.
class CartCouponCodeNotifier extends Notifier<String> {
  @override
  String build() {
    ref.watch(currentUserProvider.select((user) => user?.id));
    return '';
  }

  void setCode(String code) => state = code.trim();

  void clear() => state = '';
}

final cartCouponCodeProvider = NotifierProvider<CartCouponCodeNotifier, String>(
  CartCouponCodeNotifier.new,
);

/// Generates a fresh idempotency key for checkout, reuses it on retries of the
/// same attempt, and rotates it after any cart change, order success, or cancel.
class CheckoutIdempotencyKeyNotifier extends Notifier<String> {
  @override
  String build() {
    ref.watch(currentUserProvider.select((user) => user?.id));
    ref.watch(cartCouponCodeProvider);
    return _newIdempotencyKey();
  }

  void rotate() => state = _newIdempotencyKey();
}

final checkoutIdempotencyKeyProvider =
    NotifierProvider<CheckoutIdempotencyKeyNotifier, String>(
      CheckoutIdempotencyKeyNotifier.new,
    );

/// Server-computed cart summary (`get_cart_summary(p_coupon_code)`).
/// Disables silent retries so errors surface immediately with a Retry action.
final cartSummaryProvider = FutureProvider<CartSummary>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return const CartSummary();
  final couponCode = ref.watch(cartCouponCodeProvider);
  return ref
      .watch(cartRepositoryProvider)
      .getCartSummary(couponCode: couponCode.isEmpty ? null : couponCode);
}, retry: (_, _) => null);

/// Total item quantity across the active cart for the Cart tab badge.
final cartItemCountProvider = Provider<int>((ref) {
  return ref.watch(cartSummaryProvider).value?.itemCount ?? 0;
});

enum CartDelivery {
  checking,
  addressError,
  noDefault,
  missingLocation,
  coverageError,
  outsideArea,
  available,
}

/// A nearby store cannot fulfill a cart belonging to a different store.
/// Ignore cached coverage while the address or the radius check is updating.
final cartDeliveryProvider = Provider.autoDispose.family<CartDelivery, String?>(
  (ref, storeId) {
    final addresses = ref.watch(addressesProvider);
    if (addresses.isLoading) return CartDelivery.checking;
    if (addresses.hasError) return CartDelivery.addressError;
    final address = ref.watch(defaultAddressProvider);
    if (address == null) return CartDelivery.noDefault;
    if (address.latitude == null || address.longitude == null) {
      return CartDelivery.missingLocation;
    }
    final coverage = ref.watch(serviceableStoresProvider);
    if (coverage.isLoading) return CartDelivery.checking;
    if (coverage.hasError) return CartDelivery.coverageError;
    return coverage.requireValue.any((store) => store.storeId == storeId)
        ? CartDelivery.available
        : CartDelivery.outsideArea;
  },
);

/// Coordinates cart mutations and order placement/cancellation.
class CartController extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  Future<void> addItem({
    required String storeId,
    required String productId,
    required String variantId,
    int quantity = 1,
    bool replaceCart = false,
  }) async {
    state = const AsyncLoading();
    try {
      await ref
          .read(cartRepositoryProvider)
          .addItem(
            storeId: storeId,
            productId: productId,
            variantId: variantId,
            quantity: quantity,
            replaceCart: replaceCart,
          );
      if (replaceCart) ref.read(cartCouponCodeProvider.notifier).clear();
      ref.read(checkoutIdempotencyKeyProvider.notifier).rotate();
      ref.invalidate(cartSummaryProvider);
      state = const AsyncData(null);
    } catch (error, stackTrace) {
      state = AsyncError(error, stackTrace);
      rethrow;
    }
  }

  Future<void> updateQuantity({
    required String cartItemId,
    required int quantity,
  }) async {
    state = const AsyncLoading();
    try {
      await ref
          .read(cartRepositoryProvider)
          .updateItemQuantity(cartItemId: cartItemId, quantity: quantity);
      ref.read(checkoutIdempotencyKeyProvider.notifier).rotate();
      ref.invalidate(cartSummaryProvider);
      state = const AsyncData(null);
    } catch (error, stackTrace) {
      state = AsyncError(error, stackTrace);
      rethrow;
    }
  }

  Future<void> clearCart() async {
    state = const AsyncLoading();
    try {
      await ref.read(cartRepositoryProvider).clearCart();
      ref.read(cartCouponCodeProvider.notifier).clear();
      ref.read(checkoutIdempotencyKeyProvider.notifier).rotate();
      ref.invalidate(cartSummaryProvider);
      state = const AsyncData(null);
    } catch (error, stackTrace) {
      state = AsyncError(error, stackTrace);
      rethrow;
    }
  }

  Future<void> removeItem(String cartItemId) async {
    state = const AsyncLoading();
    try {
      await ref.read(cartRepositoryProvider).removeItem(cartItemId);
      ref.read(checkoutIdempotencyKeyProvider.notifier).rotate();
      ref.invalidate(cartSummaryProvider);
      state = const AsyncData(null);
    } catch (error, stackTrace) {
      state = AsyncError(error, stackTrace);
      rethrow;
    }
  }

  Future<PlacedOrderResult> placeOrder({required String addressId}) async {
    state = const AsyncLoading();
    try {
      final couponCode = ref.read(cartCouponCodeProvider);
      final idempotencyKey = ref.read(checkoutIdempotencyKeyProvider);
      final order = await ref
          .read(cartRepositoryProvider)
          .placeOrder(
            addressId: addressId,
            couponCode: couponCode.isEmpty ? null : couponCode,
            idempotencyKey: idempotencyKey,
          );
      ref.read(checkoutIdempotencyKeyProvider.notifier).rotate();
      ref.read(cartCouponCodeProvider.notifier).clear();
      ref.invalidate(cartSummaryProvider);
      state = const AsyncData(null);
      return order;
    } catch (error, stackTrace) {
      // Keep idempotencyKey intact on failure so retries reuse the same key.
      state = AsyncError(error, stackTrace);
      rethrow;
    }
  }

  Future<void> cancelOrder(String orderId) async {
    state = const AsyncLoading();
    try {
      await ref.read(cartRepositoryProvider).cancelOrder(orderId);
      ref.read(checkoutIdempotencyKeyProvider.notifier).rotate();
      ref.invalidate(cartSummaryProvider);
      state = const AsyncData(null);
    } catch (error, stackTrace) {
      state = AsyncError(error, stackTrace);
      rethrow;
    }
  }
}

final cartControllerProvider =
    NotifierProvider<CartController, AsyncValue<void>>(CartController.new);
