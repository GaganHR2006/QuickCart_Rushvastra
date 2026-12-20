-- QuickCart Phase 1: Development Seed Data (Deterministic, Non-Production)
-- Contains:
--   - 1 deterministic dev seller account (for stores.owner_id FK)
--   - 5 Bengaluru stores with PostGIS geography points
--   - 5 categories
--   - 40 products with realistic category-specific variants (Apparel S/M/L/XL, Shoes UK 7-10, Accessories One Size)
--   - 40 primary images (base URL configurable via `app.seed_image_base_url`)
--   - Varied store inventory (including zero/unavailable stock rows)
--   - 3 sample image_embeddings rows (`model_name = 'test-fixture'`, 512-dim)
--   - 3 coupons

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Dev Seller User (auth.users -> trigger creates profiles row)
-- ---------------------------------------------------------------------------
INSERT INTO auth.users (
  id,
  instance_id,
  aud,
  role,
  email,
  encrypted_password,
  email_confirmed_at,
  raw_app_meta_data,
  raw_user_meta_data,
  created_at,
  updated_at
)
VALUES (
  '00000000-0000-4000-8000-000000000001',
  '00000000-0000-0000-0000-000000000000',
  'authenticated',
  'authenticated',
  'dev-seller@quickcart.local',
  '$2a$10$devseedplaceholderhashdonotuseinprod000000000000000000',
  now(),
  '{"provider":"email","providers":["email"]}'::jsonb,
  '{"full_name":"RushVastra Dev Seller"}'::jsonb,
  now(),
  now()
)
ON CONFLICT (id) DO NOTHING;

UPDATE public.profiles
SET role = 'seller',
    full_name = 'RushVastra Dev Seller'
WHERE id = '00000000-0000-4000-8000-000000000001';

-- ---------------------------------------------------------------------------
-- 2. 5 Bengaluru Stores
-- ---------------------------------------------------------------------------
INSERT INTO public.stores (
  id, owner_id, name, slug, description, phone,
  address_line, city, state, postal_code,
  location, delivery_radius_meters, is_active, opens_at, closes_at
)
VALUES
  (
    '10000000-0000-4000-8000-000000000001',
    '00000000-0000-4000-8000-000000000001',
    'RushVastra Indiranagar Hub',
    'rushvastra-indiranagar',
    '100 Feet Road quick-commerce fashion hub',
    '+918000000001',
    '100 Feet Road, HAL 2nd Stage, Indiranagar (Demo Hub near MG Road)',
    'Bengaluru', 'Karnataka', '560038',
    extensions.ST_SetSRID(extensions.ST_MakePoint(77.6095, 12.9748), 4326)::extensions.geography,
    5000, true, '07:00', '23:00'
  ),
  (
    '10000000-0000-4000-8000-000000000002',
    '00000000-0000-4000-8000-000000000001',
    'RushVastra Koramangala Hub',
    'rushvastra-koramangala',
    'Koramangala 4th Block express store',
    '+918000000002',
    '80 Feet Road, 4th Block, Koramangala',
    'Bengaluru', 'Karnataka', '560034',
    extensions.ST_SetSRID(extensions.ST_MakePoint(77.6271, 12.9352), 4326)::extensions.geography,
    5500, true, '07:00', '23:00'
  ),
  (
    '10000000-0000-4000-8000-000000000003',
    '00000000-0000-4000-8000-000000000001',
    'RushVastra Jayanagar Hub',
    'rushvastra-jayanagar',
    'Jayanagar 4th Block apparel dispatch',
    '+918000000003',
    '11th Main Road, 4th Block, Jayanagar',
    'Bengaluru', 'Karnataka', '560011',
    extensions.ST_SetSRID(extensions.ST_MakePoint(77.5838, 12.9299), 4326)::extensions.geography,
    6000, true, '07:00', '23:00'
  ),
  (
    '10000000-0000-4000-8000-000000000004',
    '00000000-0000-4000-8000-000000000001',
    'RushVastra Whitefield Hub',
    'rushvastra-whitefield',
    'ITPL Main Road quick delivery store',
    '+918000000004',
    'ITPL Main Road, Brookefield, Whitefield',
    'Bengaluru', 'Karnataka', '560066',
    extensions.ST_SetSRID(extensions.ST_MakePoint(77.7499, 12.9698), 4326)::extensions.geography,
    7000, true, '07:00', '23:00'
  ),
  (
    '10000000-0000-4000-8000-000000000005',
    '00000000-0000-4000-8000-000000000001',
    'RushVastra HSR Layout Hub',
    'rushvastra-hsr-layout',
    'HSR Sector 2 express fashion hub',
    '+918000000005',
    '27th Main Road, Sector 2, HSR Layout',
    'Bengaluru', 'Karnataka', '560102',
    extensions.ST_SetSRID(extensions.ST_MakePoint(77.6476, 12.9121), 4326)::extensions.geography,
    5500, true, '07:00', '23:00'
  )
