# QuickCart — Phase 1 RLS & Security Review

## 1. Security Model Summary

- **RLS is enabled on all 17 application tables** in `public`.
- Policies use `(select auth.uid())` for PostgreSQL `initPlan` caching and never rely on `USING (true)` for private customer data.
- **Orders, Order Items, Payments, Order Status History:** Customers and store owners have **`SELECT` only**; all mutations must go through trusted server-side functions or `service_role` Edge Functions.
- **Coupons:** No direct `SELECT` or write policies exist for `anon` or `authenticated`. Customers validate a specific code via `public.validate_coupon(p_code, p_subtotal_paise)`.
- **Seller Scoping & Privilege Escalation Prevention:**
  - Seller ownership is scoped via `stores.owner_id = (select auth.uid())`. (`store_members` for multi-staff store access is deferred.)
  - `profiles.role` cannot be modified by `anon` or `authenticated` — enforced by `BEFORE UPDATE` trigger `public.prevent_profile_role_escalation()`.
  - `public.handle_new_user()` always sets `role = 'customer'`, ignoring any client-supplied metadata.
- **Private Storage Bucket:** `visual-search-queries` (`public = false`, 5 MB limit, `image/jpeg`, `image/png`, `image/webp`) restricts `storage.objects` `SELECT`/`INSERT`/`UPDATE`/`DELETE` to `authenticated` users where the first path segment equals `(select auth.uid())::text`.

## 2. Policy Matrix

| Table | `anon` | `authenticated` (Customer) | `authenticated` (Store Owner) |
| --- | --- | --- | --- |
| `profiles` | None | `SELECT`, `UPDATE` own (`role` locked) | Same |
| `addresses` | None | `SELECT`, `INSERT`, `UPDATE`, `DELETE` own | Same |
| `stores` | `SELECT` active | `SELECT` active | `SELECT`, `INSERT`, `UPDATE` owned (`role IN ('seller','admin')`) |
| `categories`, `products`, `product_variants`, `product_images` | `SELECT` active | `SELECT` active | Same (catalogue writes via `service_role` in Phase 1) |
| `inventory` | `SELECT` available at active stores | `SELECT` available at active stores | `SELECT`, `UPDATE` for owned store (including unavailable stock) |
| `coupons` | None | None (use `validate_coupon()`) | None |
| `carts`, `cart_items` | None | `SELECT`, `INSERT`, `UPDATE`, `DELETE` own | Same |
| `customer_requests` | None | `SELECT`, `INSERT`, `UPDATE`, `DELETE` own | Same |
| `image_embeddings` | None | `SELECT` for active products | Same |
| `orders`, `order_items`, `order_status_history` | None | `SELECT` own | `SELECT` for owned store |
| `payments` | None | `SELECT` own | `SELECT` own |

## 3. `SECURITY DEFINER` Functions Review

Every function in `20261205000004_functions_triggers.sql` explicitly sets `SET search_path = ''`, qualifies all objects (`public.*`, `auth.*`, `extensions.*`, `pg_catalog.*`), and revokes `EXECUTE` from `PUBLIC, anon, authenticated` before granting only what is required.

### 3.1 `public.handle_new_user()`
- **Why `SECURITY DEFINER` is necessary:** Triggered `AFTER INSERT ON auth.users` by Supabase Auth (`supabase_auth_admin`), which needs permission to insert into `public.profiles` even when RLS is enabled with no client `INSERT` policy on `public.profiles`.
- **Operation:** Inserts `(id, role='customer', full_name, phone, email, avatar_url)` into `public.profiles` with `ON CONFLICT (id) DO NOTHING`.
- **Who can execute:** Trigger-only (`REVOKE ALL ... FROM PUBLIC, anon, authenticated`).
- **How unauthorized access is prevented:** Cannot be called directly via RPC by `anon` or `authenticated`; ignores any `role` in `raw_user_meta_data` and hardcodes `'customer'`.
- **Could `SECURITY INVOKER` work?** No — `authenticated`/`anon` have no `INSERT` policy on `public.profiles` by design.

### 3.2 `public.validate_coupon(p_code text, p_subtotal_paise bigint)`
- **Why `SECURITY DEFINER` is necessary:** `public.coupons` has RLS enabled with zero `SELECT` policies so customers cannot enumerate or scrape all active promo codes. `validate_coupon` must read `public.coupons` on the customer's behalf for a single exact code.
- **Operation:** Looks up `upper(btrim(p_code))`, checks `is_active`, `valid_from`/`valid_until`, `usage_limit`, `min_order_paise`, and computes `discount_paise` in integer math.
- **Who can execute:** `authenticated` and `service_role` only (`anon` revoked).
- **How unauthorized access is prevented:** Read-only (`STABLE`), returns only validation result for the exact supplied code, never lists other coupons, and cannot mutate `used_count`.
- **Could `SECURITY INVOKER` work?** Only if `public.coupons` allowed `SELECT`, which would violate the requirement not to expose coupons for listing.

### 3.3 `public.log_order_status_history()`
- **Why `SECURITY DEFINER` is necessary:** Triggered `AFTER INSERT OR UPDATE OF status ON public.orders`. Because `public.order_status_history` has RLS enabled with `SELECT` only (no client `INSERT` policy), the audit trigger needs `SECURITY DEFINER` to insert transition rows reliably.
- **Operation:** Inserts `(order_id, from_status, to_status, changed_by)` using `auth.uid()` when available.
- **Who can execute:** Trigger-only (`REVOKE ALL ... FROM PUBLIC, anon, authenticated`).
- **How unauthorized access is prevented:** Cannot be invoked directly via RPC; only fires from `public.orders` mutations after `enforce_order_status_transition()` validates the state change.
- **Could `SECURITY INVOKER` work?** No — `authenticated` has no `INSERT` policy on `public.order_status_history`.

## 4. Known Risks & Local Validation Status

- **Local Execution Status:** **PASSED** on local stack (`127.0.0.1:54322`) via `npx supabase start`, `npx supabase db reset`, and `npx supabase test db` (`Files=1, Tests=61, Result: PASS`).
- **Risk — Deferred Seller Staff Model:** `stores.owner_id` supports single-owner stores; multi-user store staff (`store_members`) and seller product/image write policies are deferred.
- **Risk — Checkout & Payment Mutations:** Because customers have `SELECT` only on `orders`/`payments`, Phase 5/7 will add transactional server-side RPCs / Edge Functions to create orders and payments.
