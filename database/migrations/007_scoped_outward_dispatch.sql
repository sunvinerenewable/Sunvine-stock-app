BEGIN;

ALTER FUNCTION public.commit_outward_dispatch_atomic(text,text,text,text,jsonb)
  RENAME TO commit_outward_dispatch_core;
REVOKE ALL ON FUNCTION public.commit_outward_dispatch_core(text,text,text,text,jsonb)
  FROM PUBLIC, anon, authenticated;

-- Preserve the legacy entry point for unscoped stock.
CREATE FUNCTION public.commit_outward_dispatch_atomic(
  p_party_name text, p_challan_no text, p_vehicle_no text,
  p_session_id text, p_items jsonb
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
BEGIN
  PERFORM s.id FROM public.inventory_stock s
  WHERE s.serial_normalized IN (
    SELECT upper(regexp_replace(trim(i->>'serial_raw'),'[[:space:]_-]','','g'))
    FROM jsonb_array_elements(p_items) i
  ) ORDER BY s.id FOR UPDATE;
  IF EXISTS (
    SELECT 1 FROM public.inventory_stock s
    JOIN jsonb_array_elements(p_items) i ON s.serial_normalized =
      upper(regexp_replace(trim(i->>'serial_raw'),'[[:space:]_-]','','g'))
    WHERE s.warehouse_id IS NOT NULL
  ) THEN RAISE EXCEPTION 'Cannot dispatch scoped stock using the legacy writer'; END IF;
  RETURN public.commit_outward_dispatch_core(p_party_name,p_challan_no,p_vehicle_no,p_session_id,p_items);
END;
$$;
REVOKE ALL ON FUNCTION public.commit_outward_dispatch_atomic(text,text,text,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.commit_outward_dispatch_atomic(text,text,text,text,jsonb) TO anon, authenticated;

CREATE POLICY member_dispatch_header ON public.dispatch_sessions FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.scanner_memberships m WHERE m.warehouse_id=dispatch_sessions.warehouse_id));
CREATE POLICY member_dispatch_lines ON public.dispatch_items FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.dispatch_sessions s WHERE s.id=session_id AND s.warehouse_id IS NOT NULL));

