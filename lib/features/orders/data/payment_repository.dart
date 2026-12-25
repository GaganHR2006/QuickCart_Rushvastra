import 'package:supabase_flutter/supabase_flutter.dart';

class PaymentOrder {
  const PaymentOrder({
    required this.id,
    required this.number,
    required this.totalPaise,
    required this.status,
    required this.placedAt,
    this.paymentStatus,
  });
  final String id, number, status;
  final int totalPaise;
  final DateTime placedAt;
  final String? paymentStatus;

  DateTime get deadline => placedAt.add(const Duration(minutes: 15));
  bool get confirmed => status == 'confirmed' && paymentStatus == 'captured';
  bool get payable => status == 'pending' && DateTime.now().isBefore(deadline);

  factory PaymentOrder.fromJson(Map<String, dynamic> row) {
    final payment = (row['payments'] as List)
        .where((p) => p['provider'] == 'razorpay')
        .singleOrNull;
    return PaymentOrder(
      id: row['id'],
      number: row['order_number'],
      totalPaise: row['total_paise'],
      status: row['status'],
      placedAt: DateTime.parse(row['placed_at']),
      paymentStatus: payment?['status'],
    );
  }
}

enum PaymentIssue {
  configuration,
  testKeyRequired,
  unavailable,
  processing,
  closed,
  mismatch,
}

class CheckoutOptions {
  const CheckoutOptions._(this.keyId, this.providerOrderId, this.amount);
  final String keyId, providerOrderId;
  final int amount;

  factory CheckoutOptions.checked(Map data, PaymentOrder order) {
    final key = data['key_id'],
        id = data['razorpay_order_id'],
        amount = data['amount'];
    if (key is! String ||
        !RegExp(r'^rzp_test_[A-Za-z0-9]+$').hasMatch(key) ||
        id is! String ||
        !RegExp(r'^order_[A-Za-z0-9]+$').hasMatch(id) ||
        amount is! int ||
        amount < 100 ||
        amount != order.totalPaise ||
        data['currency'] != 'INR') {
      throw PaymentIssue.mismatch;
    }
    if (!order.payable) throw PaymentIssue.closed;
    return CheckoutOptions._(key, id, amount);
  }

  Map<String, dynamic> get options => {
    'key': keyId,
    'order_id': providerOrderId,
    'amount': amount,
    'currency': 'INR',
    'name': 'QuickCart',
    'retry': {'enabled': false},
  };
}

typedef PaymentProof = ({String orderId, String paymentId, String signature});

class PaymentRepository {
  PaymentRepository(this._client);
  final SupabaseClient _client;
  static const _fields =
      'id,order_number,total_paise,status,placed_at,payments(provider,status)';
  String get _buyer =>
      _client.auth.currentUser?.id ?? (throw PaymentIssue.unavailable);
  Future<PaymentOrder> getOrder(String id) async => PaymentOrder.fromJson(
    await _client
        .from('orders')
        .select(_fields)
        .eq('user_id', _buyer)
        .eq('id', id)
        .single(),
  );

  Future<List<PaymentOrder>> pending() async {
    final rows = await _client
        .from('orders')
        .select(_fields)
        .eq('user_id', _buyer)
        .eq('status', 'pending')
        .order('placed_at');
    return rows.map(PaymentOrder.fromJson).toList();
  }

  Future<Map> _call(String name, Map<String, String> body) async {
    try {
      final response = await _client.functions.invoke(name, body: body);
      if (response.status == 202) throw PaymentIssue.processing;
      if (response.status != 200 || response.data is! Map) {
        throw PaymentIssue.unavailable;
      }
      return response.data as Map;
    } on FunctionException catch (e) {
      final details = e.details;
      throw switch (details is Map ? details['error'] : null) {
        'test_mode_required' => PaymentIssue.testKeyRequired,
        'payment_configuration_unavailable' => PaymentIssue.configuration,
        'order_not_payable' || 'order_not_found' => PaymentIssue.closed,
        'payment_mismatch' ||
        'invalid_signature' ||
        'provider_order_mismatch' => PaymentIssue.mismatch,
        _ => PaymentIssue.unavailable,
      };
    }
  }

  // A null result means the server reconciled an earlier attempt. Reload the order.
  Future<CheckoutOptions?> create(PaymentOrder order) async {
    final data = await _call('create-payment', {'order_id': order.id});
    if (data['payment_status'] != null) return null;
    return CheckoutOptions.checked(data, order);
  }

  Future<void> verify(PaymentProof proof) async {
    await _call('verify-payment', {
      'razorpay_order_id': proof.orderId,
      'razorpay_payment_id': proof.paymentId,
      'razorpay_signature': proof.signature,
    });
  }
}
