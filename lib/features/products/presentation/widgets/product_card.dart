import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/product.dart';

/// Compact catalogue product card showing image, INR price, MRP, and stock pill.
class ProductCard extends StatelessWidget {
  const ProductCard({
    super.key,
    required this.product,
    required this.isInStock,
    required this.onTap,
    this.showAvailabilityBadge = true,
  });

  final Product product;
  final bool isInStock;
  final VoidCallback onTap;
  final bool showAvailabilityBadge;

  @override
  Widget build(BuildContext context) {
    final price = product.displayPricePaise;
    final mrp = product.displayMrpPaise;
    final hasDiscount = mrp != null && mrp > price;
    final imageUrl = product.primaryImageUrl;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radius),
      child: Card(
        clipBehavior: Clip.antiAlias,
        margin: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1.05,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: AppColors.softSurface,
                    child: imageUrl != null && imageUrl.isNotEmpty
                        ? Image.network(
                            imageUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const _ImagePlaceholder(),
                          )
                        : const _ImagePlaceholder(),
                  ),
                  if (showAvailabilityBadge)
                    Positioned(
                      top: AppSpacing.sm,
                      left: AppSpacing.sm,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: isInStock
                              ? AppColors.inStockBackground
                              : AppColors.outOfStockBackground,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          isInStock ? 'In stock' : 'Out of stock',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isInStock
                                ? AppColors.inStockText
                                : AppColors.outOfStockText,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppColors.text,
                        ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text(
                        formatInrPaise(price),
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                      ),
                      if (hasDiscount) ...[
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            formatInrPaise(mrp),
                            overflow: TextOverflow.ellipsis,
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: AppColors.mutedText,
                                      decoration: TextDecoration.lineThrough,
                                    ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImagePlaceholder extends StatelessWidget {
  const _ImagePlaceholder();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Icon(
        Icons.inventory_2_outlined,
        size: 36,
        color: AppColors.mutedText,
      ),
    );
  }
}
