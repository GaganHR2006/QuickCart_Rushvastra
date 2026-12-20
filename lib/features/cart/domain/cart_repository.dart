import 'cart_models.dart';

/// Repository contract for Phase 5 cart, coupons, and order placement.
abstract class CartRepository {
  Future<CartSummary> getCartSummary({String? couponCode});

  Future<void> addItem({
    required String storeId,
    required String productId,
    required String variantId,
    int quantity = 1,
    bool replaceCart = false,
  });

  Future<void> updateItemQuantity({
    required String cartItemId,
    required int quantity,
  });

  Future<void> removeItem(String cartItemId);

  Future<void> clearCart();

  Future<PlacedOrderResult> placeOrder({
    required String addressId,
    String? couponCode,
    required String idempotencyKey,
  });

  Future<void> cancelOrder(String orderId);
}
