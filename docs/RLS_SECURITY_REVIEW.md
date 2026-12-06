# QuickCart — Phase 1 RLS & Security Review

## 1. Security Model Summary

- **RLS is enabled on all 17 application tables** in `public`.
- Policies use `(select auth.uid())` for PostgreSQL `initPlan` caching and never rely on `USING (true)` for private customer data.
- **Orders, Order Items, Payments, Order Status History:** Customers and store owners have **`SELECT` only**; all mutations must go through trusted server-side functions or `service_role` Edge Functions.
- **Customer Requests:** `customer_requests` allows `SELECT` and column-restricted `INSERT (user_id, storage_path, filters)` for `authenticated` owners only; `UPDATE` and `DELETE` policies were dropped so customers cannot alter backend-managed processing status.
- **Least-Privilege Table & Column Grants (`20261205234500_corrective_least_privilege_rls.sql`):**
  - Broad default grants to `anon` and `authenticated` were revoked across all 17 tables (`TRUNCATE`, `REFERENCES`, `TRIGGER` removed).
  - `profiles` `UPDATE` is column-restricted to `(full_name, avatar_url)`.
  - `coupons` and `image_embeddings` have zero direct table privileges for `anon` and `authenticated`.
  - Default privileges for future `TABLES`, `SEQUENCES`, and `FUNCTIONS` created by `postgres` in `public` were revoked from `anon`, `authenticated`, and `PUBLIC`.
  - **Note on `supabase_admin` default privileges:** Attempting `ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public ...` as `postgres` fails with `ERROR: permission denied to change default privileges` (requires superuser). It is intentionally omitted without superuser workarounds.
- **Seller Scoping & Privilege Escalation Prevention:**
  - Seller ownership is scoped via `stores.owner_id = (select auth.uid())`. (`store_members` for multi-staff store access is deferred.)
  - `profiles.role` cannot be modified by `anon` or `authenticated` — enforced by `BEFORE UPDATE` trigger `public.prevent_profile_role_escalation()`.
  - `public.handle_new_user()` always sets `role = 'customer'`, ignoring any client-supplied metadata.
- **Private Storage Bucket:** `visual-search-queries` (`public = false`, 5 MB limit, `image/jpeg`, `image/png`, `image/webp`) restricts `storage.objects` `SELECT`/`INSERT`/`UPDATE`/`DELETE` to `authenticated` users where the first path segment equals `(select auth.uid())::text`.

## 2. Policy Matrix

| Table | `anon` | `authenticated` (Customer) | `authenticated` (Store Owner) |
| --- | --- | --- | --- |
| `profiles` | None | `SELECT`, `UPDATE (full_name, avatar_url)` own (`role`/`phone`/`email` locked) | Same |
| `addresses` | None | `SELECT`, `INSERT`, `UPDATE`, `DELETE` own | Same |
| `stores` | `SELECT` active | `SELECT` active | `SELECT`, `INSERT`, `UPDATE` owned (`role IN ('seller','admin')`) |
| `categories`, `products`, `product_variants`, `product_images` | `SELECT` active | `SELECT` active | Same (catalogue writes via `service_role` in Phase 1) |
| `inventory` | `SELECT` available at active stores | `SELECT` available at active stores | `SELECT`, `UPDATE` for owned store (including unavailable stock) |
| `coupons` | None | None (use `validate_coupon()`) | None |
| `carts`, `cart_items` | None | `SELECT`, `INSERT`, `UPDATE`, `DELETE` own | Same |
| `customer_requests` | None | `SELECT`, `INSERT (user_id, storage_path, filters)` own | Same |
| `image_embeddings` | None | None (use `match_product_embeddings()`) | None |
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

### 3.4 `public.match_product_embeddings(p_query_embedding extensions.vector(512), p_match_count integer, p_min_similarity double precision)`
- **Why `SECURITY DEFINER` is necessary:** `public.image_embeddings` has zero direct table privileges and no client `SELECT` policy so embedding vectors cannot be scraped or queried directly via PostgREST. `match_product_embeddings` runs as `SECURITY DEFINER` to perform the `pgvector` cosine similarity search internally and return only `(product_id, product_image_id, similarity)` for active products (`p.is_active = true`).
- **Operation:** Computes cosine similarity (`1.0 - (ie.embedding <=> p_query_embedding)`) against `public.image_embeddings` joined with active `public.products`, ordered by nearest cosine distance, capped at `1..100` results.
- **Who can execute:** `authenticated` and `service_role` only (`PUBLIC` and `anon` revoked).
- **Could `SECURITY INVOKER` work?** No — `authenticated` has no `SELECT` privilege on `public.image_embeddings`.

## 4. Known Risks & Local Validation Status

- **Local Execution Status:** **PASSED** on local stack (`127.0.0.1:54322`) via `npx supabase start`, `npx supabase db reset`, and `npx supabase test db` (`Files=1, Tests=61, Result: PASS`).
- **Risk — Deferred Seller Staff Model:** `stores.owner_id` supports single-owner stores; multi-user store staff (`store_members`) and seller product/image write policies are deferred.
- **Risk — Checkout & Payment Mutations:** Because customers have `SELECT` only on `orders`/`payments`, Phase 5/7 will add transactional server-side RPCs / Edge Functions to create orders and payments.

## 5. Deferred Launch Security Items (Non-Blocking for Prototype Demo)

Before production launch, implement:
- **Rate limiting for `public.validate_coupon()`** to mitigate automated/repeated coupon-code guessing.
- **Rate limiting and resource controls for `public.match_product_embeddings()`** to prevent vector-search abuse or CPU exhaustion.
- **Abuse monitoring & anomaly alerting** across authenticated RPC endpoints.
