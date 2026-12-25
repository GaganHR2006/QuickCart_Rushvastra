import 'package:mocktail/mocktail.dart';
import 'package:quickcart/features/orders/domain/order.dart';

class MockOrders extends Mock implements OrderRepository {}

Map<String, dynamic> orderRow(
  String status, {
  String? payment = 'captured',
  String id = 'one',
}) => {
  'id': id,
  'order_number': 'TEST-$id',
  'status': status,
  'placed_at': '2026-12-25T04:00:00Z',
  'total_paise': 63950,
  'subtotal_paise': 59950,
  'delivery_fee_paise': 4000,
  'tax_paise': 0,
  'discount_paise': 0,
  'house': 'Test house',
  'city': 'Test city',
  'payments': [
    if (payment != null) {'provider': 'razorpay', 'status': payment},
  ],
  'order_items': [
    {
      'product_name_snapshot': 'Photo frame',
      'variant_title_snapshot': 'Oak',
      'quantity': 2,
      'line_total_paise': 59950,
    },
  ],
  'order_status_history': [
    {'to_status': status, 'created_at': '2026-12-25T04:02:00Z'},
    if (status != 'pending')
      {'to_status': 'pending', 'created_at': '2026-12-25T04:00:00Z'},
  ],
};

OrderDetails snapshot(
  String status, {
  String? payment = 'captured',
  String id = 'one',
}) => OrderDetails.fromJson(orderRow(status, payment: payment, id: id));
