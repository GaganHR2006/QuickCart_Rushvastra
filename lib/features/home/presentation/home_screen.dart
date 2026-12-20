import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../addresses/domain/address.dart';
import '../../addresses/presentation/address_providers.dart';
import '../../authentication/presentation/auth_providers.dart';
import '../../categories/domain/category.dart';
import '../../products/domain/product.dart';
import '../../products/presentation/catalog_providers.dart';
import '../../products/presentation/widgets/product_card.dart';
import '../../profile/presentation/profile_providers.dart';

/// Phase 3 Home shell with address availability, categories, popular picks,
/// curated Gifts/Festival sections, and 4-tab navigation (Orders/Cart placeholders).
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _selectedTab = 0;

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final isSigningOut = authState.isLoading;

    ref.listen(authControllerProvider, (_, next) {
      if (next.hasError && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(next.error.toString())),
        );
      }
    });

    final body = switch (_selectedTab) {
      0 => _HomeCatalogTab(isSigningOut: isSigningOut),
      1 => const _CategoriesTabBody(),
      2 => const _PlaceholderTab(
          icon: Icons.receipt_long_outlined,
          title: 'Orders',
          subtitle: 'Order history and live tracking arrive in Phase 5.',
        ),
      _ => const _PlaceholderTab(
          icon: Icons.shopping_cart_outlined,
          title: 'Cart',
          subtitle: 'Cart and checkout arrive in Phase 4.',
        ),
    };

    return Scaffold(
      body: SafeArea(child: body),
      bottomNavigationBar: NavigationBar(
        key: const Key('home_bottom_nav'),
        selectedIndex: _selectedTab,
        onDestinationSelected: (index) => setState(() => _selectedTab = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.grid_view_outlined),
            selectedIcon: Icon(Icons.grid_view_rounded),
            label: 'Categories',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Orders',
          ),
          NavigationDestination(
            icon: Icon(Icons.shopping_cart_outlined),
            selectedIcon: Icon(Icons.shopping_cart),
            label: 'Cart',
          ),
        ],
      ),
    );
  }
}

class _HomeCatalogTab extends ConsumerWidget {
  const _HomeCatalogTab({required this.isSigningOut});

  final bool isSigningOut;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(currentProfileProvider);
    final addressesAsync = ref.watch(addressesProvider);
    final defaultAddress = ref.watch(defaultAddressProvider);
    final storesAsync = ref.watch(serviceableStoresProvider);
    final categoriesAsync = ref.watch(categoriesProvider);
    final popularAsync = ref.watch(popularProductsProvider);

    final categories = categoriesAsync.value ?? const <Category>[];
    final giftsCategory =
        categories.where((c) => c.slug == 'gifts').firstOrNull;
    final festivalCategory =
        categories.where((c) => c.slug == 'festival').firstOrNull;

    final giftsAsync = giftsCategory != null
        ? ref.watch(
            filteredProductsProvider(
              CatalogFilter(categoryId: giftsCategory.id, limit: 4),
            ),
          )
        : null;
    final festivalAsync = festivalCategory != null
        ? ref.watch(
            filteredProductsProvider(
              CatalogFilter(categoryId: festivalCategory.id, limit: 4),
            ),
          )
        : null;

    final visibleProductIds = <String>{
      ...(popularAsync.value ?? const <Product>[]).map((p) => p.id),
      ...(giftsAsync?.value ?? const <Product>[]).map((p) => p.id),
      ...(festivalAsync?.value ?? const <Product>[]).map((p) => p.id),
    }.toList()
      ..sort();

