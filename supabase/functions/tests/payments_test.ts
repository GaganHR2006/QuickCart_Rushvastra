import assert from "node:assert/strict";
import { createHmac } from "node:crypto";
import { handle as create } from "../create-payment/handler.ts";
import { handle as verify } from "../verify-payment/handler.ts";

const uid = crypto.randomUUID(), id = crypto.randomUUID();
const rid = "order_abc123",
  pid = "pay_abc123",
  amount = 12000,
  receipt = "QC-TEST";
const payment = {
  entity: "payment",
  id: pid,
  order_id: rid,
  currency: "INR",
  amount,
  status: "captured",
  captured: true,
  amount_refunded: 0,
};
const remote = {
  entity: "order",
  id: rid,
  receipt,
  notes: { quickcart_order_id: id },
  currency: "INR",
  amount,
  amount_due: amount,
  amount_paid: 0,
  status: "created",
};
type Json = Record<string, unknown>;

function check(
  name: string,
  run: (t: ReturnType<typeof fixture>) => Promise<void>,
) {
  Deno.test(name, async () => {
    const oldFetch = globalThis.fetch, get = Deno.env.get;
    const t = fixture();
    try {
      Deno.env.get = (key) => t.env[key];
      globalThis.fetch = t.fetch;
      await run(t);
    } finally {
      globalThis.fetch = oldFetch;
      Deno.env.get = get;
    }
  });
}

