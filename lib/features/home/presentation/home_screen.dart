import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../addresses/presentation/address_providers.dart';
import '../../authentication/presentation/auth_providers.dart';
import '../../profile/presentation/profile_providers.dart';

/// Minimal Phase 2 authenticated home shell (catalogue deferred to Phase 3).
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(currentProfileProvider);
    final addressesAsync = ref.watch(addressesProvider);
    final defaultAddress = ref.watch(defaultAddressProvider);
    final authState = ref.watch(authControllerProvider);
    final isSigningOut = authState.isLoading;

    ref.listen(authControllerProvider, (_, next) {
      if (next.hasError && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(next.error.toString())),
        );
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text('QuickCart'),
        actions: [
          IconButton(
            key: const Key('home_logout_button'),
            tooltip: 'Log out',
            onPressed: isSigningOut
                ? null
                : () => ref.read(authControllerProvider.notifier).signOut(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Welcome, ${profileAsync.value?.fullName ?? 'Customer'}',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: AppSpacing.md),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Default Delivery Address',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      addressesAsync.when(
                        loading: () => const LinearProgressIndicator(),
                        error: (error, _) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(error.toString()),
                            const SizedBox(height: AppSpacing.xs),
                            TextButton(
                              onPressed: () =>
                                  ref.invalidate(addressesProvider),
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                        data: (addresses) {
                          if (addresses.isEmpty) {
                            return const Text('No saved addresses yet.');
                          }
                          if (defaultAddress == null) {
                            return const Text(
                              'Choose a default address',
                              key: Key('home_no_default_text'),
                            );
                          }
                          return Text(
                            '${defaultAddress.label}: ${defaultAddress.formattedSummary}',
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              ElevatedButton.icon(
                key: const Key('home_manage_addresses_button'),
                onPressed: () => context.push(AppRoutes.addresses),
                icon: const Icon(Icons.location_on_outlined),
                label: Text(
                  addressesAsync.hasValue &&
                          addressesAsync.value!.isNotEmpty &&
                          defaultAddress == null
                      ? 'Choose a Default Address'
                      : 'Manage Addresses',
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              OutlinedButton.icon(
                onPressed: isSigningOut
                    ? null
                    : () => ref.read(authControllerProvider.notifier).signOut(),
                icon: const Icon(Icons.logout),
                label: const Text('Log Out'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
