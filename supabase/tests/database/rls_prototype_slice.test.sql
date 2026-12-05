-- QuickCart Phase 1: pgTAP RLS & Security Integration Tests
-- Run locally with: npx supabase test db

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

BEGIN;

SET LOCAL search_path = extensions, public, auth;

SELECT plan(61);

-- ---------------------------------------------------------------------------
-- 1. Schema, RLS, Indexes, and Storage Bucket Verification (21 assertions)
-- ---------------------------------------------------------------------------
SELECT has_table('public', 'profiles', 'profiles table exists');
SELECT has_table('public', 'addresses', 'addresses table exists');
SELECT has_table('public', 'stores', 'stores table exists');
SELECT has_table('public', 'categories', 'categories table exists');
SELECT has_table('public', 'products', 'products table exists');
SELECT has_table('public', 'product_variants', 'product_variants table exists');
SELECT has_table('public', 'product_images', 'product_images table exists');
SELECT has_table('public', 'inventory', 'inventory table exists');
SELECT has_table('public', 'coupons', 'coupons table exists');
SELECT has_table('public', 'carts', 'carts table exists');
SELECT has_table('public', 'cart_items', 'cart_items table exists');
SELECT has_table('public', 'customer_requests', 'customer_requests table exists');
SELECT has_table('public', 'image_embeddings', 'image_embeddings table exists');
SELECT has_table('public', 'orders', 'orders table exists');
SELECT has_table('public', 'order_items', 'order_items table exists');
SELECT has_table('public', 'payments', 'payments table exists');
SELECT has_table('public', 'order_status_history', 'order_status_history table exists');

SELECT is(
  (
    SELECT count(*)::integer
    FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind = 'r'
      AND c.relrowsecurity = true
      AND c.relname IN (
        'profiles', 'addresses', 'stores', 'categories', 'products',
        'product_variants', 'product_images', 'inventory', 'coupons',
        'carts', 'cart_items', 'customer_requests', 'image_embeddings',
        'orders', 'order_items', 'payments', 'order_status_history'
      )
  ),
  17,
  'RLS is enabled on all 17 application tables'
);

SELECT has_index('public', 'stores', 'idx_stores_location_gist', 'GiST spatial index exists on stores');
SELECT has_index('public', 'image_embeddings', 'idx_image_embeddings_hnsw_cosine', 'HNSW cosine index exists on image_embeddings');

SELECT is(
  (SELECT public FROM storage.buckets WHERE id = 'visual-search-queries'),
  false,
  'visual-search-queries storage bucket exists and is private'
);

-- ---------------------------------------------------------------------------
-- 2. Privileged Fixture Setup (Customer A, Customer B, Seller C)
-- ---------------------------------------------------------------------------
INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
VALUES
  (
    'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
    '00000000-0000-0000-0000-000000000000',
    'authenticated', 'authenticated', 'cust-a@quickcart.local',
    '$2a$10$testfixturehash000000000000000000000000000000000000',
    now(), '{"provider":"email","providers":["email"]}'::jsonb, '{"full_name":"Customer A"}'::jsonb, now(), now()
  ),
  (
    'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
    '00000000-0000-0000-0000-000000000000',
    'authenticated', 'authenticated', 'cust-b@quickcart.local',
    '$2a$10$testfixturehash000000000000000000000000000000000000',
    now(), '{"provider":"email","providers":["email"]}'::jsonb, '{"full_name":"Customer B"}'::jsonb, now(), now()
  ),
  (
    'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
    '00000000-0000-0000-0000-000000000000',
    'authenticated', 'authenticated', 'other-seller@quickcart.local',
    '$2a$10$testfixturehash000000000000000000000000000000000000',
    now(), '{"provider":"email","providers":["email"]}'::jsonb, '{"full_name":"Other Seller"}'::jsonb, now(), now()
  );

UPDATE public.profiles SET role = 'seller' WHERE id = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';