ON CONFLICT (id) DO NOTHING;

-- ---------------------------------------------------------------------------
-- 3. 5 Categories
-- ---------------------------------------------------------------------------
INSERT INTO public.categories (id, name, slug, description, sort_order, is_active)
VALUES
  ('20000000-0000-4000-8000-000000000001', 'T-Shirts', 't-shirts', 'Everyday cotton & oversized tees', 1, true),
  ('20000000-0000-4000-8000-000000000002', 'Shirts', 'shirts', 'Casual, linen, and formal shirts', 2, true),
  ('20000000-0000-4000-8000-000000000003', 'Kurtas & Ethnic', 'kurtas-ethnic', 'Festive and daily ethnic wear', 3, true),
  ('20000000-0000-4000-8000-000000000004', 'Denim & Trousers', 'denim-trousers', 'Jeans, chinos, and joggers', 4, true),
  ('20000000-0000-4000-8000-000000000005', 'Footwear & Accessories', 'footwear-accessories', 'Sneakers, belts, and caps', 5, true),
  ('20000000-0000-4000-8000-000000000006', 'Gifts', 'gifts', 'Curated hampers, mugs, candles, and keepsakes', 6, true),
  ('20000000-0000-4000-8000-000000000007', 'Festival', 'festival', 'Diyas, lights, torans, and festive essentials', 7, true)
ON CONFLICT (id) DO NOTHING;

