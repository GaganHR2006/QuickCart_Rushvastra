import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/supabase_providers.dart';
import '../../authentication/presentation/auth_providers.dart';
import '../data/payment_repository.dart';
import '../data/razorpay_checkout.dart';

final paymentRepositoryProvider = Provider((ref) {
  ref.watch(currentUserProvider.select((user) => user?.id));
  return PaymentRepository(ref.watch(supabaseClientProvider));
});
final checkoutProvider = Provider((ref) => RazorpayCheckout());
final pendingOrdersProvider = FutureProvider.autoDispose<List<PaymentOrder>>(
  (ref) => ref.watch(paymentRepositoryProvider).pending(),
  retry: (_, _) => null,
);
final paymentOrderProvider = FutureProvider.autoDispose
    .family<PaymentOrder, String>(
      (ref, id) => ref.watch(paymentRepositoryProvider).getOrder(id),
      retry: (_, _) => null,
    );
