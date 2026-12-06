import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../domain/address.dart';
import 'address_providers.dart';

class AddressesScreen extends ConsumerWidget {
  const AddressesScreen({super.key});

  Future<void> _setDefault(
    BuildContext context,
    WidgetRef ref,
    String addressId,
  ) async {
    try {
      await ref.read(addressRepositoryProvider).setDefaultAddress(addressId);
      if (context.mounted) {
        ref.invalidate(addressesProvider);
      }
    } catch (error) {
      if (context.mounted) {
        ref.invalidate(addressesProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    }
  }

  Future<void> _deleteAddress(
    BuildContext context,
    WidgetRef ref,
    Address address,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete address?'),
        content: Text('Remove "${address.label}" (${address.locality})?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await ref.read(addressRepositoryProvider).deleteAddress(address.id);
        if (context.mounted) {
          ref.invalidate(addressesProvider);
        }
      } catch (error) {
        if (context.mounted) {
          ref.invalidate(addressesProvider);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(error.toString())),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final addressesAsync = ref.watch(addressesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Saved Addresses')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(AppRoutes.addressNew),
        icon: const Icon(Icons.add),
        label: const Text('Add Address'),
      ),
      body: addressesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(error.toString()),
                const SizedBox(height: AppSpacing.md),
                OutlinedButton(
                  onPressed: () => ref.invalidate(addressesProvider),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
        data: (addresses) {
          if (addresses.isEmpty) {
            return const Center(
              child: Text('No saved addresses yet.'),
            );
          }

          final hasDefault = addresses.any((a) => a.isDefault);

          return ListView.separated(
            padding: const EdgeInsets.all(AppSpacing.md),
            itemCount: addresses.length + (hasDefault ? 0 : 1),
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
            itemBuilder: (context, index) {
              if (!hasDefault && index == 0) {
                return Card(
                  key: const Key('addresses_no_default_banner'),
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Text(
                      'Choose a default address for deliveries.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                );
              }

              final address = addresses[hasDefault ? index : index - 1];
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            address.label,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          if (address.isDefault)
                            const Chip(
                              label: Text('Default'),
                              visualDensity: VisualDensity.compact,
                            ),
                          const Spacer(),
                          IconButton(
                            tooltip: 'Edit',
                            onPressed: () => context.push(
                              AppRoutes.addressEdit,
                              extra: address,
                            ),
                            icon: const Icon(Icons.edit_outlined),
                          ),
                          IconButton(
                            tooltip: 'Delete',
                            onPressed: () =>
                                _deleteAddress(context, ref, address),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(address.recipientName),
                      Text(address.formattedSummary),
                      if (!address.isDefault) ...[
                        const SizedBox(height: AppSpacing.sm),
                        TextButton(
                          key: Key('set_default_${address.id}'),
                          onPressed: () => _setDefault(context, ref, address.id),
                          child: const Text('Set as Default'),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
