BEGIN;

CREATE TABLE public.scanner_shared_stock_config (
  singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
  warehouse_id uuid NOT NULL REFERENCES public.scanner_warehouses(id)
);
ALTER TABLE public.scanner_shared_stock_config ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.scanner_shared_stock_config FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.scanner_shared_stock()
RETURNS TABLE (id uuid, organization_id uuid, name text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
  SELECT w.id,w.organization_id,w.name
  FROM public.scanner_shared_stock_config c
  JOIN public.scanner_warehouses w ON w.id=c.warehouse_id
  JOIN public.scanner_memberships m ON m.warehouse_id=w.id AND m.user_id=auth.uid();
$$;
REVOKE ALL ON FUNCTION public.scanner_shared_stock() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.scanner_shared_stock() TO authenticated;

-- Owner-side approval. The deployment selects the pool once for all staff.
CREATE FUNCTION public.scanner_set_shared_staff_access(p_user_id uuid, p_approved boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
  v_warehouse uuid;
BEGIN
  SELECT warehouse_id INTO STRICT v_warehouse FROM public.scanner_shared_stock_config;
  IF p_approved IS NULL THEN RAISE EXCEPTION 'Staff approval is required' USING ERRCODE='22023'; END IF;
  IF p_approved THEN
    INSERT INTO public.scanner_memberships(user_id,warehouse_id,can_receive,can_dispatch)
    VALUES(p_user_id,v_warehouse,true,true)
    ON CONFLICT(user_id,warehouse_id) DO UPDATE SET can_receive=true,can_dispatch=true;
  ELSE
    DELETE FROM public.scanner_memberships WHERE user_id=p_user_id AND warehouse_id=v_warehouse;
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.scanner_set_shared_staff_access(uuid,boolean) FROM PUBLIC, anon, authenticated;

COMMIT;
