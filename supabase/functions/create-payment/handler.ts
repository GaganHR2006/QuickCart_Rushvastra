import {
  endpoint,
  expire,
  Failure,
  object,
  orderPattern,
  reply,
  requireThat,
  settle,
} from "../_shared/razorpay.ts";

export const handle = endpoint(["order_id"], async (ctx, input) => {
  const id = input.order_id;
  requireThat(
    /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i.test(id),
    400,
    "invalid_order_id",
  );
  await expire(ctx);
  async function prepare(bind?: string, expected?: number) {
    const { data, error } = await ctx.admin.rpc("prepare_payment", {
      p_order_id: id,
      p_user_id: ctx.uid,
      p_bind: bind ?? null,
      p_expected_paise: expected ?? null,
    });
    if (error && ["23505", "22023"].includes(error.code)) {
      throw new Failure(409, "payment_conflict");
    }
    requireThat(!error && object(data), 503, "order_lookup_unavailable");
    requireThat(data.action !== "not_found", 404, "order_not_found");
    requireThat(data.action !== "closed", 409, "order_not_payable");
    requireThat(data.action !== "unsupported", 422, "unsupported_order");
    return data;
  }

  const x = await prepare();
  const amount = x.amount_paise;
  const receipt = x.receipt;
  requireThat(
    typeof amount === "number" && Number.isSafeInteger(amount) &&
      amount >= 100 && typeof receipt === "string" && receipt.length <= 40,
    422,
    "unsupported_order",
  );
  let remote: Record<string, unknown>;
  if (x.action === "create") {
    remote = await ctx.request("orders", {
      amount,
      currency: "INR",
      receipt,
      partial_payment: false,
      notes: { quickcart_order_id: id.toLowerCase() },
    });
  } else if (x.action === "reuse") {
    const existing = x.provider_order_id;
    requireThat(
      typeof existing === "string" && orderPattern.test(existing),
      409,
      "invalid_binding",
    );
    remote = await ctx.request("orders/" + encodeURIComponent(existing));
    requireThat(remote.id === existing, 409, "provider_order_mismatch");
  } else if (x.action === "recover") {
    // Another request owns the only POST, or a previous response was lost.
    // Receipt filtering is a substring match. Require exact identity.
    const list = await ctx.request(
      "orders?count=100&receipt=" + encodeURIComponent(receipt),
    );
    requireThat(
      Array.isArray(list.items) && list.items.length < 100,
      409,
      "reconciliation_required",
    );
    const matches = list.items.filter((o) =>
      object(o) && o.receipt === receipt
    );
    if (matches.length === 0) return reply({ state: "creation_pending" }, 202);
    requireThat(
      matches.length === 1 && object(matches[0]) &&
        object(matches[0].notes) &&
        matches[0].notes.quickcart_order_id === id.toLowerCase(),
      409,
      "reconciliation_required",
    );
    remote = matches[0];
  } else {
    throw new Failure(503, "unexpected_claim_state");
  }
  const rid = remote.id;
  requireThat(
    remote.entity === "order" && typeof rid === "string" &&
      orderPattern.test(rid) && remote.receipt === receipt &&
      remote.currency === "INR" && remote.amount === amount,
    409,
    "provider_order_mismatch",
  );

  // Persist the binding before any checkout response or recovery.
  await prepare(rid, amount);
  if (remote.status === "attempted" || remote.status === "paid") {
    const history = await ctx.request(
      "orders/" + encodeURIComponent(rid) + "/payments",
    );
    requireThat(
      Array.isArray(history.items) && history.items.length > 0 &&
        history.items.every((p) => object(p) && p.order_id === rid),
      409,
      "reconciliation_required",
    );
    const captured = history.items.filter((p) => p.status === "captured");
    if (captured.length === 1 && typeof captured[0].id === "string") {
      // Recovery after the app died. Payment ID comes only from Razorpay.
      return await settle(ctx, {
        uid: ctx.uid,
        orderId: id,
        razorpayId: rid,
        amount,
      }, captured[0].id);
    }
    if (
      remote.status === "paid" ||
      !history.items.every((p) => p.status === "failed")
    ) {
      return reply({ state: "processing" }, 202);
    }
  }
  requireThat(
    (remote.status === "created" || remote.status === "attempted") &&
      remote.amount_paid === 0 && remote.amount_due === amount,
    409,
    "order_not_payable",
  );
  const ready = await prepare(rid, amount);
  requireThat(
    ready.provider_order_id === rid && ready.amount_paise === amount &&
      ready.action === "reuse",
    409,
    "payment_conflict",
  );
  return reply({
    razorpay_order_id: rid,
    key_id: ctx.keyId,
    amount,
    currency: "INR",
    expires_at: ready.expires_at,
  });
});