-- ---------------------------------------------------------------------------
-- 4. 40 Products across 5 categories (prices in INR paise)
-- ---------------------------------------------------------------------------
INSERT INTO public.products (id, category_id, name, slug, brand, description, attributes, base_price_paise, is_active)
VALUES
  -- T-Shirts (8)
  ('30000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', 'Classic Crew Neck Tee', 'classic-crew-neck-tee', 'RushBasics', '180 GSM combed cotton crew neck t-shirt', '{"fabric":"cotton","fit":"regular"}'::jsonb, 49900, true),
  ('30000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000001', 'Oversized Drop-Shoulder Tee', 'oversized-drop-shoulder-tee', 'VastraStreet', '240 GSM heavy jersey oversized t-shirt', '{"fabric":"cotton","fit":"oversized"}'::jsonb, 79900, true),
  ('30000000-0000-4000-8000-000000000003', '20000000-0000-4000-8000-000000000001', 'Pique Polo T-Shirt', 'pique-polo-t-shirt', 'RushBasics', 'Breathable cotton pique collar polo', '{"fabric":"cotton pique","fit":"regular"}'::jsonb, 89900, true),
  ('30000000-0000-4000-8000-000000000004', '20000000-0000-4000-8000-000000000001', 'Striped Henley Tee', 'striped-henley-tee', 'NammaThreads', '3-button placket striped henley', '{"fabric":"cotton blend","fit":"slim"}'::jsonb, 69900, true),
  ('30000000-0000-4000-8000-000000000005', '20000000-0000-4000-8000-000000000001', 'Graphic Back-Print Tee', 'graphic-back-print-tee', 'VastraStreet', 'Minimal front with Bengaluru graphic back print', '{"fabric":"cotton","fit":"relaxed"}'::jsonb, 84900, true),
  ('30000000-0000-4000-8000-000000000006', '20000000-0000-4000-8000-000000000001', 'Quick-Dry Active Tee', 'quick-dry-active-tee', 'SprintFit', 'Moisture-wicking athletic performance t-shirt', '{"fabric":"polyester","fit":"athletic"}'::jsonb, 64900, true),
  ('30000000-0000-4000-8000-000000000007', '20000000-0000-4000-8000-000000000001', 'Ribbed V-Neck Tee', 'ribbed-v-neck-tee', 'RushBasics', 'Soft-touch everyday v-neck t-shirt', '{"fabric":"modal cotton","fit":"slim"}'::jsonb, 54900, true),
  ('30000000-0000-4000-8000-000000000008', '20000000-0000-4000-8000-000000000001', 'Longline Waffle Tee', 'longline-waffle-tee', 'VastraStreet', 'Textured waffle knit longline t-shirt', '{"fabric":"cotton","fit":"relaxed"}'::jsonb, 94900, true),

  -- Shirts (8)
  ('30000000-0000-4000-8000-000000000009', '20000000-0000-4000-8000-000000000002', 'Oxford Button-Down Shirt', 'oxford-button-down-shirt', 'NammaThreads', 'Crisp woven cotton oxford shirt', '{"fabric":"oxford cotton","fit":"regular"}'::jsonb, 149900, true),
  ('30000000-0000-4000-8000-000000000010', '20000000-0000-4000-8000-000000000002', 'Pure Linen Mandarin Shirt', 'pure-linen-mandarin-shirt', 'DeccanLoom', 'Airy European flax linen collarless shirt', '{"fabric":"linen","fit":"regular"}'::jsonb, 189900, true),
  ('30000000-0000-4000-8000-000000000011', '20000000-0000-4000-8000-000000000002', 'Checked Flannel Overshirt', 'checked-flannel-overshirt', 'VastraStreet', 'Brushed cotton twill overshirt', '{"fabric":"flannel","fit":"relaxed"}'::jsonb, 169900, true),
  ('30000000-0000-4000-8000-000000000012', '20000000-0000-4000-8000-000000000002', 'Poplin Formal Shirt', 'poplin-formal-shirt', 'RushFormal', 'Wrinkle-resistant cotton poplin dress shirt', '{"fabric":"poplin","fit":"slim"}'::jsonb, 139900, true),
  ('30000000-0000-4000-8000-000000000013', '20000000-0000-4000-8000-000000000002', 'Chambray Work Shirt', 'chambray-work-shirt', 'NammaThreads', 'Lightweight indigo-dyed chambray shirt', '{"fabric":"chambray","fit":"regular"}'::jsonb, 159900, true),
  ('30000000-0000-4000-8000-000000000014', '20000000-0000-4000-8000-000000000002', 'Camp Collar Resort Shirt', 'camp-collar-resort-shirt', 'DeccanLoom', 'Relaxed short-sleeve Cuban collar shirt', '{"fabric":"viscose","fit":"relaxed"}'::jsonb, 119900, true),
  ('30000000-0000-4000-8000-000000000015', '20000000-0000-4000-8000-000000000002', 'Stretch Twill Shirt', 'stretch-twill-shirt', 'RushFormal', '2% elastane comfort stretch twill shirt', '{"fabric":"cotton stretch","fit":"slim"}'::jsonb, 144900, true),
  ('30000000-0000-4000-8000-000000000016', '20000000-0000-4000-8000-000000000002', 'Denim Snap Shirt', 'denim-snap-shirt', 'VastraStreet', 'Washed 8oz denim western snap shirt', '{"fabric":"denim","fit":"regular"}'::jsonb, 179900, true),

  -- Kurtas & Ethnic (8)
  ('30000000-0000-4000-8000-000000000017', '20000000-0000-4000-8000-000000000003', 'Cotton Straight Kurta', 'cotton-straight-kurta', 'DeccanLoom', 'Handloom-inspired breathable cotton kurta', '{"fabric":"cotton","fit":"regular"}'::jsonb, 129900, true),
  ('30000000-0000-4000-8000-000000000018', '20000000-0000-4000-8000-000000000003', 'Chikankari Festive Kurta', 'chikankari-festive-kurta', 'KalaVastra', 'Embroidered cotton silk festive kurta', '{"fabric":"cotton silk","fit":"regular","popular":"true"}'::jsonb, 229900, true),
  ('30000000-0000-4000-8000-000000000019', '20000000-0000-4000-8000-000000000003', 'Linen Short Kurta', 'linen-short-kurta', 'DeccanLoom', 'Hip-length casual linen kurta', '{"fabric":"linen blend","fit":"regular"}'::jsonb, 119900, true),
  ('30000000-0000-4000-8000-000000000020', '20000000-0000-4000-8000-000000000003', 'Nehru Jacket Textured', 'nehru-jacket-textured', 'KalaVastra', 'Sleeveless woven jacquard Nehru waistcoat', '{"fabric":"jacquard","fit":"tailored"}'::jsonb, 249900, true),
  ('30000000-0000-4000-8000-000000000021', '20000000-0000-4000-8000-000000000003', 'Pathani Cotton Set', 'pathani-cotton-set', 'KalaVastra', 'Classic collared Pathani kurta with salwar', '{"fabric":"cotton","fit":"relaxed"}'::jsonb, 219900, true),
  ('30000000-0000-4000-8000-000000000022', '20000000-0000-4000-8000-000000000003', 'Printed Anarkali Kurta', 'printed-anarkali-kurta', 'KalaVastra', 'Block-printed flared festive kurta', '{"fabric":"cotton","fit":"flared"}'::jsonb, 199900, true),
  ('30000000-0000-4000-8000-000000000023', '20000000-0000-4000-8000-000000000003', 'Slub Cotton Asymmetric Kurta', 'slub-cotton-asymmetric-kurta', 'DeccanLoom', 'Modern asymmetric hem slub kurta', '{"fabric":"slub cotton","fit":"slim"}'::jsonb, 149900, true),
  ('30000000-0000-4000-8000-000000000024', '20000000-0000-4000-8000-000000000003', 'Cotton Churidar Pyjama', 'cotton-churidar-pyjama', 'DeccanLoom', 'Drawstring waist ethnic cotton pyjama', '{"fabric":"cotton","fit":"tapered"}'::jsonb, 79900, true),

  -- Denim & Trousers (8)
  ('30000000-0000-4000-8000-000000000025', '20000000-0000-4000-8000-000000000004', 'Slim Tapered Indigo Jeans', 'slim-tapered-indigo-jeans', 'VastraDenim', '12oz stretch selvedge-look denim', '{"fabric":"denim","fit":"slim"}'::jsonb, 199900, true),
  ('30000000-0000-4000-8000-000000000026', '20000000-0000-4000-8000-000000000004', 'Relaxed Straight Jeans', 'relaxed-straight-jeans', 'VastraDenim', 'Vintage wash 100% cotton straight jeans', '{"fabric":"denim","fit":"relaxed"}'::jsonb, 209900, true),
  ('30000000-0000-4000-8000-000000000027', '20000000-0000-4000-8000-000000000004', 'Stretch Cotton Chinos', 'stretch-cotton-chinos', 'RushFormal', 'Everyday smart-casual twill chinos', '{"fabric":"twill","fit":"slim"}'::jsonb, 159900, true),
  ('30000000-0000-4000-8000-000000000028', '20000000-0000-4000-8000-000000000004', 'Utility Cargo Trousers', 'utility-cargo-trousers', 'VastraStreet', '6-pocket ripstop cargo pants', '{"fabric":"ripstop","fit":"relaxed"}'::jsonb, 189900, true),
  ('30000000-0000-4000-8000-000000000029', '20000000-0000-4000-8000-000000000004', 'Pleated Linen Trousers', 'pleated-linen-trousers', 'DeccanLoom', 'Tailored summer linen drawstring trousers', '{"fabric":"linen","fit":"relaxed"}'::jsonb, 179900, true),
  ('30000000-0000-4000-8000-000000000030', '20000000-0000-4000-8000-000000000004', 'Fleece Track Joggers', 'fleece-track-joggers', 'SprintFit', 'Soft-brushed cotton fleece cuffed joggers', '{"fabric":"fleece","fit":"tapered"}'::jsonb, 119900, true),
  ('30000000-0000-4000-8000-000000000031', '20000000-0000-4000-8000-000000000004', 'Charcoal Formal Trousers', 'charcoal-formal-trousers', 'RushFormal', 'Flat-front poly-viscose office trousers', '{"fabric":"poly-viscose","fit":"tailored"}'::jsonb, 169900, true),
  ('30000000-0000-4000-8000-000000000032', '20000000-0000-4000-8000-000000000004', 'Corduroy Straight Pants', 'corduroy-straight-pants', 'NammaThreads', '8-wale cotton corduroy casual pants', '{"fabric":"corduroy","fit":"straight"}'::jsonb, 194900, true),

  -- Footwear (4) & Accessories (4)
  ('30000000-0000-4000-8000-000000000033', '20000000-0000-4000-8000-000000000005', 'Minimalist White Sneakers', 'minimalist-white-sneakers', 'WalkRush', 'Vegan leather cupsole low-top sneakers', '{"material":"synthetic leather","type":"footwear"}'::jsonb, 249900, true),
  ('30000000-0000-4000-8000-000000000034', '20000000-0000-4000-8000-000000000005', 'Canvas Slip-On Loafers', 'canvas-slip-on-loafers', 'WalkRush', 'Cushioned EVA sole canvas slip-ons', '{"material":"canvas","type":"footwear"}'::jsonb, 149900, true),
  ('30000000-0000-4000-8000-000000000035', '20000000-0000-4000-8000-000000000005', 'Knit Running Shoes', 'knit-running-shoes', 'SprintFit', 'Breathable engineered mesh running shoes', '{"material":"mesh","type":"footwear"}'::jsonb, 279900, true),
  ('30000000-0000-4000-8000-000000000036', '20000000-0000-4000-8000-000000000005', 'Kolhapuri Leather Sandals', 'kolhapuri-leather-sandals', 'DeccanLoom', 'Handcrafted tan ethnic flat sandals', '{"material":"leather","type":"footwear"}'::jsonb, 159900, true),
  ('30000000-0000-4000-8000-000000000037', '20000000-0000-4000-8000-000000000005', 'Reversible Leather Belt', 'reversible-leather-belt', 'RushFormal', 'Black/brown reversible formal belt', '{"material":"leather","type":"accessory"}'::jsonb, 89900, true),
  ('30000000-0000-4000-8000-000000000038', '20000000-0000-4000-8000-000000000005', 'Cotton Twill Baseball Cap', 'cotton-twill-baseball-cap', 'VastraStreet', 'Adjustable 6-panel washed twill cap', '{"material":"cotton","type":"accessory"}'::jsonb, 49900, true),
  ('30000000-0000-4000-8000-000000000039', '20000000-0000-4000-8000-000000000005', 'Ankle Cotton Socks Pack', 'ankle-cotton-socks-pack', 'RushBasics', 'Pack of 3 combed cotton cushioned socks', '{"material":"cotton","type":"accessory"}'::jsonb, 39900, true),
  ('30000000-0000-4000-8000-000000000040', '20000000-0000-4000-8000-000000000005', 'Canvas Everyday Tote Bag', 'canvas-everyday-tote-bag', 'NammaThreads', 'Heavyweight 14oz cotton canvas tote', '{"material":"canvas","type":"accessory"}'::jsonb, 69900, true),

  -- Gifts (5)
  ('30000000-0000-4000-8000-000000000041', '20000000-0000-4000-8000-000000000006', 'Premium Gift Hamper', 'premium-gift-hamper', 'QuickCart Curated', 'Artisanal treats, gourmet nuts, and keepsake basket', '{"type":"gift","popular":"true"}'::jsonb, 189900, true),
  ('30000000-0000-4000-8000-000000000042', '20000000-0000-4000-8000-000000000006', 'Plush Teddy Bear', 'plush-teddy-bear', 'CuddleCraft', 'Ultra-soft 30cm plush teddy bear with ribbon bow', '{"type":"gift"}'::jsonb, 64900, true),
  ('30000000-0000-4000-8000-000000000043', '20000000-0000-4000-8000-000000000006', 'Ceramic Mug Gift Set', 'ceramic-mug-gift-set', 'ClayStudio', 'Hand-glazed stoneware mug duo in gift box', '{"type":"gift"}'::jsonb, 89900, true),
  ('30000000-0000-4000-8000-000000000044', '20000000-0000-4000-8000-000000000006', 'Scented Candle Duo', 'scented-candle-duo', 'AromaHouse', 'Soy wax sandalwood and jasmine candle gift set', '{"type":"gift"}'::jsonb, 74900, true),
  ('30000000-0000-4000-8000-000000000045', '20000000-0000-4000-8000-000000000006', 'Desk Photo Frame', 'desk-photo-frame', 'TimberCraft', 'Solid beechwood 4x6 portrait and landscape frame', '{"type":"gift"}'::jsonb, 59900, true),

  -- Festival (5)
  ('30000000-0000-4000-8000-000000000046', '20000000-0000-4000-8000-000000000007', 'Brass Lotus Diya Set', 'brass-lotus-diya-set', 'KalaVastra', 'Handcrafted solid brass lotus diyas for festive rituals', '{"type":"festival","popular":"true"}'::jsonb, 89900, true),
  ('30000000-0000-4000-8000-000000000047', '20000000-0000-4000-8000-000000000007', 'LED Decorative Lights', 'led-decorative-lights', 'LuminaFest', 'Warm white copper-wire fairy string lights', '{"type":"festival"}'::jsonb, 49900, true),
  ('30000000-0000-4000-8000-000000000048', '20000000-0000-4000-8000-000000000007', 'Festive Toran', 'festive-toran', 'KalaVastra', 'Traditional marigold and mango leaf doorway toran', '{"type":"festival"}'::jsonb, 44900, true),
  ('30000000-0000-4000-8000-000000000049', '20000000-0000-4000-8000-000000000007', 'Rangoli Stencil Kit', 'rangoli-stencil-kit', 'UtsavCraft', 'Reusable wooden stencils with vibrant organic colours', '{"type":"festival"}'::jsonb, 39900, true),
  ('30000000-0000-4000-8000-000000000050', '20000000-0000-4000-8000-000000000007', 'Puja Thali Set', 'puja-thali-set', 'KalaVastra', '10-inch engraved brass puja thali with kalash and spoon', '{"type":"festival","popular":"true"}'::jsonb, 149900, true)
