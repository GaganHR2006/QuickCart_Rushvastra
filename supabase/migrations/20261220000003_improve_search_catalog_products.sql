-- QuickCart Phase 3: Improve search_catalog_products() for partial/prefix & word-typo matching.
-- Uses extensions.word_similarity(v_query, p.name) >= 0.3 directly instead of
-- `SET pg_trgm.word_similarity_threshold = 0.3` so hosted Supabase (non-superuser)
-- can apply the migration without SQLSTATE 42501.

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
  v_prefix text;
  v_prefix_tsquery tsquery;
  v_like text;
BEGIN
  v_query := pg_catalog.btrim(coalesce(p_query, ''));
  IF v_query = '' THEN
    RETURN;
  END IF;

  IF pg_catalog.length(v_query) > 120 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Search query is too long';
  END IF;

  v_limit := LEAST(GREATEST(COALESCE(p_limit, 20), 1), 100);
  v_tsquery := pg_catalog.websearch_to_tsquery('english', v_query);

  -- word-prefix query: "shi" -> shi:* ; several words are ANDed
  v_prefix := pg_catalog.array_to_string(
    ARRAY(
      SELECT w || ':*'
      FROM pg_catalog.regexp_split_to_table(pg_catalog.lower(v_query), '[^[:alnum:]]+') AS w
      WHERE w <> ''
    ),
    ' & '
  );
  IF v_prefix <> '' THEN
    v_prefix_tsquery := pg_catalog.to_tsquery('simple', v_prefix);
  END IF;

  -- escape LIKE wildcards so "%" or "_" typed by a user are literal
  v_like := '%' ||
    pg_catalog.replace(pg_catalog.replace(pg_catalog.replace(v_query, '\', '\\'), '%', '\%'), '_', '\_')
    || '%';

  RETURN QUERY
  WITH ranked AS (
    SELECT
      p.id AS pid,
      (
        CASE WHEN pg_catalog.lower(p.name) = pg_catalog.lower(v_query) THEN 10.0 ELSE 0.0 END
        + CASE WHEN p.name ILIKE v_like THEN 3.0 ELSE 0.0 END
        + CASE WHEN p.brand ILIKE v_like THEN 1.0 ELSE 0.0 END
        + CASE WHEN p.search_vector @@ v_tsquery
            THEN 2.0 + pg_catalog.ts_rank_cd(p.search_vector, v_tsquery)::double precision
            ELSE 0.0 END
        + CASE WHEN v_prefix_tsquery IS NOT NULL AND p.search_vector @@ v_prefix_tsquery
            THEN 1.0 ELSE 0.0 END
        + extensions.word_similarity(v_query, p.name)::double precision
      ) AS score
    FROM public.products AS p
    WHERE p.is_active = true
      AND (
        p.name ILIKE v_like
        OR p.brand ILIKE v_like
        OR p.search_vector @@ v_tsquery
        OR (v_prefix_tsquery IS NOT NULL AND p.search_vector @@ v_prefix_tsquery)
        OR extensions.word_similarity(v_query, p.name) >= 0.3
      )
  )
  SELECT r.pid, r.score
  FROM ranked AS r
  ORDER BY r.score DESC, r.pid ASC
  LIMIT v_limit;
END;
$$;

REVOKE ALL ON FUNCTION public.search_catalog_products(text, integer)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.search_catalog_products(text, integer)
  TO authenticated, service_role;
