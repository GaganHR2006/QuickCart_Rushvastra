/// Single server-priced line item returned by `public.get_cart_summary`.
class CartItem {
  const CartItem({
    required this.cartItemId,
    required this.productId,
    required this.variantId,
    required this.productName,
    required this.variantTitle,
    this.size,
    this.color,
    this.imageUrl,
    required this.unitPricePaise,
    this.mrpPaise,
    required this.quantity,
    required this.lineTotalPaise,
    required this.inStock,
  });

  final String cartItemId;
  final String productId;
  final String variantId;
  final String productName;
  final String variantTitle;
  final String? size;
  final String? color;
  final String? imageUrl;
  final int unitPricePaise;
  final int? mrpPaise;
  final int quantity;
  final int lineTotalPaise;
  final bool inStock;

  factory CartItem.fromMap(
    Map<String, dynamic> map, {
    String Function(String rawUrl)? resolveImageUrl,
  }) {
    final rawImg = map['image_url'] as String?;
    return CartItem(
      cartItemId: map['cart_item_id'] as String,
      productId: map['product_id'] as String,
      variantId: map['variant_id'] as String,
      productName: map['product_name'] as String,
      variantTitle: map['variant_title'] as String,
      size: map['size'] as String?,
      color: map['color'] as String?,
      imageUrl: rawImg != null && resolveImageUrl != null
          ? resolveImageUrl(rawImg)
          : rawImg,
      unitPricePaise: (map['unit_price_paise'] as num).toInt(),
      mrpPaise: (map['mrp_paise'] as num?)?.toInt(),
      quantity: (map['quantity'] as num).toInt(),
      lineTotalPaise: (map['line_total_paise'] as num).toInt(),
      inStock: (map['in_stock'] as bool?) ?? false,
    );
  }
}

/// Server-computed cart totals & coupon evaluation from `public.get_cart_summary`.
class CartSummary {
  const CartSummary({
    this.cartId,
    this.storeId,
    this.storeName,
    this.items = const [],
    this.itemCount = 0,
    this.subtotalPaise = 0,
    this.deliveryFeePaise = 0,
    this.discountPaise = 0,
    this.taxPaise = 0,
    this.totalPaise = 0,
    this.appliedCouponCode,
    this.couponValid = false,
    this.couponMessage,
  });

  final String? cartId;
  final String? storeId;
  final String? storeName;
  final List<CartItem> items;
  final int itemCount;
  final int subtotalPaise;
  final int deliveryFeePaise;
  final int discountPaise;
  final int taxPaise;
  final int totalPaise;
  final String? appliedCouponCode;
  final bool couponValid;
  final String? couponMessage;

  bool get isEmpty => items.isEmpty;

  bool get hasOutOfStockItems => items.any((i) => !i.inStock);

  factory CartSummary.fromMap(
    Map<String, dynamic> map, {
    String Function(String rawUrl)? resolveImageUrl,
  }) {
    final rawItems = (map['items'] as List<dynamic>?) ?? const [];
    return CartSummary(
      cartId: map['cart_id'] as String?,
      storeId: map['store_id'] as String?,
      storeName: map['store_name'] as String?,
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map((m) => CartItem.fromMap(m, resolveImageUrl: resolveImageUrl))
          .toList(),
      itemCount: (map['item_count'] as num?)?.toInt() ?? 0,
      subtotalPaise: (map['subtotal_paise'] as num?)?.toInt() ?? 0,
      deliveryFeePaise: (map['delivery_fee_paise'] as num?)?.toInt() ?? 0,
      discountPaise: (map['discount_paise'] as num?)?.toInt() ?? 0,
      taxPaise: (map['tax_paise'] as num?)?.toInt() ?? 0,
      totalPaise: (map['total_paise'] as num?)?.toInt() ?? 0,
      appliedCouponCode: map['applied_coupon_code'] as String?,
      couponValid: (map['coupon_valid'] as bool?) ?? false,
      couponMessage: map['coupon_message'] as String?,
    );
  }
}

/// Result returned by `public.place_order`.
class PlacedOrderResult {
  const PlacedOrderResult({
    required this.orderId,
    required this.orderNumber,
    required this.totalPaise,
    required this.status,
  });

  final String orderId;
  final String orderNumber;
  final int totalPaise;
  final String status;

  factory PlacedOrderResult.fromMap(Map<String, dynamic> map) {
    return PlacedOrderResult(
      orderId: map['order_id'] as String,
      orderNumber: map['order_number'] as String,
      totalPaise: (map['total_paise'] as num).toInt(),
      status: map['status'] as String,
    );
  }
}