ON CONFLICT (id) DO NOTHING;

-- ---------------------------------------------------------------------------
-- 5. Realistic Variants per Category + Varied MRP
--    - Apparel (categories 1-4): S, M, L, XL (128 variants)
--    - Footwear (attributes->>'type' = 'footwear'): UK 7, UK 8, UK 9, UK 10 (16 variants)
--    - Accessories (attributes->>'type' = 'accessory'): One Size (4 variants)
-- ---------------------------------------------------------------------------
INSERT INTO public.product_variants (product_id, sku, title, size, color, price_paise, mrp_paise, is_active)
SELECT
  p.id,
  'SKU-' || upper(replace(p.slug, '-', '')) || '-' || v.sz_code,
  v.color || ' / ' || v.sz_label,
  v.sz_label,
  v.color,
  p.base_price_paise + v.price_delta,
  p.base_price_paise + v.price_delta + (15000 + (abs(hashtext(p.slug || v.sz_code)) % 4) * 5000),
  true
FROM public.products p
CROSS JOIN (
  VALUES
    ('S',  'S',  'Midnight Black', 0),
    ('M',  'M',  'Midnight Black', 0),
    ('L',  'L',  'Ivory White',    0),
    ('XL', 'XL', 'Charcoal Grey',  5000)
) AS v(sz_code, sz_label, color, price_delta)
WHERE p.category_id IN (
  '20000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000002',
  '20000000-0000-4000-8000-000000000003',
  '20000000-0000-4000-8000-000000000004'
)
ON CONFLICT (sku) DO NOTHING;

