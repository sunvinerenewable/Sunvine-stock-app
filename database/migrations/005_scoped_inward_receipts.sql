BEGIN;

CREATE TABLE public.scanner_warehouses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  name text NOT NULL
);
CREATE TABLE public.scanner_memberships (
  user_id uuid NOT NULL REFERENCES auth.users(id),
  warehouse_id uuid NOT NULL REFERENCES public.scanner_warehouses(id),
  can_receive boolean NOT NULL DEFAULT false,
  PRIMARY KEY (user_id, warehouse_id)
);
ALTER TABLE public.scanner_memberships ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.scanner_warehouses ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_memberships ON public.scanner_memberships FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));
CREATE POLICY member_warehouses ON public.scanner_warehouses FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.scanner_memberships m WHERE m.warehouse_id = id));
REVOKE ALL ON public.scanner_memberships, public.scanner_warehouses FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.scanner_memberships, public.scanner_warehouses TO authenticated;

ALTER TABLE public.parties ADD COLUMN organization_id uuid;
ALTER TABLE public.inventory_stock ADD COLUMN warehouse_id uuid REFERENCES public.scanner_warehouses(id);
ALTER TABLE public.inward_batches ADD COLUMN warehouse_id uuid REFERENCES public.scanner_warehouses(id);
ALTER TABLE public.dispatch_sessions ADD COLUMN warehouse_id uuid REFERENCES public.scanner_warehouses(id);

CREATE TABLE public.inward_receipt_lines (
  batch_id uuid NOT NULL REFERENCES public.inward_batches(id),
  stock_id uuid NOT NULL REFERENCES public.inventory_stock(id),
  serial_raw text NOT NULL,
  brand text NOT NULL,
  item_type text NOT NULL,
  capacity text NOT NULL,
  dcr_type text NOT NULL,
  PRIMARY KEY (batch_id, stock_id)
);
CREATE TABLE public.inward_receipt_requests (
  actor uuid NOT NULL,
  event_id uuid NOT NULL,
  request jsonb NOT NULL,
  batch_id uuid REFERENCES public.inward_batches(id),
  PRIMARY KEY (actor, event_id)
);
ALTER TABLE public.inward_receipt_lines ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inward_receipt_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.inward_receipt_lines, public.inward_receipt_requests FROM PUBLIC, anon, authenticated;

-- Existing grants are preserved. RLS keeps direct legacy writes unscoped.
DROP POLICY IF EXISTS "Public access for inward_batches" ON public.inward_batches;
CREATE POLICY legacy_inward_header ON public.inward_batches FOR ALL
  USING (warehouse_id IS NULL) WITH CHECK (warehouse_id IS NULL);
DROP POLICY IF EXISTS "Public access for dispatch_sessions" ON public.dispatch_sessions;
CREATE POLICY legacy_dispatch_header ON public.dispatch_sessions FOR ALL
  USING (warehouse_id IS NULL) WITH CHECK (warehouse_id IS NULL);
DROP POLICY IF EXISTS "Public access for dispatch_items" ON public.dispatch_items;
CREATE POLICY legacy_dispatch_lines ON public.dispatch_items FOR ALL
  USING (EXISTS (SELECT 1 FROM public.dispatch_sessions s WHERE s.id = session_id AND s.warehouse_id IS NULL))
  WITH CHECK (EXISTS (SELECT 1 FROM public.dispatch_sessions s WHERE s.id = session_id AND s.warehouse_id IS NULL));
DROP POLICY IF EXISTS "Public access for inventory_stock" ON public.inventory_stock;
CREATE POLICY legacy_stock ON public.inventory_stock FOR ALL
  USING (warehouse_id IS NULL) WITH CHECK (warehouse_id IS NULL);
CREATE POLICY member_stock ON public.inventory_stock FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.scanner_memberships m WHERE m.warehouse_id = inventory_stock.warehouse_id));
DROP POLICY IF EXISTS "Public access for parties" ON public.parties;
CREATE POLICY legacy_parties ON public.parties FOR ALL
  USING (organization_id IS NULL) WITH CHECK (organization_id IS NULL);
