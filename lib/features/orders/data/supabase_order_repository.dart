import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/order.dart';

class SupabaseOrderRepository implements OrderRepository {
  SupabaseOrderRepository(this._client, this._buyer);
  final SupabaseClient _client;
  final String _buyer;

  static const _summary =
      'id,order_number,status,placed_at,total_paise,'
      'payments(provider,status),'
      'order_items(product_name_snapshot,variant_title_snapshot,quantity,line_total_paise)';
  static const _details =
      '$_summary,subtotal_paise,delivery_fee_paise,discount_paise,tax_paise,'
      'house:address_snapshot->>house_details,street:address_snapshot->>street,'
      'locality:address_snapshot->>locality,city:address_snapshot->>city,'
      'state:address_snapshot->>state,postcode:address_snapshot->>postal_code,'
      'order_status_history(to_status,created_at)';

  Future<T> _read<T>(Future<T> Function() query) async {
    try {
      return await query().timeout(const Duration(seconds: 15));
    } on AuthRetryableFetchException {
      rethrow;
    } on AuthException {
      throw const OrderAccessDenied();
    } on PostgrestException catch (e) {
      // Invalid UUIDs, missing sessions and RLS failures must never reveal
      // whether the supplied order belongs to a different customer.
      if (const {
        '22P02',
        '42501',
        '401',
        '403',
        'PGRST301',
        'PGRST302',
        'PGRST303',
      }.contains(e.code)) {
        throw const OrderAccessDenied();
      }
      rethrow;
    }
  }

  // RLS also permits store owners to see store orders. Keep the buyer predicate.
  @override
  Future<List<CustomerOrder>> list(OrderPage page) => _read(() async {
    final offset = page.page * OrderRepository.pageSize;
    final statuses = OrderStatus.values
        .where((s) => s.past == page.past)
        .map((s) => s.code)
        .toList();
    final rows = await _client
        .from('orders')
        .select(_summary)
        .eq('user_id', _buyer)
        .inFilter('status', statuses)
        .order('created_at')
        .order('id')
        .range(offset, offset + OrderRepository.pageSize);
    return rows.map(CustomerOrder.fromJson).toList(growable: false);
  });

  @override
  Future<OrderDetails?> details(String id) => _read(() async {
    final row = await _client
        .from('orders')
        .select(_details)
        .eq('user_id', _buyer)
        .eq('id', id)
        .maybeSingle();
    return row == null ? null : OrderDetails.fromJson(row);
  });
}