INSERT INTO public.product_variants (product_id, sku, title, size, color, price_paise, mrp_paise, is_active)
SELECT
  p.id,
  'SKU-' || upper(replace(p.slug, '-', '')) || '-' || v.sz_code,
  v.color || ' / ' || v.sz_label,
  v.sz_label,
  v.color,
  p.base_price_paise,
  p.base_price_paise + (25000 + (abs(hashtext(p.slug || v.sz_code)) % 3) * 5000),
  true
FROM public.products p
CROSS JOIN (
  VALUES
    ('UK7',  'UK 7',  'Classic Tan'),
    ('UK8',  'UK 8',  'Classic Tan'),
    ('UK9',  'UK 9',  'Ivory'),
    ('UK10', 'UK 10', 'Ivory')
) AS v(sz_code, sz_label, color)
WHERE p.attributes ->> 'type' = 'footwear'
ON CONFLICT (sku) DO NOTHING;

INSERT INTO public.product_variants (product_id, sku, title, size, color, price_paise, mrp_paise, is_active)
SELECT
  p.id,
  'SKU-' || upper(replace(p.slug, '-', '')) || '-OS',
  'Classic / One Size',
  'One Size',
  'Black',
  p.base_price_paise,
  p.base_price_paise + 10000,
  true
FROM public.products p
WHERE p.attributes ->> 'type' = 'accessory'
ON CONFLICT (sku) DO NOTHING;

