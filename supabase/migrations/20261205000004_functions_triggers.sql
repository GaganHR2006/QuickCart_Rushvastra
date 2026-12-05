-- QuickCart Phase 1: Functions and Triggers
-- Every function explicitly sets `SET search_path = ''`, uses fully qualified
-- object names (`public.*`, `auth.*`, `extensions.*`, `pg_catalog.*`),
-- revokes EXECUTE from PUBLIC/anon/authenticated, and grants only what is needed.

-- ---------------------------------------------------------------------------
-- 1. Generic updated_at trigger function (SECURITY INVOKER)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
BEGIN
  NEW.updated_at := pg_catalog.now();
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.set_updated_at() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_profiles_updated_at
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_addresses_updated_at
  BEFORE UPDATE ON public.addresses
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_stores_updated_at
  BEFORE UPDATE ON public.stores
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_categories_updated_at
  BEFORE UPDATE ON public.categories
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_products_updated_at
  BEFORE UPDATE ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_product_variants_updated_at
  BEFORE UPDATE ON public.product_variants
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_inventory_updated_at
  BEFORE UPDATE ON public.inventory
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_coupons_updated_at
  BEFORE UPDATE ON public.coupons
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_carts_updated_at
  BEFORE UPDATE ON public.carts
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_cart_items_updated_at
  BEFORE UPDATE ON public.cart_items
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_customer_requests_updated_at
  BEFORE UPDATE ON public.customer_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_image_embeddings_updated_at
  BEFORE UPDATE ON public.image_embeddings
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_orders_updated_at
  BEFORE UPDATE ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_payments_updated_at
  BEFORE UPDATE ON public.payments
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- ---------------------------------------------------------------------------
-- 2. Auto-create profile on auth.users insert (SECURITY DEFINER)
--    Always forces role = 'customer' regardless of client-supplied metadata.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.profiles (
    id,
    role,
    full_name,
    phone,
    email,
    avatar_url
  )
  VALUES (
    NEW.id,
    'customer',
    NULLIF(pg_catalog.btrim(NEW.raw_user_meta_data ->> 'full_name'), ''),
    NULLIF(pg_catalog.btrim(NEW.phone), ''),
    NULLIF(pg_catalog.btrim(NEW.email), ''),
    NULLIF(pg_catalog.btrim(NEW.raw_user_meta_data ->> 'avatar_url'), '')
  )
  ON CONFLICT (id) DO NOTHING;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- ---------------------------------------------------------------------------
-- 3. Prevent client-side privilege escalation on profiles.role (SECURITY INVOKER)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.prevent_profile_role_escalation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
BEGIN
  IF NEW.role IS DISTINCT FROM OLD.role THEN
    IF current_user NOT IN ('postgres', 'supabase_admin', 'service_role') THEN
      RAISE EXCEPTION 'Unauthorized: profiles.role cannot be modified by client roles'
        USING ERRCODE = '42501';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.prevent_profile_role_escalation() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_profiles_prevent_role_escalation
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.prevent_profile_role_escalation();

