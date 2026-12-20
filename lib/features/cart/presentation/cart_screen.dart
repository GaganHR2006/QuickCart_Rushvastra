import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../addresses/presentation/address_providers.dart';
import '../../products/domain/product.dart';
import '../domain/cart_models.dart';
import 'cart_providers.dart';

/// Standalone Cart route wrapper.
class CartScreen extends StatelessWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Your Cart')),
      body: const SafeArea(child: CartView()),
    );
  }
}

/// Reusable Cart view embedded in [HomeScreen] Cart tab and [CartScreen].
class CartView extends ConsumerStatefulWidget {
  const CartView({super.key});

  @override
  ConsumerState<CartView> createState() => _CartViewState();
}

class _CartViewState extends ConsumerState<CartView> {
  late final TextEditingController _couponController;

  @override
  void initState() {
    super.initState();
    _couponController = TextEditingController(
      text: ref.read(cartCouponCodeProvider),
    );
  }

  @override
  void dispose() {
    _couponController.dispose();
    super.dispose();
  }

  Future<void> _placeOrder(String addressId) async {
    try {
      final order = await ref
          .read(cartControllerProvider.notifier)
          .placeOrder(addressId: addressId);
      if (!mounted) return;
      _couponController.clear();
      context.push(AppRoutes.orderSummary, extra: order);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final summaryAsync = ref.watch(cartSummaryProvider);
    final controllerState = ref.watch(cartControllerProvider);
    final defaultAddress = ref.watch(defaultAddressProvider);
    final isBusy = controllerState.isLoading;

    return summaryAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        key: const Key('cart_error_state'),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline,
                size: 40,
                color: AppColors.outOfStockText,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(error.toString(), textAlign: TextAlign.center),
              const SizedBox(height: AppSpacing.md),
              ElevatedButton(
                key: const Key('cart_retry_button'),
                onPressed: () => ref.invalidate(cartSummaryProvider),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
      data: (summary) {
        if (summary.isEmpty) {
          return Center(
            key: const Key('cart_empty_state'),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.shopping_cart_outlined,
                    size: 48,
                    color: AppColors.mutedText,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'Your cart is empty',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  const Text(
                    'Add items from any nearby store to get started.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.mutedText),
                  ),
                ],
              ),
            ),
          );
        }

        return Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
                  if (summary.storeName != null) ...[
                    Row(
                      children: [
                        const Icon(
                          Icons.storefront_outlined,
                          size: 18,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Fulfilled by ${summary.storeName}',
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  ...summary.items.map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: _CartItemCard(
                        item: item,
                        isBusy: isBusy,
                        onDecrement: () => ref
                            .read(cartControllerProvider.notifier)
                            .updateQuantity(
                              cartItemId: item.cartItemId,
                              quantity: item.quantity - 1,
                            ),
                        onIncrement: () => ref
                            .read(cartControllerProvider.notifier)
                            .updateQuantity(
                              cartItemId: item.cartItemId,
                              quantity: item.quantity + 1,
                            ),
                        onRemove: () => ref
                            .read(cartControllerProvider.notifier)
                            .removeItem(item.cartItemId),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _CouponCard(
                    controller: _couponController,
                    summary: summary,
                    onApply: () {
                      ref
                          .read(cartCouponCodeProvider.notifier)
                          .setCode(_couponController.text);
                    },
                    onClear: () {
                      _couponController.clear();
                      ref.read(cartCouponCodeProvider.notifier).clear();
                    },
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _AddressSelectorCard(
                    addressSummary: defaultAddress == null
                        ? null
                        : '${defaultAddress.label}: ${defaultAddress.formattedSummary}',
                    onChange: () => context.push(AppRoutes.addresses),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _PriceBreakdownCard(summary: summary),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: const BoxDecoration(
                color: AppColors.surface,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: ElevatedButton(
                key: const Key('cart_place_order_button'),
                onPressed: (isBusy ||
                        defaultAddress == null ||
                        summary.hasOutOfStockItems)
                    ? null
                    : () => _placeOrder(defaultAddress.id),
                child: isBusy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        'Place Order · ${formatInrPaise(summary.totalPaise)}',
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _CartItemCard extends StatelessWidget {
  const _CartItemCard({
    required this.item,
    required this.isBusy,
    required this.onDecrement,
    required this.onIncrement,
    required this.onRemove,
  });

  final CartItem item;
  final bool isBusy;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 64,
                height: 64,
                color: AppColors.softSurface,
                child: item.imageUrl != null && item.imageUrl!.isNotEmpty
                    ? Image.network(
                        item.imageUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const Icon(
                          Icons.inventory_2_outlined,
                          color: AppColors.mutedText,
                        ),
                      )
                    : const Icon(
                        Icons.inventory_2_outlined,
                        color: AppColors.mutedText,
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.productName,
                    style: Theme.of(context)
                        .textTheme
                        .titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    item.variantTitle,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: AppColors.mutedText),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text(
                        formatInrPaise(item.lineTotalPaise),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (!item.inStock)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.outOfStockBackground,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'Out of stock',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.outOfStockText,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  key: Key('cart_remove_${item.cartItemId}'),
                  tooltip: 'Remove item',
                  onPressed: isBusy ? null : onRemove,
                  icon: const Icon(Icons.delete_outline, size: 20),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: Key('cart_dec_${item.cartItemId}'),
                      onPressed: isBusy ? null : onDecrement,
                      icon: const Icon(Icons.remove_circle_outline, size: 20),
                    ),
                    Text(
                      '${item.quantity}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    IconButton(
                      key: Key('cart_inc_${item.cartItemId}'),
                      onPressed: isBusy || item.quantity >= 50 ? null : onIncrement,
                      icon: const Icon(Icons.add_circle_outline, size: 20),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CouponCard extends StatelessWidget {
  const _CouponCard({
    required this.controller,
    required this.summary,
    required this.onApply,
    required this.onClear,
  });

  final TextEditingController controller;
  final CartSummary summary;
  final VoidCallback onApply;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('cart_coupon_field'),
                    controller: controller,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Coupon code',
                      hintText: 'e.g. WELCOME100 or RUSH10',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  key: const Key('cart_apply_coupon_button'),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(84, 44),
                  ),
                  onPressed: onApply,
                  child: const Text('Apply'),
                ),
                if ((summary.appliedCouponCode ?? '').isNotEmpty)
                  IconButton(
                    tooltip: 'Clear coupon',
                    onPressed: onClear,
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
            if (summary.couponMessage != null &&
                summary.couponMessage!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                summary.couponMessage!,
                key: const Key('cart_coupon_message'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: summary.couponValid
                      ? AppColors.inStockText
                      : AppColors.outOfStockText,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AddressSelectorCard extends StatelessWidget {
  const _AddressSelectorCard({
    required this.addressSummary,
    required this.onChange,
  });

  final String? addressSummary;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: const Icon(
          Icons.location_on_outlined,
          color: AppColors.primary,
        ),
        title: const Text(
          'Delivery Address',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
        subtitle: Text(
          addressSummary ?? 'Please select a default delivery address',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: TextButton(
          onPressed: onChange,
          child: Text(addressSummary == null ? 'Select' : 'Change'),
        ),
      ),
    );
  }
}

class _PriceBreakdownCard extends StatelessWidget {
  const _PriceBreakdownCard({required this.summary});

  final CartSummary summary;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            _Row('Subtotal', formatInrPaise(summary.subtotalPaise)),
            const SizedBox(height: 6),
            _Row(
              'Delivery fee',
              summary.deliveryFeePaise == 0
                  ? 'Free'
                  : formatInrPaise(summary.deliveryFeePaise),
            ),
            if (summary.discountPaise > 0) ...[
              const SizedBox(height: 6),
              _Row(
                'Coupon discount',
                '-${formatInrPaise(summary.discountPaise)}',
                valueColor: AppColors.inStockText,
              ),
            ],
            const SizedBox(height: 6),
            _Row('Tax (inclusive)', formatInrPaise(summary.taxPaise)),
            const Divider(height: 16),
            _Row(
              'Total',
              formatInrPaise(summary.totalPaise),
              isBold: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(
    this.label,
    this.value, {
    this.isBold = false,
    this.valueColor,
  });

  final String label;
  final String value;
  final bool isBold;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontWeight: isBold ? FontWeight.w800 : FontWeight.w500,
      fontSize: isBold ? 16 : 14,
      color: valueColor ?? AppColors.text,
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: style.copyWith(color: AppColors.text)),
        Text(value, style: style),
      ],
    );
  }
}