    final inStockMap = visibleProductIds.isEmpty
        ? const <String, bool>{}
        : (ref
                .watch(productsInStockMapProvider(visibleProductIds.join(',')))
                .value ??
            const <String, bool>{});

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(addressesProvider);
        ref.invalidate(serviceableStoresProvider);
        ref.invalidate(categoriesProvider);
        ref.invalidate(popularProductsProvider);
      },
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.md,
              AppSpacing.lg,
            ),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                _TopHeader(
                  isSigningOut: isSigningOut,
                  customerName: profileAsync.value?.fullName,
                ),
                const SizedBox(height: AppSpacing.sm),
                _AddressSelectorRow(
                  addressesAsync: addressesAsync,
                  defaultAddress: defaultAddress,
                ),
                const SizedBox(height: AppSpacing.sm),
                _DeliveryAvailabilityBanner(
                  addressesAsync: addressesAsync,
                  defaultAddress: defaultAddress,
                  storesAsync: storesAsync,
                ),
                const SizedBox(height: AppSpacing.md),
                _SearchBarCard(
                  onTap: () => context.push(AppRoutes.search),
                ),
                const SizedBox(height: AppSpacing.lg),
                _SectionHeader(
                  title: 'Shop by category',
                  actionLabel: 'See all',
                  onAction: () => context.push(AppRoutes.categories),
                ),
                const SizedBox(height: AppSpacing.sm),
                _CategoryStrip(categoriesAsync: categoriesAsync),
                const SizedBox(height: AppSpacing.lg),
                _SectionHeader(
                  title: 'Popular picks',
                  actionLabel: 'See all',
                  onAction: () => context.push(AppRoutes.categories),
                ),
                const SizedBox(height: AppSpacing.sm),
                _HorizontalProductsRow(
                  productsAsync: popularAsync,
                  inStockMap: inStockMap,
                  emptyMessage: 'No popular picks available right now.',
                  onRetry: () => ref.invalidate(popularProductsProvider),
                ),
                if (giftsCategory != null && giftsAsync != null) ...[
                  const SizedBox(height: AppSpacing.lg),
                  _SectionHeader(
                    title: 'Gifts for every occasion',
                    actionLabel: 'View all',
                    onAction: () => context.push(
                      AppRoutes.categories,
                      extra: giftsCategory.id,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _ProductGridSection(
                    productsAsync: giftsAsync,
                    inStockMap: inStockMap,
                    onRetry: () => ref.invalidate(
                      filteredProductsProvider(
                        CatalogFilter(categoryId: giftsCategory.id, limit: 4),
                      ),
                    ),
                  ),
                ],
                if (festivalCategory != null && festivalAsync != null) ...[
                  const SizedBox(height: AppSpacing.lg),
                  _SectionHeader(
                    title: 'Festival favourites',
                    actionLabel: 'View all',
                    onAction: () => context.push(
                      AppRoutes.categories,
                      extra: festivalCategory.id,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _ProductGridSection(
                    productsAsync: festivalAsync,
                    inStockMap: inStockMap,
                    onRetry: () => ref.invalidate(
                      filteredProductsProvider(
                        CatalogFilter(
                          categoryId: festivalCategory.id,
                          limit: 4,
                        ),
                      ),
                    ),
                  ),
                ],
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _TopHeader extends ConsumerWidget {
  const _TopHeader({required this.isSigningOut, this.customerName});

  final bool isSigningOut;
  final String? customerName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'QuickCart',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
              ),
              Text(
                'Welcome, ${customerName ?? 'Customer'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.mutedText,
                    ),
              ),
            ],
          ),
        ),
        IconButton(
          key: const Key('home_logout_button'),
          tooltip: 'Log out',
          onPressed: isSigningOut
              ? null
              : () => ref.read(authControllerProvider.notifier).signOut(),
          icon: const Icon(Icons.logout, color: AppColors.primary),
        ),
      ],
    );
  }
}

class _AddressSelectorRow extends StatelessWidget {
  const _AddressSelectorRow({
    required this.addressesAsync,
    required this.defaultAddress,
  });

  final AsyncValue<List<Address>> addressesAsync;
  final Address? defaultAddress;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: const Key('home_manage_addresses_button'),
      onTap: () => context.push(AppRoutes.addresses),
      borderRadius: BorderRadius.circular(AppTheme.radius),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            const Icon(
              Icons.location_on_outlined,
              color: AppColors.primary,
              size: 20,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Deliver to',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.mutedText,
                        ),
                  ),
                  if (addressesAsync.isLoading && !addressesAsync.hasValue)
                    const Text('Loading saved address...')
                  else if (defaultAddress == null)
                    const Text(
                      'Choose a Default Address',
                      key: Key('home_no_default_text'),
                      style: TextStyle(fontWeight: FontWeight.w600),
                    )
                  else
                    Text(
                      '${defaultAddress!.label}: ${defaultAddress!.formattedSummary}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                ],
              ),
            ),
            const Icon(Icons.keyboard_arrow_down, color: AppColors.text),
          ],
        ),
      ),
    );
  }
}

