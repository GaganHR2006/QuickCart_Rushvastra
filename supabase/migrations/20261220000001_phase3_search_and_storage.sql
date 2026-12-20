-- QuickCart Phase 3: Catalog Search RPC & Public Product Images Bucket
-- 1. public.search_catalog_products(p_query, p_limit):
--    Combines English full-text search (search_vector) and deterministic
--    pg_trgm typo-tolerant matching (similarity_threshold = 0.3) using
--    existing GIN indexes. SECURITY INVOKER, empty search_path, bounded
--    query length (<= 120 chars) and result limit (1..100).
-- 2. product-images Storage bucket:
--    Public-read bucket with SELECT-only policy for anon & authenticated.
--    No client INSERT, UPDATE, or DELETE policies.

CREATE OR REPLACE FUNCTION public.search_catalog_products(
  p_query text,
  p_limit integer DEFAULT 20
)
RETURNS TABLE (
  product_id uuid,
  relevance_score double precision
)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_query text;
  v_limit integer;
  v_tsquery tsquery;
BEGIN
  v_query := pg_catalog.btrim(coalesce(p_query, ''));
  IF v_query = '' THEN
    RETURN;
  END IF;

  IF pg_catalog.length(v_query) > 120 THEN
    RAISE EXCEPTION
      USING ERRCODE = '22023',
            MESSAGE = 'Search query is too long';
  END IF;

  v_limit := LEAST(GREATEST(COALESCE(p_limit, 20), 1), 100);
  v_tsquery := pg_catalog.websearch_to_tsquery('english', v_query);

  RETURN QUERY
  WITH ranked AS (
    SELECT
      p.id AS product_id,
      (
        CASE WHEN pg_catalog.lower(p.name) = pg_catalog.lower(v_query) THEN 10.0 ELSE 0.0 END
        + CASE WHEN p.search_vector @@ v_tsquery
            THEN 2.0 + pg_catalog.ts_rank_cd(p.search_vector, v_tsquery)::double precision
            ELSE 0.0
          END
        + extensions.similarity(p.name, v_query)::double precision
      ) AS relevance_score
    FROM public.products AS p
    WHERE p.is_active = true
      AND (
        p.search_vector @@ v_tsquery
        OR extensions.similarity(p.name, v_query) >= 0.3
      )
  )
  SELECT r.product_id, r.relevance_score
  FROM ranked AS r
  ORDER BY r.relevance_score DESC, r.product_id ASC
  LIMIT v_limit;
END;
$$;

REVOKE ALL ON FUNCTION public.search_catalog_products(text, integer)
  FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.search_catalog_products(text, integer)
  TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Public Storage Bucket for Product Catalogue Images (read-only for clients)
-- ---------------------------------------------------------------------------
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'product-images',
  'product-images',
  true,
  5242880,
  ARRAY['image/jpeg', 'image/png', 'image/webp']
)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY product_images_objects_select_public
  ON storage.objects FOR SELECT
  TO anon, authenticated
  USING (bucket_id = 'product-images');
