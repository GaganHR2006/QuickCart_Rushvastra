import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../cart/presentation/cart_providers.dart';
import '../../products/domain/product.dart';
import '../data/payment_repository.dart';
import 'payment_providers.dart';

class OrderSummaryScreen extends ConsumerStatefulWidget {
  const OrderSummaryScreen({super.key, required this.orderId});
  final String orderId;
  @override
  ConsumerState<OrderSummaryScreen> createState() => _OrderSummaryScreenState();
}

class _OrderSummaryScreenState extends ConsumerState<OrderSummaryScreen> {
  bool _busy = false;
  String? _notice;
  Timer? _expiry;
  late final AppLifecycleListener _listener;
  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(
      onResume: () {
        if (!_busy) _reload();
      },
    );
  }

  @override
  void dispose() {
    _listener.dispose();
    _expiry?.cancel();
    super.dispose();
  }

  void _reload() {
    ref.invalidate(paymentOrderProvider(widget.orderId));
    ref.invalidate(pendingOrdersProvider);
  }

  Future<void> _pay(PaymentOrder order) async {
    if (_busy || !order.payable) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    String? message;
    try {
      final repo = ref.read(paymentRepositoryProvider);
      final checkout = await repo.create(order);
      if (!mounted || checkout == null) return;
      final proof = await ref.read(checkoutProvider).open(checkout);
      if (proof == null) {
        message = 'Checkout closed. You can retry or cancel this order.';
        return;
      }
      await repo.verify(proof);
    } catch (e) {
      message = switch (e) {
        PaymentIssue.configuration =>
          'Razorpay test keys are missing on the server.',
        PaymentIssue.testKeyRequired =>
          'The server requires a Razorpay test key ID.',
        PaymentIssue.processing => 'Payment is processing. Retry to check its status before paying again.',
        PaymentIssue.closed => 'This order is no longer available for payment.',
        PaymentIssue.mismatch => 'Payment details could not be verified. Check the order before retrying.',
        _ =>
          'Payment could not be confirmed. Retry to check the payment status.',
      };
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _notice = message;
        });
        _reload();
      }
    }
  }

  Future<void> _cancel() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Cancel this order?'),
        content: const Text(
          'This releases the reserved items. If you already paid, check the payment status first.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Keep order'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Yes, cancel order'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      await ref
          .read(cartControllerProvider.notifier)
          .cancelOrder(widget.orderId);
    } catch (_) {
      _notice = 'Could not cancel this order. Check its status and try again.';
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _reload();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(paymentOrderProvider(widget.orderId));
    _expiry?.cancel();
    final current = result.value;
    if (current != null && current.payable) {
      _expiry = Timer(current.deadline.difference(DateTime.now()), () {
        if (!_busy) {
          _reload();
        }
      });
    }
    if (current != null &&
        current.status == 'pending' &&
        !current.payable &&
        DateTime.now().difference(current.deadline).inSeconds < 65) {
      _expiry = Timer(
        current.deadline
            .add(const Duration(seconds: 66))
            .difference(DateTime.now()),
        () {
          if (!_busy) _reload();
        },
      );
    }
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Order payment'),
          actions: [
            IconButton(
              onPressed: _busy ? null : _reload,
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SafeArea(
          child: result.when(
            skipLoadingOnRefresh: false,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => Center(
              child: TextButton(
                onPressed: _reload,
                child: const Text('Could not load this order. Retry'),
              ),
            ),
            data: _summary,
          ),
        ),
      ),
    );
  }

  Widget _summary(PaymentOrder order) {
    final pending = order.payable;
    final title = switch (order.paymentStatus) {
      'refund_pending' => 'Refund pending',
      'refunded' => 'Payment refunded',
      _ when order.confirmed => 'Payment confirmed',
      _ when order.status == 'cancelled' => 'Order cancelled',
      _ when pending => 'Payment pending',
      _ when order.status == 'pending' => 'Payment window expired',
      _ => 'Payment unavailable',
    };
    final retry = _notice != null || order.paymentStatus != null;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              children: [
                Icon(
                  order.confirmed
                      ? Icons.check_circle_outline
                      : pending
                      ? Icons.schedule
                      : Icons.info_outline,
                  size: 56,
                  color: order.confirmed
                      ? AppColors.inStockText
                      : AppColors.primary,
                ),
                const SizedBox(height: 12),
                Text(
                  title,
                  style: Theme.of(context).textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text('Order #${order.number}'),
                const SizedBox(height: 8),
                Text(
                  formatInrPaise(order.totalPaise),
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                if (pending)
                  Text(
                    'Pay by ${TimeOfDay.fromDateTime(order.deadline.toLocal()).format(context)} · Razorpay test mode',
                  ),
                if (order.paymentStatus == 'refund_pending')
                  const Text(
                    'The order was cancelled. Your payment needs a refund review.',
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (_busy)
          const Center(child: CircularProgressIndicator())
        else if (pending) ...[
          if (_notice != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(_notice!, textAlign: TextAlign.center),
            ),
          ElevatedButton(
            onPressed: () => _pay(order),
            child: Text(retry ? 'Retry payment' : 'Pay now'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('order_summary_cancel_button'),
            onPressed: _cancel,
            child: const Text('Cancel order'),
          ),
        ],
        if (!_busy && order.confirmed)
          ElevatedButton.icon(
            onPressed: () =>
                context.pushReplacement(AppRoutes.trackingPath(order.id)),
            icon: const Icon(Icons.local_shipping_outlined),
            label: const Text('Track Order'),
          ),
        TextButton(
          onPressed: _busy ? null : () => context.go(AppRoutes.home),
          child: const Text('Back to Home'),
        ),
      ],
    );
  }
}
