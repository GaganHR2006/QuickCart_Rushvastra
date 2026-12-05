-- QuickCart Phase 1: Harden RPC NULL Handling & Numeric Bounds
-- 1. match_product_embeddings: explicitly reject NULL p_query_embedding with SQLSTATE 22023.
-- 2. validate_coupon: perform percentage calculation, max-discount cap, and
--    subtotal cap entirely in NUMERIC before casting to BIGINT.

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
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_limit integer;
BEGIN
  IF p_query_embedding IS NULL THEN
    RAISE EXCEPTION 'p_query_embedding must not be NULL'
      USING ERRCODE = '22023';
  END IF;

  IF p_min_similarity IS NULL
     OR p_min_similarity = 'NaN'::double precision
     OR p_min_similarity < -1.0
     OR p_min_similarity > 1.0 THEN
    RAISE EXCEPTION 'Invalid p_min_similarity: % (must be between -1.0 and 1.0)', p_min_similarity
      USING ERRCODE = '22023';
  END IF;

  v_limit := LEAST(GREATEST(COALESCE(p_match_count, 20), 1), 100);

  RETURN QUERY
  SELECT
    ie.product_id,
    ie.product_image_id,
    (1.0 - (ie.embedding OPERATOR(extensions.<=>) p_query_embedding)) AS similarity
  FROM public.image_embeddings AS ie
  INNER JOIN public.products AS p ON p.id = ie.product_id
  WHERE p.is_active = true
    AND (1.0 - (ie.embedding OPERATOR(extensions.<=>) p_query_embedding)) >= p_min_similarity
  ORDER BY ie.embedding OPERATOR(extensions.<=>) p_query_embedding ASC
  LIMIT v_limit;
END;
$$;

REVOKE ALL ON FUNCTION public.match_product_embeddings(extensions.vector, integer, double precision)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.match_product_embeddings(extensions.vector, integer, double precision)
  TO authenticated, service_role;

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
  v_discount_num numeric := 0;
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
    v_discount_num := pg_catalog.trunc((p_subtotal_paise::numeric * v_coupon.discount_value::numeric) / 100::numeric);
    IF v_coupon.max_discount_paise IS NOT NULL AND v_discount_num > v_coupon.max_discount_paise::numeric THEN
      v_discount_num := v_coupon.max_discount_paise::numeric;
    END IF;
  ELSE
    v_discount_num := v_coupon.discount_value::numeric;
  END IF;

  IF v_discount_num > p_subtotal_paise::numeric THEN
    v_discount_num := p_subtotal_paise::numeric;
  END IF;

  IF v_discount_num < 0 THEN
    v_discount_num := 0;
  END IF;

  v_discount := v_discount_num::bigint;

  RETURN QUERY SELECT v_coupon.id, v_coupon.code, v_coupon.discount_type, v_coupon.discount_value, v_discount, true, 'Coupon applied';
END;
$$;

REVOKE ALL ON FUNCTION public.validate_coupon(text, bigint)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.validate_coupon(text, bigint)
  TO authenticated, service_role;
