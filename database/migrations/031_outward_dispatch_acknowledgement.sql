BEGIN;

CREATE OR REPLACE FUNCTION public.get_outward_dispatch_receipt(p_client_event_id uuid)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
  v_result jsonb;
BEGIN
  IF NOT public.scanner_signed_in() THEN
    RAISE EXCEPTION 'Sign in required' USING ERRCODE = '42501';
  END IF;
  SELECT result INTO v_result
    FROM public.scoped_dispatch_requests
    WHERE actor = auth.uid() AND event_id = p_client_event_id;
  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.get_outward_dispatch_receipt(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_outward_dispatch_receipt(uuid) TO authenticated;

COMMIT;