INSERT INTO public.addresses (id, user_id, label, recipient_name, phone, house_details, street, locality, city, state, postal_code, is_default)
VALUES
  ('a1000000-0000-4000-8000-000000000001', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'Home', 'Customer A', '+919000000001', 'Flat 101', '12th Main', 'Indiranagar', 'Bengaluru', 'Karnataka', '560038', true),
  ('b1000000-0000-4000-8000-000000000001', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'Home', 'Customer B', '+919000000002', 'Flat 202', '80 Feet Rd', 'Koramangala', 'Bengaluru', 'Karnataka', '560034', true);

INSERT INTO public.carts (id, user_id, store_id)
VALUES
  ('a2000000-0000-4000-8000-000000000001', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', '10000000-0000-4000-8000-000000000001'),
  ('b2000000-0000-4000-8000-000000000001', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', '10000000-0000-4000-8000-000000000002');

INSERT INTO public.cart_items (cart_id, store_id, product_id, variant_id, quantity)
SELECT
  'a2000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000001',
  pv.product_id,
  pv.id,
  1
FROM public.product_variants pv
LIMIT 1;

INSERT INTO public.cart_items (cart_id, store_id, product_id, variant_id, quantity)
SELECT
  'b2000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000002',
  pv.product_id,
  pv.id,
  2
FROM public.product_variants pv
LIMIT 1;

INSERT INTO public.customer_requests (id, user_id, storage_path, status)
VALUES
  ('a3000000-0000-4000-8000-000000000001', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa/req1.jpg', 'pending'),
  ('b3000000-0000-4000-8000-000000000001', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb/req1.jpg', 'pending');

-- Insert orders as 'pending' then transition to 'confirmed' to exercise status history trigger
INSERT INTO public.orders (id, order_number, user_id, store_id, address_snapshot, status, subtotal_paise, delivery_fee_paise, discount_paise, tax_paise, total_paise)
VALUES
  ('a4000000-0000-4000-8000-000000000001', 'QC-TEST-A001', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', '10000000-0000-4000-8000-000000000001', '{"city":"Bengaluru"}'::jsonb, 'pending', 49900, 0, 0, 0, 49900),
  ('b4000000-0000-4000-8000-000000000001', 'QC-TEST-B001', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', '10000000-0000-4000-8000-000000000002', '{"city":"Bengaluru"}'::jsonb, 'pending', 79900, 0, 0, 0, 79900);

UPDATE public.orders
SET status = 'confirmed'
WHERE id IN ('a4000000-0000-4000-8000-000000000001', 'b4000000-0000-4000-8000-000000000001');

INSERT INTO public.order_items (order_id, product_id, variant_id, product_name_snapshot, variant_title_snapshot, sku_snapshot, unit_price_paise, quantity, line_total_paise)
SELECT 'a4000000-0000-4000-8000-000000000001', pv.product_id, pv.id, 'Classic Crew Neck Tee', pv.title, pv.sku, 49900, 1, 49900
FROM public.product_variants pv LIMIT 1;

INSERT INTO public.order_items (order_id, product_id, variant_id, product_name_snapshot, variant_title_snapshot, sku_snapshot, unit_price_paise, quantity, line_total_paise)
SELECT 'b4000000-0000-4000-8000-000000000001', pv.product_id, pv.id, 'Classic Crew Neck Tee', pv.title, pv.sku, 79900, 1, 79900
FROM public.product_variants pv LIMIT 1;

INSERT INTO public.payments (order_id, user_id, idempotency_key, provider, amount_paise, status)
VALUES
  ('a4000000-0000-4000-8000-000000000001', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'idem-test-a-001', 'razorpay', 49900, 'captured'),
  ('b4000000-0000-4000-8000-000000000001', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'idem-test-b-001', 'razorpay', 79900, 'captured');

-- ---------------------------------------------------------------------------
-- 3. Customer A Tests (25 assertions)
-- ---------------------------------------------------------------------------
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);

SELECT is((SELECT count(*)::integer FROM public.profiles), 1, 'Customer A sees only 1 profile');
SELECT is((SELECT count(*)::integer FROM public.addresses), 1, 'Customer A sees only 1 address');
SELECT is((SELECT count(*)::integer FROM public.carts), 1, 'Customer A sees only 1 cart');
SELECT is((SELECT count(*)::integer FROM public.cart_items), 1, 'Customer A sees only 1 cart_item');
SELECT is((SELECT count(*)::integer FROM public.customer_requests), 1, 'Customer A sees only 1 customer_request');
SELECT is((SELECT count(*)::integer FROM public.orders), 1, 'Customer A sees only 1 order');
SELECT is((SELECT count(*)::integer FROM public.order_items), 1, 'Customer A sees only 1 order_item');
SELECT is((SELECT count(*)::integer FROM public.payments), 1, 'Customer A sees only 1 payment');
SELECT is((SELECT count(*)::integer FROM public.order_status_history), 2, 'Customer A sees 2 order_status_history rows from trigger (pending -> confirmed)');

SELECT is(
  (SELECT is_valid FROM public.validate_coupon('RUSH10', 100000)),
  true,
  'Customer A can validate coupon via validate_coupon()'
);

SELECT ok(
  (SELECT count(*) >= 1 FROM public.get_serviceable_stores(12.9784, 77.6412)),
  'Customer A can query serviceable stores near Indiranagar'
);

SELECT is(
  (
    SELECT product_id
    FROM public.match_product_embeddings(
      (
        SELECT array_agg(CASE WHEN i = 1 THEN 1.0::real ELSE 0.0::real END ORDER BY i)::extensions.vector(512)
        FROM generate_series(1, 512) AS i
      ),
      1,
      0.9
    )
    LIMIT 1
  ),
  '30000000-0000-4000-8000-000000000001'::uuid,
  'match_product_embeddings returns expected product for test vector'
);

SELECT is(
  (SELECT count(*)::integer FROM public.addresses WHERE user_id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'),
  0,
  'Customer A cannot read Customer B addresses'
);
SELECT is(
  (SELECT count(*)::integer FROM public.orders WHERE user_id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'),
  0,
  'Customer A cannot read Customer B orders'
);
SELECT is(
  (SELECT count(*)::integer FROM public.payments WHERE user_id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'),
  0,
  'Customer A cannot read Customer B payments'
);

SELECT throws_ok(
  $$INSERT INTO public.addresses (user_id, label, recipient_name, phone, house_details, street, locality, city, state, postal_code)
    VALUES ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'Home', 'Spoof', '+919999999999', '1', 'St', 'Loc', 'BLR', 'KA', '560001')$$,
  '42501',
  NULL,
  'Customer A cannot insert address with Customer B user_id'
);

SELECT throws_ok(
  $$INSERT INTO public.cart_items (cart_id, store_id, product_id, variant_id, quantity)
    SELECT 'b2000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000002', pv.product_id, pv.id, 1
    FROM public.product_variants pv OFFSET 1 LIMIT 1$$,
  '42501',
  NULL,
  'Customer A cannot insert cart_items into Customer B cart'
);

SELECT throws_ok(
  $$UPDATE public.addresses SET user_id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
    WHERE id = 'a1000000-0000-4000-8000-000000000001'$$,
  '42501',
  NULL,
  'Customer A cannot change user_id on address update'
);

SELECT throws_ok(
  $$INSERT INTO public.customer_requests (user_id, storage_path)
    VALUES ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb/stolen.jpg')$$,
  '23514',
  NULL,
  'customer_requests CHECK constraint rejects storage_path without owner prefix'
);

SELECT throws_ok(
  $$UPDATE public.profiles SET role = 'seller' WHERE id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'$$,
  '42501',
  NULL,
  'Customer A cannot escalate profiles.role to seller'
);

UPDATE public.products SET base_price_paise = 1 WHERE id = '30000000-0000-4000-8000-000000000001';
SELECT is(
  (SELECT base_price_paise FROM public.products WHERE id = '30000000-0000-4000-8000-000000000001'),
  49900::bigint,
  'Customer A cannot update products'
);

UPDATE public.inventory SET stock_quantity = 999 WHERE store_id = '10000000-0000-4000-8000-000000000001';
SELECT is(
  (SELECT count(*)::integer FROM public.inventory WHERE stock_quantity = 999),
  0,
  'Customer A cannot update inventory stock'
);

SELECT throws_ok(
  $$INSERT INTO public.orders (order_number, user_id, store_id, address_snapshot, subtotal_paise, total_paise)
    VALUES ('QC-SPOOF-1', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', '10000000-0000-4000-8000-000000000001', '{}'::jsonb, 100, 100)$$,
  '42501',
  NULL,
  'Customer A cannot directly INSERT into orders'
);

SELECT throws_ok(
  $$INSERT INTO public.payments (order_id, user_id, idempotency_key, amount_paise)
    VALUES ('a4000000-0000-4000-8000-000000000001', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'spoof-key', 100)$$,
  '42501',
  NULL,
  'Customer A cannot directly INSERT into payments'
);

SELECT is(
  (SELECT count(*)::integer FROM public.coupons),
  0,
  'Customer A cannot list coupons table directly'
);

-- ---------------------------------------------------------------------------
-- 4. Customer B Tests (4 assertions)
-- ---------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","role":"authenticated"}', true);

SELECT is((SELECT count(*)::integer FROM public.profiles), 1, 'Customer B sees only 1 profile');
SELECT is(
  (SELECT count(*)::integer FROM public.addresses WHERE user_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  0,
  'Customer B cannot read Customer A addresses'
);
SELECT is(
  (SELECT count(*)::integer FROM public.carts WHERE user_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  0,
  'Customer B cannot read Customer A carts'
);
SELECT is(
  (SELECT count(*)::integer FROM public.orders WHERE user_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  0,
  'Customer B cannot read Customer A orders'
);

-- ---------------------------------------------------------------------------
-- 5. Seller Inventory Scoping Tests (3 assertions)
-- ---------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-000000000001","role":"authenticated"}', true);

SELECT ok(
  (SELECT count(*) >= 1 FROM public.inventory WHERE is_available = false),
  'Store owner can SELECT own unavailable inventory'
);

UPDATE public.inventory
SET stock_quantity = 42, is_available = true
WHERE id = (
  SELECT id FROM public.inventory
  WHERE store_id = '10000000-0000-4000-8000-000000000001'
  ORDER BY id LIMIT 1
);

SELECT is(
  (SELECT count(*)::integer FROM public.inventory WHERE stock_quantity = 42),
  1,
  'Store owner can UPDATE own store inventory'
);

SELECT set_config('request.jwt.claims', '{"sub":"cccccccc-cccc-4ccc-8ccc-cccccccccccc","role":"authenticated"}', true);

SELECT is(
  (SELECT count(*)::integer FROM public.inventory WHERE is_available = false),
  0,
  'Unrelated seller cannot SELECT another seller unavailable inventory'
);

-- ---------------------------------------------------------------------------
-- 6. Order Status Transition Guard Test (1 assertion)
-- ---------------------------------------------------------------------------
RESET ROLE;

SELECT throws_ok(
  $$UPDATE public.orders SET status = 'delivered' WHERE id = 'a4000000-0000-4000-8000-000000000001'$$,
  '22023',
  NULL,
  'Order status transition guard rejects invalid transition confirmed -> delivered'
);

-- ---------------------------------------------------------------------------
-- 7. Anonymous User Tests (7 assertions)
-- ---------------------------------------------------------------------------
SET LOCAL ROLE anon;
SELECT set_config('request.jwt.claims', '{"role":"anon"}', true);

SELECT is((SELECT count(*)::integer FROM public.profiles), 0, 'anon cannot read profiles');
SELECT is((SELECT count(*)::integer FROM public.addresses), 0, 'anon cannot read addresses');
SELECT is((SELECT count(*)::integer FROM public.orders), 0, 'anon cannot read orders');
SELECT is((SELECT count(*)::integer FROM public.coupons), 0, 'anon cannot read coupons');

SELECT ok((SELECT count(*) >= 5 FROM public.stores), 'anon can read active stores');
SELECT ok((SELECT count(*) >= 40 FROM public.products), 'anon can read active products');
SELECT ok(
  (SELECT count(*) >= 1 FROM public.get_serviceable_stores(12.9784, 77.6412)),
  'anon can call get_serviceable_stores()'
);

RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
