-- QuickCart Phase 1: Revoke EXECUTE on public.rls_auto_enable()
-- Hosted Supabase installs event trigger `ensure_rls` -> `public.rls_auto_enable()`
-- (owned by `postgres`, SECURITY DEFINER, search_path = pg_catalog).
-- This migration revokes unnecessary EXECUTE privileges from PUBLIC, anon,
-- authenticated, and service_role without altering the function or `ensure_rls`.
-- Guarded with `to_regprocedure` so local stacks without the hosted platform
-- trigger also apply cleanly.

DO $$
BEGIN
  IF pg_catalog.to_regprocedure('public.rls_auto_enable()') IS NOT NULL THEN
    REVOKE EXECUTE ON FUNCTION public.rls_auto_enable()
      FROM PUBLIC, anon, authenticated, service_role;
  END IF;
END;
$$;
