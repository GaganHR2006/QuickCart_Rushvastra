import {
  endpoint,
  orderPattern,
  paymentPattern,
  requireThat,
  settle,
} from "../_shared/razorpay.ts";

export const handle = endpoint([
  "razorpay_order_id",
  "razorpay_payment_id",
  "razorpay_signature",
], async (ctx, input) => {
  const {
    razorpay_order_id: rid,
    razorpay_payment_id: pid,
    razorpay_signature: sig,
  } = input;
  requireThat(
    orderPattern.test(rid) && paymentPattern.test(pid),
    400,
    "invalid_id",
  );

  // Caller JWT + payments_select_own + explicit buyer predicate.
  const { data: p, error } = await ctx.user.from("payments")
    .select("order_id,user_id,provider_order_id,amount_paise,currency")
    .eq("user_id", ctx.uid).eq("provider", "razorpay")
    .eq("provider_order_id", rid).maybeSingle();
  requireThat(!error, 503, "lookup_unavailable");
  requireThat(
    p && p.user_id === ctx.uid && p.provider_order_id === rid,
    404,
    "payment_not_found",
  );
  // Use the persisted Razorpay order ID, never the QuickCart UUID.
  requireThat(
    ctx.valid(p.provider_order_id, pid, sig),
    403,
    "invalid_signature",
  );

  const { data: o, error: orderError } = await ctx.user.from("orders")
    .select("id,total_paise").eq("id", p.order_id).eq("user_id", ctx.uid)
    .maybeSingle();
  requireThat(!orderError, 503, "lookup_unavailable");
  requireThat(o, 404, "order_not_found");
  requireThat(
    p.currency === "INR" && p.amount_paise === o.total_paise,
    409,
    "payment_mismatch",
  );
  // Do not filter out cancelled orders. A real late capture must be recorded.
  return await settle(ctx, {
    uid: ctx.uid,
    orderId: o.id,
    razorpayId: p.provider_order_id,
    amount: o.total_paise,
  }, pid);
});
