import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:quickcart/features/orders/data/payment_repository.dart';
import 'package:quickcart/features/orders/presentation/order_summary_screen.dart';
import 'package:quickcart/features/orders/presentation/payment_providers.dart';
import 'package:quickcart/features/orders/presentation/pending_orders_tab.dart';

class _Payments extends Mock implements PaymentRepository {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Payments repo;
  late PaymentOrder order;
  late Map reply;
  late int opens;
  const channel = MethodChannel('razorpay_flutter');
  const data = {
    'key_id': 'rzp_test_dummy',
    'razorpay_order_id': 'order_test',
    'amount': 2500,
    'currency': 'INR',
  };
  const proof = (
    orderId: 'order_test',
    paymentId: 'pay_test',
    signature: 'fixture',
  );
  PaymentOrder snapshot([
    String status = 'pending',
    String? payment,
    int age = 0,
  ]) => PaymentOrder(
    id: 'one',
    number: 'TEST',
    totalPaise: 2500,
    status: status,
    paymentStatus: payment,
    placedAt: DateTime.now().subtract(Duration(minutes: age)),
  );

  setUp(() {
    order = snapshot();
    repo = _Payments();
    opens = 0;
    reply = {
      'type': 0,
      'data': {
        'razorpay_order_id': proof.orderId,
        'razorpay_payment_id': proof.paymentId,
        'razorpay_signature': proof.signature,
      },
    };
    when(() => repo.getOrder('one')).thenAnswer((_) async => order);
    when(() => repo.create(order))
        .thenAnswer((_) async => CheckoutOptions.checked(data, order));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'resync') return null;
          expect(call.method, 'open');
          opens++;
          expect(call.arguments, {
            'key': 'rzp_test_dummy',
            'order_id': 'order_test',
            'amount': 2500,
            'currency': 'INR',
            'name': 'QuickCart',
            'retry': {'enabled': false},
          });
          return reply;
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });
  Future<void> display(
    WidgetTester t, [
    Widget screen = const OrderSummaryScreen(orderId: 'one'),
  ]) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [paymentRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(home: Scaffold(body: screen)),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> pay(WidgetTester t) async {
    await display(t);
    await t.tap(find.text('Pay now'));
    await t.pumpAndSettle();
  }

  test(
    'live key, changed amount, wrong currency and malformed ID are rejected',
    () {
      for (final changes in [
        {'key_id': 'rzp_live_bad'},
        {'amount': 1},
        {'currency': 'USD'},
        {'razorpay_order_id': 'invalid'},
      ]) {
        expect(
          () => CheckoutOptions.checked({...data, ...changes}, order),
          throwsA(PaymentIssue.mismatch),
        );
      }
    },
  );
  testWidgets(
    'actual SDK bridge forwards proof, durable capture shows confirmation',
    (t) async {
      when(() => repo.verify(proof)).thenAnswer((_) async {
        order = snapshot('confirmed', 'captured');
      });
      await pay(t);
      expect(opens, 1);
      verify(() => repo.verify(proof)).called(1);
      expect(find.text('Payment confirmed'), findsOneWidget);
      expect(find.text('Cancel order'), findsNothing);
    },
  );
  testWidgets('SDK success without a verified server result stays pending', (
    t,
  ) async {
    when(() => repo.verify(proof)).thenThrow(PaymentIssue.processing);
    await pay(t);
    verify(() => repo.verify(proof)).called(1);
    expect(find.text('Payment confirmed'), findsNothing);
    expect(find.text('Retry payment'), findsOneWidget);
    expect(find.textContaining('processing'), findsOneWidget);
  });
  for (final code in [2, 0]) {
    testWidgets(
      'SDK error $code leaves pending, retry and explicit cancellation available',
      (t) async {
        reply = {
          'type': 1,
          'data': {'code': code, 'message': 'private error text'},
        };
        await pay(t);
        expect(opens, 1);
        verifyNever(() => repo.verify(proof));
        expect(find.text('Payment pending'), findsOneWidget);
        expect(find.text('Cancel order'), findsOneWidget);
        expect(find.text('Retry payment'), findsOneWidget);
        expect(find.textContaining('private error text'), findsNothing);
        if (code == 2) {
          expect(find.textContaining('Checkout closed'), findsOneWidget);
        }
      },
    );
  }
  testWidgets('recovered payment reconciles without reopening SDK', (t) async {
    when(() => repo.create(order)).thenAnswer((_) async {
      order = snapshot('confirmed', 'captured');
      return null;
    });
    await pay(t);
    expect(opens, 0);
    expect(find.text('Payment confirmed'), findsOneWidget);
  });
  testWidgets('late capture shows refund pending and blocks further payment', (
    t,
  ) async {
    when(() => repo.verify(proof)).thenAnswer((_) async {
      order = snapshot('cancelled', 'refund_pending');
    });
    await pay(t);
    expect(find.text('Refund pending'), findsOneWidget);
    expect(find.text('Payment confirmed'), findsNothing);
    expect(find.text('Retry payment'), findsNothing);
  });
  testWidgets(
    'expired order cannot open checkout before scheduler catches up',
    (t) async {
      order = snapshot('pending', null, 16);
      await display(t);
      expect(find.text('Payment window expired'), findsOneWidget);
      expect(find.text('Pay now'), findsNothing);
    },
  );
  testWidgets('Orders restores only payable rows after restart', (t) async {
    when(() => repo.pending())
        .thenAnswer((_) async => [order, snapshot('pending', null, 16)]);
    await display(t, const PendingOrdersTab());
    expect(find.text('Order #TEST'), findsOneWidget);
  });
  testWidgets('configuration failure shows a safe notice, no SDK', (t) async {
    when(() => repo.create(order)).thenThrow(PaymentIssue.configuration);
    await pay(t);
    expect(opens, 0);
    expect(find.textContaining('test keys'), findsOneWidget);
    expect(find.text('Retry payment'), findsOneWidget);
  });
}
