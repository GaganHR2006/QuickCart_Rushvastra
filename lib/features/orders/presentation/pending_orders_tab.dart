import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
import '../../products/domain/product.dart';
import 'payment_providers.dart';

class PendingOrdersTab extends ConsumerStatefulWidget {
  const PendingOrdersTab({super.key});
  @override
  ConsumerState<PendingOrdersTab> createState() => _PendingOrdersTabState();
}

class _PendingOrdersTabState extends ConsumerState<PendingOrdersTab> {
  late final AppLifecycleListener _listener;
  Timer? _expiry;
  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(onResume: _reload);
  }

  void _reload() => ref.invalidate(pendingOrdersProvider);
  @override
  void dispose() {
    _listener.dispose();
    _expiry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final orders = ref.watch(pendingOrdersProvider);
    _expiry?.cancel();
    final pending = orders.value?.where((o) => o.payable).toList() ?? [];
    if (pending.isNotEmpty) {
      _expiry = Timer(
        pending.last.deadline.difference(DateTime.now()),
        _reload,
      );
    }
    return Column(
      children: [
        ListTile(
          title: Text(
            'Orders',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          subtitle: const Text('Pending payments'),
          trailing: IconButton(
            onPressed: _reload,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
          ),
        ),
        Expanded(
          child: orders.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => Center(
              child: TextButton(
                onPressed: _reload,
                child: const Text('Could not load orders. Retry'),
              ),
            ),
            data: (_) => pending.isEmpty
                ? const Center(child: Text('No pending payments'))
                : ListView.builder(
                    itemCount: pending.length,
                    itemBuilder: (context, index) {
                      final order = pending[index];
                      return Card(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 6,
                        ),
                        child: ListTile(
                          title: Text('Order #${order.number}'),
                          subtitle: Text(
                            '${formatInrPaise(order.totalPaise)} · Payment pending',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () async {
                            await context.push(AppRoutes.paymentPath(order.id));
                            if (mounted) _reload();
                          },
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}
