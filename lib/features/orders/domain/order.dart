enum OrderStatus {
  pending('pending', 'Payment pending'),
  confirmed('confirmed', 'Order confirmed'),
  storeAccepted('store_accepted', 'Store accepted your order'),
  preparing('preparing', 'Preparing your order'),
  packed('packed', 'Order packed'),
  riderAssigned('rider_assigned', 'Delivery partner assigned'),
  outForDelivery('out_for_delivery', 'Out for delivery'),
  delivered('delivered', 'Delivered'),
  cancelled('cancelled', 'Order cancelled'),
  refundPending('refund_pending', 'Refund pending'),
  refunded('refunded', 'Refund completed');

  const OrderStatus(this.code, this.label);
  final String code;
  final String label;

  static OrderStatus parse(String code) =>
      values.firstWhere((status) => status.code == code);

  bool get terminal =>
      this == delivered || this == cancelled || this == refunded;
  bool get past => terminal || this == refundPending;

  static const fulfillment = [
    confirmed,
    storeAccepted,
    preparing,
    packed,
    riderAssigned,
    outForDelivery,
    delivered,
  ];
}

class OrderItem {
  const OrderItem(this.name, this.variant, this.quantity, this.linePaise);
  final String name, variant;
  final int quantity, linePaise;

  factory OrderItem.fromJson(Map<String, dynamic> row) => OrderItem(
    row['product_name_snapshot'],
    row['variant_title_snapshot'],
    row['quantity'],
    row['line_total_paise'],
  );
}

class CustomerOrder {
  const CustomerOrder({
    required this.id,
    required this.number,
    required this.status,
    required this.placedAt,
    required this.items,
    required this.totalPaise,
    this.paymentStatus,
  });
  final String id, number;
  final OrderStatus status;
  final DateTime placedAt;
  final List<OrderItem> items;
  final int totalPaise;
  final String? paymentStatus;

  int get itemCount => items.fold(0, (n, item) => n + item.quantity);
  DateTime get paymentDeadline => placedAt.add(const Duration(minutes: 15));
  bool get paymentExpired =>
      status == OrderStatus.pending &&
      !DateTime.now().isBefore(paymentDeadline);
  String get paymentLabel => switch (paymentStatus) {
    'captured' => 'Paid',
    'refund_pending' => 'Refund pending',
    'refunded' => 'Refund completed',
    'authorized' => 'Awaiting capture',
    'failed' => 'Payment failed',
    _ => status == OrderStatus.cancelled ? 'Unpaid' : 'Payment pending',
  };

  factory CustomerOrder.fromJson(Map<String, dynamic> row) {
    final payment = (row['payments'] as List)
        .where((p) => p['provider'] == 'razorpay')
        .singleOrNull;
    return CustomerOrder(
      id: row['id'],
      number: row['order_number'],
      status: OrderStatus.parse(row['status']),
      placedAt: DateTime.parse(row['placed_at']),
      totalPaise: row['total_paise'],
      items: (row['order_items'] as List)
          .cast<Map<String, dynamic>>()
          .map(OrderItem.fromJson)
          .toList(growable: false),
      paymentStatus: payment?['status'],
    );
  }
}

class OrderDetails {
  const OrderDetails({
    required this.order,
    required this.history,
    required this.address,
    required this.subtotalPaise,
    required this.deliveryPaise,
    required this.taxPaise,
    required this.discountPaise,
  });
  final CustomerOrder order;
  // The transition graph is acyclic. Keep the first actual timestamp per stage.
  final Map<OrderStatus, DateTime> history;
  final String address;
  final int subtotalPaise, deliveryPaise, taxPaise, discountPaise;

  factory OrderDetails.fromJson(Map<String, dynamic> row) {
    final history = <OrderStatus, DateTime>{};
    for (final event in row['order_status_history'] as List) {
      final stage = OrderStatus.parse(event['to_status']);
      final at = DateTime.parse(event['created_at']);
      if (history[stage] == null || at.isBefore(history[stage]!)) {
        history[stage] = at;
      }
    }
    final address = [
      for (final key in [
        'house',
        'street',
        'locality',
        'city',
        'state',
        'postcode',
      ])
        if (row[key] is String && (row[key] as String).trim().isNotEmpty)
          (row[key] as String).trim(),
    ].join(', ');
    return OrderDetails(
      order: CustomerOrder.fromJson(row),
      history: Map.unmodifiable(history),
      address: address,
      subtotalPaise: row['subtotal_paise'],
      deliveryPaise: row['delivery_fee_paise'],
      taxPaise: row['tax_paise'],
      discountPaise: row['discount_paise'],
    );
  }
}

typedef OrderPage = ({bool past, int page});

class OrderAccessDenied implements Exception {
  const OrderAccessDenied();
}

abstract interface class OrderRepository {
  static const pageSize = 20;

  /// Includes one lookahead row for the next-page control.
  Future<List<CustomerOrder>> list(OrderPage page);
  Future<OrderDetails?> details(String id);
}
