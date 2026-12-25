import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:quickcart/core/routing/app_routes.dart';
import 'package:quickcart/features/orders/data/payment_repository.dart';
import 'package:quickcart/features/orders/domain/order.dart';
import 'package:quickcart/features/orders/presentation/order_format.dart';
import 'package:quickcart/features/orders/presentation/order_providers.dart';
import 'package:quickcart/features/orders/presentation/order_summary_screen.dart';
import 'package:quickcart/features/orders/presentation/order_timeline.dart';
import 'package:quickcart/features/orders/presentation/order_tracking_screen.dart';
import 'package:quickcart/features/orders/presentation/orders_tab.dart';
import 'package:quickcart/features/orders/presentation/payment_providers.dart';

import '../order_fixtures.dart';

void main() {
  late MockOrders repo;
  const active = (past: false, page: 0);
  const past = (past: true, page: 0);
  setUp(() => repo = MockOrders());

  Future<void> display(WidgetTester t, Widget child) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [orderRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(home: Scaffold(body: child)),
      ),
    );
    await t.pumpAndSettle();
  }

  for (final stage in OrderStatus.fulfillment) {
    testWidgets('timeline highlights ${stage.code} with only recorded times', (
      t,
    ) async {
      final details = snapshot(stage.code);
      await display(t, OrderTimeline(details: details));
      expect(find.text(stage.label), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Current status')), findsOneWidget);
      expect(
        find.byIcon(Icons.check_circle),
        findsNWidgets(
          OrderStatus.fulfillment.indexOf(stage) + (stage.terminal ? 1 : 0),
        ),
      );
      expect(
        find.byIcon(Icons.radio_button_checked),
        stage.terminal ? findsNothing : findsOneWidget,
      );
      final label = orderTime(
        t.element(find.byType(OrderTimeline)),
        details.history[stage]!,
      );
      expect(find.text(label), findsOneWidget);
      expect(find.textContaining(' · '), findsOneWidget);
    });
  }

  testWidgets(
    'cancellation shows actual history and independent refund status',
    (t) async {
      when(() => repo.details('one')).thenAnswer(
        (_) async => snapshot('cancelled', payment: 'refund_pending'),
      );
      await display(t, const OrderTrackingScreen(orderId: 'one'));
      expect(find.text('Order placed'), findsOneWidget);
      expect(find.text('Order cancelled'), findsNWidgets(2));
      expect(find.text('Refund pending'), findsOneWidget);
      expect(find.text('Delivered'), findsNothing);
      expect(find.text('Out for delivery'), findsNothing);
      expect(find.text('Pay or cancel'), findsNothing);
      await t.pump(const Duration(seconds: 10));
      verify(() => repo.details('one')).called(1);
    },
  );

  testWidgets(
    'tracking updates in place and shows exact snapshot prices and address',
    (t) async {
      var reads = 0;
      when(() => repo.details('one')).thenAnswer(
        (_) async => snapshot(++reads == 1 ? 'preparing' : 'packed'),
      );
      await display(t, const OrderTrackingScreen(orderId: 'one'));
      expect(find.text('Preparing your order'), findsNWidgets(2));
      expect(find.text('Test house, Test city'), findsOneWidget);
      expect(find.text('2 × Photo frame'), findsOneWidget);
      expect(find.text('₹639.50'), findsOneWidget);
      expect(find.text('Paid'), findsOneWidget);
      await t.pump(const Duration(seconds: 5));
      await t.pump();
      expect(find.text('Order packed'), findsNWidgets(2));
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 10));
      expect(reads, 2);
    },
  );

  testWidgets(
    'active and past pages separate payment, delivery and refund states',
    (t) async {
      final unpaid = CustomerOrder.fromJson(
        orderRow('pending', payment: null, id: 'unpaid')
          ..['placed_at'] = DateTime.now().toUtc().toIso8601String(),
      );
      when(() => repo.list(active))
          .thenAnswer((_) async => [unpaid, snapshot('confirmed').order]);
      when(() => repo.list(past)).thenAnswer(
        (_) async => [
          snapshot('delivered').order,
          snapshot('cancelled', id: 'two', payment: 'refund_pending').order,
        ],
      );
      await display(t, const OrdersTab());
      expect(find.text('Pay or cancel'), findsOneWidget);
      expect(find.text('Track Order'), findsOneWidget);
      expect(find.text('Delivered'), findsNothing);
      await t.tap(find.text('Past'));
      await t.pumpAndSettle();
      expect(find.text('Delivered'), findsOneWidget);
      expect(find.text('Refund pending'), findsOneWidget);
      expect(find.text('Track Order'), findsNothing);
      expect(find.text('Pay or cancel'), findsNothing);
    },
  );

  testWidgets('list and detail routes stay scoped to the selected order', (
    t,
  ) async {
    when(() => repo.list(active))
        .thenAnswer((_) async => [snapshot('confirmed').order]);
    when(() => repo.details('one')).thenAnswer((_) async => snapshot('packed'));
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: OrdersTab()),
        ),
        GoRoute(
          path: AppRoutes.tracking,
          builder: (_, state) =>
              OrderTrackingScreen(orderId: state.pathParameters['id']!),
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(
      ProviderScope(
        overrides: [orderRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Track Order'));
    await t.pumpAndSettle();
    expect(find.text('Order #TEST-one'), findsOneWidget);
    router.pop();
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 10));
    verify(() => repo.details('one')).called(1);
    verify(() => repo.list(active)).called(2);
  });

  testWidgets(
    'Track Order opens tracking from confirmed checkout without a payment request',
    (t) async {
      when(() => repo.details('one'))
          .thenAnswer((_) async => snapshot('confirmed'));
      final router = GoRouter(
        initialLocation: AppRoutes.paymentPath('one'),
        routes: [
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
        ],
      );
      addTearDown(router.dispose);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            orderRepositoryProvider.overrideWithValue(repo),
            paymentOrderProvider('one').overrideWith(
              (_) async => PaymentOrder(
                id: 'one',
                number: 'TEST-one',
                totalPaise: 63950,
                status: 'confirmed',
                placedAt: DateTime.now(),
                paymentStatus: 'captured',
              ),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Payment confirmed'), findsOneWidget);
      await t.tap(find.text('Track Order'));
      await t.pumpAndSettle();
      expect(find.byType(OrderTimeline), findsOneWidget);
      verify(() => repo.details('one')).called(1);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('pending action opens the existing checkout with the chosen id', (
    t,
  ) async {
    final order = CustomerOrder.fromJson(
      orderRow('pending', payment: null)
        ..['placed_at'] = DateTime.now().toUtc().toIso8601String(),
    );
    when(() => repo.list(active)).thenAnswer((_) async => [order]);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: OrdersTab()),
        ),
        GoRoute(
          path: AppRoutes.orderSummary,
          builder: (_, state) =>
              Scaffold(body: Text('Checkout ${state.pathParameters['id']}')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(
      ProviderScope(
        overrides: [orderRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Pay or cancel'));
    await t.pumpAndSettle();
    expect(find.text('Checkout one'), findsOneWidget);
    verifyNever(() => repo.details('one'));
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'older pages have no repeated lookahead card and support Previous',
    (t) async {
      final rows = List.generate(
        21,
        (i) => snapshot('confirmed', id: '$i').order,
      );
      when(() => repo.list(active)).thenAnswer((_) async => rows);
      when(() => repo.list((past: false, page: 1)))
          .thenAnswer((_) async => [rows.last]);
      await display(t, const OrdersTab());
      await t.scrollUntilVisible(
        find.text('Next'),
        500,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('#TEST-20'), findsNothing);
      await t.tap(find.text('Next'));
      await t.pumpAndSettle();
      expect(find.text('#TEST-20'), findsOneWidget);
      expect(find.text('Page 2'), findsOneWidget);
      await t.tap(find.text('Previous'));
      await t.pumpAndSettle();
      expect(find.text('#TEST-0'), findsOneWidget);
    },
  );
}
