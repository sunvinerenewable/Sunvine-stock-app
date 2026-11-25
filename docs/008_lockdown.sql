-- DRAFT ONLY. Keep outside migrations until all devices use SCOPED_MODE=true
-- and a scoped replacement exists for every remaining legacy operation.
BEGIN;
REVOKE ALL ON public.inventory_stock, public.inward_batches,
  public.dispatch_sessions, public.dispatch_items FROM anon, PUBLIC;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.inventory_stock,
  public.inward_batches, public.dispatch_sessions, public.dispatch_items FROM authenticated;
REVOKE EXECUTE ON FUNCTION public.commit_outward_dispatch_atomic(text,text,text,text,jsonb)
  FROM anon, authenticated, PUBLIC;
DROP POLICY legacy_stock ON public.inventory_stock;
DROP POLICY legacy_inward_header ON public.inward_batches;
DROP POLICY legacy_dispatch_header ON public.dispatch_sessions;
DROP POLICY legacy_dispatch_lines ON public.dispatch_items;
COMMIT;
