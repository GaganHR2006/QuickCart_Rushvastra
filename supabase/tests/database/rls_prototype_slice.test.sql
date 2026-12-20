-- QuickCart Phase 1: pgTAP RLS & Least-Privilege Security Integration Tests
-- Run locally with: npx supabase test db

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

BEGIN;

SET LOCAL search_path = extensions, public, auth;

SELECT plan(120);

-- ---------------------------------------------------------------------------
-- 1. Schema, RLS, Indexes, Storage Bucket, Default ACLs & Service Role (23 assertions)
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

SELECT ok(
  has_table_privilege('service_role', 'public.orders', 'INSERT')
  AND has_table_privilege('service_role', 'public.coupons', 'SELECT')
  AND has_table_privilege('service_role', 'public.image_embeddings', 'INSERT'),
  'service_role retains full required table privileges'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM pg_catalog.pg_default_acl d
    JOIN pg_catalog.pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL pg_catalog.aclexplode(d.defaclacl) AS acl
    WHERE n.nspname = 'public'
      AND pg_get_userbyid(d.defaclrole) = 'postgres'
      AND (
        acl.grantee = 0
        OR pg_get_userbyid(acl.grantee) IN ('anon', 'authenticated')
      )
  ),
  0,
  'postgres default ACLs in public no longer grant privileges to anon, authenticated, or PUBLIC'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM pg_catalog.pg_default_acl d
    WHERE d.defaclnamespace = 0
      AND pg_get_userbyid(d.defaclrole) = 'postgres'
      AND d.defaclobjtype = 'f'
      AND NOT EXISTS (
        SELECT 1
        FROM pg_catalog.aclexplode(d.defaclacl) AS acl
        WHERE acl.grantee = 0
           OR pg_get_userbyid(acl.grantee) IN ('anon', 'authenticated')
      )
  ),
  1,
  'postgres global default function ACL exists and excludes PUBLIC, anon, and authenticated'
);

CREATE FUNCTION public._test_default_priv_probe()
RETURNS integer
LANGUAGE sql
AS $$ SELECT 1 $$;

SELECT is(
  has_function_privilege('anon', 'public._test_default_priv_probe()', 'EXECUTE'),
  false,
  'Newly created function does not grant EXECUTE to anon by default'
);

SELECT is(
  has_function_privilege('authenticated', 'public._test_default_priv_probe()', 'EXECUTE'),
  false,
  'Newly created function does not grant EXECUTE to authenticated by default'
);

SET LOCAL ROLE anon;
SELECT throws_ok(
  $$SELECT public._test_default_priv_probe()$$,
  '42501',
  NULL,
  'anon cannot execute newly created function without explicit GRANT'
);

SET LOCAL ROLE authenticated;
SELECT throws_ok(
  $$SELECT public._test_default_priv_probe()$$,
  '42501',
  NULL,
  'authenticated cannot execute newly created function without explicit GRANT'
);

RESET ROLE;
DROP FUNCTION public._test_default_priv_probe();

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

INSERT INTO public.coupons (code, description, discount_type, discount_value, max_discount_paise, min_order_paise, valid_from, valid_until, is_active)
VALUES ('TEST50UNCAP', 'Test 50% un-capped for overflow check', 'percentage', 50, NULL, 0, now() - interval '1 day', now() + interval '1 day', true);

-- ---------------------------------------------------------------------------
-- 3. Customer A Tests (34 assertions)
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
  'match_product_embeddings (SECURITY DEFINER) returns expected product for test vector'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM public.match_product_embeddings(
      (
        SELECT array_agg(CASE WHEN i = 1 THEN 1.0::real ELSE 0.0::real END ORDER BY i)::extensions.vector(512)
        FROM generate_series(1, 512) AS i
      ),
      NULL,
      0.9
    )
  ),
  1,
  'match_product_embeddings handles NULL p_match_count with default 20'
);

SELECT throws_ok(
  $$SELECT * FROM public.match_product_embeddings(NULL::extensions.vector(512), 5, 0.5)$$,
  '22023',
  NULL,
  'match_product_embeddings rejects NULL p_query_embedding'
);

