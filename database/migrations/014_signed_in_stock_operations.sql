BEGIN;
CREATE OR REPLACE FUNCTION public.scanner_signed_in() RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT auth.uid() IS NOT NULL AND NOT coalesce((nullif(current_setting('request.jwt.claims',true),'')::jsonb->>'is_anonymous')::boolean,false)
$$;
REVOKE ALL ON public.inventory_stock FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.inventory_stock TO authenticated;
DROP POLICY IF EXISTS staff_read ON public.inventory_stock;
CREATE POLICY staff_read ON public.inventory_stock FOR SELECT TO authenticated USING(public.scanner_signed_in());
REVOKE ALL ON public.inward_batches FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.inward_batches TO authenticated;
DROP POLICY IF EXISTS staff_read ON public.inward_batches;
CREATE POLICY staff_read ON public.inward_batches FOR SELECT TO authenticated USING(public.scanner_signed_in());
REVOKE ALL ON public.dispatch_sessions FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.dispatch_sessions TO authenticated;
DROP POLICY IF EXISTS staff_read ON public.dispatch_sessions;
CREATE POLICY staff_read ON public.dispatch_sessions FOR SELECT TO authenticated USING(public.scanner_signed_in());
REVOKE ALL ON public.dispatch_items FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.dispatch_items TO authenticated;
DROP POLICY IF EXISTS staff_read ON public.dispatch_items;
CREATE POLICY staff_read ON public.dispatch_items FOR SELECT TO authenticated USING(public.scanner_signed_in());
REVOKE ALL ON public.parties FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.parties TO authenticated;
DROP POLICY IF EXISTS staff_read ON public.parties;
CREATE POLICY staff_read ON public.parties FOR SELECT TO authenticated USING(public.scanner_signed_in());
REVOKE ALL ON public.brands FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.brands TO authenticated;
DROP POLICY IF EXISTS staff_read ON public.brands;
CREATE POLICY staff_read ON public.brands FOR SELECT TO authenticated USING(public.scanner_signed_in());
DROP POLICY IF EXISTS legacy_stock ON public.inventory_stock;
DROP POLICY IF EXISTS member_stock ON public.inventory_stock;
DROP POLICY IF EXISTS legacy_inward_header ON public.inward_batches;
DROP POLICY IF EXISTS legacy_dispatch_header ON public.dispatch_sessions;
DROP POLICY IF EXISTS member_dispatch_header ON public.dispatch_sessions;
DROP POLICY IF EXISTS legacy_dispatch_lines ON public.dispatch_items;
DROP POLICY IF EXISTS member_dispatch_lines ON public.dispatch_items;
DROP POLICY IF EXISTS legacy_parties ON public.parties;
DROP POLICY IF EXISTS member_parties ON public.parties;
DROP POLICY IF EXISTS "Public access for brands" ON public.brands;
GRANT INSERT(name,type,phone,city) ON public.parties TO authenticated;
DROP POLICY IF EXISTS staff_add_party ON public.parties;
CREATE POLICY staff_add_party ON public.parties FOR INSERT TO authenticated WITH CHECK(public.scanner_signed_in());
CREATE OR REPLACE FUNCTION public.commit_inward_batch(
  p_client_event_id uuid, p_supplier_id uuid,
  p_challan_no text, p_items jsonb, p_vehicle_no text DEFAULT NULL, p_batch_code text DEFAULT NULL, p_remarks text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
  v_actor uuid := auth.uid();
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

  INSERT INTO public.inward_batches(supplier_name,challan_no,total_items,vehicle_no,batch_code,remarks)
  VALUES (v_supplier,p_challan_no,v_items,p_vehicle_no,p_batch_code,p_remarks) RETURNING id INTO v_batch;
  WITH stock AS (
    INSERT INTO public.inventory_stock(serial_normalized,serial_raw,brand,item_type,
      wattage_or_capacity,wattage_wp,dcr_type,inward_supplier,inward_challan)
    SELECT upper(regexp_replace(trim(i->>'serial_raw'),'[[:space:]_-]','','g')),
      i->>'serial_raw',i->>'brand',i->>'item_type',i->>'wattage_or_capacity',
      coalesce((i->>'wattage_wp')::integer,550),i->>'dcr_type',v_supplier,p_challan_no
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

CREATE OR REPLACE FUNCTION public.commit_outward_dispatch_core(
    p_party_name   TEXT,
    p_challan_no   TEXT,
    p_vehicle_no   TEXT,
    p_session_id   TEXT,
    p_items        JSONB   -- Array of objects: [{ "serial_raw": "...", "brand": "..." }]
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER SET search_path=pg_catalog
AS $$
DECLARE
    v_today        TEXT := TO_CHAR(CURRENT_DATE, 'YYYY-MM-DD');
    v_now          TIMESTAMPTZ := NOW();
    v_panels       INTEGER := 0;
    v_inverters    INTEGER := 0;
    v_item         JSONB;
    v_norm         TEXT;
    v_stock_row    RECORD;
    v_session_id   TEXT := p_session_id;
BEGIN
    IF p_party_name IS NULL OR TRIM(p_party_name) = '' THEN
        RAISE EXCEPTION 'Customer party name is required';
    END IF;

    IF p_items IS NULL OR jsonb_array_length(p_items) = 0 THEN
        RAISE EXCEPTION 'At least one item is required for outward dispatch';
    END IF;

    -- Fallback session ID if not provided
    IF v_session_id IS NULL OR TRIM(v_session_id) = '' THEN
        v_session_id := 'DSP-' || TO_CHAR(v_now, 'YYYYMMDD') || '-' || LPAD((EXTRACT(EPOCH FROM v_now)::BIGINT % 100000)::TEXT, 5, '0');
    END IF;

    IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_items) i GROUP BY i->>'serial_raw',i->>'brand' HAVING count(*)>1) THEN RAISE EXCEPTION 'Duplicate dispatch line' USING ERRCODE='22023'; END IF;
    -- 1. Validation loop: check existence and AVAILABLE status for all items before any writes
    FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
        -- Normalize serial: uppercase, remove spaces, hyphens, underscores
        v_norm := UPPER(REGEXP_REPLACE(TRIM(v_item->>'serial_raw'), '[\s\-_]', '', 'g'));

        SELECT * INTO v_stock_row
        FROM public.inventory_stock
        WHERE serial_raw = v_item->>'serial_raw' AND brand = v_item->>'brand' FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Serial % is not found in inward inventory.', (v_item->>'serial_raw');
        END IF;

        IF v_stock_row.status != 'AVAILABLE' THEN
            RAISE EXCEPTION 'Serial % is already % (Dispatched to: %, Date: %). Cannot dispatch again.',
                v_stock_row.serial_raw,
                v_stock_row.status,
                COALESCE(v_stock_row.outward_party, 'Unknown'),
                COALESCE(v_stock_row.outward_date, 'Unknown');
        END IF;

        IF v_stock_row.item_type = 'PANEL' THEN
            v_panels := v_panels + 1;
        ELSE
            v_inverters := v_inverters + 1;
        END IF;
    END LOOP;

    -- 2. Insert dispatch session
    INSERT INTO public.dispatch_sessions (
        id,
        party_name,
        dispatch_date,
        challan_no,
        vehicle_no,
        total_panels,
        total_inverters,
        created_at
    ) VALUES (
        v_session_id,
        p_party_name,
        v_today,
        p_challan_no,
        p_vehicle_no,
        v_panels,
        v_inverters,
        v_now
    );

    -- 3. Insert dispatch items and update inventory_stock to DISPATCHED
    FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
        v_norm := UPPER(REGEXP_REPLACE(TRIM(v_item->>'serial_raw'), '[\s\-_]', '', 'g'));

        SELECT * INTO v_stock_row
        FROM public.inventory_stock
        WHERE serial_raw = v_item->>'serial_raw' AND brand = v_item->>'brand' FOR UPDATE;

        INSERT INTO public.dispatch_items (
            session_id,
            serial_normalized,
            serial_raw,
            item_type,
            brand,
            wattage_or_capacity,
            dcr_type,
            scanned_at
        ) VALUES (
            v_session_id,
            v_stock_row.serial_normalized,
            v_stock_row.serial_raw,
            v_stock_row.item_type,
            v_stock_row.brand,
            v_stock_row.wattage_or_capacity,
            v_stock_row.dcr_type,
            v_now
        );

        UPDATE public.inventory_stock SET
            status          = 'DISPATCHED',
            outward_date    = v_today,
            outward_party   = p_party_name,
            outward_challan = p_challan_no,
            outward_vehicle = p_vehicle_no,
            updated_at      = v_now
        WHERE id = v_stock_row.id;
    END LOOP;

    RETURN jsonb_build_object(
        'id', v_session_id,
        'party_name', p_party_name,
        'dispatch_date', v_today,
        'challan_no', p_challan_no,
        'vehicle_no', p_vehicle_no,
        'total_panels', v_panels,
        'total_inverters', v_inverters,
        'created_at', v_now
    );
END;
$$;
-- Some installations skipped 007. Existing receipts and dispatches stay intact.
REVOKE ALL ON FUNCTION public.commit_outward_dispatch_core(text,text,text,text,jsonb) FROM PUBLIC,anon,authenticated;
CREATE TABLE IF NOT EXISTS public.scoped_dispatch_requests(
  actor uuid NOT NULL,event_id uuid NOT NULL,request jsonb NOT NULL,
  result jsonb,PRIMARY KEY(actor,event_id)
);
ALTER TABLE public.scoped_dispatch_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.scoped_dispatch_requests FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.commit_scoped_outward_dispatch(
  p_client_event_id uuid, p_party_name text, p_challan_no text,
  p_vehicle_no text, p_items jsonb, p_session_id text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_id text := coalesce(nullif(trim(p_session_id),''),'DSP-'||p_client_event_id::text);
  v_request jsonb := jsonb_build_array(p_party_name,p_challan_no,p_vehicle_no,p_items,p_session_id);
  v_saved public.scoped_dispatch_requests%ROWTYPE;
  v_result jsonb;
BEGIN
  IF NOT public.scanner_signed_in() THEN RAISE EXCEPTION 'Sign in required' USING ERRCODE='42501'; END IF;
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
    RETURN v_saved.result;
  END IF;
  PERFORM s.id FROM public.inventory_stock s
  WHERE s.serial_normalized IN (
    SELECT upper(regexp_replace(trim(i->>'serial_raw'),'[[:space:]_-]','','g'))
    FROM jsonb_array_elements(p_items) i
  ) ORDER BY s.id FOR UPDATE;

  v_result := public.commit_outward_dispatch_core(trim(p_party_name),p_challan_no,p_vehicle_no,v_id,p_items);

  UPDATE public.scoped_dispatch_requests SET result=v_result
    WHERE actor=v_actor AND event_id=p_client_event_id;
  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.commit_scoped_outward_dispatch(uuid,text,text,text,jsonb,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.commit_scoped_outward_dispatch(uuid,text,text,text,jsonb,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.master_excel_snapshot(
  p_preview boolean, p_from date DEFAULT NULL,
  p_to date DEFAULT NULL, p_brand text DEFAULT NULL, p_serial text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
  v_result jsonb;
BEGIN
  IF NOT public.scanner_signed_in() THEN RAISE EXCEPTION 'Sign in required' USING ERRCODE='42501'; END IF;
  WITH receipts AS (
    SELECT b.*, EXISTS (SELECT 1 FROM public.inward_receipt_lines l WHERE l.batch_id=b.id) AS verified
    FROM public.inward_batches b
  ), dispatches AS (
    SELECT s.*, s.total_panels+s.total_inverters=(SELECT count(*) FROM public.dispatch_items i WHERE i.session_id=s.id) AS verified
    FROM public.dispatch_sessions s
  ), matching_receipts AS (
    SELECT b.id, b.batch_date AS date, b.supplier_name, b.remarks, (SELECT w.name FROM public.scanner_warehouses w WHERE w.id=b.warehouse_id) AS warehouse_name, to_jsonb(b)->>'pallet_id' AS pallet_id,
      ARRAY[to_jsonb(b)->>'invoice_no', CASE WHEN count(DISTINCT l.item_type)=1 THEN min(l.item_type) END,
        CASE WHEN count(DISTINCT l.brand)=1 THEN min(l.brand) END,
        CASE WHEN count(DISTINCT l.capacity)=1 THEN min(l.capacity) END,
        CASE WHEN count(DISTINCT l.dcr_type)=1 THEN min(l.dcr_type) END] AS metadata,
      count(*) AS qty
    FROM receipts b JOIN public.inward_receipt_lines l ON l.batch_id=b.id
    WHERE (p_from IS NULL OR b.batch_date>=p_from::text)
      AND (p_to IS NULL OR b.batch_date<=p_to::text)
      AND (p_brand IS NULL OR l.brand=p_brand)
      AND (p_serial IS NULL OR l.serial_raw=p_serial)
    GROUP BY b.id,b.batch_date,b.supplier_name,b.remarks,b.warehouse_id,to_jsonb(b)
  ), unlinked_stock AS (
    SELECT s.id,s.serial_raw,s.inward_date AS date,s.inward_supplier AS supplier_name,
      s.warehouse_id,s.item_type,s.brand,s.wattage_or_capacity,s.dcr_type,
      (row_number() OVER (
        PARTITION BY s.inward_date,s.inward_supplier,s.warehouse_id,s.item_type,
                     s.brand,s.wattage_or_capacity,s.dcr_type
        ORDER BY s.id
      )-1)/85 AS chunk
    FROM public.inventory_stock s
    WHERE true
      AND NOT EXISTS (SELECT 1 FROM public.inward_receipt_lines l WHERE l.stock_id=s.id)
      AND (p_from IS NULL OR s.inward_date>=p_from::text)
      AND (p_to IS NULL OR s.inward_date<=p_to::text)
      AND (p_brand IS NULL OR s.brand=p_brand)
      AND (p_serial IS NULL OR s.serial_raw=p_serial)
  ), unlinked_groups AS (
    SELECT s.date,min(s.id::text) AS sort_id,
      ARRAY[s.supplier_name,NULL::text,s.item_type,s.brand,s.wattage_or_capacity,s.dcr_type] AS metadata,
      w.name AS warehouse_name,count(*) AS qty,array_agg(s.serial_raw ORDER BY s.id) AS serials
    FROM unlinked_stock s
    LEFT JOIN public.scanner_warehouses w ON w.id=s.warehouse_id
    GROUP BY s.date,s.supplier_name,s.warehouse_id,w.name,s.item_type,s.brand,
             s.wattage_or_capacity,s.dcr_type,s.chunk
  ), matching_dispatches AS (
    SELECT s.id,s.dispatch_date AS date, to_jsonb(s)->>'remarks' AS remarks,
      CASE WHEN count(DISTINCT i.brand)=1 THEN min(i.brand) END AS brand,
      CASE WHEN count(DISTINCT i.wattage_or_capacity)=1 THEN min(i.wattage_or_capacity) END AS capacity,
      ARRAY[s.party_name,s.challan_no,to_jsonb(s)->>'order_file_id',to_jsonb(s)->>'dealer_installer',s.vehicle_no,
        CASE WHEN count(DISTINCT i.item_type)=1 THEN min(i.item_type) END] AS metadata,
      count(*) AS qty
    FROM dispatches s JOIN public.dispatch_items i ON i.session_id=s.id
    WHERE s.verified AND (p_from IS NULL OR s.dispatch_date>=p_from::text)
      AND (p_to IS NULL OR s.dispatch_date<=p_to::text)
      AND (p_brand IS NULL OR i.brand=p_brand)
      AND (p_serial IS NULL OR i.serial_raw=p_serial)
    GROUP BY s.id,s.dispatch_date,s.party_name,s.challan_no,s.vehicle_no,to_jsonb(s)
  ), limits AS (
    SELECT (SELECT count(*) FROM matching_receipts) + (SELECT count(*) FROM unlinked_groups) AS inward_columns,
           (SELECT count(*) FROM matching_dispatches) AS outward_columns,
           (SELECT coalesce(sum(qty),0) FROM matching_receipts) + (SELECT coalesce(sum(qty),0) FROM unlinked_groups)
           + (SELECT coalesce(sum(qty),0) FROM matching_dispatches) AS serials,
           greatest(coalesce((SELECT max(qty) FROM matching_receipts),0),
                    coalesce((SELECT max(qty) FROM matching_dispatches),0)) AS max_rows
  )
  SELECT jsonb_build_object(
    'inward_columns',inward_columns,'outward_columns',outward_columns,
    'over_limit',greatest(inward_columns,outward_columns)>16383 OR max_rows>1048564,
    'estimated_bytes',8192+serials*12+(inward_columns+outward_columns)*180,
    'verified_from',(SELECT min(batch_date) FROM receipts b
      WHERE EXISTS (SELECT 1 FROM public.inward_receipt_requests r WHERE r.batch_id=b.id)),
    'verified_to',(SELECT max(batch_date) FROM receipts WHERE verified),
    'excluded_receipts',(SELECT count(*) FROM receipts WHERE NOT verified),
    'excluded_receipts_from',(SELECT min(batch_date) FROM receipts WHERE NOT verified),
    'excluded_receipts_to',(SELECT max(batch_date) FROM receipts WHERE NOT verified),
    'excluded_receipt_serials',(SELECT coalesce(sum(total_items),0) FROM receipts WHERE NOT verified),
    'unlinked_inward_serials',(SELECT coalesce(sum(qty),0) FROM unlinked_groups),
    'excluded_dispatches',(SELECT count(*) FROM dispatches WHERE verified IS NOT TRUE),
    'inward',CASE WHEN NOT p_preview AND greatest(inward_columns,outward_columns)<=16383 AND max_rows<=1048564 THEN
      coalesce((SELECT jsonb_agg(row_data ORDER BY date,sort_id) FROM (
        SELECT m.date,m.id::text AS sort_id,jsonb_build_object(
          'date',m.date,'metadata',ARRAY[m.supplier_name]||m.metadata,'remarks',m.remarks,
          'pallet_id',m.pallet_id,'warehouse_name',m.warehouse_name,
          'serials',(SELECT jsonb_agg(l.serial_raw ORDER BY l.stock_id)
            FROM public.inward_receipt_lines l
            WHERE l.batch_id=m.id AND (p_brand IS NULL OR l.brand=p_brand)
              AND (p_serial IS NULL OR l.serial_raw=p_serial))
        ) AS row_data
        FROM matching_receipts m
        UNION ALL
        SELECT g.date,g.sort_id,jsonb_build_object(
          'date',g.date,'metadata',g.metadata,'warehouse_name',g.warehouse_name,
          'remarks','Legacy stock - receipt link unavailable','serials',g.serials
        )
        FROM unlinked_groups g
      ) entries),'[]'::jsonb) END,
    'outward',CASE WHEN NOT p_preview AND greatest(inward_columns,outward_columns)<=16383 AND max_rows<=1048564 THEN
      coalesce((SELECT jsonb_agg(jsonb_build_object('date',m.date,'metadata',m.metadata,'remarks',m.remarks,'brand',m.brand,'capacity',m.capacity,
        'serials',(SELECT jsonb_agg(i.serial_raw ORDER BY i.scanned_at,i.id) FROM public.dispatch_items i
          WHERE i.session_id=m.id AND (p_brand IS NULL OR i.brand=p_brand) AND (p_serial IS NULL OR i.serial_raw=p_serial)))
        ORDER BY m.date,m.id) FROM matching_dispatches m),'[]'::jsonb) END
  ) INTO v_result FROM limits;
  RETURN v_result;
END;
$$;
REVOKE ALL ON FUNCTION public.master_excel_snapshot(boolean,date,date,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.master_excel_snapshot(boolean,date,date,text,text) TO authenticated;



DROP FUNCTION IF EXISTS public.master_excel_snapshot(uuid,boolean,date,date,text,text);
DROP FUNCTION IF EXISTS public.commit_inward_batch(uuid,uuid,uuid,text,jsonb);
DROP FUNCTION IF EXISTS public.commit_outward_dispatch_atomic(text,text,text,text,jsonb);
DROP FUNCTION IF EXISTS public.scanner_shared_stock();
DROP FUNCTION IF EXISTS public.scanner_set_shared_staff_access(uuid,boolean);
DROP TABLE IF EXISTS public.scanner_shared_stock_config;
DROP POLICY IF EXISTS member_warehouses ON public.scanner_warehouses;
REVOKE ALL ON public.scanner_warehouses FROM PUBLIC,anon,authenticated;
DROP TABLE IF EXISTS public.scanner_memberships;
ALTER TABLE public.inventory_stock DROP CONSTRAINT IF EXISTS inventory_stock_serial_normalized_key;
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'inventory_stock_brand_serial_raw_key'
  ) THEN
    ALTER TABLE public.inventory_stock ADD CONSTRAINT inventory_stock_brand_serial_raw_key UNIQUE(brand,serial_raw);
  END IF;
END $$;
CREATE TABLE IF NOT EXISTS public.stock_return_requests (
  actor uuid NOT NULL, event_id uuid NOT NULL, request jsonb NOT NULL,
  result jsonb, PRIMARY KEY(actor,event_id)
);
ALTER TABLE public.stock_return_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.stock_return_requests FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.record_stock_return(p_client_event_id uuid,p_serial_raw text,p_brand text,p_disposition text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
  v_request jsonb := jsonb_build_array(p_serial_raw,p_brand,p_disposition);
  v_saved public.stock_return_requests%ROWTYPE;
  v_status text;
BEGIN
  IF NOT public.scanner_signed_in() THEN RAISE EXCEPTION 'Sign in required' USING ERRCODE='42501'; END IF;
  IF p_disposition IS NOT NULL AND p_disposition NOT IN ('AVAILABLE','DAMAGED') THEN RAISE EXCEPTION 'Invalid inspection' USING ERRCODE='22023'; END IF;
  INSERT INTO public.stock_return_requests(actor,event_id,request) VALUES(auth.uid(),p_client_event_id,v_request) ON CONFLICT DO NOTHING;
  SELECT * INTO STRICT v_saved FROM public.stock_return_requests WHERE actor=auth.uid() AND event_id=p_client_event_id FOR UPDATE;
  IF v_saved.request<>v_request THEN RAISE EXCEPTION 'Retry ID conflict' USING ERRCODE='22023'; END IF;
  IF v_saved.result IS NOT NULL THEN RETURN v_saved.result; END IF;
  UPDATE public.inventory_stock SET status=coalesce(p_disposition,'QUARANTINED'),updated_at=now()
  WHERE serial_raw=p_serial_raw AND brand=p_brand AND status=CASE WHEN p_disposition IS NULL THEN 'DISPATCHED' ELSE 'QUARANTINED' END RETURNING status INTO v_status;
  IF NOT FOUND THEN RAISE EXCEPTION 'Stock status does not allow this movement' USING ERRCODE='22023'; END IF;
  UPDATE public.stock_return_requests SET result=jsonb_build_object('status',v_status) WHERE actor=auth.uid() AND event_id=p_client_event_id;
  RETURN jsonb_build_object('status',v_status);
END;
$$;
REVOKE ALL ON FUNCTION public.record_stock_return(uuid,text,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.record_stock_return(uuid,text,text,text) TO authenticated;
COMMIT;
