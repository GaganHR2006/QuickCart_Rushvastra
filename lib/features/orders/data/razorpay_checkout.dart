import 'dart:async';

import 'package:razorpay_flutter/razorpay_flutter.dart';

import 'payment_repository.dart';

class RazorpayCheckout {
  // The SDK also replays callbacks on listener registration after process death.
  // Only accept a proof for the checkout opened here.
  Future<PaymentProof?> open(CheckoutOptions options) async {
    final result = Completer<PaymentProof?>();
    final sdk = Razorpay();
    void fail() {
      if (!result.isCompleted) result.completeError(PaymentIssue.unavailable);
    }

    try {
      // The plugin implements open and resync as async void.
      runZonedGuarded(() {
        sdk.on(Razorpay.EVENT_PAYMENT_SUCCESS, (
          PaymentSuccessResponse response,
        ) {
          if (result.isCompleted) return;
          final id = response.paymentId, signature = response.signature;
          if (response.orderId != options.providerOrderId ||
              id == null ||
              signature == null) {
            fail();
            return;
          }
          result.complete((
            orderId: options.providerOrderId,
            paymentId: id,
            signature: signature,
          ));
        });
        sdk.on(Razorpay.EVENT_PAYMENT_ERROR, (PaymentFailureResponse response) {
          if (response.code == Razorpay.PAYMENT_CANCELLED &&
              !result.isCompleted) {
            result.complete(null);
          } else {
            fail();
          }
        });
        sdk.on(
          Razorpay.EVENT_EXTERNAL_WALLET,
          (ExternalWalletResponse response) => fail(),
        );
        sdk.open(options.options);
      }, (_, _) => fail());
      return await result.future.timeout(const Duration(minutes: 15));
    } finally {
      sdk.clear();
    }
  }
}