SELECT throws_ok(
  $$SELECT * FROM public.match_product_embeddings(
    (SELECT array_agg(CASE WHEN i = 1 THEN 1.0::real ELSE 0.0::real END ORDER BY i)::extensions.vector(512) FROM generate_series(1, 512) AS i),
    5,
    NULL
  )$$,
  '22023',
  NULL,
  'match_product_embeddings rejects NULL p_min_similarity'
);

SELECT throws_ok(
  $$SELECT * FROM public.match_product_embeddings(
    (SELECT array_agg(CASE WHEN i = 1 THEN 1.0::real ELSE 0.0::real END ORDER BY i)::extensions.vector(512) FROM generate_series(1, 512) AS i),
    5,
    'NaN'::double precision
  )$$,
  '22023',
  NULL,
  'match_product_embeddings rejects NaN p_min_similarity'
);

SELECT throws_ok(
  $$SELECT * FROM public.match_product_embeddings(
    (SELECT array_agg(CASE WHEN i = 1 THEN 1.0::real ELSE 0.0::real END ORDER BY i)::extensions.vector(512) FROM generate_series(1, 512) AS i),
    5,
    1.5
  )$$,
  '22023',
  NULL,
  'match_product_embeddings rejects p_min_similarity > 1.0'
);

SELECT throws_ok(
  $$SELECT * FROM public.match_product_embeddings(
    (SELECT array_agg(CASE WHEN i = 1 THEN 1.0::real ELSE 0.0::real END ORDER BY i)::extensions.vector(512) FROM generate_series(1, 512) AS i),
    5,
    -1.5
  )$$,
  '22023',
  NULL,
  'match_product_embeddings rejects p_min_similarity < -1.0'
);

SELECT is(
  (SELECT discount_paise FROM public.validate_coupon('RUSH10', 9000000000000000000::bigint)),
  20000::bigint,
  'validate_coupon handles large BIGINT subtotal without overflow and caps at max_discount_paise'
);

SELECT is(
  (SELECT discount_paise FROM public.validate_coupon('TEST50UNCAP', 9000000000000000000::bigint)),
  4500000000000000000::bigint,
  'validate_coupon computes uncapped percentage in NUMERIC and casts to BIGINT without overflow'
);

SELECT is(
  (SELECT discount_paise FROM public.validate_coupon('WELCOME100', 50000)),
  10000::bigint,
  'validate_coupon computes flat_paise discount accurately'
);

SELECT is(
  (SELECT is_valid FROM public.validate_coupon('RUSH10', 50000)),
  false,
  'validate_coupon rejects subtotal below min_order_paise'
);

SELECT lives_ok(
  $$UPDATE public.profiles SET full_name = 'Customer A Updated' WHERE id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'$$,
  'Customer A can update allowed profile columns (full_name)'
);

SELECT lives_ok(
  $$INSERT INTO public.customer_requests (user_id, storage_path, filters)
    VALUES ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa/req2.jpg', '{}'::jsonb)$$,
  'Customer A can insert customer_requests with allowed columns'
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
  $$INSERT INTO public.customer_requests (user_id, storage_path, filters)
    VALUES ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb/stolen.jpg', '{}'::jsonb)$$,
  '23514',
  NULL,
  'customer_requests CHECK constraint rejects storage_path without owner prefix'
);

SELECT throws_ok(
  $$INSERT INTO public.customer_requests (user_id, storage_path, status)
    VALUES ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa/spoof.jpg', 'completed')$$,
  '42501',
  NULL,
  'Customer A cannot insert customer_request with status = completed'
);

SELECT throws_ok(
  $$UPDATE public.customer_requests SET status = 'completed' WHERE id = 'a3000000-0000-4000-8000-000000000001'$$,
  '42501',
  NULL,
  'Customer A cannot UPDATE customer_requests'
);

SELECT throws_ok(
  $$DELETE FROM public.customer_requests WHERE id = 'a3000000-0000-4000-8000-000000000001'$$,
  '42501',
  NULL,
  'Customer A cannot DELETE customer_requests'
);

SELECT throws_ok(
  $$UPDATE public.profiles SET role = 'seller' WHERE id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'$$,
  '42501',
  NULL,
  'Customer A cannot escalate profiles.role to seller'
);

