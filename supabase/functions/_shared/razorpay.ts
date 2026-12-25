import { createClient } from "npm:@supabase/supabase-js@2.121.0";
import { createHmac, timingSafeEqual } from "node:crypto";
import { Buffer } from "node:buffer";

type DB = ReturnType<typeof client>;
type Json = Record<string, unknown>;
type Body = Record<string, string>;
type Context = {
  uid: string;
  user: DB;
  admin: DB;
  keyId: string;
  request: (path: string, body?: Json) => Promise<Json>;
  valid: (order: string, payment: string, signature: string) => boolean;
};
export type PaymentContext = Context;
export type OrderFacts = {
  uid: string;
  orderId: string;
  razorpayId: string;
  amount: number;
};
type Handler = (ctx: Context, input: Body) => Promise<Response>;

export class Failure extends Error {
  constructor(readonly status: number, readonly code: string) {
    super(code);
  }
}
export function requireThat(
  ok: unknown,
  status: number,
  code: string,
): asserts ok {
  if (!ok) throw new Failure(status, code);
}
export const orderPattern = /^order_[A-Za-z0-9]{1,64}$/;
export const paymentPattern = /^pay_[A-Za-z0-9]{1,64}$/;
export function object(v: unknown): v is Json {
  return !!v && typeof v === "object" && !Array.isArray(v);
}
export function reply(body: unknown, status = 200) {
  return Response.json(body, {
    status,
    headers: { "Cache-Control": "no-store" },
  });
}
function env(name: string): string {
  const v = Deno.env.get(name);
  requireThat(v, 503, "payment_configuration_unavailable");
  return v;
}
function client(key: string, jwt?: string) {
  return createClient(env("SUPABASE_URL"), key, {
    auth: {
      persistSession: false,
      autoRefreshToken: false,
      detectSessionInUrl: false,
    },
    global: jwt ? { headers: { Authorization: "Bearer " + jwt } } : {},
  });
}
function parse(v: unknown, fields: string[]): Body {
  requireThat(
    object(v) && Object.keys(v).length === fields.length &&
      fields.every((k) =>
        Object.hasOwn(v, k) && typeof v[k] === "string" &&
        v[k].length > 0 && v[k].length <= 128
      ),
    400,
    "invalid_input",
  );
  return v as Body;
}
export function endpoint(fields: string[], handler: Handler) {
  return async (req: Request) => {
    try {
      requireThat(req.method === "POST", 405, "post_required");
      const jwt = req.headers.get("Authorization")?.match(/^Bearer ([^\s]+)$/i)
        ?.[1];
      requireThat(jwt, 401, "sign_in_required");
      const user = client(env("SUPABASE_ANON_KEY"), jwt);
      const { data, error } = await user.auth.getUser(jwt);
      requireThat(
        !error && data.user && !data.user.is_anonymous,
        401,
        "sign_in_required",
      );
      const input = parse(await req.json().catch(() => null), fields);
      const keyId = env("RAZORPAY_KEY_ID");
      requireThat(
        /^rzp_test_[A-Za-z0-9]+$/.test(keyId),
        503,
        "test_mode_required",
      );
      const secret = env("RAZORPAY_KEY_SECRET");
      const admin = client(env("SUPABASE_SERVICE_ROLE_KEY"));
      const request = async (path: string, body?: Json): Promise<Json> => {
        // Paths are built internally from validated IDs. Never retry a POST.
        let res: Response;
        try {
          res = await fetch("https://api.razorpay.com/v1/" + path, {
            method: body ? "POST" : "GET",
            headers: {
              Authorization: "Basic " + btoa(keyId + ":" + secret),
              "Content-Type": "application/json",
            },
            body: body ? JSON.stringify(body) : undefined,
            signal: AbortSignal.timeout(8000),
            redirect: "error",
          });
        } catch {
          throw new Failure(503, "provider_unavailable");
        }
        requireThat(res.ok, 502, "provider_request_failed");
        const value: unknown = await res.json().catch(() => null);
        requireThat(object(value), 502, "invalid_provider_response");
        return value;
      };
      const valid = (order: string, payment: string, sig: string) => {
        if (!/^[0-9a-fA-F]{64}$/.test(sig)) return false;
        const expected = createHmac("sha256", secret)
          .update(order + "|" + payment, "utf8").digest();
        return timingSafeEqual(expected, Buffer.from(sig, "hex"));
      };
      return await handler({
        uid: data.user.id,
        user,
        admin,
        keyId,
        request,
        valid,
      }, input);
    } catch (e) {
      // Do not forward provider bodies, headers, inputs or database errors.
      return e instanceof Failure
        ? reply({ error: e.code }, e.status)
        : reply({ error: "payment_service_unavailable" }, 503);
    }
  };
}

export async function expire(ctx: Context) {
  const { error } = await ctx.admin.rpc("expire_pending_orders", {
    p_older_than: "15 minutes",
  });
  requireThat(!error, 503, "expiry_unavailable");
}

// Both the signed Checkout callback and server-only recovery use these
// provider checks. Recovery never accepts a client-supplied payment ID.
export async function settle(ctx: Context, facts: OrderFacts, id: string) {
  requireThat(
    paymentPattern.test(id) && orderPattern.test(facts.razorpayId) &&
      ctx.uid === facts.uid,
    409,
    "payment_mismatch",
  );
  const p = await ctx.request("payments/" + encodeURIComponent(id));
  requireThat(
    p.entity === "payment" && p.id === id &&
      p.order_id === facts.razorpayId && p.currency === "INR" &&
      Number.isSafeInteger(facts.amount) && facts.amount > 0 &&
      Number.isSafeInteger(p.amount) && p.amount === facts.amount,
    409,
    "payment_mismatch",
  );
  if (p.status === "authorized" || p.status === "created") {
    return reply({ state: "processing" }, 202);
  }
  requireThat(
    p.status === "captured" && p.captured === true &&
      p.amount_refunded === 0,
    409,
    "not_captured_or_refunded",
  );
  const { data, error } = await ctx.admin.rpc("confirm_payment", {
    p_user_id: ctx.uid,
    p_order_id: facts.orderId,
    p_provider_order_id: facts.razorpayId,
    p_provider_payment_id: id,
    p_amount_paise: p.amount,
    p_currency: p.currency,
  });
  if (error && ["23505", "22023", "42501"].includes(error.code)) {
    throw new Failure(409, "payment_conflict");
  }
  requireThat(!error && object(data), 503, "confirmation_unavailable");
  return reply(data);
}
