import 'package:flutter_test/flutter_test.dart';
import 'package:quickcart/features/products/domain/product.dart';

void main() {
  group('Catalog domain models', () {
    const product = Product(
      id: 'prod-1',
      categoryId: 'cat-festival',
      categoryName: 'Festival',
      name: 'Brass Lotus Diya Set',
      slug: 'brass-lotus-diya-set',
      brand: 'KalaVastra',
      attributes: {'popular': 'true'},
      basePricePaise: 89900,
      images: [
        ProductImage(
          id: 'img-2',
          productId: 'prod-1',
          imageUrl: 'festival/brass-lotus-diya-set/alt.webp',
          sortOrder: 1,
          isPrimary: false,
        ),
        ProductImage(
          id: 'img-1',
          productId: 'prod-1',
          imageUrl: 'festival/brass-lotus-diya-set/cover.webp',
          sortOrder: 2,
          isPrimary: true,
        ),
      ],
      variants: [
        ProductVariant(
          id: 'var-1',
          productId: 'prod-1',
          sku: 'SKU-1',
          title: 'Antique Brass / Set of 4',
          size: 'Set of 4',
          color: 'Antique Brass',
          pricePaise: 89900,
          mrpPaise: 119900,
          isActive: true,
        ),
        ProductVariant(
          id: 'var-2',
          productId: 'prod-1',
          sku: 'SKU-2',
          title: 'Rose Gold / Set of 8',
          size: 'Set of 8',
          color: 'Rose Gold',
          pricePaise: 149900,
          mrpPaise: 189900,
          isActive: true,
        ),
        ProductVariant(
          id: 'var-3',
          productId: 'prod-1',
          sku: 'SKU-3',
          title: 'Inactive Variant',
          size: 'Gift Box',
          color: 'Matte Copper',
          pricePaise: 50000,
          isActive: false,
        ),
      ],
    );

    test('isPopular checks exact string "true"', () {
      expect(product.isPopular, isTrue);

      const nonPopular = Product(
        id: 'prod-2',
        categoryId: 'cat-1',
        name: 'Plain',
        slug: 'plain',
        attributes: {'popular': true},
        basePricePaise: 10000,
      );
      expect(nonPopular.isPopular, isFalse);
    });

    test('primaryImageUrl prioritizes isPrimary over sortOrder', () {
      expect(
        product.primaryImageUrl,
        'festival/brass-lotus-diya-set/cover.webp',
      );
    });

    test('matchingVariants filters active variants by price, size, and color',
        () {
      expect(
        product.matchingVariants(const CatalogFilter(maxPricePaise: 100000)),
        hasLength(1),
      );
      expect(
        product
            .matchingVariants(
              const CatalogFilter(size: 'Set of 8', color: 'Rose Gold'),
            )
            .single
            .id,
        'var-2',
      );
      expect(
        product.matchingVariants(const CatalogFilter(size: 'Gift Box')),
        isEmpty,
      );
    });

    test('discountPercent and formatInrPaise format INR values cleanly', () {
      expect(product.variants.first.discountPercent, 25);
      expect(formatInrPaise(89900), '₹899');
      expect(formatInrPaise(189900), '₹1,899');
      expect(formatInrPaise(1249900), '₹12,499');
    });

    test('ServiceableStore computes bounded delivery estimate', () {
      const nearStore = ServiceableStore(
        storeId: 's1',
        name: 'Hub',
        slug: 'hub',
        city: 'Bengaluru',
        deliveryRadiusMeters: 5000,
        distanceMeters: 400,
      );
      expect(nearStore.estimatedMinutes, inInclusiveRange(10, 45));
    });
  });
}