SELECT throws_ok(
  $$UPDATE public.profiles SET phone = '+919999999999' WHERE id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'$$,
  '42501',
  NULL,
  'Customer A cannot update profiles.phone directly'
);

SELECT throws_ok(
  $$UPDATE public.profiles SET email = 'spoof@quickcart.local' WHERE id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'$$,
  '42501',
  NULL,
  'Customer A cannot update profiles.email directly'
);

SELECT throws_ok(
  $$UPDATE public.products SET base_price_paise = 1 WHERE id = '30000000-0000-4000-8000-000000000001'$$,
  '42501',
  NULL,
  'Customer A cannot update products (no UPDATE privilege)'
);

UPDATE public.inventory SET stock_quantity = 999 WHERE store_id = '10000000-0000-4000-8000-000000000001';
SELECT is(
  (SELECT count(*)::integer FROM public.inventory WHERE stock_quantity = 999),
  0,
  'Customer A cannot update inventory stock'
);

SELECT throws_ok(
  $$TRUNCATE public.products$$,
  '42501',
  NULL,
  'authenticated cannot TRUNCATE application tables'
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

SELECT throws_ok(
  $$SELECT count(*) FROM public.coupons$$,
  '42501',
  NULL,
  'Customer A cannot SELECT coupons table directly'
);

SELECT throws_ok(
  $$SELECT count(*) FROM public.image_embeddings$$,
  '42501',
  NULL,
  'Customer A cannot SELECT image_embeddings table directly'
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
-- 7. Anonymous User Tests (11 assertions)
-- ---------------------------------------------------------------------------
SET LOCAL ROLE anon;
SELECT set_config('request.jwt.claims', '{"role":"anon"}', true);

SELECT throws_ok($$SELECT count(*) FROM public.profiles$$, '42501', NULL, 'anon cannot SELECT profiles');
SELECT throws_ok($$SELECT count(*) FROM public.addresses$$, '42501', NULL, 'anon cannot SELECT addresses');
SELECT throws_ok($$SELECT count(*) FROM public.orders$$, '42501', NULL, 'anon cannot SELECT orders');
SELECT throws_ok($$SELECT count(*) FROM public.coupons$$, '42501', NULL, 'anon cannot SELECT coupons');

SELECT throws_ok(
  $$INSERT INTO public.products (category_id, name, slug, base_price_paise)
    VALUES ('20000000-0000-4000-8000-000000000001', 'Spoof', 'spoof-prod', 100)$$,
  '42501',
  NULL,
  'anon cannot INSERT into products'
);

SELECT throws_ok($$TRUNCATE public.products$$, '42501', NULL, 'anon cannot TRUNCATE application tables');

SELECT throws_ok(
  $$SELECT * FROM public.match_product_embeddings(
    (SELECT array_agg(0.0::real ORDER BY i)::extensions.vector(512) FROM generate_series(1, 512) AS i),
    1,
    0.0
  )$$,
  '42501',
  NULL,
  'anon cannot execute match_product_embeddings()'
);

SELECT throws_ok(
  $$SELECT * FROM public.validate_coupon('RUSH10', 100000)$$,
  '42501',
  NULL,
  'anon cannot execute validate_coupon()'
);

SELECT ok((SELECT count(*) >= 5 FROM public.stores), 'anon can read active stores');
SELECT ok((SELECT count(*) >= 40 FROM public.products), 'anon can read active products');
SELECT ok(
  (SELECT count(*) >= 1 FROM public.get_serviceable_stores(12.9784, 77.6412)),
  'anon can call get_serviceable_stores()'
);

SELECT * FROM (
  SELECT CASE
    WHEN pg_catalog.to_regprocedure('public.rls_auto_enable()') IS NOT NULL THEN
      extensions.collect_tap(
        extensions.is(
          has_function_privilege('anon', 'public.rls_auto_enable()', 'EXECUTE'),
          false,
          'anon cannot execute public.rls_auto_enable()'
        ),
        extensions.is(
          has_function_privilege('authenticated', 'public.rls_auto_enable()', 'EXECUTE'),
          false,
          'authenticated cannot execute public.rls_auto_enable()'
        ),
        extensions.is(
          has_function_privilege('service_role', 'public.rls_auto_enable()', 'EXECUTE'),
          false,
          'service_role cannot execute public.rls_auto_enable()'
        ),
        extensions.ok(
          EXISTS (
            SELECT 1
            FROM pg_catalog.pg_event_trigger
            WHERE evtname = 'ensure_rls'
              AND evtenabled <> 'D'
          ),
          'ensure_rls event trigger remains registered and enabled'
        )
      )
    ELSE
      extensions.skip('public.rls_auto_enable() and ensure_rls are hosted-only platform objects not present in local image', 4)
  END
) AS rls_auto_enable_checks;

RESET ROLE;

-- ---------------------------------------------------------------------------
-- 8. Phase 3 search_catalog_products() & product-images Storage Tests (16 assertions)
-- ---------------------------------------------------------------------------
SELECT is(
  has_function_privilege('anon', 'public.search_catalog_products(text, integer)', 'EXECUTE'),
  false,
  'anon does not have EXECUTE privilege on search_catalog_products()'
);

SELECT is(
  has_function_privilege('authenticated', 'public.search_catalog_products(text, integer)', 'EXECUTE'),
  true,
  'authenticated has EXECUTE privilege on search_catalog_products()'
);

SELECT is(
  has_function_privilege('service_role', 'public.search_catalog_products(text, integer)', 'EXECUTE'),
  true,
  'service_role has EXECUTE privilege on search_catalog_products()'
);

SELECT is(
  (SELECT public FROM storage.buckets WHERE id = 'product-images'),
  true,
  'product-images storage bucket exists and is public'
);

SELECT is(
  EXISTS (
    SELECT 1
    FROM pg_catalog.pg_policies
    WHERE schemaname = 'storage'
      AND tablename = 'objects'
      AND policyname = 'product_images_objects_select_public'
  ),
  false,
  'product_images_objects_select_public policy is removed from storage.objects'
);

-- Seed deterministic search test fixtures inside the rolled-back test txn
INSERT INTO public.products (id, category_id, name, slug, brand, description, base_price_paise, is_active)
VALUES
  (
    '30000000-0000-4000-8000-000000009001',
    '20000000-0000-4000-8000-000000000001',
    'Lotus Brass Diya',
    'test-lotus-brass-diya',
    'TestBrand',
    'Handcrafted festive brass diya lamp',
    49900,
    true
  ),
  (
    '30000000-0000-4000-8000-000000009002',
    '20000000-0000-4000-8000-000000000001',
    'Lotus Brass Bowl',
    'test-lotus-brass-bowl',
    'TestBrand',
    'Decorative metalware bowl',
    59900,
    true
  ),
  (
    '30000000-0000-4000-8000-000000009003',
    '20000000-0000-4000-8000-000000000001',
    'Inactive Lotus Diya',
    'test-inactive-lotus-diya',
    'TestBrand',
    'Should never be returned',
    49900,
    false
  );

INSERT INTO public.products (category_id, name, slug, brand, description, base_price_paise, is_active)
SELECT
  '20000000-0000-4000-8000-000000000001',
  'SearchLimitItem ' || g,
  'test-search-limit-item-' || g,
  'TestBrand',
  'SearchLimitToken product for limit bounds testing',
  19900,
  true
FROM generate_series(1, 105) AS g;

SET LOCAL ROLE anon;
SELECT set_config('request.jwt.claims', '{"role":"anon"}', true);

SELECT throws_ok(
  $$SELECT * FROM public.search_catalog_products('Lotus Brass Diya', 10)$$,
  '42501',
  NULL,
  'anon cannot execute search_catalog_products()'
);

RESET ROLE;
SET LOCAL ROLE service_role;
SELECT set_config('request.jwt.claims', '{"role":"service_role"}', true);

SELECT ok(
  (SELECT count(*) >= 1 FROM public.search_catalog_products('Lotus Brass Diya', 10)),
  'service_role can execute search_catalog_products()'
);

RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-000000000001","role":"authenticated"}', true);

SELECT is(
  (SELECT count(*)::integer FROM public.search_catalog_products('   ', 10)),
  0,
  'empty/whitespace search query returns zero results'
);

SELECT is(
  (SELECT product_id FROM public.search_catalog_products('Lotus Brass Diya', 10) LIMIT 1),
  '30000000-0000-4000-8000-000000009001'::uuid,
  'exact match ranks first with highest relevance'
);

SELECT ok(
  (
    SELECT r1.relevance_score > r2.relevance_score
    FROM public.search_catalog_products('festive diya', 10) r1
    CROSS JOIN (
      SELECT coalesce(
        (SELECT relevance_score FROM public.search_catalog_products('festive diya', 10)
         WHERE product_id = '30000000-0000-4000-8000-000000009002'::uuid),
        0.0
      ) AS relevance_score
    ) r2
    WHERE r1.product_id = '30000000-0000-4000-8000-000000009001'::uuid
  ),
  'full-text match ranks above weaker fuzzy match'
);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM public.search_catalog_products('Lotuss Brss Diya', 10)
    WHERE product_id = '30000000-0000-4000-8000-000000009001'::uuid
  ),
  'typo-tolerant trigram query returns expected active product'
);

