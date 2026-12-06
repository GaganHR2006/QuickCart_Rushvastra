import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../addresses/presentation/address_providers.dart';
import '../../authentication/presentation/auth_providers.dart';
import '../../profile/presentation/profile_providers.dart';

/// Shown when profile or address bootstrap fails (e.g. network unavailable),
/// preventing existing users from being misrouted into onboarding.
class OnboardingErrorScreen extends ConsumerWidget {
  const OnboardingErrorScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const message =
        'Unable to load your account details. Please check your internet '
        'connection and try again.';

    return Scaffold(
      appBar: AppBar(title: const Text('QuickCart')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(
                  Icons.cloud_off_outlined,
                  size: 48,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Could not load your account',
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  message,
                  key: const Key('onboarding_error_message'),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.lg),
                ElevatedButton(
                  key: const Key('onboarding_error_retry_button'),
                  onPressed: () {
                    ref.invalidate(currentProfileProvider);
                    ref.invalidate(addressesProvider);
                  },
                  child: const Text('Retry'),
                ),
                const SizedBox(height: AppSpacing.sm),
                OutlinedButton(
                  key: const Key('onboarding_error_logout_button'),
                  onPressed: () =>
                      ref.read(authControllerProvider.notifier).signOut(),
                  child: const Text('Log Out'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
