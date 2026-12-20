-- QuickCart Phase 5: Cart Summary, Transactional Order Placement, Cancel & Expiry
-- 1. Add per-user idempotency_key to public.orders.
-- 2. public.get_cart_summary(p_coupon_code): server-side pricing, stock status, coupon evaluation.
-- 3. public.place_order(p_address_id, p_coupon_code, p_idempotency_key):
--    single-transaction validation, separate FOR UPDATE inventory locking,
--    coupon enforcement (including per-user & WELCOME100 first-order rules),
--    order & snapshot creation, stock reservation, and cart clearing.
--    Note on idempotency after cancel_order: retrying place_order with the same
--    p_idempotency_key after cancel_order intentionally returns the existing
--    cancelled order rather than creating a second order; clients must generate a
--    new idempotency key after any cancellation or cart change.
-- 4. public.cancel_order(p_order_id): customer cancellation of pending orders
--    with stock & coupon release.
-- 5. public.expire_pending_orders(p_older_than): service_role-only cleanup of
--    abandoned pending orders.

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS idempotency_key text;

CREATE UNIQUE INDEX IF NOT EXISTS uq_orders_user_idempotency_key
  ON public.orders (user_id, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

-- ---------------------------------------------------------------------------
-- 1. Server-computed Cart Summary (authenticated only)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_cart_summary(
  p_coupon_code text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_cart public.carts%ROWTYPE;
  v_store_name text;
  v_items jsonb := '[]'::jsonb;
  v_subtotal_num numeric := 0;
  v_subtotal bigint := 0;
  v_delivery_fee bigint := 0;
  v_discount bigint := 0;
  v_tax bigint := 0;
  v_total bigint := 0;
  v_item_count integer := 0;
  v_norm_code text;
  v_coupon_code text;
  v_coupon_valid boolean := false;
  v_coupon_message text;
  v_coupon_row record;
  v_prior_orders integer := 0;
  v_coupon_uses integer := 0;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required'
      USING ERRCODE = '42501';
  END IF;

  SELECT *
  INTO v_cart
  FROM public.carts AS c
  WHERE c.user_id = v_user_id
  LIMIT 1;

  IF NOT FOUND THEN
    RETURN jsonb_build_object(
      'cart_id', NULL,
      'store_id', NULL,
      'store_name', NULL,
      'items', '[]'::jsonb,
      'item_count', 0,
      'subtotal_paise', 0,
      'delivery_fee_paise', 0,
      'discount_paise', 0,
      'tax_paise', 0,
      'total_paise', 0,
      'applied_coupon_code', NULL,
      'coupon_valid', false,
      'coupon_message', NULL
    );
  END IF;

  IF v_cart.store_id IS NOT NULL THEN
    SELECT s.name
    INTO v_store_name
    FROM public.stores AS s
    WHERE s.id = v_cart.store_id;
  END IF;

  SELECT
    coalesce(
      pg_catalog.jsonb_agg(
        pg_catalog.jsonb_build_object(
          'cart_item_id', ci.id,
          'product_id', p.id,
          'variant_id', pv.id,
          'product_name', p.name,
          'variant_title', pv.title,
          'size', pv.size,
          'color', pv.color,
          'image_url', (
            SELECT pi.image_url
            FROM public.product_images AS pi
            WHERE pi.product_id = p.id
            ORDER BY pi.is_primary DESC, pi.sort_order ASC
            LIMIT 1
          ),
          'unit_price_paise', COALESCE(inv.store_price_paise, pv.price_paise),
          'mrp_paise', pv.mrp_paise,
          'quantity', ci.quantity,
          'line_total_paise', (COALESCE(inv.store_price_paise, pv.price_paise)::numeric * ci.quantity::numeric)::bigint,
          'in_stock', (
            p.is_active = true
            AND pv.is_active = true
            AND s.is_active = true
            AND inv.id IS NOT NULL
            AND inv.is_available = true
            AND (inv.stock_quantity - inv.reserved_quantity) >= ci.quantity
          )
        )
        ORDER BY ci.created_at ASC, ci.id ASC
      ),
      '[]'::jsonb
    ),
    coalesce(pg_catalog.sum(COALESCE(inv.store_price_paise, pv.price_paise)::numeric * ci.quantity::numeric), 0),
    coalesce(pg_catalog.sum(ci.quantity), 0)::integer
  INTO v_items, v_subtotal_num, v_item_count
  FROM public.cart_items AS ci
  INNER JOIN public.products AS p ON p.id = ci.product_id
  INNER JOIN public.product_variants AS pv ON pv.id = ci.variant_id
  LEFT JOIN public.stores AS s ON s.id = ci.store_id
  LEFT JOIN public.inventory AS inv
    ON inv.store_id = ci.store_id
   AND inv.product_id = ci.product_id
   AND inv.variant_id = ci.variant_id
  WHERE ci.cart_id = v_cart.id;

  IF v_subtotal_num > 9223372036854775807::numeric THEN
    RAISE EXCEPTION 'Cart subtotal exceeds supported range'
      USING ERRCODE = '22003';
  END IF;

  v_subtotal := v_subtotal_num::bigint;
  IF v_item_count > 0 THEN
    v_delivery_fee := CASE WHEN v_subtotal >= 99900 THEN 0::bigint ELSE 4000::bigint END;
  END IF;

  v_norm_code := pg_catalog.upper(pg_catalog.btrim(coalesce(p_coupon_code, '')));
  IF v_norm_code <> '' AND v_item_count > 0 THEN
    SELECT * INTO v_coupon_row
    FROM public.validate_coupon(v_norm_code, v_subtotal);

    v_coupon_code := coalesce(v_coupon_row.code, v_norm_code);
    v_coupon_valid := coalesce(v_coupon_row.is_valid, false);
    v_coupon_message := v_coupon_row.message;
    v_discount := coalesce(v_coupon_row.discount_paise, 0);

    IF v_coupon_valid THEN
      IF pg_catalog.upper(v_coupon_code) = 'WELCOME100' THEN
        SELECT pg_catalog.count(*)::integer INTO v_prior_orders
        FROM public.orders AS o
        WHERE o.user_id = v_user_id
          AND o.status NOT IN ('cancelled', 'refunded');
        IF v_prior_orders > 0 THEN
          v_coupon_valid := false;
          v_discount := 0;
          v_coupon_message := 'WELCOME100 is valid on your first order only';
        END IF;
      END IF;

      IF v_coupon_valid THEN
        SELECT pg_catalog.count(*)::integer INTO v_coupon_uses
        FROM public.orders AS o
        WHERE o.user_id = v_user_id
          AND o.coupon_id = v_coupon_row.coupon_id
          AND o.status NOT IN ('cancelled', 'refunded');
        IF v_coupon_uses > 0 THEN
          v_coupon_valid := false;
          v_discount := 0;
          v_coupon_message := 'Coupon already used on a previous order';
        END IF;
      END IF;
    END IF;
  END IF;

  v_total := GREATEST(0::bigint, v_subtotal + v_delivery_fee + v_tax - v_discount);

  RETURN jsonb_build_object(
    'cart_id', v_cart.id,
    'store_id', v_cart.store_id,
    'store_name', v_store_name,
    'items', v_items,
    'item_count', v_item_count,
    'subtotal_paise', v_subtotal,
    'delivery_fee_paise', v_delivery_fee,
    'discount_paise', v_discount,
    'tax_paise', v_tax,
    'total_paise', v_total,
    'applied_coupon_code', v_coupon_code,
    'coupon_valid', v_coupon_valid,
    'coupon_message', v_coupon_message
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_cart_summary(text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_cart_summary(text)
  TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. Transactional Order Placement (SECURITY DEFINER)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.place_order(
  p_address_id uuid,
  p_coupon_code text DEFAULT NULL,
  p_idempotency_key text DEFAULT NULL
)
RETURNS TABLE (
  order_id uuid,
  order_number text,
  total_paise bigint,
  status text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_idem_key text;
  v_existing_order public.orders%ROWTYPE;
  v_cart public.carts%ROWTYPE;
  v_store public.stores%ROWTYPE;
  v_address public.addresses%ROWTYPE;
  v_address_snapshot jsonb;
  v_line record;
  v_line_count integer := 0;
  v_unit_price bigint;
  v_line_total_num numeric;
  v_subtotal_num numeric := 0;
  v_subtotal bigint := 0;
  v_delivery_fee bigint := 0;
  v_discount bigint := 0;
  v_discount_num numeric := 0;
  v_tax bigint := 0;
  v_total_num numeric := 0;
  v_total bigint := 0;
  v_norm_code text;
  v_coupon public.coupons%ROWTYPE;
  v_prior_orders integer := 0;
  v_coupon_uses integer := 0;
  v_now timestamptz := pg_catalog.now();
  v_order_id uuid;
  v_order_number text;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required'
      USING ERRCODE = '42501';
  END IF;

  IF p_address_id IS NULL THEN
    RAISE EXCEPTION 'Delivery address is required'
      USING ERRCODE = '22023';
  END IF;

  v_idem_key := pg_catalog.btrim(coalesce(p_idempotency_key, ''));
  IF v_idem_key = '' OR pg_catalog.length(v_idem_key) > 128 THEN
    RAISE EXCEPTION 'Valid idempotency key is required'
      USING ERRCODE = '22023';
  END IF;

  -- Fast-path idempotency check
  SELECT * INTO v_existing_order
  FROM public.orders AS o
  WHERE o.user_id = v_user_id
    AND o.idempotency_key = v_idem_key
  LIMIT 1;

  IF FOUND THEN
    RETURN QUERY SELECT v_existing_order.id, v_existing_order.order_number, v_existing_order.total_paise, v_existing_order.status;
    RETURN;
  END IF;

  -- Lock user's cart to serialize concurrent double-submissions
  SELECT * INTO v_cart
  FROM public.carts AS c
  WHERE c.user_id = v_user_id
  FOR UPDATE;

  -- Re-check idempotency after acquiring cart lock
  SELECT * INTO v_existing_order
  FROM public.orders AS o
  WHERE o.user_id = v_user_id
    AND o.idempotency_key = v_idem_key
  LIMIT 1;

  IF FOUND THEN
    RETURN QUERY SELECT v_existing_order.id, v_existing_order.order_number, v_existing_order.total_paise, v_existing_order.status;
    RETURN;
  END IF;

  IF v_cart.id IS NULL OR v_cart.store_id IS NULL THEN
    RAISE EXCEPTION 'Cart is empty'
      USING ERRCODE = '22023';
  END IF;

  -- Verify store is active
  SELECT * INTO v_store
  FROM public.stores AS s
  WHERE s.id = v_cart.store_id
    AND s.is_active = true;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Selected store is currently unavailable'
      USING ERRCODE = '22023';
  END IF;

  -- Verify address ownership and delivery radius
  SELECT * INTO v_address
  FROM public.addresses AS a
  WHERE a.id = p_address_id
    AND a.user_id = v_user_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Delivery address not found'
      USING ERRCODE = '42501';
  END IF;

  IF v_address.latitude IS NULL OR v_address.longitude IS NULL THEN
    RAISE EXCEPTION 'Delivery address is missing coordinates'
      USING ERRCODE = '22023';
  END IF;

  IF NOT extensions.ST_DWithin(
    v_store.location,
    extensions.ST_SetSRID(extensions.ST_MakePoint(v_address.longitude, v_address.latitude), 4326)::extensions.geography,
    v_store.delivery_radius_meters
  ) THEN
    RAISE EXCEPTION 'Delivery address is outside the store delivery radius'
      USING ERRCODE = '22023';
  END IF;

  v_address_snapshot := pg_catalog.jsonb_build_object(
    'id', v_address.id,
    'label', v_address.label,
    'recipient_name', v_address.recipient_name,
    'phone', v_address.phone,
    'house_details', v_address.house_details,
    'street', v_address.street,
    'locality', v_address.locality,
    'city', v_address.city,
    'state', v_address.state,
    'postal_code', v_address.postal_code,
    'latitude', v_address.latitude,
    'longitude', v_address.longitude,
    'delivery_instructions', v_address.delivery_instructions
  );

  -- Lock every inventory row this cart touches, in a fixed order
  PERFORM 1
  FROM public.inventory AS inv
  WHERE inv.store_id = v_cart.store_id
    AND (inv.product_id, inv.variant_id) IN (
      SELECT ci.product_id, ci.variant_id
      FROM public.cart_items AS ci
      WHERE ci.cart_id = v_cart.id
    )
  ORDER BY inv.id
  FOR UPDATE;

  -- Validate every cart line and compute subtotal
  FOR v_line IN
    SELECT
      ci.id AS cart_item_id,
      ci.store_id AS line_store_id,
      ci.product_id,
      ci.variant_id,
      ci.quantity,
      p.is_active AS product_active,
      pv.is_active AS variant_active,
      pv.price_paise AS variant_price_paise,
      inv.id AS inventory_id,
      inv.is_available,
      inv.stock_quantity,
      inv.reserved_quantity,
      inv.store_price_paise
    FROM public.cart_items AS ci
    INNER JOIN public.products AS p ON p.id = ci.product_id
    INNER JOIN public.product_variants AS pv ON pv.id = ci.variant_id
    LEFT JOIN public.inventory AS inv
      ON inv.store_id = v_cart.store_id
     AND inv.product_id = ci.product_id
     AND inv.variant_id = ci.variant_id
    WHERE ci.cart_id = v_cart.id
    ORDER BY ci.variant_id ASC
  LOOP
    v_line_count := v_line_count + 1;

    IF v_line.line_store_id <> v_cart.store_id THEN
      RAISE EXCEPTION 'Cart contains items from multiple stores'
        USING ERRCODE = '22023';
    END IF;

    IF NOT v_line.product_active OR NOT v_line.variant_active THEN
      RAISE EXCEPTION 'One or more items in your cart are no longer available'
        USING ERRCODE = '22023';
    END IF;

    IF v_line.inventory_id IS NULL
       OR NOT v_line.is_available
       OR (v_line.stock_quantity - v_line.reserved_quantity) < v_line.quantity THEN
      RAISE EXCEPTION 'Insufficient stock for one or more items in your cart'
        USING ERRCODE = '22023';
    END IF;

    v_unit_price := COALESCE(v_line.store_price_paise, v_line.variant_price_paise);
    v_line_total_num := v_unit_price::numeric * v_line.quantity::numeric;
    v_subtotal_num := v_subtotal_num + v_line_total_num;
  END LOOP;

  IF v_line_count = 0 THEN
    RAISE EXCEPTION 'Cart is empty'
      USING ERRCODE = '22023';
  END IF;

  IF v_subtotal_num > 9223372036854775807::numeric THEN
    RAISE EXCEPTION 'Order subtotal exceeds supported range'
      USING ERRCODE = '22003';
  END IF;

  v_subtotal := v_subtotal_num::bigint;
  v_delivery_fee := CASE WHEN v_subtotal >= 99900 THEN 0::bigint ELSE 4000::bigint END;

  -- Coupon validation & locking
  v_norm_code := pg_catalog.upper(pg_catalog.btrim(coalesce(p_coupon_code, '')));
  IF v_norm_code <> '' THEN
    SELECT * INTO v_coupon
    FROM public.coupons AS c
    WHERE pg_catalog.upper(c.code) = v_norm_code
    FOR UPDATE;

    IF NOT FOUND OR NOT v_coupon.is_active THEN
      RAISE EXCEPTION 'Coupon is invalid or inactive'
        USING ERRCODE = '22023';
    END IF;

    IF v_now < v_coupon.valid_from OR v_now > v_coupon.valid_until THEN
      RAISE EXCEPTION 'Coupon is expired or not yet active'
        USING ERRCODE = '22023';
    END IF;

    IF v_coupon.usage_limit IS NOT NULL AND v_coupon.used_count >= v_coupon.usage_limit THEN
      RAISE EXCEPTION 'Coupon usage limit reached'
        USING ERRCODE = '22023';
    END IF;

    IF v_subtotal < v_coupon.min_order_paise THEN
      RAISE EXCEPTION 'Order subtotal does not meet coupon minimum'
        USING ERRCODE = '22023';
    END IF;

    IF pg_catalog.upper(v_coupon.code) = 'WELCOME100' THEN
      SELECT pg_catalog.count(*)::integer INTO v_prior_orders
      FROM public.orders AS o
      WHERE o.user_id = v_user_id
        AND o.status NOT IN ('cancelled', 'refunded');

      IF v_prior_orders > 0 THEN
        RAISE EXCEPTION 'WELCOME100 is valid on your first order only'
          USING ERRCODE = '22023';
      END IF;
    END IF;

    SELECT pg_catalog.count(*)::integer INTO v_coupon_uses
    FROM public.orders AS o
    WHERE o.user_id = v_user_id
      AND o.coupon_id = v_coupon.id
      AND o.status NOT IN ('cancelled', 'refunded');

    IF v_coupon_uses > 0 THEN
      RAISE EXCEPTION 'Coupon already used on a previous order'
        USING ERRCODE = '22023';
    END IF;

    IF v_coupon.discount_type = 'percentage' THEN
      v_discount_num := pg_catalog.trunc((v_subtotal::numeric * v_coupon.discount_value::numeric) / 100::numeric);
      IF v_coupon.max_discount_paise IS NOT NULL AND v_discount_num > v_coupon.max_discount_paise::numeric THEN
        v_discount_num := v_coupon.max_discount_paise::numeric;
      END IF;
    ELSE
      v_discount_num := v_coupon.discount_value::numeric;
    END IF;

    IF v_discount_num > v_subtotal::numeric THEN
      v_discount_num := v_subtotal::numeric;
    END IF;
    IF v_discount_num < 0 THEN
      v_discount_num := 0;
    END IF;
    v_discount := v_discount_num::bigint;

    UPDATE public.coupons AS c
    SET used_count = c.used_count + 1
    WHERE c.id = v_coupon.id;
  END IF;

  v_total_num := GREATEST(0::numeric, v_subtotal::numeric + v_delivery_fee::numeric + v_tax::numeric - v_discount::numeric);
  IF v_total_num > 9223372036854775807::numeric THEN
    RAISE EXCEPTION 'Order total exceeds supported range'
      USING ERRCODE = '22003';
  END IF;
  v_total := v_total_num::bigint;

  v_order_number := 'QC-' || pg_catalog.to_char(v_now AT TIME ZONE 'UTC', 'YYYYMMDD') || '-' ||
                    pg_catalog.upper(pg_catalog.substr(pg_catalog.replace(gen_random_uuid()::text, '-', ''), 1, 6));

  INSERT INTO public.orders (
    order_number,
    user_id,
    store_id,
    address_snapshot,
    coupon_id,
    coupon_code,
    status,
    subtotal_paise,
    delivery_fee_paise,
    discount_paise,
    tax_paise,
    total_paise,
    idempotency_key
  )
  VALUES (
    v_order_number,
    v_user_id,
    v_cart.store_id,
    v_address_snapshot,
    v_coupon.id,
    v_coupon.code,
    'pending',
    v_subtotal,
    v_delivery_fee,
    v_discount,
    v_tax,
    v_total,
    v_idem_key
  )
  RETURNING id INTO v_order_id;

  -- Insert immutable order_items snapshots
  INSERT INTO public.order_items (
    order_id,
    product_id,
    variant_id,
    product_name_snapshot,
    variant_title_snapshot,
    product_description_snapshot,
    sku_snapshot,
    unit_price_paise,
    quantity,
    line_total_paise
  )
  SELECT
    v_order_id,
    ci.product_id,
    ci.variant_id,
    p.name,
    pv.title,
    p.description,
    pv.sku,
    COALESCE(inv.store_price_paise, pv.price_paise),
    ci.quantity,
    (COALESCE(inv.store_price_paise, pv.price_paise)::numeric * ci.quantity::numeric)::bigint
  FROM public.cart_items AS ci
  INNER JOIN public.products AS p ON p.id = ci.product_id
  INNER JOIN public.product_variants AS pv ON pv.id = ci.variant_id
  INNER JOIN public.inventory AS inv
    ON inv.store_id = v_cart.store_id
   AND inv.product_id = ci.product_id
   AND inv.variant_id = ci.variant_id
  WHERE ci.cart_id = v_cart.id;

  -- Reserve stock
  UPDATE public.inventory AS inv
  SET reserved_quantity = inv.reserved_quantity + ci.quantity
  FROM public.cart_items AS ci
  WHERE ci.cart_id = v_cart.id
    AND inv.store_id = v_cart.store_id
    AND inv.product_id = ci.product_id
    AND inv.variant_id = ci.variant_id;

  -- Clear cart
  DELETE FROM public.cart_items AS ci WHERE ci.cart_id = v_cart.id;
  UPDATE public.carts AS c
  SET store_id = NULL,
      applied_coupon_id = NULL
  WHERE c.id = v_cart.id;

  RETURN QUERY SELECT v_order_id, v_order_number, v_total, 'pending'::text;
END;
$$;

REVOKE ALL ON FUNCTION public.place_order(uuid, text, text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.place_order(uuid, text, text)
  TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. Customer Cancellation of Pending Orders (SECURITY DEFINER)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.cancel_order(
  p_order_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_order public.orders%ROWTYPE;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required'
      USING ERRCODE = '42501';
  END IF;

  IF p_order_id IS NULL THEN
    RAISE EXCEPTION 'Order id is required'
      USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_order
  FROM public.orders AS o
  WHERE o.id = p_order_id
    AND o.user_id = v_user_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order not found'
      USING ERRCODE = '42501';
  END IF;

  IF v_order.status <> 'pending' THEN
    RAISE EXCEPTION 'Only pending orders can be cancelled'
      USING ERRCODE = '22023';
  END IF;

  UPDATE public.orders AS o
  SET status = 'cancelled'
  WHERE o.id = v_order.id;

  PERFORM 1
  FROM public.inventory AS inv
  INNER JOIN public.order_items AS oi
    ON oi.product_id = inv.product_id
   AND oi.variant_id = inv.variant_id
  WHERE oi.order_id = v_order.id
    AND inv.store_id = v_order.store_id
  ORDER BY inv.id
  FOR UPDATE OF inv;

  UPDATE public.inventory AS inv
  SET reserved_quantity = GREATEST(0, inv.reserved_quantity - oi.quantity)
  FROM public.order_items AS oi
  WHERE oi.order_id = v_order.id
    AND inv.store_id = v_order.store_id
    AND inv.product_id = oi.product_id
    AND inv.variant_id = oi.variant_id;

  IF v_order.coupon_id IS NOT NULL THEN
    UPDATE public.coupons AS c
    SET used_count = GREATEST(0, c.used_count - 1)
    WHERE c.id = v_order.coupon_id;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.cancel_order(uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.cancel_order(uuid)
  TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 4. Expire Stale Pending Orders (service_role only)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.expire_pending_orders(
  p_older_than interval DEFAULT '15 minutes'
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_order public.orders%ROWTYPE;
  v_cutoff timestamptz;
  v_expired_count integer := 0;
BEGIN
  IF p_older_than IS NULL OR p_older_than <= interval '0 seconds' THEN
    RAISE EXCEPTION 'p_older_than must be a positive interval'
      USING ERRCODE = '22023';
  END IF;

  v_cutoff := pg_catalog.now() - p_older_than;

  FOR v_order IN
    SELECT *
    FROM public.orders AS o
    WHERE o.status = 'pending'
      AND o.placed_at < v_cutoff
    ORDER BY o.id ASC
    FOR UPDATE OF o SKIP LOCKED
  LOOP
    UPDATE public.orders AS o
    SET status = 'cancelled'
    WHERE o.id = v_order.id;

    PERFORM 1
    FROM public.inventory AS inv
    INNER JOIN public.order_items AS oi
      ON oi.product_id = inv.product_id
     AND oi.variant_id = inv.variant_id
    WHERE oi.order_id = v_order.id
      AND inv.store_id = v_order.store_id
    ORDER BY inv.id
    FOR UPDATE OF inv;

    UPDATE public.inventory AS inv
    SET reserved_quantity = GREATEST(0, inv.reserved_quantity - oi.quantity)
    FROM public.order_items AS oi
    WHERE oi.order_id = v_order.id
      AND inv.store_id = v_order.store_id
      AND inv.product_id = oi.product_id
      AND inv.variant_id = oi.variant_id;

    IF v_order.coupon_id IS NOT NULL THEN
      UPDATE public.coupons AS c
      SET used_count = GREATEST(0, c.used_count - 1)
      WHERE c.id = v_order.coupon_id;
    END IF;

    v_expired_count := v_expired_count + 1;
  END LOOP;

  RETURN v_expired_count;
END;
$$;

REVOKE ALL ON FUNCTION public.expire_pending_orders(interval)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.expire_pending_orders(interval)
  TO service_role;
