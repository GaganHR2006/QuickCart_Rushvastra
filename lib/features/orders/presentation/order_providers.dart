import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/supabase_providers.dart';
import '../../authentication/presentation/auth_providers.dart';
import '../data/supabase_order_repository.dart';
import '../domain/order.dart';

final orderRepositoryProvider = Provider<OrderRepository?>((ref) {
  final buyer = ref.watch(currentUserProvider.select((user) => user?.id));
  if (buyer == null) return null;
  return SupabaseOrderRepository(ref.watch(supabaseClientProvider), buyer);
});

final ordersPageProvider = FutureProvider.autoDispose
    .family<List<CustomerOrder>, OrderPage>((ref, page) async {
      final repository = ref.watch(orderRepositoryProvider);
      if (repository == null) return const [];
      return repository.list(page);
    }, retry: (_, _) => null);

/// Only the tracking route listens. A slow read skips ticks instead of overlapping.
final orderDetailsProvider = StreamProvider.autoDispose
    .family<OrderDetails?, String>((ref, id) {
      final repository = ref.watch(orderRepositoryProvider);
      if (repository == null) return Stream.value(null);
      final events = StreamController<OrderDetails?>();
      Timer? timer;
      var loading = false;
      var stopped = false;
      var watching = true;
      var foreground =
          WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

      Future<void> read() async {
        if (loading || stopped || !watching || !foreground) return;
        loading = true;
        try {
          final details = await repository.details(id);
          if (stopped) return;
          events.add(details);
          if (details == null || details.order.status.terminal) {
            stopped = true;
            timer?.cancel();
          }
        } catch (error, stack) {
          if (stopped) return;
          if (error is OrderAccessDenied) {
            stopped = true;
            timer?.cancel();
            events.add(null);
          } else {
            events.addError(error, stack);
          }
        } finally {
          loading = false;
        }
      }

      void schedule() {
        timer?.cancel();
        if (stopped || !watching || !foreground) return;
        unawaited(read());
        timer = Timer.periodic(
          const Duration(seconds: 5),
          (_) => unawaited(read()),
        );
      }

      final lifecycle = AppLifecycleListener(
        onStateChange: (state) {
          foreground = state == AppLifecycleState.resumed;
          schedule();
        },
      );
      events.onListen = schedule;
      ref.onCancel(() {
        watching = false;
        timer?.cancel();
      });
      ref.onResume(() {
        watching = true;
        schedule();
      });
      ref.onDispose(() {
        stopped = true;
        timer?.cancel();
        lifecycle.dispose();
        unawaited(events.close());
      });
      return events.stream;
    }, retry: (_, _) => null);
