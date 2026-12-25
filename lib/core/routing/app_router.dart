import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/addresses/domain/address.dart';
import '../../features/addresses/presentation/address_form_screen.dart';
import '../../features/addresses/presentation/address_providers.dart';
import '../../features/addresses/presentation/addresses_screen.dart';
import '../../features/authentication/presentation/auth_providers.dart';
import '../../features/authentication/presentation/login_screen.dart';
import '../../features/authentication/presentation/otp_verification_screen.dart';
import '../../features/authentication/presentation/splash_screen.dart';
import '../../features/categories/presentation/categories_screen.dart';
import '../../features/cart/presentation/cart_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/onboarding/presentation/onboarding_error_screen.dart';
import '../../features/onboarding/presentation/profile_name_screen.dart';
import '../../features/orders/presentation/order_summary_screen.dart';
import '../../features/orders/presentation/order_tracking_screen.dart';
import '../../features/products/presentation/product_detail_screen.dart';
import '../../features/products/presentation/search_screen.dart';
import '../../features/profile/presentation/profile_providers.dart';
import '../../features/visual_search/presentation/visual_search_questions_screen.dart';
import '../../features/visual_search/presentation/visual_search_results_screen.dart';
import 'app_routes.dart';

/// Pure redirect resolver for auth and onboarding guards (unit-testable).
///
/// Fetch errors (`hasOnboardingError`) route to `/onboarding/error` so an
/// existing user is never misrouted into onboarding on a network failure.
String? resolveAuthRedirect({
  required String location,
  required bool isAuthenticated,
  required bool isOnboardingLoading,
  required bool hasOnboardingError,
  required bool hasConfirmedProfile,
  required bool hasCompletedName,
  required bool hasConfirmedAddresses,
  required bool hasAddresses,
}) {
  if (!isAuthenticated) {
    if (location == AppRoutes.login || location == AppRoutes.otp) {
      return null;
    }
    return AppRoutes.login;
  }

  if (hasOnboardingError) {
    return location == AppRoutes.onboardingError
        ? null
        : AppRoutes.onboardingError;
  }

  if (isOnboardingLoading || !hasConfirmedProfile || !hasConfirmedAddresses) {
    return location == AppRoutes.splash ? null : AppRoutes.splash;
  }

  if (!hasCompletedName) {
    return location == AppRoutes.onboardingName
        ? null
        : AppRoutes.onboardingName;
  }

  if (!hasAddresses) {
    return location == AppRoutes.onboardingAddress
        ? null
        : AppRoutes.onboardingAddress;
  }

  if (location == AppRoutes.splash ||
      location == AppRoutes.login ||
      location == AppRoutes.otp ||
      location.startsWith('/onboarding')) {
    return AppRoutes.home;
  }

  return null;
}

class _RouterRefreshNotifier extends ChangeNotifier {
  void refresh() => notifyListeners();
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier();

  ref.listen(authStateProvider, (_, _) => refreshNotifier.refresh());
  ref.listen(currentUserProvider, (_, _) => refreshNotifier.refresh());
  ref.listen(currentProfileProvider, (_, _) => refreshNotifier.refresh());
  ref.listen(addressesProvider, (_, _) => refreshNotifier.refresh());

  ref.onDispose(refreshNotifier.dispose);

  return GoRouter(
    initialLocation: AppRoutes.splash,
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final user = ref.read(currentUserProvider);
      final profileAsync = ref.read(currentProfileProvider);
      final addressesAsync = ref.read(addressesProvider);

      final isAuthenticated = user != null;
      final isOnboardingLoading =
          isAuthenticated &&
          ((profileAsync.isLoading && !profileAsync.hasValue) ||
              (addressesAsync.isLoading && !addressesAsync.hasValue));
      final hasMissingProfile =
          isAuthenticated &&
          profileAsync.hasValue &&
          profileAsync.value == null;

      final hasOnboardingError =
          isAuthenticated &&
          ((profileAsync.hasError && !profileAsync.hasValue) ||
              (addressesAsync.hasError && !addressesAsync.hasValue) ||
              hasMissingProfile);
      final hasConfirmedProfile =
          profileAsync.hasValue && profileAsync.value != null;
      final hasCompletedName = profileAsync.value?.hasCompletedName ?? false;
      final hasConfirmedAddresses = addressesAsync.hasValue;
      final hasAddresses = addressesAsync.value?.isNotEmpty ?? false;

      return resolveAuthRedirect(
        location: state.matchedLocation,
        isAuthenticated: isAuthenticated,
        isOnboardingLoading: isOnboardingLoading,
        hasOnboardingError: hasOnboardingError,
        hasConfirmedProfile: hasConfirmedProfile,
        hasCompletedName: hasCompletedName,
        hasConfirmedAddresses: hasConfirmedAddresses,
        hasAddresses: hasAddresses,
      );
    },
    routes: [
      GoRoute(
        path: AppRoutes.splash,
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: AppRoutes.otp,
        builder: (context, state) {
          final phone = state.extra as String? ?? '';
          return OtpVerificationScreen(e164Phone: phone);
        },
      ),
      GoRoute(
        path: AppRoutes.onboardingError,
        builder: (context, state) => const OnboardingErrorScreen(),
      ),
      GoRoute(
        path: AppRoutes.onboardingName,
        builder: (context, state) => const ProfileNameScreen(),
      ),
      GoRoute(
        path: AppRoutes.onboardingAddress,
        builder: (context, state) =>
            const AddressFormScreen(isOnboarding: true),
      ),
      GoRoute(
        path: AppRoutes.home,
        builder: (context, state) => const HomeScreen(),
      ),
      GoRoute(
        path: AppRoutes.categories,
        builder: (context, state) {
          final categoryId = state.extra as String?;
          return CategoriesScreen(initialCategoryId: categoryId);
        },
      ),
      GoRoute(
        path: AppRoutes.search,
        builder: (context, state) => const SearchScreen(),
      ),
      GoRoute(
        path: AppRoutes.visualSearchQuestions,
        builder: (context, state) => const VisualSearchQuestionsScreen(),
      ),
      GoRoute(
        path: AppRoutes.visualSearchResults,
        builder: (context, state) => const VisualSearchResultsScreen(),
      ),
      GoRoute(
        path: AppRoutes.cart,
        builder: (context, state) => const CartScreen(),
      ),
      GoRoute(
        path: AppRoutes.orderSummary,
        builder: (_, state) =>
            OrderSummaryScreen(orderId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: AppRoutes.tracking,
        builder: (_, state) =>
            OrderTrackingScreen(orderId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: AppRoutes.productDetail,
        builder: (context, state) {
          final productId = state.pathParameters['id'] ?? '';
          return ProductDetailScreen(productId: productId);
        },
      ),
      GoRoute(
        path: AppRoutes.addresses,
        builder: (context, state) => const AddressesScreen(),
      ),
      GoRoute(
        path: AppRoutes.addressNew,
        builder: (context, state) => const AddressFormScreen(),
      ),
      GoRoute(
        path: AppRoutes.addressEdit,
        builder: (context, state) {
          final address = state.extra as Address?;
          return AddressFormScreen(existingAddress: address);
        },
      ),
    ],
  );
});
