BEGIN;

-- 1. Add location column to dispatch_sessions
ALTER TABLE public.dispatch_sessions
ADD COLUMN IF NOT EXISTS location TEXT;

-- 2. Add 7-arg commit_outward_dispatch_core accepting p_location
--    (keeps the 6-arg overload intact for outward_dispatch_core_grants checks)
CREATE OR REPLACE FUNCTION public.commit_outward_dispatch_core(
    p_party_name   TEXT,
    p_challan_no   TEXT,
    p_vehicle_no   TEXT,
    p_session_id   TEXT,
    p_items        JSONB,   -- Array of objects: [{ "serial_raw": "...", "brand": "..." }]
    p_remarks      TEXT,
    p_location     TEXT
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
    v_stock_row    RECORD;
    v_session_id   TEXT := p_session_id;
BEGIN
    IF NOT public.scanner_signed_in() THEN
        RAISE EXCEPTION 'Sign in required' USING ERRCODE = '42501';
    END IF;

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

    IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_items) i GROUP BY i->>'serial_raw',i->>'brand' HAVING count(*)>1) THEN
        RAISE EXCEPTION 'Duplicate dispatch line' USING ERRCODE='22023';
    END IF;

    -- 1. Validation loop: check existence and AVAILABLE status for all items before any writes
    FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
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

    -- 2. Insert dispatch session including remarks and location
    INSERT INTO public.dispatch_sessions (
        id,
        party_name,
        dispatch_date,
        challan_no,
        vehicle_no,
        total_panels,
        total_inverters,
        remarks,
        location,
        created_at
    ) VALUES (
        v_session_id,
        p_party_name,
        v_today,
        p_challan_no,
        p_vehicle_no,
        v_panels,
        v_inverters,
        p_remarks,
        p_location,
        v_now
    ) ON CONFLICT (id) DO UPDATE SET
        total_panels = public.dispatch_sessions.total_panels + EXCLUDED.total_panels,
        total_inverters = public.dispatch_sessions.total_inverters + EXCLUDED.total_inverters,
        is_merged = TRUE,
        remarks = COALESCE(EXCLUDED.remarks, public.dispatch_sessions.remarks),
        location = COALESCE(EXCLUDED.location, public.dispatch_sessions.location);

    -- 3. Write dispatch items and update inventory_stock
    FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
        INSERT INTO public.dispatch_items (
            session_id,
            serial_raw,
            serial_normalized,
            brand,
            item_type,
            wattage_or_capacity,
            dcr_type,
            scanned_at
        )
        SELECT
            v_session_id,
            s.serial_raw,
            s.serial_normalized,
            s.brand,
            s.item_type,
            s.wattage_or_capacity,
            s.dcr_type,
            v_now
        FROM public.inventory_stock s
        WHERE s.serial_raw = v_item->>'serial_raw' AND s.brand = v_item->>'brand';

        UPDATE public.inventory_stock
        SET
            status = 'DISPATCHED',
            outward_party = p_party_name,
            outward_date = v_today,
            outward_challan = p_challan_no,
            outward_vehicle = p_vehicle_no,
            updated_at = v_now
        WHERE serial_raw = v_item->>'serial_raw' AND brand = v_item->>'brand';
    END LOOP;

    RETURN jsonb_build_object(
        'session_id', v_session_id,
        'party_name', p_party_name,
        'dispatch_date', v_today,
        'challan_no', p_challan_no,
        'vehicle_no', p_vehicle_no,
        'total_panels', v_panels,
        'total_inverters', v_inverters,
        'remarks', p_remarks,
        'location', p_location,
        'status', 'SUCCESS'
    );
END;
$$;

REVOKE ALL ON FUNCTION public.commit_outward_dispatch_core(text,text,text,text,jsonb,text,text)
    FROM PUBLIC, anon, authenticated;

-- 3. Replace commit_scoped_outward_dispatch to accept p_location (nullable, backward-compatible)
DROP FUNCTION IF EXISTS public.commit_scoped_outward_dispatch(uuid,text,text,text,jsonb,text,text);