class _DeliveryAvailabilityBanner extends ConsumerWidget {
  const _DeliveryAvailabilityBanner({
    required this.addressesAsync,
    required this.defaultAddress,
    required this.storesAsync,
  });

  final AsyncValue<List<Address>> addressesAsync;
  final Address? defaultAddress;
  final AsyncValue<List<ServiceableStore>> storesAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (addressesAsync.hasError && !addressesAsync.hasValue) {
      return _BannerShell(
        key: const Key('availability_error_banner'),
        background: AppColors.outOfStockBackground,
        foreground: AppColors.outOfStockText,
        icon: Icons.error_outline,
        text: 'Could not load your delivery address.',
        actionLabel: 'Retry',
        onAction: () => ref.invalidate(addressesProvider),
      );
    }

    if (defaultAddress == null) {
      return const _BannerShell(
        key: Key('availability_no_address_banner'),
        background: AppColors.warningBackground,
        foreground: AppColors.warningText,
        icon: Icons.info_outline,
        text: 'Select a default address to check store availability.',
      );
    }

    if (defaultAddress!.latitude == null || defaultAddress!.longitude == null) {
      return _BannerShell(
        key: const Key('availability_missing_location_banner'),
        background: AppColors.warningBackground,
        foreground: AppColors.warningText,
        icon: Icons.add_location_alt_outlined,
        text: 'Add location to check delivery',
        actionLabel: 'Add location',
        onAction: () => context.push(
          AppRoutes.addressEdit,
          extra: defaultAddress,
        ),
      );
    }

    return storesAsync.when(
      loading: () => const _BannerShell(
        key: Key('availability_loading_banner'),
        background: AppColors.softSurface,
        foreground: AppColors.text,
        icon: Icons.schedule,
        text: 'Checking delivery availability...',
      ),
      error: (_, _) => _BannerShell(
        key: const Key('availability_error_banner'),
        background: AppColors.outOfStockBackground,
        foreground: AppColors.outOfStockText,
        icon: Icons.error_outline,
        text: 'Unable to check delivery availability.',
        actionLabel: 'Retry',
        onAction: () => ref.invalidate(serviceableStoresProvider),
      ),
      data: (stores) {
        if (stores.isEmpty) {
          return const _BannerShell(
            key: Key('availability_not_serviceable_banner'),
            background: AppColors.warningBackground,
            foreground: AppColors.warningText,
            icon: Icons.location_off_outlined,
            text: 'Not serviceable at this address',
          );
        }
        final nearest = stores.first;
        return _BannerShell(
          key: const Key('availability_serviceable_banner'),
          background: AppColors.inStockBackground,
          foreground: AppColors.inStockText,
          icon: Icons.bolt,
          text:
              'Delivering in ${nearest.estimatedMinutes} mins from ${nearest.name}',
        );
      },
    );
  }
}

class _BannerShell extends StatelessWidget {
  const _BannerShell({
    super.key,
    required this.background,
    required this.foreground,
    required this.icon,
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  final Color background;
  final Color foreground;
  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTheme.radius),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: foreground),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: foreground,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: foreground,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 32),
              ),
              child: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}

class _SearchBarCard extends StatelessWidget {
  const _SearchBarCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: const Key('home_search_bar'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radius),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppTheme.radius),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            const Icon(Icons.search, color: AppColors.mutedText),
            const SizedBox(width: AppSpacing.sm),
            const Expanded(
              child: Text(
                'Search products...',
                style: TextStyle(color: AppColors.mutedText, fontSize: 15),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.softSurface,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.camera_alt_outlined,
                    size: 16,
                    color: AppColors.mutedText,
                  ),
                  SizedBox(width: 4),
                  Text(
                    'Soon',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.mutedText,
                    ),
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

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
          ),
        ),
        if (actionLabel != null && onAction != null)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primary,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 32),
            ),
            child: Text(actionLabel!),
          ),
      ],
    );
  }
}

class _CategoryStrip extends ConsumerWidget {
  const _CategoryStrip({required this.categoriesAsync});

  final AsyncValue<List<Category>> categoriesAsync;

