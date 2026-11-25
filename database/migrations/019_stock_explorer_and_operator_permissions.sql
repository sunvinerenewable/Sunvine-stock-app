BEGIN;

-- 1. Operator Permission for Stock Explorer
ALTER TABLE public.scanner_users 
ADD COLUMN IF NOT EXISTS can_view_stock BOOLEAN NOT NULL DEFAULT FALSE;

-- Super admin always has can_view_stock = TRUE
UPDATE public.scanner_users 
SET can_view_stock = TRUE 
WHERE role = 'super_admin';

ALTER TABLE public.scanner_users 
DROP CONSTRAINT IF EXISTS chk_super_admin_stock_perm;

ALTER TABLE public.scanner_users 
ADD CONSTRAINT chk_super_admin_stock_perm 
CHECK (role <> 'super_admin' OR can_view_stock = TRUE);

-- 2. Operator Attribution on Inward Batches & Stock
ALTER TABLE public.inward_batches 
ADD COLUMN IF NOT EXISTS operator_id UUID REFERENCES auth.users(id),
ADD COLUMN IF NOT EXISTS operator_email TEXT;

ALTER TABLE public.inventory_stock 
ADD COLUMN IF NOT EXISTS operator_id UUID REFERENCES auth.users(id),
ADD COLUMN IF NOT EXISTS operator_email TEXT;

-- 3. Update commit_inward_batch to store operator identity
CREATE OR REPLACE FUNCTION public.commit_inward_batch(
  p_client_event_id uuid, p_supplier_id uuid,
  p_challan_no text, p_items jsonb, p_vehicle_no text DEFAULT NULL, p_batch_code text DEFAULT NULL, p_remarks text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_actor_email text;
  v_supplier text;
  v_batch uuid;
  v_items integer;
  v_request jsonb := jsonb_build_array(NULL::uuid, p_supplier_id, p_challan_no, p_items,p_vehicle_no,p_batch_code,p_remarks);
  v_previous jsonb;
BEGIN
  IF NOT public.scanner_signed_in() THEN RAISE EXCEPTION 'Sign in required' USING ERRCODE='42501'; END IF;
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
  IF v_previous IS DISTINCT FROM v_request AND NOT (
    jsonb_array_length(v_previous)=4 AND v_batch IS NOT NULL
    AND v_previous->1 IS NOT DISTINCT FROM v_request->1
    AND v_previous->2 IS NOT DISTINCT FROM v_request->2
    AND v_previous->3 IS NOT DISTINCT FROM v_request->3
  ) THEN
    RAISE EXCEPTION 'Retry ID already used for another receipt' USING ERRCODE = '22023';
  END IF;
  IF v_batch IS NOT NULL THEN
    RETURN jsonb_build_object('batch_id',v_batch,'total_items',v_items);
  END IF;
  SELECT name INTO v_supplier FROM public.parties
    WHERE id=p_supplier_id AND type='SUPPLIER';
  IF p_supplier_id IS NULL THEN v_supplier := 'Direct Inward'; ELSIF NOT FOUND THEN RAISE EXCEPTION 'Select a valid supplier' USING ERRCODE='22023'; END IF;

  SELECT email INTO v_actor_email FROM public.scanner_users WHERE id = v_actor;

  INSERT INTO public.inward_batches(supplier_name,challan_no,total_items,vehicle_no,batch_code,remarks,operator_id,operator_email)
  VALUES (v_supplier,p_challan_no,v_items,p_vehicle_no,p_batch_code,p_remarks,v_actor,v_actor_email) RETURNING id INTO v_batch;
  WITH stock AS (
    INSERT INTO public.inventory_stock(serial_normalized,serial_raw,brand,item_type,
      wattage_or_capacity,wattage_wp,dcr_type,inward_supplier,inward_challan,operator_id,operator_email)
    SELECT upper(regexp_replace(trim(i->>'serial_raw'),'[[:space:]_-]','','g')),
      i->>'serial_raw',i->>'brand',i->>'item_type',i->>'wattage_or_capacity',
      coalesce((i->>'wattage_wp')::integer,550),i->>'dcr_type',v_supplier,p_challan_no,v_actor,v_actor_email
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
REVOKE ALL ON FUNCTION public.commit_inward_batch(uuid,uuid,text,jsonb,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.commit_inward_batch(uuid,uuid,text,jsonb,text,text,text) TO authenticated;

-- 4. RPC & Policies to grant/revoke operator Stock Explorer permission (Super Admin only)
CREATE OR REPLACE FUNCTION public.set_operator_stock_permission(
  p_operator_id uuid,
  p_can_view boolean
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_catalog
AS $$
DECLARE
  v_caller_role text;
BEGIN
  IF NOT public.scanner_signed_in() THEN 
    RAISE EXCEPTION 'Sign in required' USING ERRCODE = '42501'; 
  END IF;

  SELECT role INTO v_caller_role
  FROM public.scanner_users
  WHERE id = auth.uid() AND active = true;

  IF v_caller_role <> 'super_admin' THEN
    RAISE EXCEPTION 'Administrator access required.' USING ERRCODE = '42501';
  END IF;

  UPDATE public.scanner_users
  SET can_view_stock = p_can_view
  WHERE id = p_operator_id AND role <> 'super_admin';

  RETURN true;
END;
$$;

REVOKE ALL ON FUNCTION public.set_operator_stock_permission(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_operator_stock_permission(uuid, boolean) TO authenticated;

COMMIT;

