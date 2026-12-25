import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:quickcart/core/routing/app_routes.dart';
import 'package:quickcart/features/orders/data/payment_repository.dart';
import 'package:quickcart/features/orders/domain/order.dart';
import 'package:quickcart/features/orders/presentation/order_providers.dart';
import 'package:quickcart/features/orders/presentation/order_summary_screen.dart';
import 'package:quickcart/features/orders/presentation/order_timeline.dart';
import 'package:quickcart/features/orders/presentation/order_tracking_screen.dart';
import 'package:quickcart/features/orders/presentation/orders_tab.dart';
import 'package:quickcart/features/orders/presentation/payment_providers.dart';

import '../order_fixtures.dart';

class _Payments extends Mock implements PaymentRepository {}

void main() {
  const tick = Duration(seconds: 5);
  const active = (past: false, page: 0);
  const past = (past: true, page: 0);
  const tracking = OrderTrackingScreen(orderId: 'one');
  late MockOrders repo;
  setUp(() => repo = MockOrders());

  Future<void> show(WidgetTester t, Widget screen) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [orderRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(home: Scaffold(body: screen)),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> poll(WidgetTester t) async {
    await t.pump(tick);
    await t.pumpAndSettle();
  }

  testWidgets(
    'a failed poll retains the last timeline, retry loads the latest stage',
    (t) async {
      var count = 0;
      final retry = Completer<OrderDetails?>();
      when(() => repo.details('one')).thenAnswer((_) async {
        switch (++count) {
          case 1:
            return snapshot('preparing');
          case 2:
            throw TimeoutException('do not display');
          default:
            return retry.future;
        }
      });
      await show(t, tracking);
      await poll(t);
      expect(find.byType(OrderTimeline), findsOneWidget);
      expect(find.text('Preparing your order'), findsNWidgets(2));
      expect(find.textContaining('Showing the last update'), findsOneWidget);
      expect(find.textContaining('do not display'), findsNothing);
      await t.tap(find.text('Retry'));
      await t.pump();
      expect(find.byType(OrderTimeline), findsOneWidget);
      retry.complete(snapshot('packed'));
      await t.pumpAndSettle();
      expect(find.text('Order packed'), findsNWidgets(2));
      expect(find.text('Retry'), findsNothing);
      expect(count, 3);
    },
  );

  testWidgets(
    'failed initial read has no fabricated status and automatic recovery works',
    (t) async {
      var reads = 0;
      when(() => repo.details('one')).thenAnswer((_) async {
        if (++reads == 1) throw TimeoutException('offline');
        return snapshot('confirmed');
      });
      await show(t, tracking);
      expect(find.byType(OrderTimeline), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
      await poll(t);
      expect(find.byType(OrderTimeline), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    },
  );

  for (final denied in [true, false]) {
    testWidgets(
      'access loss clears prior private details and stops polling (denied=$denied)',
      (t) async {
        var reads = 0;
        when(() => repo.details('one')).thenAnswer((_) async {
          if (++reads == 1) return snapshot('confirmed');
          if (denied) throw const OrderAccessDenied();
          return null;
        });
        await show(t, tracking);
        expect(find.text('Test house, Test city'), findsOneWidget);
        await poll(t);
        expect(find.text('Order unavailable'), findsOneWidget);
        expect(find.text('Test house, Test city'), findsNothing);
        expect(find.textContaining('TEST-one'), findsNothing);
        expect(find.byType(OrderTimeline), findsNothing);
        await poll(t);
        expect(reads, 2);
      },
    );
  }

  testWidgets(
    'failed list refresh keeps the selected page and cannot bleed into Past',
    (t) async {
      var reads = 0;
      when(() => repo.list(active)).thenAnswer((_) async {
        if (++reads == 2) throw TimeoutException('offline');
        return [snapshot(reads == 1 ? 'confirmed' : 'preparing').order];
      });
      when(() => repo.list(past)).thenThrow(StateError('offline'));
      await show(t, const OrdersTab());
      await t.tap(find.byTooltip('Refresh orders'));
      await t.pumpAndSettle();
      expect(find.text('#TEST-one'), findsOneWidget);
      expect(find.text('Order confirmed'), findsOneWidget);
      await t.tap(find.text('Retry'));
      await t.pumpAndSettle();
      expect(find.text('Preparing your order'), findsOneWidget);
      await t.tap(find.text('Past'));
      await t.pumpAndSettle();
      expect(find.textContaining('TEST-one'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
    },
  );

  testWidgets(
    'a different buyer never inherits the previous buyer snapshot on failure',
    (t) async {
      final next = MockOrders();
      when(() => repo.details('one'))
          .thenAnswer((_) async => snapshot('preparing'));
      when(() => next.details('one')).thenThrow(TimeoutException('offline'));
      await show(t, tracking);
      expect(find.text('Test house, Test city'), findsOneWidget);
      repo = next;
      await show(t, tracking);
      expect(find.text('Test house, Test city'), findsNothing);
      expect(find.textContaining('TEST-one'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
    },
  );

  testWidgets(
    'reopening a created payment uses the same order and reconciles only on explicit retry',
    (t) async {
      final row = orderRow('pending', payment: 'created')
        ..['placed_at'] = DateTime.now().toUtc().toIso8601String();
      when(() => repo.list(active))
          .thenAnswer((_) async => [CustomerOrder.fromJson(row)]);
      final payments = _Payments();
      final pending = PaymentOrder.fromJson(row);
      final confirmed = PaymentOrder.fromJson(orderRow('confirmed'));
      var reconciled = false;
      when(() => payments.getOrder('one'))
          .thenAnswer((_) async => reconciled ? confirmed : pending);
      when(() => payments.create(pending)).thenAnswer((_) async {
        reconciled = true;
        return null;
      });
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: OrdersTab()),
          ),
          GoRoute(
            path: AppRoutes.orderSummary,
            builder: (_, s) =>
                OrderSummaryScreen(orderId: s.pathParameters['id']!),
          ),
        ],
      );
      addTearDown(router.dispose);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            orderRepositoryProvider.overrideWithValue(repo),
            paymentRepositoryProvider.overrideWithValue(payments),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Resume payment'));
      await t.pumpAndSettle();
      expect(find.text('Cancel order'), findsOneWidget);
      verifyNever(() => payments.create(pending));
      await t.tap(find.text('Retry payment'));
      await t.pumpAndSettle();
      expect(find.text('Payment confirmed'), findsOneWidget);
      expect(find.text('Track Order'), findsOneWidget);
      verify(() => payments.create(pending)).called(1);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
