-- ====================================================================
-- Sunvine Scanner Bridge — Migration 050:
-- 1. Remove Pass step: Receive transitions DISPATCHED -> AVAILABLE
--    directly (full history preserved in public.stock_return_events).
-- 2. DAMAGED is terminal (AVAILABLE/QUARANTINED -> DAMAGED).
-- 3. Split master_excel_snapshot into separate 'returns' and 'damaged'
--    arrays for dedicated RETURNS & DAMAGED sheets.
-- 4. Add public.get_serial_history(p_serial_raw, p_brand) RPC for
--    chronological audit trail in Serial Inspector.
-- Leaves existing QUARANTINED rows untouched (recommended default).
-- ====================================================================

BEGIN;

-- 1. Updated atomic batch return/damaged RPC
CREATE OR REPLACE FUNCTION public.record_stock_return_batch(
  p_client_event_id uuid,
  p_items jsonb,
  p_disposition text DEFAULT NULL,
  p_remarks text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_remarks text := nullif(btrim(p_remarks), '');
  v_request jsonb;
  v_saved public.stock_return_requests%ROWTYPE;
  v_allowed_from text[];
  v_to_status text;
  v_item jsonb;
  v_serial text;
  v_brand text;
  v_actual_from text;
  v_outward_party text;
  v_outward_date text;
  v_outward_challan text;
  v_seen text[] := ARRAY[]::text[];
  v_key text;
  v_count integer := 0;
  v_result jsonb;
BEGIN
  IF NOT public.scanner_signed_in() THEN
    RAISE EXCEPTION 'Sign in required' USING ERRCODE = '42501';
  END IF;

  IF p_disposition IS NOT NULL AND p_disposition <> 'DAMAGED' THEN
    RAISE EXCEPTION 'Invalid movement. Only Receive (NULL) and DAMAGED are allowed.'
      USING ERRCODE = '22023';
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'At least one serial is required' USING ERRCODE = '22023';
  END IF;

  v_request := jsonb_build_object(
    'op', 'batch_return',
    'items', p_items,
    'disposition', p_disposition,
    'remarks', v_remarks
  );

  INSERT INTO public.stock_return_requests (actor, event_id, request)
  VALUES (auth.uid(), p_client_event_id, v_request)
  ON CONFLICT DO NOTHING;

  SELECT * INTO STRICT v_saved
  FROM public.stock_return_requests
  WHERE actor = auth.uid() AND event_id = p_client_event_id
  FOR UPDATE;

  IF v_saved.request <> v_request THEN
    RAISE EXCEPTION 'Retry ID conflict' USING ERRCODE = '22023';
  END IF;

  IF v_saved.result IS NOT NULL THEN
    RETURN v_saved.result;
  END IF;

  IF p_disposition IS NULL THEN
    v_allowed_from := ARRAY['DISPATCHED'];
    v_to_status := 'AVAILABLE';
  ELSE
    v_allowed_from := ARRAY['AVAILABLE', 'QUARANTINED'];
    v_to_status := 'DAMAGED';
  END IF;

  FOR v_item IN SELECT value FROM jsonb_array_elements(p_items)
  LOOP
    v_serial := btrim(coalesce(v_item ->> 'serial_raw', ''));
    v_brand := btrim(coalesce(v_item ->> 'brand', ''));

    IF v_serial = '' OR v_brand = '' THEN
      RAISE EXCEPTION 'Each item must include serial_raw and brand'
        USING ERRCODE = '22023';
    END IF;

    v_key := lower(v_brand) || '::' || v_serial;
    IF v_key = ANY(v_seen) THEN
      RAISE EXCEPTION 'Duplicate serial % (%) in batch', v_serial, v_brand
        USING ERRCODE = '22023';
    END IF;
    v_seen := array_append(v_seen, v_key);

    SELECT status, outward_party, outward_date, outward_challan
    INTO v_actual_from, v_outward_party, v_outward_date, v_outward_challan
    FROM public.inventory_stock
    WHERE serial_raw = v_serial
      AND brand = v_brand
      AND deleted_at IS NULL
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Serial % (%) is not in stock yet', v_serial, v_brand
        USING ERRCODE = '22023';
    END IF;

    IF NOT (v_actual_from = ANY(v_allowed_from)) THEN
      IF v_actual_from = 'DAMAGED' THEN
        RAISE EXCEPTION 'Serial % (%) is marked DAMAGED and cannot be modified', v_serial, v_brand
          USING ERRCODE = '22023';
      ELSIF p_disposition IS NULL AND v_actual_from = 'AVAILABLE' THEN
        RAISE EXCEPTION 'Serial % (%) is already in warehouse — cannot return before outward', v_serial, v_brand
          USING ERRCODE = '22023';
      ELSIF p_disposition = 'DAMAGED' AND v_actual_from = 'DISPATCHED' THEN
        RAISE EXCEPTION 'Serial % (%) is DISPATCHED — return it first before marking damaged', v_serial, v_brand
          USING ERRCODE = '22023';
      ELSE
        RAISE EXCEPTION 'Serial % (%) is % — needs %',
          v_serial, v_brand, v_actual_from, array_to_string(v_allowed_from, ' or ')
          USING ERRCODE = '22023';
      END IF;
    END IF;

    UPDATE public.inventory_stock
    SET status = v_to_status,
        updated_at = now()
    WHERE serial_raw = v_serial
      AND brand = v_brand
      AND deleted_at IS NULL
      AND status = v_actual_from;

    INSERT INTO public.stock_return_events (
      event_id,
      actor,
      serial_raw,
      brand,
      from_status,
      to_status,
      outward_party,
      outward_date,
      outward_challan,
      remarks
    ) VALUES (
      p_client_event_id,
      auth.uid(),
      v_serial,
      v_brand,
      v_actual_from,
      v_to_status,
      v_outward_party,
      v_outward_date,
      v_outward_challan,
      v_remarks
    );

    v_count := v_count + 1;
  END LOOP;

  v_result := jsonb_build_object(
    'count', v_count,
    'status', v_to_status
  );

  UPDATE public.stock_return_requests
  SET result = v_result
  WHERE actor = auth.uid() AND event_id = p_client_event_id;

  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.record_stock_return_batch(uuid, jsonb, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_stock_return_batch(uuid, jsonb, text, text) TO authenticated;

-- 2. Split master_excel_snapshot into separate 'returns' and 'damaged' arrays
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
    SELECT s.id,s.dispatch_date AS date, s.created_at, s.remarks AS remarks, s.location AS location,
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
    GROUP BY s.id,s.dispatch_date,s.created_at,s.party_name,s.challan_no,s.vehicle_no,s.remarks,s.location,to_jsonb(s)
  ), all_events AS (
    SELECT
      to_char(e.created_at AT TIME ZONE 'Asia/Kolkata', 'YYYY-MM-DD') AS date,
      e.serial_raw,
      e.brand,
      s.item_type,
      s.wattage_or_capacity AS capacity,
      s.dcr_type,
      e.from_status,
      e.to_status,
      s.status AS current_status,
      e.outward_party,
      e.outward_date,
      e.outward_challan,
      e.remarks,
      e.created_at
    FROM public.stock_return_events e
    LEFT JOIN public.inventory_stock s
      ON s.brand = e.brand
     AND s.serial_raw = e.serial_raw
     AND s.deleted_at IS NULL
    WHERE (p_from IS NULL OR (e.created_at AT TIME ZONE 'Asia/Kolkata')::date >= p_from)
      AND (p_to IS NULL OR (e.created_at AT TIME ZONE 'Asia/Kolkata')::date <= p_to)
      AND (p_brand IS NULL OR e.brand = p_brand)
      AND (p_serial IS NULL OR e.serial_raw = p_serial)
  ), limits AS (
    SELECT (SELECT count(*) FROM matching_receipts) + (SELECT count(*) FROM unlinked_groups) AS inward_columns,
           (SELECT count(*) FROM matching_dispatches) AS outward_columns,
           (SELECT count(*) FROM all_events WHERE to_status <> 'DAMAGED') AS return_rows,
           (SELECT count(*) FROM all_events WHERE to_status = 'DAMAGED') AS damaged_rows,
           (SELECT coalesce(sum(qty),0) FROM matching_receipts) + (SELECT coalesce(sum(qty),0) FROM unlinked_groups)
           + (SELECT coalesce(sum(qty),0) FROM matching_dispatches) AS serials,
           greatest(coalesce((SELECT max(qty) FROM matching_receipts),0),
                    coalesce((SELECT max(qty) FROM matching_dispatches),0),
                    coalesce((SELECT max(qty) FROM unlinked_groups),0)) AS max_rows
  )
  SELECT jsonb_build_object(
    'inward_columns',inward_columns,'outward_columns',outward_columns,
    'return_rows',return_rows,'damaged_rows',damaged_rows,
    'over_limit',greatest(inward_columns,outward_columns)>16383 OR max_rows>1048563,
    'estimated_bytes',8192+serials*12+(return_rows+damaged_rows)*180+(inward_columns+outward_columns)*180,
    'verified_from',(SELECT min(batch_date) FROM receipts WHERE verified),
    'verified_to',(SELECT max(batch_date) FROM receipts WHERE verified),
    'excluded_receipts',(SELECT count(*) FROM receipts WHERE NOT verified),
    'excluded_receipts_from',(SELECT min(batch_date) FROM receipts WHERE NOT verified),
    'excluded_receipts_to',(SELECT max(batch_date) FROM receipts WHERE NOT verified),
    'excluded_receipt_serials',(SELECT coalesce(sum(total_items),0) FROM receipts WHERE NOT verified),
    'unlinked_inward_serials',(SELECT coalesce(sum(qty),0) FROM unlinked_groups),
    'excluded_dispatches',(SELECT count(*) FROM dispatches WHERE verified IS NOT TRUE),
    'inward',CASE WHEN NOT p_preview AND greatest(inward_columns,outward_columns)<=16383 AND max_rows<=1048563 THEN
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
    'outward',CASE WHEN NOT p_preview AND greatest(inward_columns,outward_columns)<=16383 AND max_rows<=1048563 THEN
      coalesce((SELECT jsonb_agg(jsonb_build_object(
        'date',m.date,'metadata',m.metadata,'remarks',m.remarks,'location',m.location,'brand',m.brand,'capacity',m.capacity,
        'serials',(SELECT jsonb_agg(i.serial_raw
          ORDER BY CASE WHEN i.item_type = 'PANEL' THEN 0 ELSE 1 END, i.scanned_at, i.brand, i.wattage_or_capacity, i.serial_raw, i.id)
          FROM public.dispatch_items i
          WHERE i.session_id=m.id AND (p_brand IS NULL OR i.brand=p_brand) AND (p_serial IS NULL OR i.serial_raw=p_serial)),
        'serial_labels',(SELECT jsonb_agg(
          CASE
            WHEN nullif(trim(i.brand),'') IS NOT NULL AND nullif(trim(i.wattage_or_capacity),'') IS NOT NULL
              THEN i.serial_raw || ' (' || trim(i.brand) || ' ' || trim(i.wattage_or_capacity) || ')'
            WHEN nullif(trim(i.wattage_or_capacity),'') IS NOT NULL
              THEN i.serial_raw || ' (' || trim(i.wattage_or_capacity) || ')'
            WHEN nullif(trim(i.brand),'') IS NOT NULL
              THEN i.serial_raw || ' (' || trim(i.brand) || ')'
            ELSE i.serial_raw
          END
          ORDER BY CASE WHEN i.item_type = 'PANEL' THEN 0 ELSE 1 END, i.scanned_at, i.brand, i.wattage_or_capacity, i.serial_raw, i.id)
          FROM public.dispatch_items i
          WHERE i.session_id=m.id AND (p_brand IS NULL OR i.brand=p_brand) AND (p_serial IS NULL OR i.serial_raw=p_serial))
      ) ORDER BY m.date, m.created_at NULLS LAST, m.id) FROM matching_dispatches m),'[]'::jsonb) END,
    'returns',CASE WHEN NOT p_preview THEN
      coalesce((SELECT jsonb_agg(jsonb_build_object(
        'date',r.date,
        'serial_raw',r.serial_raw,
        'brand',r.brand,
        'item_type',r.item_type,
        'capacity',r.capacity,
        'dcr_type',r.dcr_type,
        'from_status',r.from_status,
        'to_status',r.to_status,
        'current_status',r.current_status,
        'outward_party',r.outward_party,
        'outward_date',r.outward_date,
        'outward_challan',r.outward_challan,
        'remarks',r.remarks
      ) ORDER BY r.created_at DESC, r.serial_raw) FROM all_events r WHERE r.to_status <> 'DAMAGED'),'[]'::jsonb) END,
    'damaged',CASE WHEN NOT p_preview THEN
      coalesce((SELECT jsonb_agg(jsonb_build_object(
        'date',r.date,
        'serial_raw',r.serial_raw,
        'brand',r.brand,
        'item_type',r.item_type,
        'capacity',r.capacity,
        'dcr_type',r.dcr_type,
        'from_status',r.from_status,
        'to_status',r.to_status,
        'current_status',r.current_status,
        'outward_party',r.outward_party,
        'outward_date',r.outward_date,
        'outward_challan',r.outward_challan,
        'remarks',r.remarks
      ) ORDER BY r.created_at DESC, r.serial_raw) FROM all_events r WHERE r.to_status = 'DAMAGED'),'[]'::jsonb) END
  ) INTO v_result FROM limits;
  RETURN v_result;
END;
$$;

-- 3. Full chronological audit trail RPC for Serial Inspector
CREATE OR REPLACE FUNCTION public.get_serial_history(
  p_serial_raw text,
  p_brand text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_result jsonb;
BEGIN
  IF NOT public.scanner_signed_in() THEN
    RAISE EXCEPTION 'Sign in required' USING ERRCODE = '42501';
  END IF;

  WITH events AS (
    -- Inward receipt event(s)
    SELECT
      b.created_at AS occurred_at,
      to_char(b.created_at AT TIME ZONE 'Asia/Kolkata', 'YYYY-MM-DD HH24:MI') AS timestamp_label,
      'INWARD' AS event_type,
      NULL::text AS from_status,
      'AVAILABLE' AS to_status,
      b.supplier_name AS party,
      coalesce(nullif(to_jsonb(b)->>'challan_no', ''), to_jsonb(b)->>'invoice_no') AS challan,
      b.remarks AS remarks
    FROM public.inward_receipt_lines l
    JOIN public.inward_batches b ON b.id = l.batch_id
    WHERE l.serial_raw = p_serial_raw
      AND l.brand = p_brand
      AND b.deleted_at IS NULL

    UNION ALL

    -- Legacy inward fallback (no receipt line)
    SELECT
      s.updated_at AS occurred_at,
      coalesce(s.inward_date, to_char(s.updated_at AT TIME ZONE 'Asia/Kolkata', 'YYYY-MM-DD')) AS timestamp_label,
      'INWARD' AS event_type,
      NULL::text AS from_status,
      'AVAILABLE' AS to_status,
      s.inward_supplier AS party,
      s.inward_challan AS challan,
      'Initial inward record' AS remarks
    FROM public.inventory_stock s
    WHERE s.serial_raw = p_serial_raw
      AND s.brand = p_brand
      AND s.deleted_at IS NULL
      AND NOT EXISTS (
        SELECT 1 FROM public.inward_receipt_lines l WHERE l.stock_id = s.id
      )

    UNION ALL

    -- All outward dispatch events (supports multiple outward cycles!)
    SELECT
      i.scanned_at AS occurred_at,
      to_char(i.scanned_at AT TIME ZONE 'Asia/Kolkata', 'YYYY-MM-DD HH24:MI') AS timestamp_label,
      'OUTWARD' AS event_type,
      'AVAILABLE' AS from_status,
      'DISPATCHED' AS to_status,
      d.party_name AS party,
      d.challan_no AS challan,
      d.remarks AS remarks
    FROM public.dispatch_items i
    JOIN public.dispatch_sessions d ON d.id = i.session_id
    WHERE i.serial_raw = p_serial_raw
      AND i.brand = p_brand

    UNION ALL

    -- All return & damaged events
    SELECT
      e.created_at AS occurred_at,
      to_char(e.created_at AT TIME ZONE 'Asia/Kolkata', 'YYYY-MM-DD HH24:MI') AS timestamp_label,
      CASE WHEN e.to_status = 'DAMAGED' THEN 'DAMAGED' ELSE 'RETURN' END AS event_type,
      e.from_status,
      e.to_status,
      e.outward_party AS party,
      e.outward_challan AS challan,
      e.remarks
    FROM public.stock_return_events e
    WHERE e.serial_raw = p_serial_raw
      AND e.brand = p_brand
  )
  SELECT coalesce(
    jsonb_agg(
      jsonb_build_object(
        'timestamp', timestamp_label,
        'event_type', event_type,
        'from_status', from_status,
        'to_status', to_status,
        'party', party,
        'challan', challan,
        'remarks', remarks
      )
      ORDER BY occurred_at ASC, event_type ASC
    ),
    '[]'::jsonb
  )
  INTO v_result
  FROM events;

  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.get_serial_history(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_serial_history(text, text) TO authenticated;

COMMIT;