CREATE TABLE public.scoped_dispatch_requests (
  actor uuid NOT NULL,
  event_id uuid NOT NULL,
  request jsonb NOT NULL,
  warehouse_id uuid REFERENCES public.scanner_warehouses(id),
  result jsonb,
  PRIMARY KEY (actor,event_id)
);
ALTER TABLE public.scoped_dispatch_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.scoped_dispatch_requests FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.commit_scoped_outward_dispatch(
  p_client_event_id uuid, p_party_name text, p_challan_no text,
  p_vehicle_no text, p_items jsonb, p_session_id text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_id text := coalesce(nullif(trim(p_session_id),''),'DSP-'||p_client_event_id::text);
  v_request jsonb := jsonb_build_array(p_party_name,p_challan_no,p_vehicle_no,p_items,p_session_id);
  v_saved public.scoped_dispatch_requests%ROWTYPE;
  v_warehouses uuid[];
  v_found integer;
  v_breakdown text;
  v_result jsonb;
BEGIN
  IF v_actor IS NULL THEN RAISE EXCEPTION 'Sign in to dispatch stock' USING ERRCODE='42501'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.scanner_memberships
    WHERE user_id=v_actor AND can_dispatch) THEN
    RAISE EXCEPTION 'Dispatch warehouse access denied' USING ERRCODE='42501';
  END IF;
  IF p_client_event_id IS NULL OR jsonb_typeof(p_items) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Retry ID and dispatch items are required' USING ERRCODE='22023';
  END IF;
  IF jsonb_array_length(p_items)=0 OR nullif(trim(p_party_name),'') IS NULL THEN
    RAISE EXCEPTION 'Customer and dispatch items are required' USING ERRCODE='22023';
  END IF;
  INSERT INTO public.scoped_dispatch_requests(actor,event_id,request)
    VALUES(v_actor,p_client_event_id,v_request) ON CONFLICT DO NOTHING;
  SELECT * INTO v_saved FROM public.scoped_dispatch_requests
    WHERE actor=v_actor AND event_id=p_client_event_id FOR UPDATE;
  IF v_saved.request IS DISTINCT FROM v_request THEN
    RAISE EXCEPTION 'Retry ID already used for another dispatch' USING ERRCODE='22023';
  END IF;
  IF v_saved.result IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM public.scanner_memberships
      WHERE user_id=v_actor AND warehouse_id=v_saved.warehouse_id AND can_dispatch) THEN
      RAISE EXCEPTION 'Dispatch warehouse access denied' USING ERRCODE='42501';
    END IF;
    RETURN v_saved.result;
  END IF;
  PERFORM s.id FROM public.inventory_stock s
  WHERE s.serial_normalized IN (
    SELECT upper(regexp_replace(trim(i->>'serial_raw'),'[[:space:]_-]','','g'))
    FROM jsonb_array_elements(p_items) i
  ) ORDER BY s.id FOR UPDATE;

  SELECT array_agg(DISTINCT s.warehouse_id), count(DISTINCT s.id)
  INTO v_warehouses,v_found
  FROM jsonb_array_elements(p_items) i
  JOIN public.inventory_stock s ON s.serial_raw=i->>'serial_raw' AND s.brand=i->>'brand'
    AND s.serial_normalized=upper(regexp_replace(trim(i->>'serial_raw'),'[[:space:]_-]','','g'))
  JOIN public.scanner_memberships m ON m.warehouse_id=s.warehouse_id
    AND m.user_id=v_actor AND m.can_dispatch
  WHERE s.status='AVAILABLE';
  IF v_found=jsonb_array_length(p_items) AND cardinality(v_warehouses)>1 THEN
    SELECT string_agg(format('%s: %s', name, serials), E'\n' ORDER BY name,id)
    INTO v_breakdown
    FROM (
      SELECT w.id,w.name,string_agg(s.serial_raw, ', ' ORDER BY s.serial_raw) AS serials
      FROM jsonb_array_elements(p_items) i
      JOIN public.inventory_stock s ON s.serial_raw=i->>'serial_raw' AND s.brand=i->>'brand'
      JOIN public.scanner_warehouses w ON w.id=s.warehouse_id
      JOIN public.scanner_memberships m ON m.warehouse_id=w.id AND m.user_id=v_actor AND m.can_dispatch
      WHERE s.warehouse_id=ANY(v_warehouses) AND s.status='AVAILABLE'
      GROUP BY w.id,w.name
    ) grouped;
    RAISE EXCEPTION USING ERRCODE='22023',
      MESSAGE='Dispatch contains serials from multiple warehouses.',
      DETAIL=v_breakdown;
  END IF;
  IF v_found<>jsonb_array_length(p_items) OR cardinality(v_warehouses) IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION 'Dispatch requires available serials from one authorized warehouse' USING ERRCODE='22023';
  END IF;
  v_result := public.commit_outward_dispatch_core(trim(p_party_name),p_challan_no,p_vehicle_no,v_id,p_items);
  UPDATE public.dispatch_sessions SET warehouse_id=v_warehouses[1] WHERE id=v_id;
  UPDATE public.scoped_dispatch_requests SET warehouse_id=v_warehouses[1],result=v_result
    WHERE actor=v_actor AND event_id=p_client_event_id;
  RETURN v_result;
END;
$$;
ALTER TABLE public.scanner_memberships ADD COLUMN can_dispatch boolean NOT NULL DEFAULT false;
REVOKE ALL ON FUNCTION public.commit_scoped_outward_dispatch(uuid,text,text,text,jsonb,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.commit_scoped_outward_dispatch(uuid,text,text,text,jsonb,text) TO authenticated;
COMMIT;