-- Gifts & Festival variants (2-3 variants each)
INSERT INTO public.product_variants (product_id, sku, title, size, color, price_paise, mrp_paise, is_active)
SELECT
  p.id,
  'SKU-' || upper(replace(p.slug, '-', '')) || '-' || v.sz_code,
  v.color || ' / ' || v.sz_label,
  v.sz_label,
  v.color,
  p.base_price_paise + v.price_delta,
  p.base_price_paise + v.price_delta + 30000,
  true
FROM public.products p
CROSS JOIN (
  VALUES
    ('STD',  'Standard',  'Burgundy Ribbon', 0),
    ('DLX',  'Deluxe',    'Gold Ribbon',     40000),
    ('GIFT', 'Gift Box',  'Ivory & Gold',    60000)
) AS v(sz_code, sz_label, color, price_delta)
WHERE p.category_id = '20000000-0000-4000-8000-000000000006'
ON CONFLICT (sku) DO NOTHING;

INSERT INTO public.product_variants (product_id, sku, title, size, color, price_paise, mrp_paise, is_active)
SELECT
  p.id,
  'SKU-' || upper(replace(p.slug, '-', '')) || '-' || v.sz_code,
  v.color || ' / ' || v.sz_label,
  v.sz_label,
  v.color,
  p.base_price_paise + v.price_delta,
  p.base_price_paise + v.price_delta + 25000,
  true