CREATE POLICY member_parties ON public.parties FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.scanner_warehouses w WHERE w.organization_id = parties.organization_id));

CREATE FUNCTION public.commit_inward_batch(
  p_client_event_id uuid, p_warehouse_id uuid, p_supplier_id uuid,
  p_challan_no text, p_items jsonb
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_org uuid;
  v_supplier text;
  v_batch uuid;
  v_items integer;
  v_request jsonb := jsonb_build_array(p_warehouse_id, p_supplier_id, p_challan_no, p_items);
  v_previous jsonb;
BEGIN
  SELECT w.organization_id INTO v_org
  FROM public.scanner_memberships m JOIN public.scanner_warehouses w ON w.id = m.warehouse_id
  WHERE m.user_id = v_actor AND w.id = p_warehouse_id AND m.can_receive;
  IF NOT FOUND THEN RAISE EXCEPTION 'Inward warehouse access denied' USING ERRCODE = '42501'; END IF;
  IF p_client_event_id IS NULL OR jsonb_typeof(p_items) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Retry ID and receipt items are required' USING ERRCODE = '22023';
  END IF;
  v_items := jsonb_array_length(p_items);
  IF v_items = 0 OR EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_items) i
    WHERE nullif(regexp_replace(trim(i->>'serial_raw'), '[[:space:]_-]', '', 'g'), '') IS NULL
      OR nullif(trim(i->>'brand'), '') IS NULL
  ) THEN RAISE EXCEPTION 'Receipt serial and brand required' USING ERRCODE = '22023'; END IF;
  INSERT INTO public.inward_receipt_requests(actor,event_id,request)
  VALUES (v_actor,p_client_event_id,v_request) ON CONFLICT DO NOTHING;
  SELECT request,batch_id INTO v_previous,v_batch FROM public.inward_receipt_requests
    WHERE actor=v_actor AND event_id=p_client_event_id FOR UPDATE;
  IF v_previous IS DISTINCT FROM v_request THEN
    RAISE EXCEPTION 'Retry ID already used for another receipt' USING ERRCODE = '22023';
  END IF;
  IF v_batch IS NOT NULL THEN
    RETURN jsonb_build_object('batch_id',v_batch,'total_items',v_items);
  END IF;
  SELECT name INTO v_supplier FROM public.parties
    WHERE id=p_supplier_id AND organization_id=v_org AND type='SUPPLIER';
  IF NOT FOUND THEN RAISE EXCEPTION 'Supplier outside receipt organization' USING ERRCODE='22023'; END IF;

  INSERT INTO public.inward_batches(supplier_name,challan_no,total_items,warehouse_id)
  VALUES (v_supplier,p_challan_no,v_items,p_warehouse_id) RETURNING id INTO v_batch;
  WITH stock AS (
    INSERT INTO public.inventory_stock(serial_normalized,serial_raw,brand,item_type,
      wattage_or_capacity,wattage_wp,dcr_type,inward_supplier,inward_challan,warehouse_id)
    SELECT upper(regexp_replace(trim(i->>'serial_raw'),'[[:space:]_-]','','g')),
      i->>'serial_raw',i->>'brand',i->>'item_type',i->>'wattage_or_capacity',
      coalesce((i->>'wattage_wp')::integer,550),i->>'dcr_type',v_supplier,p_challan_no,p_warehouse_id
    FROM jsonb_array_elements(p_items) i
    RETURNING id,serial_raw,brand,item_type,wattage_or_capacity,dcr_type
  )
  INSERT INTO public.inward_receipt_lines
    (batch_id,stock_id,serial_raw,brand,item_type,capacity,dcr_type)
  SELECT v_batch,id,serial_raw,brand,item_type,wattage_or_capacity,dcr_type FROM stock;
  UPDATE public.inward_receipt_requests SET batch_id=v_batch
    WHERE actor=v_actor AND event_id=p_client_event_id;
  RETURN jsonb_build_object('batch_id',v_batch,'total_items',v_items);
END;
$$;
REVOKE ALL ON FUNCTION public.commit_inward_batch(uuid,uuid,uuid,text,jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.commit_inward_batch(uuid,uuid,uuid,text,jsonb) TO authenticated;
COMMIT;