function fixture() {
  const seed = crypto.randomUUID();
  const env: Record<string, string> = {
    SUPABASE_URL: "https://quickcart.invalid",
    SUPABASE_ANON_KEY: "mock",
    SUPABASE_SERVICE_ROLE_KEY: "fake",
    RAZORPAY_KEY_ID: "rzp_test_fake",
    RAZORPAY_KEY_SECRET: seed,
  };
  const callback = {
    razorpay_order_id: rid,
    razorpay_payment_id: pid,
    razorpay_signature: createHmac("sha256", seed).update(rid + "|" + pid)
      .digest("hex"),
  };
  const state = {
    owner: true,
    mode: "create",
    payment: { ...payment },
    remote: { ...remote },
    items: [remote],
    history: [payment],
    result: "captured",
    login: true,
  };
  const paths: string[] = [], posts: Json[] = [], confirms: Json[] = [];
  const fetch: typeof globalThis.fetch = async (url, opts) => {
    const u = new URL(url instanceof Request ? url.url : String(url));
    const path = u.pathname;
    paths.push(path);
    const data = opts?.body ? await new Response(opts.body).json() : {};
    if (u.hostname === "quickcart.invalid") {
      if (path === "/auth/v1/user") {
        return state.login
          ? Response.json({ id: uid, is_anonymous: false })
          : Response.json({ message: "invalid" }, { status: 401 });
      }
      if (path === "/rest/v1/rpc/expire_pending_orders") {
        return Response.json(0);
      }
      if (path === "/rest/v1/rpc/prepare_payment") {
        if (data.p_order_id !== id || data.p_user_id !== uid || !state.owner) {
          return Response.json({ action: "not_found" });
        }
        if (data.p_bind === rid && data.p_expected_paise === amount) {
          state.mode = "reuse";
        }
        return Response.json({
          action: state.mode,
          amount_paise: amount,
          receipt,
          provider_order_id: state.mode === "reuse" ? rid : null,
          expires_at: "2030-01-01T00:00:00Z",
        });
      }
      if (path === "/rest/v1/rpc/confirm_payment") {
        confirms.push(data);
        return Response.json({
          payment_status: state.result,
          order_id: id,
          order_status: state.result === "captured" ? "confirmed" : "cancelled",
        });
      }
      if (u.searchParams.get("user_id") !== "eq." + uid) {
        throw Error("missing owner filter");
      }
      if (path === "/rest/v1/payments") {
        return Response.json(
          state.owner
            ? [{
              order_id: id,
              user_id: uid,
              provider_order_id: rid,
              amount_paise: amount,
              currency: "INR",
            }]
            : [],
        );
      }
      if (path === "/rest/v1/orders") {
        return Response.json([{ id, total_paise: amount }]);
      }
    }
    if (u.hostname === "api.razorpay.com") {
      if (path === "/v1/payments/" + pid) return Response.json(state.payment);
      if (path === "/v1/orders/" + rid + "/payments") {
        return Response.json({ items: state.history });
      }
      if (path === "/v1/orders/" + rid) return Response.json(state.remote);
      if (path === "/v1/orders" && opts?.method === "POST") {
        posts.push(data);
        return Response.json(state.remote);
      }
      if (path === "/v1/orders" && u.searchParams.get("receipt") === receipt) {
        return Response.json({ items: state.items });
      }
    }
    throw Error("unexpected request");
  };
  const call = async (
    handler: typeof verify,
    body: Json = handler === verify ? callback : { order_id: id },
    auth = true,
  ) => {
    const res = await handler(
      new Request("https://quickcart.invalid/", {
        method: "POST",
        headers: auth ? { Authorization: "Bearer mock" } : {},
        body: JSON.stringify(body),
      }),
    );
    return { status: res.status, data: await res.json() };
  };
  return { env, state, callback, paths, posts, confirms, fetch, call };
}
check(
  "authentication, test mode and exact client inputs are required",
  async (t) => {
    assert.equal((await t.call(create, {}, false)).status, 401);
    t.state.login = false;
    assert.equal((await t.call(verify)).status, 401);
    t.state.login = true;
    assert.equal(
      (await t.call(create, { order_id: id, amount: 1 })).status,
      400,
    );
    t.env.RAZORPAY_KEY_ID = "rzp_live_invalid";
    assert.equal((await t.call(create)).status, 503);
    delete t.env.RAZORPAY_KEY_ID;
    assert.equal((await t.call(verify)).status, 503);
    assert.equal(t.posts.length, 0);
  },
);
check("wrong buyer cannot create or verify", async (t) => {
  t.state.owner = false;
  for (const handler of [create, verify]) {
    assert.equal((await t.call(handler)).status, 404);
  }
  assert(!t.paths.some((p) => p.startsWith("/v1/")));
});
check(
  "expiry precedes claim, retries reuse server total and receipt",
  async (t) => {
    const first = await t.call(create);
    assert.equal(first.status, 200);
    assert.deepEqual(first.data, {
      key_id: "rzp_test_fake",
      razorpay_order_id: rid,
      amount,
      currency: "INR",
      expires_at: "2030-01-01T00:00:00Z",
    });
    assert.deepEqual(await t.call(create), first);
    assert.deepEqual(t.posts, [{
      amount,
      currency: "INR",
      partial_payment: false,
      receipt,
      notes: { quickcart_order_id: id },
    }]);
    assert.deepEqual(t.paths.slice(1, 3), [
      "/rest/v1/rpc/expire_pending_orders",
      "/rest/v1/rpc/prepare_payment",
    ]);
  },
);
check("cancelled order cannot start checkout", async (t) => {
  t.state.mode = "closed";
  assert.equal((await t.call(create)).status, 409);
  assert.equal(t.posts.length, 0);
});
check(
  "lost creation response recovers only exact, unambiguous receipt and notes",
  async (t) => {
    t.state.mode = "recover";
    t.state.items = [];
    assert.equal((await t.call(create)).status, 202);
    t.state.items = [{
      ...remote,
      notes: { quickcart_order_id: crypto.randomUUID() },
    }];
    assert.equal((await t.call(create)).status, 409);
    t.state.items = [remote, remote];
    assert.equal((await t.call(create)).status, 409);
    t.state.items = [remote];
    assert.equal((await t.call(create)).status, 200);
    assert.equal(t.posts.length, 0);
  },
);
check("wrong or malformed signature never reaches provider", async (t) => {
  for (const sig of ["bad", "0".repeat(64)]) {
    assert.equal(
      (await t.call(verify, { ...t.callback, razorpay_signature: sig })).status,
      403,
    );
  }
  assert(!t.paths.some((p) => p.startsWith("/v1/")));
  assert.equal(t.confirms.length, 0);
});
check(
  "signed capture and identical replay use same database key",
  async (t) => {
    const first = await t.call(verify);
    assert.equal(first.status, 200);
    assert.deepEqual(await t.call(verify), first);
    assert.equal(t.confirms.length, 2);
    assert.deepEqual(t.confirms[0], {
      p_order_id: id,
      p_user_id: uid,
      p_provider_order_id: rid,
      p_provider_payment_id: pid,
      p_amount_paise: amount,
      p_currency: "INR",
    });
    assert.deepEqual(t.confirms[0], t.confirms[1]);
  },
);
check(
  "wrong amount, order, payment, currency or capture state cannot settle",
  async (t) => {
    for (
      const diff of [
        { amount: 1 },
        { order_id: "order_other" },
        { id: "pay_other" },
        { currency: "USD" },
        { captured: false },
        { status: "failed" },
        { amount_refunded: 1 },
      ]
    ) {
      t.state.payment = { ...payment, ...diff };
      assert.equal((await t.call(verify)).status, 409);
    }
    t.state.payment = { ...payment, status: "authorized", captured: false };
    assert.equal((await t.call(verify)).status, 202);
    assert.equal(t.confirms.length, 0);
  },
);
check("late capture reports refund pending", async (t) => {
  t.state.result = "refund_pending";
  assert.equal((await t.call(verify)).data.payment_status, "refund_pending");
});
check(
  "restart recovers a capture and never opens checkout on an authorization",
  async (t) => {
    t.state.mode = "reuse";
    t.state.remote.status = "attempted";
    t.state.history = [{ ...payment, status: "authorized" }];
    assert.equal((await t.call(create)).status, 202);
    t.state.history = [{ ...payment, status: "failed" }];
    assert.equal((await t.call(create)).status, 200);
    t.state.remote.status = "paid";
    t.state.history = [payment];
    assert.equal((await t.call(create)).data.payment_status, "captured");
    assert.equal(t.posts.length, 0);
    assert.equal(t.confirms.length, 1);
  },
);
