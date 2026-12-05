-- QuickCart Phase 1: Corrective Database Security Migration
-- Enforces least-privilege table grants, column-level grants, default ACL
-- hardening for `postgres` in `public`, customer_requests policy tightening,
-- and SECURITY DEFINER conversion of `match_product_embeddings`.
--
-- Note on `supabase_admin` default privileges:
--   `ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public ...`
--   fails with `ERROR: permission denied to change default privileges` when
--   executed as `postgres` (standard Supabase migration role without superuser).
--   Per least-privilege policy, it is omitted here and documented in
--   `docs/RLS_SECURITY_REVIEW.md`.

-- ---------------------------------------------------------------------------
-- 1. Preserve USAGE on public schema for client roles
-- ---------------------------------------------------------------------------
GRANT USAGE ON SCHEMA public TO anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. Revoke overly broad table privileges from PUBLIC, anon, authenticated
--    (service_role, postgres, and supabase_admin remain untouched)
-- ---------------------------------------------------------------------------
REVOKE ALL ON TABLE
  public.profiles,
  public.addresses,
  public.stores,
  public.categories,
  public.products,
  public.product_images,
  public.product_variants,
  public.inventory,
  public.carts,
  public.cart_items,
  public.coupons,
  public.customer_requests,
  public.image_embeddings,
  public.orders,
  public.order_items,
  public.payments,
  public.order_status_history
FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Grant minimum required table and column-level privileges
-- ---------------------------------------------------------------------------

-- Publicly readable catalogue tables
GRANT SELECT ON TABLE public.categories TO anon, authenticated;
GRANT SELECT ON TABLE public.products TO anon, authenticated;
GRANT SELECT ON TABLE public.product_images TO anon, authenticated;
GRANT SELECT ON TABLE public.product_variants TO anon, authenticated;

-- Stores: public read; seller-owner insert/update (enforced by RLS)
GRANT SELECT ON TABLE public.stores TO anon, authenticated;
GRANT INSERT, UPDATE ON TABLE public.stores TO authenticated;

-- Inventory: public read; store-owner update (enforced by RLS)
GRANT SELECT ON TABLE public.inventory TO anon, authenticated;
GRANT UPDATE ON TABLE public.inventory TO authenticated;

-- Profiles: authenticated read; column-level update only on (full_name, avatar_url)
GRANT SELECT ON TABLE public.profiles TO authenticated;
GRANT UPDATE (full_name, avatar_url) ON TABLE public.profiles TO authenticated;

-- Customer-owned mutable tables (enforced by RLS)
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.addresses TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.carts TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.cart_items TO authenticated;

-- Customer requests: authenticated read + column-level insert only on (user_id, storage_path, filters)
GRANT SELECT ON TABLE public.customer_requests TO authenticated;
GRANT INSERT (user_id, storage_path, filters) ON TABLE public.customer_requests TO authenticated;

-- Backend-managed order & payment tables: authenticated SELECT only
GRANT SELECT ON TABLE public.orders TO authenticated;
GRANT SELECT ON TABLE public.order_items TO authenticated;
GRANT SELECT ON TABLE public.payments TO authenticated;
GRANT SELECT ON TABLE public.order_status_history TO authenticated;

-- Coupons and image_embeddings: NO table privileges for anon or authenticated

-- ---------------------------------------------------------------------------
-- 4. Tighten customer_requests RLS policies (remove client UPDATE / DELETE)
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS customer_requests_update_own ON public.customer_requests;
DROP POLICY IF EXISTS customer_requests_delete_own ON public.customer_requests;

-- ---------------------------------------------------------------------------
-- 5. Close direct table access to image_embeddings and convert
--    match_product_embeddings to SECURITY DEFINER
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS image_embeddings_select_active_product ON public.image_embeddings;

CREATE OR REPLACE FUNCTION public.match_product_embeddings(
  p_query_embedding extensions.vector(512),
  p_match_count integer DEFAULT 20,
  p_min_similarity double precision DEFAULT 0.25
)
RETURNS TABLE (
  product_id uuid,
  product_image_id uuid,
  similarity double precision
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT
    ie.product_id,
    ie.product_image_id,
    (1.0 - (ie.embedding OPERATOR(extensions.<=>) p_query_embedding)) AS similarity
  FROM public.image_embeddings AS ie
  INNER JOIN public.products AS p ON p.id = ie.product_id
  WHERE p.is_active = true
    AND (1.0 - (ie.embedding OPERATOR(extensions.<=>) p_query_embedding)) >= p_min_similarity
  ORDER BY ie.embedding OPERATOR(extensions.<=>) p_query_embedding ASC
  LIMIT LEAST(GREATEST(p_match_count, 1), 100);
$$;

REVOKE ALL ON FUNCTION public.match_product_embeddings(extensions.vector, integer, double precision)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.match_product_embeddings(extensions.vector, integer, double precision)
  TO authenticated, service_role;

-- Explicitly reaffirm RPC execution privileges
REVOKE ALL ON FUNCTION public.get_serviceable_stores(double precision, double precision)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_serviceable_stores(double precision, double precision)
  TO anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.validate_coupon(text, bigint)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.validate_coupon(text, bigint)
  TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 6. Revoke default privileges for future objects created by `postgres` in `public`
--    (Every new table/sequence/function migration must now grant explicitly.)
-- ---------------------------------------------------------------------------
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE ALL ON TABLES FROM anon, authenticated;

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE ALL ON SEQUENCES FROM anon, authenticated;

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE ALL ON FUNCTIONS FROM PUBLIC, anon, authenticated;
