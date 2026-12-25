// ignore_for_file: depend_on_referenced_packages

import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:quickcart/features/orders/data/supabase_order_repository.dart';
import 'package:quickcart/features/orders/domain/order.dart';
import 'package:quickcart/features/orders/presentation/order_providers.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../order_fixtures.dart';

void main() {
  const active = (past: false, page: 0);
  final details = orderDetailsProvider('one');
  const tick = Duration(seconds: 5);
  late MockOrders repo;
  late ProviderContainer container;
  setUp(() {
    repo = MockOrders();
    container = ProviderContainer(
      overrides: [orderRepositoryProvider.overrideWithValue(repo)],
    );
  });
  tearDown(() => container.dispose());

  test('all statuses have a bucket and refund review remains refreshable', () {
    expect(OrderStatus.values.where((s) => s.past).map((s) => s.code), [
      'delivered',
      'cancelled',
      'refund_pending',
      'refunded',
    ]);
    expect(OrderStatus.refundPending.terminal, isFalse);
    expect(() => OrderStatus.parse('unrecognized'), throwsStateError);
  });

  test(
    'embedded requests scope both reads to buyer and request minimal fields',
    () async {
      final requests = <Uri>[];
      final client = SupabaseClient(
        'https://quickcart.invalid',
        'test',
        authOptions: const FlutterAuthClientOptions(
          localStorage: EmptyLocalStorage(),
          autoRefreshToken: false,
        ),
        httpClient: MockClient((request) async {
          requests.add(request.url);
          final id = request.url.queryParameters['id'];
          return http.Response(
            jsonEncode(id == 'eq.hidden' ? [] : [orderRow('confirmed')]),
            200,
            request: request,
            headers: {'Content-Type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final source = SupabaseOrderRepository(client, 'buyer');
      await source.list(active);
      await source.list((past: true, page: 1));
      final row = await source.details('one');
      expect(row!.address, 'Test house, Test city');
      expect(row.order.itemCount, 2);
      expect(row.order.paymentLabel, 'Paid');
      expect(await source.details('hidden'), isNull);
      for (final uri in requests) {
        expect(uri.path, '/rest/v1/orders');
        expect(uri.queryParameters['user_id'], 'eq.buyer');
        expect(uri.queryParameters['select'], isNot(contains('phone')));
        expect(
          uri.queryParameters['select'],
          isNot(contains('provider_payment_id')),
        );
      }
      expect(requests.first.queryParameters['status'], contains('confirmed'));
      expect(
        requests.first.queryParameters['status'],
        isNot(contains('delivered')),
      );
      expect(requests[1].queryParameters['status'], contains('refunded'));
      expect(requests[1].queryParameters['offset'], '20');
      expect(requests[1].queryParameters['limit'], '21');
      expect(
        requests[2].queryParameters['select'],
        contains('order_status_history(to_status,created_at)'),
      );
      expect(requests[2].queryParameters['id'], 'eq.one');
    },
  );

  test(
    'repository maps permission errors but keeps transport errors retryable',
    () async {
      var denied = true;
      final client = SupabaseClient(
        'https://quickcart.invalid',
        'test',
        authOptions: const FlutterAuthClientOptions(
          localStorage: EmptyLocalStorage(),
          autoRefreshToken: false,
        ),
        httpClient: MockClient((request) async {
          if (!denied) throw TimeoutException('offline');
          return http.Response(
            jsonEncode({'code': '42501', 'message': 'denied'}),
            403,
            request: request,
            headers: {'Content-Type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final source = SupabaseOrderRepository(client, 'buyer');
      await expectLater(
        source.details('one'),
        throwsA(isA<OrderAccessDenied>()),
      );
      await expectLater(source.list(active), throwsA(isA<OrderAccessDenied>()));
      denied = false;
      await expectLater(
        source.details('one'),
        throwsA(isA<TimeoutException>()),
      );
    },
  );

  test('list provider propagates failures and can be refreshed', () async {
    final provider = ordersPageProvider(active);
    when(() => repo.list(active)).thenThrow(StateError('offline'));
    final sub = container.listen(provider, (_, _) {});
    await expectLater(container.read(provider.future), throwsStateError);
    when(() => repo.list(active))
        .thenAnswer((_) async => [snapshot('confirmed').order]);
    expect(
      (await container.refresh(provider.future)).single.status,
      OrderStatus.confirmed,
    );
    sub.close();
  });

  testWidgets('polls at 5 seconds exactly and stops after delivery', (t) async {
    var reads = 0;
    when(() => repo.details('one')).thenAnswer(
      (_) async => snapshot(++reads == 1 ? 'preparing' : 'delivered'),
    );
    final sub = container.listen(details, (_, _) {});
    await t.pump();
    expect(reads, 1);
    await t.pump(const Duration(milliseconds: 4999));
    expect(reads, 1);
    await t.pump(const Duration(milliseconds: 1));
    expect(reads, 2);
    expect(sub.read().requireValue!.order.status, OrderStatus.delivered);
    await t.pump(const Duration(seconds: 20));
    expect(reads, 2);
    sub.close();
    await t.pump(Duration.zero);
  });

  testWidgets('a slow request cannot overlap and closing stops the timer', (
    t,
  ) async {
    final pending = Completer<OrderDetails?>();
    var reads = 0;
    when(() => repo.details('one')).thenAnswer((_) {
      reads++;
      return pending.future;
    });
    final sub = container.listen(details, (_, _) {});
    await t.pump(const Duration(seconds: 15));
    expect(reads, 1);
    pending.complete(snapshot('preparing'));
    await t.pump();
    sub.close();
    await t.pump(Duration.zero);
    await t.pump(const Duration(seconds: 10));
    expect(reads, 1);
  });

  testWidgets('polling recovers on next tick after a transport failure', (
    t,
  ) async {
    var reads = 0;
    when(() => repo.details('one')).thenAnswer((_) async {
      if (++reads == 2) throw TimeoutException('offline');
      return snapshot(reads == 1 ? 'preparing' : 'packed');
    });
    final sub = container.listen(details, (_, _) {});
    await t.pump();
    expect(sub.read().requireValue!.order.status, OrderStatus.preparing);
    await t.pump(tick);
    expect(sub.read().hasError, isTrue);
    await t.pump(tick);
    expect(sub.read().requireValue!.order.status, OrderStatus.packed);
    sub.close();
    await t.pump(Duration.zero);
  });

  testWidgets('an inaccessible order is never retried in a loop', (t) async {
    when(() => repo.details('one')).thenAnswer((_) async => null);
    final sub = container.listen(details, (_, _) {});
    await t.pump();
    expect(sub.read().requireValue, isNull);
    await t.pump(tick);
    verify(() => repo.details('one')).called(1);
    sub.close();
    await t.pump(Duration.zero);
  });

  testWidgets('sign-out during an in-flight read discards its result', (
    t,
  ) async {
    final pending = Completer<OrderDetails?>();
    when(() => repo.details('one')).thenAnswer((_) => pending.future);
    final sub = container.listen(details, (_, _) {});
    await t.pump();
    container.updateOverrides([
      orderRepositoryProvider.overrideWithValue(null),
    ]);
    await t.pump();
    pending.complete(snapshot('preparing'));
    await t.pump(tick);
    expect(sub.read().requireValue, isNull);
    verify(() => repo.details('one')).called(1);
    sub.close();
    await t.pump(Duration.zero);
  });

  testWidgets(
    'background pauses reads and foreground triggers an immediate refresh',
    (t) async {
      var count = 0;
      when(() => repo.details('one')).thenAnswer((_) async {
        count++;
        return snapshot('confirmed');
      });
      final sub = container.listen(details, (_, _) {});
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump(tick);
      expect(count, 1);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(count, 2);
      sub.close();
      await t.pump(Duration.zero);
    },
  );
}