-- ---------------------------------------------------------------------------
-- 4. Find active stores within delivery radius of a lat/lng (SECURITY INVOKER)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_serviceable_stores(
  p_lat double precision,
  p_lng double precision
)
RETURNS TABLE (
  store_id uuid,
  name text,
  slug text,
  city text,
  delivery_radius_meters integer,
  distance_meters double precision
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  WITH customer_point AS (
    SELECT extensions.ST_SetSRID(extensions.ST_MakePoint(p_lng, p_lat), 4326)::extensions.geography AS geog
  )
  SELECT
    s.id AS store_id,
    s.name,
    s.slug,
    s.city,
    s.delivery_radius_meters,
    extensions.ST_Distance(s.location, cp.geog) AS distance_meters
  FROM public.stores AS s
  CROSS JOIN customer_point AS cp
  WHERE s.is_active = true
    AND p_lat BETWEEN -90 AND 90
    AND p_lng BETWEEN -180 AND 180
    AND extensions.ST_DWithin(s.location, cp.geog, s.delivery_radius_meters)
  ORDER BY distance_meters ASC;
$$;

REVOKE ALL ON FUNCTION public.get_serviceable_stores(double precision, double precision) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_serviceable_stores(double precision, double precision) TO anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 5. Validate a single coupon code without exposing coupons table (SECURITY DEFINER)
--    Note: First-order and per-user coupon limits are enforced at order creation (Phase 5).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.validate_coupon(
  p_code text,
  p_subtotal_paise bigint
)
RETURNS TABLE (
  coupon_id uuid,
  code text,
  discount_type text,
  discount_value integer,
  discount_paise bigint,
  is_valid boolean,
  message text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_coupon public.coupons%ROWTYPE;
  v_norm_code text;
  v_discount bigint := 0;
  v_now timestamptz := pg_catalog.now();
BEGIN
  IF p_subtotal_paise IS NULL OR p_subtotal_paise < 0 THEN
    RETURN QUERY SELECT NULL::uuid, NULL::text, NULL::text, NULL::integer, 0::bigint, false, 'Invalid subtotal amount';
    RETURN;
  END IF;

  v_norm_code := pg_catalog.upper(pg_catalog.btrim(coalesce(p_code, '')));
  IF v_norm_code = '' THEN
    RETURN QUERY SELECT NULL::uuid, NULL::text, NULL::text, NULL::integer, 0::bigint, false, 'Coupon code is required';
    RETURN;
  END IF;

  SELECT *
  INTO v_coupon
  FROM public.coupons AS c
  WHERE pg_catalog.upper(c.code) = v_norm_code
  LIMIT 1;

  IF NOT FOUND OR NOT v_coupon.is_active THEN
    RETURN QUERY SELECT NULL::uuid, v_norm_code, NULL::text, NULL::integer, 0::bigint, false, 'Coupon is invalid or inactive';
    RETURN;
  END IF;

  IF v_now < v_coupon.valid_from OR v_now > v_coupon.valid_until THEN
    RETURN QUERY SELECT v_coupon.id, v_coupon.code, v_coupon.discount_type, v_coupon.discount_value, 0::bigint, false, 'Coupon is expired or not yet active';
    RETURN;
  END IF;

  IF v_coupon.usage_limit IS NOT NULL AND v_coupon.used_count >= v_coupon.usage_limit THEN
    RETURN QUERY SELECT v_coupon.id, v_coupon.code, v_coupon.discount_type, v_coupon.discount_value, 0::bigint, false, 'Coupon usage limit reached';
    RETURN;
  END IF;

  IF p_subtotal_paise < v_coupon.min_order_paise THEN
    RETURN QUERY SELECT v_coupon.id, v_coupon.code, v_coupon.discount_type, v_coupon.discount_value, 0::bigint, false, 'Order subtotal does not meet coupon minimum';
    RETURN;
  END IF;

  IF v_coupon.discount_type = 'percentage' THEN
    v_discount := (p_subtotal_paise * v_coupon.discount_value) / 100;
    IF v_coupon.max_discount_paise IS NOT NULL AND v_discount > v_coupon.max_discount_paise THEN
      v_discount := v_coupon.max_discount_paise;
    END IF;
  ELSE
    v_discount := v_coupon.discount_value;
  END IF;

  IF v_discount > p_subtotal_paise THEN
    v_discount := p_subtotal_paise;
  END IF;

  RETURN QUERY SELECT v_coupon.id, v_coupon.code, v_coupon.discount_type, v_coupon.discount_value, v_discount, true, 'Coupon applied';
END;
$$;

REVOKE ALL ON FUNCTION public.validate_coupon(text, bigint) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.validate_coupon(text, bigint) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 6. Vector similarity search for transient 512-dim query embeddings (SECURITY INVOKER)
-- ---------------------------------------------------------------------------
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
SECURITY INVOKER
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

REVOKE ALL ON FUNCTION public.match_product_embeddings(extensions.vector, integer, double precision) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.match_product_embeddings(extensions.vector, integer, double precision) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 7. Order status transition guard (SECURITY INVOKER)
--    Allowed transitions:
--      INSERT: 'pending' only
--      pending          -> confirmed, cancelled
--      confirmed        -> store_accepted, cancelled, refund_pending
--      store_accepted   -> preparing, cancelled, refund_pending
--      preparing        -> packed, cancelled, refund_pending
--      packed           -> rider_assigned, cancelled, refund_pending
--      rider_assigned   -> out_for_delivery, cancelled, refund_pending
--      out_for_delivery -> delivered, cancelled, refund_pending
--      delivered        -> refund_pending
--      cancelled        -> refund_pending, refunded
--      refund_pending   -> refunded
--      refunded         -> (terminal; no further transitions)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.enforce_order_status_transition()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_allowed boolean := false;
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'pending' THEN
      RAISE EXCEPTION 'Invalid initial order status: % (expected pending)', NEW.status
        USING ERRCODE = '22023';
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.status IS NOT DISTINCT FROM OLD.status THEN
    RETURN NEW;
  END IF;

  v_allowed := CASE OLD.status
    WHEN 'pending'          THEN NEW.status IN ('confirmed', 'cancelled')
    WHEN 'confirmed'        THEN NEW.status IN ('store_accepted', 'cancelled', 'refund_pending')
    WHEN 'store_accepted'   THEN NEW.status IN ('preparing', 'cancelled', 'refund_pending')
    WHEN 'preparing'        THEN NEW.status IN ('packed', 'cancelled', 'refund_pending')
    WHEN 'packed'           THEN NEW.status IN ('rider_assigned', 'cancelled', 'refund_pending')
    WHEN 'rider_assigned'   THEN NEW.status IN ('out_for_delivery', 'cancelled', 'refund_pending')
    WHEN 'out_for_delivery' THEN NEW.status IN ('delivered', 'cancelled', 'refund_pending')
    WHEN 'delivered'        THEN NEW.status IN ('refund_pending')
    WHEN 'cancelled'        THEN NEW.status IN ('refund_pending', 'refunded')
    WHEN 'refund_pending'   THEN NEW.status IN ('refunded')
    WHEN 'refunded'         THEN false
    ELSE false
  END;

  IF NOT v_allowed THEN
    RAISE EXCEPTION 'Invalid order status transition from % to %', OLD.status, NEW.status
      USING ERRCODE = '22023';
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.enforce_order_status_transition() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_orders_enforce_status_transition
  BEFORE INSERT OR UPDATE OF status ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.enforce_order_status_transition();

-- ---------------------------------------------------------------------------
-- 8. Audit order status changes into order_status_history (SECURITY DEFINER)
--    Runs AFTER INSERT or AFTER UPDATE OF status on public.orders.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.log_order_status_history()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO public.order_status_history (order_id, from_status, to_status, changed_by)
    VALUES (NEW.id, NULL, NEW.status, auth.uid());
    RETURN NEW;
  END IF;

  IF NEW.status IS DISTINCT FROM OLD.status THEN
    INSERT INTO public.order_status_history (order_id, from_status, to_status, changed_by)
    VALUES (NEW.id, OLD.status, NEW.status, auth.uid());
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.log_order_status_history() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_orders_log_status_history
  AFTER INSERT OR UPDATE OF status ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.log_order_status_history();