FROM public.products p
CROSS JOIN (
  VALUES
    ('S4',  'Set of 4',  'Antique Brass', 0),
    ('S8',  'Set of 8',  'Rose Gold',     35000),
    ('BOX', 'Gift Box',  'Matte Copper',  50000)
) AS v(sz_code, sz_label, color, price_delta)
WHERE p.category_id = '20000000-0000-4000-8000-000000000007'
ON CONFLICT (sku) DO NOTHING;

-- ---------------------------------------------------------------------------
-- 6. Primary Product Images (Supabase Storage product-images bucket paths)
-- ---------------------------------------------------------------------------
WITH cfg AS (
  SELECT coalesce(
    NULLIF(current_setting('app.seed_image_base_url', true), ''),
    ''
  ) AS base_url
)
INSERT INTO public.product_images (id, product_id, image_url, alt_text, sort_order, is_primary)
SELECT
  ('40000000-0000-4000-8000-' || lpad(row_number() OVER (ORDER BY p.id)::text, 12, '0'))::uuid,
  p.id,
  CASE
    WHEN cfg.base_url <> '' THEN cfg.base_url || c.slug || '/' || p.slug || '/cover.webp'
    ELSE c.slug || '/' || p.slug || '/cover.webp'
  END,
  p.name,
  0,
  true
FROM public.products p
INNER JOIN public.categories c ON c.id = p.category_id
CROSS JOIN cfg
WHERE NOT EXISTS (
  SELECT 1 FROM public.product_images pi WHERE pi.product_id = p.id
);

