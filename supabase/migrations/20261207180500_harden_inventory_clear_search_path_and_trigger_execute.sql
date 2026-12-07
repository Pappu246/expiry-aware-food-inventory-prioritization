-- Harden the remaining SECURITY DEFINER function search path and keep the
-- timestamp helper callable only as an existing table trigger.
ALTER FUNCTION public.freshtrack_clear_inventory(text)
  SET search_path = '';

REVOKE EXECUTE ON FUNCTION public.freshtrack_set_updated_at()
  FROM PUBLIC, anon, authenticated, service_role;
