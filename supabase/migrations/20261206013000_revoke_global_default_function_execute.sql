-- QuickCart Phase 1: Revoke Global Default Function EXECUTE from PUBLIC
-- PostgreSQL's built-in global default grants EXECUTE on newly created
-- functions to PUBLIC unless explicitly revoked globally (defaclnamespace = 0).
-- Existing schema-specific revocations in `public` for anon and authenticated
-- are retained, and explicit RPC EXECUTE grants are reaffirmed.

ALTER DEFAULT PRIVILEGES FOR ROLE postgres
  REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;

-- Reaffirm explicit RPC execution privileges
REVOKE ALL ON FUNCTION public.get_serviceable_stores(double precision, double precision)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_serviceable_stores(double precision, double precision)
  TO anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.match_product_embeddings(extensions.vector, integer, double precision)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.match_product_embeddings(extensions.vector, integer, double precision)
  TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.validate_coupon(text, bigint)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.validate_coupon(text, bigint)
  TO authenticated, service_role;
