import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../domain/order.dart';
import 'order_format.dart';
import 'order_providers.dart';
import 'order_read_view.dart';

class OrdersTab extends ConsumerStatefulWidget {
  const OrdersTab({super.key});

  @override
  ConsumerState<OrdersTab> createState() => _OrdersTabState();
}

class _OrdersTabState extends ConsumerState<OrdersTab> {
  Timer? _expiry;
  bool _past = false;
  int _page = 0;
  late final AppLifecycleListener _listener;
  OrderPage get _query => (past: _past, page: _page);

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(onResume: _refresh);
  }

  @override
  void dispose() {
    _expiry?.cancel();
    _listener.dispose();
    super.dispose();
  }

  void _refresh() => ref.invalidate(ordersPageProvider(_query));

  Future<void> _open(CustomerOrder order) async {
    if (order.status == OrderStatus.pending) {
      await context.push(AppRoutes.paymentPath(order.id));
    } else {
      await context.push(AppRoutes.trackingPath(order.id));
    }
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final orders = ref.watch(ordersPageProvider(_query));
    // Match the existing checkout deadline, then let the minute sweep catch up.
    _expiry?.cancel();
    if (!_past && orders.hasValue && !orders.isLoading && !orders.hasError) {
      final now = DateTime.now();
      final deadlines = [
        for (final order in orders.requireValue)
          if (order.status == OrderStatus.pending) ...[
            order.paymentDeadline,
            order.paymentDeadline.add(const Duration(seconds: 66)),
          ],
      ].where((time) => time.isAfter(now)).toList()..sort();
      if (deadlines.isNotEmpty) {
        _expiry = Timer(deadlines.first.difference(now), _refresh);
      }
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'My Orders',
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              IconButton(
                onPressed: orders.isLoading ? null : _refresh,
                tooltip: 'Refresh orders',
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<bool>(
            expandedInsets: EdgeInsets.zero,
            segments: const [
              ButtonSegment(value: false, label: Text('Active')),
              ButtonSegment(value: true, label: Text('Past')),
            ],
            selected: {_past},
            showSelectedIcon: false,
            onSelectionChanged: (value) => setState(() {
              _past = value.single;
              _page = 0;
            }),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: OrderReadView<List<CustomerOrder>>(
            key: ValueKey((ref.watch(orderRepositoryProvider), _query)),
            result: orders,
            refresh: _refresh,
            unavailable: const Center(
              child: Text('Sign in again to see your orders.'),
            ),
            content: (rows) {
              if (rows.isEmpty && _page == 0) {
                return Center(
                  child: Text(_past ? 'No past orders' : 'No active orders'),
                );
              }
              const size = OrderRepository.pageSize;
              return ListView(
                key: ValueKey(_query),
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                children: [
                  for (final order in rows.take(size))
                    _OrderCard(order: order, onTap: () => _open(order)),
                  if (_page > 0 || rows.length > size)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton(
                          onPressed: _page > 0
                              ? () => setState(() => _page--)
                              : null,
                          child: const Text('Previous'),
                        ),
                        Text('Page ${_page + 1}'),
                        TextButton(
                          onPressed: rows.length > size
                              ? () => setState(() => _page++)
                              : null,
                          child: const Text('Next'),
                        ),
                      ],
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order, required this.onTap});
  final CustomerOrder order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pending = order.status == OrderStatus.pending;
    final action = pending
        ? (order.paymentExpired
              ? 'View payment'
              : order.paymentStatus == null
              ? 'Pay or cancel'
              : 'Resume payment')
        : (order.status.past ? 'View details' : 'Track Order');
    final count = order.itemCount;
    final first = order.items.firstOrNull;
    final theme = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      order.paymentExpired
                          ? 'Payment window expired'
                          : order.status.label,
                      style: theme.titleMedium?.copyWith(
                        color: pending
                            ? AppColors.warningText
                            : AppColors.primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * 0.38,
                    ),
                    child: Text(
                      orderAmount(order.totalPaise),
                      style: theme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (first != null)
                Text(first.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(
                '$count ${count == 1 ? 'item' : 'items'} · ${orderTime(context, order.placedAt)}',
                style: theme.bodySmall,
              ),
              if (pending && !order.paymentExpired)
                Text(
                  'Pay by ${TimeOfDay.fromDateTime(order.paymentDeadline.toLocal()).format(context)}',
                  style: theme.bodySmall,
                ),
              if (order.status == OrderStatus.cancelled &&
                  order.paymentStatus != null)
                Text(order.paymentLabel),
              const Divider(height: 24),
              Row(
                children: [
                  Expanded(
                    child: Text('#${order.number}', style: theme.bodySmall),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    action,
                    style: theme.labelLarge?.copyWith(color: AppColors.primary),
                  ),
                  const Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: AppColors.primary,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