  IconData _iconForSlug(String slug) {
    return switch (slug) {
      'gifts' => Icons.card_giftcard_outlined,
      'festival' => Icons.celebration_outlined,
      't-shirts' => Icons.checkroom_outlined,
      'shirts' => Icons.dry_cleaning_outlined,
      'kurtas-ethnic' => Icons.auto_awesome_outlined,
      'denim-trousers' => Icons.straighten_outlined,
      'footwear-accessories' => Icons.shopping_bag_outlined,
      _ => Icons.category_outlined,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return categoriesAsync.when(
      loading: () => const SizedBox(
        height: 92,
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => OutlinedButton.icon(
        onPressed: () => ref.invalidate(categoriesProvider),
        icon: const Icon(Icons.refresh),
        label: const Text('Retry categories'),
      ),
      data: (categories) {
        if (categories.isEmpty) {
          return const Text('No categories available.');
        }
        return SizedBox(
          height: 100,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: categories.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final category = categories[index];
              final isFeatured =
                  category.slug == 'gifts' || category.slug == 'festival';
              return InkWell(
                onTap: () => context.push(
                  AppRoutes.categories,
                  extra: category.id,
                ),
                borderRadius: BorderRadius.circular(AppTheme.radius),
                child: SizedBox(
                  width: 88,
                  child: Column(
                    children: [
                      Container(
                        width: 60,
                        height: 60,
                        decoration: BoxDecoration(
                          color: isFeatured
                              ? const Color(0xFFFBECEF)
                              : AppColors.surface,
                          borderRadius: BorderRadius.circular(AppTheme.radius),
                          border: Border.all(
                            color: isFeatured
                                ? AppColors.accent
                                : AppColors.border,
                          ),
                        ),
                        child: Icon(
                          _iconForSlug(category.slug),
                          color: AppColors.primary,
                          size: 26,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        category.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: AppColors.text,
                            ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _HorizontalProductsRow extends StatelessWidget {
  const _HorizontalProductsRow({
    required this.productsAsync,
    required this.inStockMap,
    required this.emptyMessage,
    required this.onRetry,
  });

  final AsyncValue<List<Product>> productsAsync;
  final Map<String, bool> inStockMap;
  final String emptyMessage;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return productsAsync.when(
      loading: () => const SizedBox(
        height: 220,
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => OutlinedButton.icon(
        onPressed: onRetry,
        icon: const Icon(Icons.refresh),
        label: const Text('Retry'),
      ),
      data: (products) {
        if (products.isEmpty) {
          return Text(emptyMessage);
        }
        return SizedBox(
          height: 248,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: products.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final product = products[index];
              return SizedBox(
                width: 164,
                child: ProductCard(
                  product: product,
                  isInStock: inStockMap[product.id] ?? false,
                  onTap: () =>
                      context.push(AppRoutes.productDetailPath(product.id)),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _ProductGridSection extends StatelessWidget {
  const _ProductGridSection({
    required this.productsAsync,
    required this.inStockMap,
    required this.onRetry,
  });

  final AsyncValue<List<Product>> productsAsync;
  final Map<String, bool> inStockMap;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return productsAsync.when(
      loading: () => const SizedBox(
        height: 160,
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => OutlinedButton.icon(
        onPressed: onRetry,
        icon: const Icon(Icons.refresh),
        label: const Text('Retry'),
      ),
      data: (products) {
        if (products.isEmpty) {
          return const Text('No products in this section yet.');
        }
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: products.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.66,
          ),
          itemBuilder: (context, index) {
            final product = products[index];
            return ProductCard(
              product: product,
              isInStock: inStockMap[product.id] ?? false,
              onTap: () =>
                  context.push(AppRoutes.productDetailPath(product.id)),
            );
          },
        );
      },
    );
  }
}

class _CategoriesTabBody extends StatelessWidget {
  const _CategoriesTabBody();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.grid_view_rounded,
              size: 48,
              color: AppColors.primary,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'Browse All Categories',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: AppSpacing.sm),
            ElevatedButton(
              onPressed: () => context.push(AppRoutes.categories),
              child: const Text('Open Catalogue & Filters'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaceholderTab extends StatelessWidget {
  const _PlaceholderTab({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: AppColors.primary),
            const SizedBox(height: AppSpacing.md),
            Text(
              title,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.mutedText,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
