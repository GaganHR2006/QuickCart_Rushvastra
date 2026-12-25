import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../domain/order.dart';
import 'order_format.dart';
import 'order_providers.dart';
import 'order_timeline.dart';

class OrderTrackingScreen extends ConsumerWidget {
  const OrderTrackingScreen({super.key, required this.orderId});
  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Release the polling subscription while another route covers this one.
    if (ModalRoute.isCurrentOf(context) == false) {
      return const SizedBox.shrink();
    }
    final provider = orderDetailsProvider(orderId);
    final result = ref.watch(provider);
    void refresh() => ref.invalidate(provider);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          result.value?.order.status.past == true
              ? 'Order details'
              : 'Track Order',
        ),
        actions: [
          IconButton(
            onPressed: result.isLoading ? null : refresh,
            tooltip: 'Refresh order',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: result.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(
            child: TextButton(
              onPressed: refresh,
              child: const Text('Could not load order. Retry'),
            ),
          ),
          data: (details) => details == null
              ? const Center(child: Text('Order unavailable'))
              : _Body(details),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body(this.details);
  final OrderDetails details;

  @override
  Widget build(BuildContext context) {
    final order = details.order;
    final text = Theme.of(context).textTheme;
    final pending = order.status == OrderStatus.pending;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            color: AppColors.softSurface,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Order #${order.number}', style: text.labelLarge),
                  const SizedBox(height: 6),
                  Text(
                    order.paymentExpired
                        ? 'Payment window expired'
                        : order.status.label,
                    style: text.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text('Placed ${orderTime(context, order.placedAt)}'),
                  if (pending && !order.paymentExpired)
                    TextButton(
                      onPressed: () => context.pushReplacement(
                        AppRoutes.paymentPath(order.id),
                      ),
                      child: const Text('Pay or cancel'),
                    ),
                ],
              ),
            ),
          ),
          _Section('Order progress', [OrderTimeline(details: details)]),
          if (details.address.isNotEmpty)
            _Section('Delivery address', [Text(details.address)]),
          _Section('Order details', [
            for (final item in order.items)
              _Price(
                '${item.quantity} × ${item.name}',
                orderAmount(item.linePaise),
                subtitle: item.variant,
              ),
            const Divider(),
            _Price('Subtotal', orderAmount(details.subtotalPaise)),
            _Price('Delivery fee', orderAmount(details.deliveryPaise)),
            if (details.discountPaise != 0)
              _Price('Discount', '−${orderAmount(details.discountPaise)}'),
            if (details.taxPaise != 0)
              _Price('Tax', orderAmount(details.taxPaise)),
            const Divider(),
            _Price('Order total', orderAmount(order.totalPaise), bold: true),
            _Price('Payment', order.paymentLabel),
          ]),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.children);
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    ),
  );
}

class _Price extends StatelessWidget {
  const _Price(this.label, this.value, {this.subtitle, this.bold = false});
  final String label, value;
  final String? subtitle;
  final bool bold;
  @override
  Widget build(BuildContext context) {
    final style = bold ? Theme.of(context).textTheme.titleMedium : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: style),
                if (subtitle?.isNotEmpty == true)
                  Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 10),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.4,
            ),
            child: Text(value, textAlign: TextAlign.end, style: style),
          ),
        ],
      ),
    );
  }
}
