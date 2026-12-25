import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/app_exception.dart';
import '../domain/cart_models.dart';
import '../domain/cart_repository.dart';

/// Supabase-backed [CartRepository].
///
/// Pricing, delivery fee, coupon evaluation, stock reservation, and order
/// creation are computed server-side via `get_cart_summary`, `place_order`,
/// and `cancel_order`.
class SupabaseCartRepository implements CartRepository {
  SupabaseCartRepository(this._client);

  final SupabaseClient _client;

  String _resolveImageUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty ||
        trimmed.startsWith('http://') ||
        trimmed.startsWith('https://')) {
      return trimmed;
    }
    final normalized = trimmed.startsWith('product-images/')
        ? trimmed.substring('product-images/'.length)
        : trimmed;
    return _client.storage.from('product-images').getPublicUrl(normalized);
  }

  String _requireUserId() {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw const AuthFailure('Please sign in to manage your cart.');
    }
    return userId;
  }

  @override
  Future<CartSummary> getCartSummary({String? couponCode}) async {
    try {
      final normalizedCode = couponCode?.trim();
      final result = await _client.rpc(
        'get_cart_summary',
        params: {
          'p_coupon_code': (normalizedCode != null && normalizedCode.isNotEmpty)
              ? normalizedCode
              : null,
        },
      );
      if (result is! Map<String, dynamic> ||
          result['items'] is! List ||
          result['total_paise'] is! int) {
        throw const UnexpectedFailure(
          'Could not load cart pricing. Please retry.',
        );
      }
      return CartSummary.fromMap(result, resolveImageUrl: _resolveImageUrl);
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  @override
  Future<void> addItem({
    required String storeId,
    required String productId,
    required String variantId,
    int quantity = 1,
    bool replaceCart = false,
  }) async {
    final userId = _requireUserId();
    try {
      final existingCart = await _client
          .from('carts')
          .select('id, store_id')
          .eq('user_id', userId)
          .maybeSingle();

      String cartId;
      final existingStoreId = existingCart?['store_id'] as String?;

      if (existingCart == null) {
        final created = await _client
            .from('carts')
            .insert({'user_id': userId, 'store_id': storeId})
            .select('id')
            .single();
        cartId = created['id'] as String;
      } else {
        cartId = existingCart['id'] as String;
        if (existingStoreId != null && existingStoreId != storeId) {
          if (!replaceCart) {
            throw CartStoreConflictException(
              existingStoreId: existingStoreId,
              requestedStoreId: storeId,
            );
          }
          await _client.from('cart_items').delete().eq('cart_id', cartId);
          await _client
              .from('carts')
              .update({'store_id': storeId, 'applied_coupon_id': null})
              .eq('id', cartId);
        } else if (existingStoreId == null) {
          await _client
              .from('carts')
              .update({'store_id': storeId})
              .eq('id', cartId);
        }
      }

      final existingItem = await _client
          .from('cart_items')
          .select('id, quantity')
          .eq('cart_id', cartId)
          .eq('store_id', storeId)
          .eq('variant_id', variantId)
          .maybeSingle();

      if (existingItem != null) {
        final currentQty = (existingItem['quantity'] as num).toInt();
        final nextQty = (currentQty + quantity).clamp(1, 50);
        await _client
            .from('cart_items')
            .update({'quantity': nextQty})
            .eq('id', existingItem['id'] as String);
      } else {
        await _client.from('cart_items').insert({
          'cart_id': cartId,
          'store_id': storeId,
          'product_id': productId,
          'variant_id': variantId,
          'quantity': quantity.clamp(1, 50),
        });
      }
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  @override
  Future<void> updateItemQuantity({
    required String cartItemId,
    required int quantity,
  }) async {
    final userId = _requireUserId();
    try {
      if (quantity <= 0) {
        await removeItem(cartItemId);
        return;
      }
      await _client
          .from('cart_items')
          .update({'quantity': quantity.clamp(1, 50)})
          .eq('id', cartItemId);
      // Keep store_id consistent if cart somehow has no items.
      await _syncEmptyCartStore(userId);
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  @override
  Future<void> removeItem(String cartItemId) async {
    final userId = _requireUserId();
    try {
      await _client.from('cart_items').delete().eq('id', cartItemId);
      await _syncEmptyCartStore(userId);
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  @override
  Future<void> clearCart() async {
    final userId = _requireUserId();
    try {
      final cart = await _client
          .from('carts')
          .select('id')
          .eq('user_id', userId)
          .maybeSingle();
      if (cart == null) return;
      final cartId = cart['id'] as String;
      await _client.from('cart_items').delete().eq('cart_id', cartId);
      await _client
          .from('carts')
          .update({'store_id': null, 'applied_coupon_id': null})
          .eq('id', cartId);
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  Future<void> _syncEmptyCartStore(String userId) async {
    final cart = await _client
        .from('carts')
        .select('id')
        .eq('user_id', userId)
        .maybeSingle();
    if (cart == null) return;
    final cartId = cart['id'] as String;
    final remaining = await _client
        .from('cart_items')
        .select('id')
        .eq('cart_id', cartId)
        .limit(1);
    if ((remaining as List<dynamic>).isEmpty) {
      await _client
          .from('carts')
          .update({'store_id': null, 'applied_coupon_id': null})
          .eq('id', cartId);
    }
  }

  @override
  Future<PlacedOrderResult> placeOrder({
    required String addressId,
    String? couponCode,
    required String idempotencyKey,
  }) async {
    try {
      final normalizedCode = couponCode?.trim();
      final result = await _client.rpc(
        'place_order',
        params: {
          'p_address_id': addressId,
          'p_coupon_code': (normalizedCode != null && normalizedCode.isNotEmpty)
              ? normalizedCode
              : null,
          'p_idempotency_key': idempotencyKey,
        },
      );
      if (result is List && result.isNotEmpty) {
        return PlacedOrderResult.fromMap(result.first as Map<String, dynamic>);
      }
      if (result is Map<String, dynamic>) {
        return PlacedOrderResult.fromMap(result);
      }
      throw const UnexpectedFailure('Order could not be placed.');
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }

  @override
  Future<void> cancelOrder(String orderId) async {
    try {
      await _client.rpc('cancel_order', params: {'p_order_id': orderId});
    } catch (e) {
      throw ErrorMapper.map(e);
    }
  }
}
