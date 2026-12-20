# QuickCart — Phase 1 Database Schema

## 1. Overview & Scope

The Phase 1 PostgreSQL schema establishes **17 application tables** under `public` in a single Supabase project designed to serve both the **QuickCart Customer App** and a future **Seller/Admin App**.

- **Migrations:** Split into 5 ordered files in `supabase/migrations/`:
  1. `20261205000001_extensions.sql` — `postgis`, `vector`, `pg_trgm` in `extensions` schema
  2. `20261205000002_tables.sql` — 17 tables, PKs, FKs, `UNIQUE`, `CHECK` constraints
  3. `20261205000003_indexes.sql` — B-tree, GiST spatial, GIN FTS/trigram, and HNSW vector indexes
  4. `20261205000004_functions_triggers.sql` — triggers, geospatial lookup, coupon validation, vector search
  5. `20261205000005_rls_policies.sql` — RLS policies for all 17 tables + private `visual-search-queries` bucket
- **Deferred Tables (Not Created in Phase 1):** `delivery_assignments`, `service_areas`, `device_tokens`, `store_members`.

## 2. Monetary & Quantity Conventions

- **All money is stored as `BIGINT` in INR paise** (`1 INR = 100 paise`, e.g., ₹499.00 = `49900`).
- Floating-point types (`real`, `double precision`, `numeric` for money) are never used for prices or totals.
- Non-negative `CHECK` constraints protect every monetary column.
- **`cart_items` holds NO price column**; unit prices are always resolved server-side from `inventory.store_price_paise` / `product_variants.price_paise`.
- **`order_items` stores immutable snapshots** (`product_name_snapshot`, `variant_title_snapshot`, `product_description_snapshot`, `sku_snapshot`, `unit_price_paise`, `line_total_paise`) so historical orders are unaffected when sellers update catalogue prices.

## 3. Table-by-Table Summary (17 Tables)

| # | Table | Purpose | Key Constraints & Relationships |
| --- | --- | --- | --- |
| 1 | `profiles` | Customer/seller user profile | PK `id` -> `auth.users(id) ON DELETE CASCADE`; `role IN ('customer','seller','admin')` |
| 2 | `addresses` | Saved delivery addresses | FK `user_id` -> `profiles(id) ON DELETE CASCADE`; partial unique index for 1 default per user |
| 3 | `stores` | Local retail hubs | FK `owner_id` -> `profiles(id) ON DELETE RESTRICT`; `location extensions.geography(Point, 4326)`; `delivery_radius_meters > 0` |
| 4 | `categories` | Hierarchical product categories | Self-FK `parent_id` -> `categories(id) ON DELETE SET NULL`; unique `slug` |
| 5 | `products` | Master product catalogue | FK `category_id` -> `categories(id) ON DELETE RESTRICT`; generated `search_vector` (`tsvector`) |
| 6 | `product_variants` | Size/color SKUs & base pricing | FK `product_id` -> `products(id) ON DELETE CASCADE`; unique `sku`; `mrp_paise >= price_paise` |
| 7 | `product_images` | Product & variant gallery URLs | FK `product_id` -> `products(id) ON DELETE CASCADE`; optional FK `variant_id` -> `product_variants(id) ON DELETE SET NULL` |
| 8 | `inventory` | Store- and variant-level stock | `UNIQUE (store_id, product_id, variant_id)`; `0 <= reserved_quantity <= stock_quantity` |
| 9 | `coupons` | Promotional discount rules | Unique `code`; `valid_until > valid_from`; percentage capped `<= 100` |
| 10 | `carts` | Active customer shopping cart | `UNIQUE user_id` (1 active cart per customer); optional `store_id` & `applied_coupon_id` |
| 11 | `cart_items` | Line items in cart (no price) | `UNIQUE (cart_id, store_id, variant_id)`; `1 <= quantity <= 50` |
| 12 | `customer_requests` | Visual search upload records | FK `user_id` -> `profiles(id) ON DELETE CASCADE`; `CHECK (storage_path LIKE user_id::text || '/%')`; query vectors are transient |
| 13 | `image_embeddings` | Product image feature vectors | `extensions.vector(512)` (CLIP/SigLIP-compatible); `UNIQUE (product_image_id, model_name, model_version)` |
| 14 | `orders` | Customer order header | `total_paise = GREATEST(0, subtotal_paise + delivery_fee_paise + tax_paise - discount_paise)`; 11-state lifecycle |
| 15 | `order_items` | Immutable order line snapshots | FK `order_id` -> `orders(id) ON DELETE CASCADE`; `line_total_paise = unit_price_paise * quantity` |
| 16 | `payments` | Payment attempts & references | Unique `idempotency_key`; unique `provider_order_id` & `provider_payment_id`; `currency = 'INR'` |
| 17 | `order_status_history` | Order transition audit log | FK `order_id` -> `orders(id) ON DELETE CASCADE`; records `from_status`, `to_status`, `changed_by`, `reason` |

