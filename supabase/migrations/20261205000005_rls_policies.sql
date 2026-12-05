-- QuickCart Phase 1: Row Level Security Policies & Private Storage Bucket
-- Uses `(select auth.uid())` for initPlan caching and avoids broad USING (true) on private tables.

-- ---------------------------------------------------------------------------
-- Enable RLS on all 17 application tables
-- ---------------------------------------------------------------------------
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.addresses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.stores ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_variants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_images ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inventory ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.coupons ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.carts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cart_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.image_embeddings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_status_history ENABLE ROW LEVEL SECURITY;

-- ---------------------------------------------------------------------------
-- 1. profiles (owner-only read & update; role escalation blocked by trigger)
-- ---------------------------------------------------------------------------
CREATE POLICY profiles_select_own
  ON public.profiles FOR SELECT
  TO authenticated
  USING ((select auth.uid()) = id);

CREATE POLICY profiles_update_own
  ON public.profiles FOR UPDATE
  TO authenticated
  USING ((select auth.uid()) = id)
  WITH CHECK ((select auth.uid()) = id);

-- ---------------------------------------------------------------------------
-- 2. addresses (owner-only full CRUD)
-- ---------------------------------------------------------------------------
CREATE POLICY addresses_select_own
  ON public.addresses FOR SELECT
  TO authenticated
  USING ((select auth.uid()) = user_id);

CREATE POLICY addresses_insert_own
  ON public.addresses FOR INSERT
  TO authenticated
  WITH CHECK ((select auth.uid()) = user_id);

CREATE POLICY addresses_update_own
  ON public.addresses FOR UPDATE
  TO authenticated
  USING ((select auth.uid()) = user_id)
  WITH CHECK ((select auth.uid()) = user_id);

CREATE POLICY addresses_delete_own
  ON public.addresses FOR DELETE
  TO authenticated
  USING ((select auth.uid()) = user_id);

-- ---------------------------------------------------------------------------
-- 3. stores (public read for active stores; owner-scoped writes for sellers/admins)
-- ---------------------------------------------------------------------------
CREATE POLICY stores_select_active_or_owner
  ON public.stores FOR SELECT
  TO anon, authenticated
  USING (is_active = true OR (select auth.uid()) = owner_id);

CREATE POLICY stores_insert_seller_owner
  ON public.stores FOR INSERT
  TO authenticated
  WITH CHECK (
    (select auth.uid()) = owner_id
    AND EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = (select auth.uid()) AND p.role IN ('seller', 'admin')
    )
  );

CREATE POLICY stores_update_owner
  ON public.stores FOR UPDATE
  TO authenticated
  USING ((select auth.uid()) = owner_id)
  WITH CHECK (
    (select auth.uid()) = owner_id
    AND EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = (select auth.uid()) AND p.role IN ('seller', 'admin')
    )
  );

-- ---------------------------------------------------------------------------
-- 4-7. Catalogue tables (public read for active records; writes via service_role)
-- ---------------------------------------------------------------------------
CREATE POLICY categories_select_active
  ON public.categories FOR SELECT
  TO anon, authenticated
  USING (is_active = true);

CREATE POLICY products_select_active
  ON public.products FOR SELECT
  TO anon, authenticated
  USING (is_active = true);

CREATE POLICY product_variants_select_active
  ON public.product_variants FOR SELECT
  TO anon, authenticated
  USING (
    is_active = true
    AND EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.id = product_id AND p.is_active = true
    )
  );

CREATE POLICY product_images_select_active
  ON public.product_images FOR SELECT
  TO anon, authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.id = product_id AND p.is_active = true
    )
  );

-- ---------------------------------------------------------------------------
-- 8. inventory (public read for available stock at active stores; seller-scoped update)
-- ---------------------------------------------------------------------------
CREATE POLICY inventory_select_available
  ON public.inventory FOR SELECT
  TO anon, authenticated
  USING (
    is_available = true
    AND EXISTS (
      SELECT 1 FROM public.stores s
      WHERE s.id = store_id AND s.is_active = true
    )
  );

CREATE POLICY inventory_select_store_owner
  ON public.inventory FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.stores s
      WHERE s.id = store_id AND s.owner_id = (select auth.uid())
    )
  );

CREATE POLICY inventory_update_store_owner
  ON public.inventory FOR UPDATE
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.stores s
      WHERE s.id = store_id AND s.owner_id = (select auth.uid())
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.stores s
      WHERE s.id = store_id AND s.owner_id = (select auth.uid())
    )
  );

-- ---------------------------------------------------------------------------
-- 9. coupons (no direct client SELECT/write; validated via public.validate_coupon)
-- ---------------------------------------------------------------------------
-- Intentionally no anon/authenticated policies on public.coupons.

-- ---------------------------------------------------------------------------
-- 10-11. carts & cart_items (owner-only CRUD)
-- ---------------------------------------------------------------------------
CREATE POLICY carts_select_own
  ON public.carts FOR SELECT
  TO authenticated
  USING ((select auth.uid()) = user_id);

CREATE POLICY carts_insert_own
  ON public.carts FOR INSERT
  TO authenticated
  WITH CHECK ((select auth.uid()) = user_id);