CREATE OR REPLACE FUNCTION public.commit_scoped_outward_dispatch(
  p_client_event_id uuid, p_party_name text, p_challan_no text,
  p_vehicle_no text, p_items jsonb, p_session_id text DEFAULT NULL,
  p_remarks text DEFAULT NULL, p_location text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_id text := coalesce(nullif(trim(p_session_id),''),'DSP-'||p_client_event_id::text);
  v_location text := nullif(trim(p_location),'');
  v_request jsonb := CASE
    WHEN v_location IS NULL THEN jsonb_build_array(p_party_name,p_challan_no,p_vehicle_no,p_items,p_session_id,p_remarks)
    ELSE jsonb_build_array(p_party_name,p_challan_no,p_vehicle_no,p_items,p_session_id,p_remarks,v_location)
  END;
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

  v_result := public.commit_outward_dispatch_core(trim(p_party_name),p_challan_no,p_vehicle_no,v_id,p_items,p_remarks,v_location);

  UPDATE public.scoped_dispatch_requests SET result=v_result
    WHERE actor=v_actor AND event_id=p_client_event_id;
  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.commit_scoped_outward_dispatch(uuid,text,text,text,jsonb,text,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.commit_scoped_outward_dispatch(uuid,text,text,text,jsonb,text,text,text) TO authenticated;

-- 4. Update master_excel_snapshot to include outward location
CREATE OR REPLACE FUNCTION public.master_excel_snapshot(
  p_preview boolean, p_from date DEFAULT NULL,
  p_to date DEFAULT NULL, p_brand text DEFAULT NULL, p_serial text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
  v_result jsonb;
BEGIN
  IF NOT public.scanner_signed_in() THEN RAISE EXCEPTION 'Sign in required' USING ERRCODE='42501'; END IF;
  WITH receipts AS (
    SELECT b.*, EXISTS (
      SELECT 1
      FROM public.inward_receipt_lines l
      JOIN public.inventory_stock s ON s.id = l.stock_id
      WHERE l.batch_id = b.id
        AND s.status <> 'DELETED'
        AND s.deleted_at IS NULL
    ) AS verified
    FROM public.inward_batches b
    WHERE b.deleted_at IS NULL
  ), dispatches AS (
    SELECT s.*, s.total_panels+s.total_inverters=(SELECT count(*) FROM public.dispatch_items i WHERE i.session_id=s.id) AS verified
    FROM public.dispatch_sessions s
  ), matching_receipts AS (
    SELECT b.id, b.batch_date AS date, b.supplier_name, b.remarks, (SELECT w.name FROM public.scanner_warehouses w WHERE w.id=b.warehouse_id) AS warehouse_name, to_jsonb(b)->>'pallet_id' AS pallet_id,
      ARRAY[coalesce(nullif(to_jsonb(b)->>'challan_no',''),to_jsonb(b)->>'invoice_no'), CASE WHEN count(DISTINCT l.item_type)=1 THEN min(l.item_type) END,
        CASE WHEN count(DISTINCT l.brand)=1 THEN min(l.brand) END,
        CASE WHEN count(DISTINCT l.capacity)=1 THEN min(l.capacity) END,
        CASE WHEN count(DISTINCT l.dcr_type)=1 THEN min(l.dcr_type) END] AS metadata,
      count(*) AS qty
    FROM receipts b
    JOIN public.inward_receipt_lines l ON l.batch_id=b.id
    JOIN public.inventory_stock s ON s.id = l.stock_id
    WHERE s.status <> 'DELETED'
      AND s.deleted_at IS NULL
      AND (p_from IS NULL OR b.batch_date>=p_from::text)
      AND (p_to IS NULL OR b.batch_date<=p_to::text)
      AND (p_brand IS NULL OR l.brand=p_brand)
      AND (p_serial IS NULL OR l.serial_raw=p_serial)
    GROUP BY b.id,b.batch_date,b.supplier_name,b.remarks,b.warehouse_id,to_jsonb(b)
  ), unlinked_stock AS (
    SELECT s.id,s.serial_raw,s.inward_date AS date,s.inward_supplier AS supplier_name,
      s.warehouse_id,s.inward_challan,s.item_type,s.brand,s.wattage_or_capacity,s.dcr_type,
      (row_number() OVER (
        PARTITION BY s.inward_date,s.inward_supplier,s.warehouse_id,s.inward_challan,s.item_type,
                     s.brand,s.wattage_or_capacity,s.dcr_type
        ORDER BY s.id
      )-1)/85 AS chunk
    FROM public.inventory_stock s
    WHERE s.status <> 'DELETED'
      AND s.deleted_at IS NULL
      AND NOT EXISTS (SELECT 1 FROM public.inward_receipt_lines l WHERE l.stock_id=s.id)
      AND (p_from IS NULL OR s.inward_date>=p_from::text)
      AND (p_to IS NULL OR s.inward_date<=p_to::text)
      AND (p_brand IS NULL OR s.brand=p_brand)
      AND (p_serial IS NULL OR s.serial_raw=p_serial)
  ), unlinked_groups AS (
    SELECT s.date,min(s.id::text) AS sort_id,
      ARRAY[s.supplier_name,s.inward_challan,s.item_type,s.brand,s.wattage_or_capacity,s.dcr_type] AS metadata,
      w.name AS warehouse_name,count(*) AS qty,array_agg(s.serial_raw ORDER BY s.id) AS serials
    FROM unlinked_stock s
    LEFT JOIN public.scanner_warehouses w ON w.id=s.warehouse_id
    GROUP BY s.date,s.supplier_name,s.warehouse_id,w.name,s.inward_challan,s.item_type,s.brand,
             s.wattage_or_capacity,s.dcr_type,s.chunk
  ), matching_dispatches AS (
    SELECT s.id,s.dispatch_date AS date, s.remarks AS remarks, s.location AS location,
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
    GROUP BY s.id,s.dispatch_date,s.party_name,s.challan_no,s.vehicle_no,s.remarks,s.location,to_jsonb(s)
  ), limits AS (
    SELECT (SELECT count(*) FROM matching_receipts) + (SELECT count(*) FROM unlinked_groups) AS inward_columns,
           (SELECT count(*) FROM matching_dispatches) AS outward_columns,
           (SELECT coalesce(sum(qty),0) FROM matching_receipts) + (SELECT coalesce(sum(qty),0) FROM unlinked_groups)
           + (SELECT coalesce(sum(qty),0) FROM matching_dispatches) AS serials,
           greatest(coalesce((SELECT max(qty)+1 FROM matching_receipts),0),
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
      coalesce((SELECT jsonb_agg(row_data ORDER BY date,received_at NULLS LAST,sort_id) FROM (
        SELECT m.date,b.created_at AS received_at,m.id::text AS sort_id,jsonb_build_object(
          'date',m.date,'metadata',ARRAY[m.supplier_name]||m.metadata,'remarks',m.remarks,
          'vehicle_no',b.vehicle_no,'pallet_id',m.pallet_id,'warehouse_name',m.warehouse_name,
          'serials',(SELECT jsonb_agg(l.serial_raw ORDER BY l.stock_id)
            FROM public.inward_receipt_lines l
            JOIN public.inventory_stock s ON s.id = l.stock_id
            WHERE l.batch_id=m.id
              AND s.status <> 'DELETED'
              AND s.deleted_at IS NULL
              AND (p_brand IS NULL OR l.brand=p_brand)
              AND (p_serial IS NULL OR l.serial_raw=p_serial))
        ) AS row_data
        FROM matching_receipts m JOIN public.inward_batches b ON b.id=m.id
        UNION ALL
        SELECT g.date,NULL::timestamptz AS received_at,g.sort_id,jsonb_build_object(
          'date',g.date,'metadata',g.metadata,'warehouse_name',g.warehouse_name,
          'remarks','Legacy stock - receipt link unavailable','serials',g.serials
        )
        FROM unlinked_groups g
      ) entries),'[]'::jsonb) END,
    'outward',CASE WHEN NOT p_preview AND greatest(inward_columns,outward_columns)<=16383 AND max_rows<=1048564 THEN
      coalesce((SELECT jsonb_agg(jsonb_build_object('date',m.date,'metadata',m.metadata,'remarks',m.remarks,'location',m.location,'brand',m.brand,'capacity',m.capacity,
        'serials',(SELECT jsonb_agg(i.serial_raw ORDER BY i.scanned_at,i.id) FROM public.dispatch_items i
          WHERE i.session_id=m.id AND (p_brand IS NULL OR i.brand=p_brand) AND (p_serial IS NULL OR i.serial_raw=p_serial)))
        ORDER BY m.date,m.id) FROM matching_dispatches m),'[]'::jsonb) END
  ) INTO v_result FROM limits;
  RETURN v_result;
END;
$$;

COMMIT;