-- ---------------------------------------------------------------------------
-- 7. Varied Store Inventory across 5 Bengaluru stores (some zero/unavailable)
-- ---------------------------------------------------------------------------
INSERT INTO public.inventory (store_id, product_id, variant_id, stock_quantity, reserved_quantity, store_price_paise, is_available)
SELECT
  s.id,
  pv.product_id,
  pv.id,
  CASE
    WHEN abs(hashtext(s.id::text || pv.sku)) % 7 = 0 THEN 0
    ELSE 4 + (abs(hashtext(s.id::text || pv.sku)) % 22)
  END AS stock_quantity,
  0,
  NULL,
  (abs(hashtext(s.id::text || pv.sku)) % 7 <> 0) AS is_available
FROM public.stores s
CROSS JOIN public.product_variants pv
ON CONFLICT (store_id, product_id, variant_id) DO NOTHING;

-- ---------------------------------------------------------------------------
-- 8. 3 Sample image_embeddings rows (deterministic 512-dim test fixtures)
-- ---------------------------------------------------------------------------
INSERT INTO public.image_embeddings (product_id, product_image_id, embedding, model_name, model_version)
SELECT
  pi.product_id,
  pi.id,
  (
    SELECT array_agg(
      CASE WHEN i = 1 THEN 1.0::real ELSE 0.0::real END
      ORDER BY i
    )::extensions.vector(512)
    FROM generate_series(1, 512) AS i
  ),
  'test-fixture',
  'v1'
FROM public.product_images pi
WHERE pi.product_id = '30000000-0000-4000-8000-000000000001'
ON CONFLICT (product_image_id, model_name, model_version) DO NOTHING;

INSERT INTO public.image_embeddings (product_id, product_image_id, embedding, model_name, model_version)
SELECT
  pi.product_id,
  pi.id,
  (
    SELECT array_agg(
      CASE WHEN i = 2 THEN 1.0::real ELSE 0.0::real END
      ORDER BY i
    )::extensions.vector(512)
    FROM generate_series(1, 512) AS i
  ),
  'test-fixture',
  'v1'
FROM public.product_images pi
WHERE pi.product_id = '30000000-0000-4000-8000-000000000002'
ON CONFLICT (product_image_id, model_name, model_version) DO NOTHING;

INSERT INTO public.image_embeddings (product_id, product_image_id, embedding, model_name, model_version)
SELECT
  pi.product_id,
  pi.id,
  (
    SELECT array_agg(
      CASE
        WHEN i IN (1, 2) THEN 0.70710677::real
        ELSE 0.0::real
      END
      ORDER BY i
    )::extensions.vector(512)
    FROM generate_series(1, 512) AS i
  ),
  'test-fixture',
  'v1'
FROM public.product_images pi
WHERE pi.product_id = '30000000-0000-4000-8000-000000000009'
ON CONFLICT (product_image_id, model_name, model_version) DO NOTHING;

-- ---------------------------------------------------------------------------
-- 9. 3 Coupons (validated via public.validate_coupon; per-user & first-order
--    limits are enforced at order creation in Phase 5)
-- ---------------------------------------------------------------------------
INSERT INTO public.coupons (
  code, description, discount_type, discount_value,
  max_discount_paise, min_order_paise, usage_limit, used_count,
  valid_from, valid_until, is_active
)
VALUES
  (
    'WELCOME100',
    'Flat Rs. 100 off on orders above Rs. 499 (first-order check enforced at checkout)',
    'flat_paise',
    10000,
    NULL,
    49900,
    1000,
    0,
    now() - interval '1 day',
    now() + interval '180 days',
    true
  ),
  (
    'RUSH10',
    '10% off up to Rs. 200 on orders above Rs. 999',
    'percentage',
    10,
    20000,
    99900,
    5000,
    0,
    now() - interval '1 day',
    now() + interval '180 days',
    true
  ),
  (
    'BENGALURU50',
    'Flat Rs. 50 off on Bengaluru express orders above Rs. 299',
    'flat_paise',
    5000,
    NULL,
    29900,
    2000,
    0,
    now() - interval '1 day',
    now() + interval '180 days',
    true
  )
ON CONFLICT (code) DO NOTHING;

COMMIT;
