/// Named route paths for QuickCart navigation.
class AppRoutes {
  const AppRoutes._();

  static const String splash = '/splash';
  static const String login = '/login';
  static const String otp = '/otp';
  static const String onboardingError = '/onboarding/error';
  static const String onboardingName = '/onboarding/name';
  static const String onboardingAddress = '/onboarding/address';
  static const String home = '/home';
  static const String categories = '/categories';
  static const String search = '/search';
  static const String visualSearchQuestions = '/visual-search/questions';
  static const String visualSearchResults = '/visual-search/results';
  static const String cart = '/cart';
  static const String orderSummary = '/orders/:id/payment';
  static String paymentPath(String id) => '/orders/$id/payment';
  static const String tracking = '/orders/:id/tracking';
  static String trackingPath(String id) => '/orders/$id/tracking';
  static const String productDetail = '/products/:id';
  static const String addresses = '/addresses';
  static const String addressNew = '/addresses/new';
  static const String addressEdit = '/addresses/edit';

  static String productDetailPath(String productId) => '/products/$productId';
}
