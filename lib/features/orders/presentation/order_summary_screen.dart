import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../cart/domain/cart_models.dart';
import '../../cart/presentation/cart_providers.dart';
import '../../products/domain/product.dart';

/// Phase 5 Order Summary screen shown after `place_order` succeeds.
class OrderSummaryScreen extends ConsumerStatefulWidget {
  const OrderSummaryScreen({super.key, required this.order});

  final PlacedOrderResult order;

  @override
  ConsumerState<OrderSummaryScreen> createState() => _OrderSummaryScreenState();
}

class _OrderSummaryScreenState extends ConsumerState<OrderSummaryScreen> {
  late String _status;
  bool _isCancelling = false;

  @override
  void initState() {
    super.initState();
    _status = widget.order.status;
  }

  Future<void> _cancelOrder() async {
    setState(() => _isCancelling = true);
    try {
      await ref
          .read(cartControllerProvider.notifier)
          .cancelOrder(widget.order.orderId);
      if (!mounted) return;
      setState(() => _status = 'cancelled');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Order cancelled.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    } finally {
      if (mounted) {
        setState(() => _isCancelling = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCancelled = _status == 'cancelled';
    return Scaffold(
      appBar: AppBar(title: const Text('Order Summary')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    children: [
                      Icon(
                        isCancelled
                            ? Icons.cancel_outlined
                            : Icons.check_circle_outline,
                        size: 56,
                        color: isCancelled
                            ? AppColors.outOfStockText
                            : AppColors.inStockText,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        isCancelled ? 'Order Cancelled' : 'Order Placed',
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'Order #${widget.order.orderNumber}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text('Status: $_status'),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'Total: ${formatInrPaise(widget.order.totalPaise)}',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              if (_status == 'pending') ...[
                OutlinedButton(
                  key: const Key('order_summary_cancel_button'),
                  onPressed: _isCancelling ? null : _cancelOrder,
                  child: _isCancelling
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Cancel Order'),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              ElevatedButton(
                onPressed: () => context.go(AppRoutes.home),
                child: const Text('Back to Home'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
