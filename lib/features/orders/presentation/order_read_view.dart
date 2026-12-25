import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../domain/order.dart';

/// Keep a successful read only for this buyer and query. A missing order or
/// revoked access must replace the entire view, including the saved address.
class OrderReadView<T> extends StatefulWidget {
  const OrderReadView({
    required super.key,
    required this.result,
    required this.refresh,
    required this.content,
    required this.unavailable,
  });
  final AsyncValue<T> result;
  final VoidCallback refresh;
  final Widget Function(T data) content;
  final Widget unavailable;

  @override
  State<OrderReadView<T>> createState() => _OrderReadViewState<T>();
}

class _OrderReadViewState<T> extends State<OrderReadView<T>> {
  AsyncData<T>? _last;

  @override
  void initState() {
    super.initState();
    _remember();
  }

  @override
  void didUpdateWidget(OrderReadView<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _remember();
  }

  void _remember() {
    final result = widget.result;
    if (result.error is OrderAccessDenied || result.isReloading) {
      _last = null;
    } else if (result is AsyncData<T> && !result.isLoading) {
      _last = result.value == null ? null : result;
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = widget.result;
    final last = _last;
    if (result.error is OrderAccessDenied) return widget.unavailable;
    if (last == null) {
      if (result.isLoading) {
        return const Center(child: CircularProgressIndicator());
      }
      if (!result.hasError) return widget.unavailable;
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined, size: 36),
            const SizedBox(height: 12),
            const Text('Could not load order information.'),
            TextButton(onPressed: widget.refresh, child: const Text('Retry')),
          ],
        ),
      );
    }
    return Column(
      children: [
        if (result.hasError)
          Material(
            color: AppColors.warningBackground,
            child: Padding(
              padding: const EdgeInsets.only(left: 16, right: 4),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Could not refresh. Showing the last update.',
                      style: TextStyle(color: AppColors.warningText),
                    ),
                  ),
                  TextButton(
                    onPressed: result.isLoading ? null : widget.refresh,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ),
        if (result.isLoading) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          key: const ValueKey('order-content'),
          child: widget.content(last.value),
        ),
      ],
    );
  }
}