CREATE POLICY carts_update_own
  ON public.carts FOR UPDATE
  TO authenticated
  USING ((select auth.uid()) = user_id)
  WITH CHECK ((select auth.uid()) = user_id);

CREATE POLICY carts_delete_own
  ON public.carts FOR DELETE
  TO authenticated
  USING ((select auth.uid()) = user_id);

CREATE POLICY cart_items_select_own
  ON public.cart_items FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.carts c
      WHERE c.id = cart_id AND c.user_id = (select auth.uid())
    )
  );

CREATE POLICY cart_items_insert_own
  ON public.cart_items FOR INSERT
  TO authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.carts c
      WHERE c.id = cart_id AND c.user_id = (select auth.uid())
    )
  );

CREATE POLICY cart_items_update_own
  ON public.cart_items FOR UPDATE
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.carts c
      WHERE c.id = cart_id AND c.user_id = (select auth.uid())
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.carts c
      WHERE c.id = cart_id AND c.user_id = (select auth.uid())
    )
  );

CREATE POLICY cart_items_delete_own
  ON public.cart_items FOR DELETE
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.carts c
      WHERE c.id = cart_id AND c.user_id = (select auth.uid())
    )
  );

-- ---------------------------------------------------------------------------
-- 12. customer_requests (owner-only CRUD)
-- ---------------------------------------------------------------------------
CREATE POLICY customer_requests_select_own
  ON public.customer_requests FOR SELECT
  TO authenticated
  USING ((select auth.uid()) = user_id);

CREATE POLICY customer_requests_insert_own
  ON public.customer_requests FOR INSERT
  TO authenticated
  WITH CHECK ((select auth.uid()) = user_id);

CREATE POLICY customer_requests_update_own
  ON public.customer_requests FOR UPDATE
  TO authenticated
  USING ((select auth.uid()) = user_id)
  WITH CHECK ((select auth.uid()) = user_id);

CREATE POLICY customer_requests_delete_own
  ON public.customer_requests FOR DELETE
  TO authenticated
  USING ((select auth.uid()) = user_id);

-- ---------------------------------------------------------------------------
-- 13. image_embeddings (read-only for active products; writes via service_role)
-- ---------------------------------------------------------------------------
CREATE POLICY image_embeddings_select_active_product
  ON public.image_embeddings FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.id = product_id AND p.is_active = true
    )
  );

-- ---------------------------------------------------------------------------
-- 14-17. orders, order_items, payments, order_status_history
--        Customers get SELECT only; all writes go through server-side functions / service_role.
--        Store owners can SELECT orders/items/history for their own stores.
-- ---------------------------------------------------------------------------
CREATE POLICY orders_select_customer_or_store_owner
  ON public.orders FOR SELECT
  TO authenticated
  USING (
    (select auth.uid()) = user_id
    OR EXISTS (
      SELECT 1 FROM public.stores s
      WHERE s.id = store_id AND s.owner_id = (select auth.uid())
    )
  );

CREATE POLICY order_items_select_customer_or_store_owner
  ON public.order_items FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.orders o
      WHERE o.id = order_id
        AND (
          o.user_id = (select auth.uid())
          OR EXISTS (
            SELECT 1 FROM public.stores s
            WHERE s.id = o.store_id AND s.owner_id = (select auth.uid())
          )
        )
    )
  );

CREATE POLICY payments_select_own
  ON public.payments FOR SELECT
  TO authenticated
  USING ((select auth.uid()) = user_id);

CREATE POLICY order_status_history_select_customer_or_store_owner
  ON public.order_status_history FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.orders o
      WHERE o.id = order_id
        AND (
          o.user_id = (select auth.uid())
          OR EXISTS (
            SELECT 1 FROM public.stores s
            WHERE s.id = o.store_id AND s.owner_id = (select auth.uid())
          )
        )
    )
  );

-- ---------------------------------------------------------------------------
-- Private Storage Bucket for Customer Reference Images (Visual Search)
-- Path convention: <auth.uid()>/<request_id>.<ext>
-- ---------------------------------------------------------------------------
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'visual-search-queries',
  'visual-search-queries',
  false,
  5242880,
  ARRAY['image/jpeg', 'image/png', 'image/webp']
)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY visual_search_objects_select_own
  ON storage.objects FOR SELECT
  TO authenticated
  USING (
    bucket_id = 'visual-search-queries'
    AND (storage.foldername(name))[1] = (select auth.uid())::text
  );

CREATE POLICY visual_search_objects_insert_own
  ON storage.objects FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'visual-search-queries'
    AND (storage.foldername(name))[1] = (select auth.uid())::text
  );

CREATE POLICY visual_search_objects_update_own
  ON storage.objects FOR UPDATE
  TO authenticated
  USING (
    bucket_id = 'visual-search-queries'
    AND (storage.foldername(name))[1] = (select auth.uid())::text
  )
  WITH CHECK (
    bucket_id = 'visual-search-queries'
    AND (storage.foldername(name))[1] = (select auth.uid())::text
  );

CREATE POLICY visual_search_objects_delete_own
  ON storage.objects FOR DELETE
  TO authenticated
  USING (
    bucket_id = 'visual-search-queries'
    AND (storage.foldername(name))[1] = (select auth.uid())::text
  );