SELECT is(
  EXISTS (
    SELECT 1
    FROM public.search_catalog_products('Inactive Lotus Diya', 10)
    WHERE product_id = '30000000-0000-4000-8000-000000009003'::uuid
  ),
  false,
  'inactive products are excluded from search_catalog_products()'
);

SELECT is(
  (SELECT count(*)::integer FROM public.search_catalog_products('SearchLimitToken', NULL)),
  20,
  'NULL p_limit defaults to 20 results'
);

SELECT is(
  (SELECT count(*)::integer FROM public.search_catalog_products('SearchLimitToken', 0)),
  1,
  'p_limit = 0 is clamped to 1 result'
);

SELECT is(
  (SELECT count(*)::integer FROM public.search_catalog_products('SearchLimitToken', 500)),
  100,
  'p_limit > 100 is clamped to 100 results'
);

SELECT throws_ok(
  $$SELECT * FROM public.search_catalog_products(repeat('a', 121), 10)$$,
  '22023',
  NULL,
  'search query longer than 120 characters raises 22023'
);

SET LOCAL pg_trgm.similarity_threshold = 0.99;
SELECT ok(
  EXISTS (
    SELECT 1
    FROM public.search_catalog_products('Lotuss Brss Diya', 10)
    WHERE product_id = '30000000-0000-4000-8000-000000009001'::uuid
  ),
  'search_catalog_products enforces consistent 0.3 word similarity threshold'
);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM public.search_catalog_products('shi', 20) s
    JOIN public.products p ON p.id = s.product_id
    WHERE p.category_id = '20000000-0000-4000-8000-000000000002'::uuid
  ),
  'prefix query "shi" returns shirt products'
);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM public.search_catalog_products('shirt', 20) s
    JOIN public.products p ON p.id = s.product_id
    WHERE p.category_id = '20000000-0000-4000-8000-000000000002'::uuid
  ),
  'whole-word query "shirt" returns shirt products'
);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM public.search_catalog_products('shrit', 20) s
    JOIN public.products p ON p.id = s.product_id
    WHERE p.category_id = '20000000-0000-4000-8000-000000000002'::uuid
  ),
  'typo query "shrit" returns at least one shirt product'
);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM public.search_catalog_products('kurta', 20) s
    JOIN public.products p ON p.id = s.product_id
    WHERE p.category_id = '20000000-0000-4000-8000-000000000003'::uuid
  ),
  'query "kurta" returns kurta products'
);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM public.search_catalog_products('kurt', 20) s
    JOIN public.products p ON p.id = s.product_id
    WHERE p.category_id = '20000000-0000-4000-8000-000000000003'::uuid
  ),
  'prefix query "kurt" returns kurta products'
);

SELECT is(
  (SELECT count(*)::integer FROM public.search_catalog_products('zzzz', 20)),
  0,
  'nonsense query "zzzz" returns zero rows'
);

SELECT is(
  (SELECT count(*)::integer FROM public.search_catalog_products('%', 20)),
  0,
  'literal "%" wildcard query returns zero rows'
);

SELECT is(
  (SELECT count(*)::integer FROM public.search_catalog_products('_', 20)),
  0,
  'literal "_" wildcard query returns zero rows'
);

RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
