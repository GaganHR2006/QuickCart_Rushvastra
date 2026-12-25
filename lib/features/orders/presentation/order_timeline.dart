import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../domain/order.dart';
import 'order_format.dart';

class OrderTimeline extends StatelessWidget {
  const OrderTimeline({super.key, required this.details});
  final OrderDetails details;

  @override
  Widget build(BuildContext context) {
    final status = details.order.status;
    final history = details.history;
    // Use the transition graph for ordering. Several events may share a timestamp.
    final stages = OrderStatus.fulfillment.contains(status)
        ? OrderStatus.fulfillment
        : OrderStatus.values
              .where((stage) => stage == status || history.containsKey(stage))
              .toList();
    final current = stages.indexOf(status);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < stages.length; i++)
          _Milestone(
            status: stages[i],
            at: history[stages[i]],
            current: i == current,
            complete: i < current || i == current && status.terminal,
            last: i == stages.length - 1,
            past: i < current,
          ),
      ],
    );
  }
}

class _Milestone extends StatelessWidget {
  const _Milestone({
    required this.status,
    required this.at,
    required this.current,
    required this.complete,
    required this.last,
    required this.past,
  });
  final OrderStatus status;
  final DateTime? at;
  final bool current, complete, last, past;

  @override
  Widget build(BuildContext context) {
    final cancelled = status == OrderStatus.cancelled;
    final color = cancelled
        ? AppColors.outOfStockText
        : complete
        ? AppColors.inStockText
        : current
        ? AppColors.primary
        : AppColors.mutedText;
    final icon = cancelled
        ? Icons.cancel
        : complete
        ? Icons.check_circle
        : current
        ? Icons.radio_button_checked
        : Icons.radio_button_unchecked;
    final step = status == OrderStatus.pending && !current
        ? 'Order placed'
        : status.label;
    return Semantics(
      key: ValueKey('timeline-${status.code}'),
      label: current
          ? 'Current status'
          : complete
          ? 'Completed'
          : 'Upcoming',
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 24,
              child: Column(
                children: [
                  Icon(icon, size: 22, color: color),
                  if (!last)
                    Expanded(
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 2),
                        width: 2,
                        color: past ? AppColors.inStockText : AppColors.border,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: last ? 0 : 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      step,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: current ? FontWeight.w800 : FontWeight.w500,
                        color: current
                            ? color
                            : complete
                            ? AppColors.text
                            : AppColors.mutedText,
                      ),
                    ),
                    if (at != null && (current || complete))
                      Text(
                        orderTime(context, at!),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