## 4. Index Strategy

- **Spatial:** `idx_stores_location_gist` (`GiST` on `stores.location`) powers `get_serviceable_stores(lat, lng)` via `ST_DWithin`.
- **Search:** `idx_products_search_vector_gin` (`GIN` on `tsvector`) + `idx_products_name_trgm_gin` (`GIN` with `extensions.gin_trgm_ops`) support full-text and fuzzy typo-tolerant product search.
- **Visual Search:** `idx_image_embeddings_hnsw_cosine` (`HNSW` with `extensions.vector_cosine_ops`) on **512-dimensional** vectors (explicit prototype decision matching standard CLIP ViT-B/32 & SigLIP-base 512-dim outputs; changing model dimension later requires a schema migration and re-embedding).
- **Redundancy Avoidance:** Secondary B-tree indexes are omitted where `PRIMARY KEY` or `UNIQUE` constraints already provide an index on the leading column(s). Foreign-key indexes are explicitly provided for `carts.store_id`, `carts.applied_coupon_id`, `product_images.variant_id`, and `order_items.product_id`.

## 5. Order Status Transition Map & Coupon Rules

- **Allowed `orders.status` Transitions** (enforced by `public.enforce_order_status_transition()` and audited by `public.log_order_status_history()`):
  - `INSERT`: must start at `'pending'`
  - `pending` -> `confirmed`, `cancelled`
  - `confirmed` -> `store_accepted`, `cancelled`, `refund_pending`
  - `store_accepted` -> `preparing`, `cancelled`, `refund_pending`
  - `preparing` -> `packed`, `cancelled`, `refund_pending`
  - `packed` -> `rider_assigned`, `cancelled`, `refund_pending`
  - `rider_assigned` -> `out_for_delivery`, `cancelled`, `refund_pending`
  - `out_for_delivery` -> `delivered`, `cancelled`, `refund_pending`
  - `delivered` -> `refund_pending`
  - `cancelled` -> `refund_pending`, `refunded`
  - `refund_pending` -> `refunded`
  - `refunded` -> terminal (no further transitions)
- **Coupon Validation Scope:** `public.validate_coupon()` validates active status, time window, global usage limit, and minimum order subtotal. First-order (`WELCOME100`) and per-user coupon limits are enforced at order creation (`public.place_order()`) and previewed in `public.get_cart_summary(p_coupon_code)`.
- **Order Idempotency & Cancellation:** `public.place_order(p_address_id, p_coupon_code, p_idempotency_key)` enforces uniqueness per `(user_id, idempotency_key)`. Retrying `place_order` with the **same** `p_idempotency_key` after `cancel_order` returns the existing `cancelled` order rather than creating a second order; clients must rotate to a fresh idempotency key after any cancellation or cart change.

## 6. Deferred Production Improvements

- **Transactional Default-Address RPC:** Phase 2 uses a two-step client update in `SupabaseAddressRepository` to clear `is_default` before setting the new default. Before production launch, replace this with a transactional PostgreSQL RPC (`public.set_default_address(p_address_id uuid)`) using explicit `REVOKE ALL ... FROM PUBLIC, anon, authenticated` and `GRANT EXECUTE ... TO authenticated`.
