BEGIN;

-- 1. Replace non-partial unique constraint on (brand, serial_raw) with a partial
--    unique index so soft-deleted serials can be re-scanned cleanly.
ALTER TABLE public.inventory_stock
  DROP CONSTRAINT IF EXISTS inventory_stock_brand_serial_raw_key;
DROP INDEX IF EXISTS public.inventory_stock_brand_serial_raw_key;
CREATE UNIQUE INDEX inventory_stock_brand_serial_raw_key
  ON public.inventory_stock (brand, serial_raw)
  WHERE status <> 'DELETED' AND deleted_at IS NULL;

-- 2. Lock down stock_audit_logs so authenticated/anon roles cannot TRUNCATE (bypasses RLS).
REVOKE ALL ON public.stock_audit_logs FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.stock_audit_logs TO authenticated;

-- 3. Default movement dates in IST (Asia/Kolkata) instead of UTC session CURRENT_DATE.
ALTER TABLE public.inventory_stock
  ALTER COLUMN inward_date SET DEFAULT TO_CHAR((NOW() AT TIME ZONE 'Asia/Kolkata')::date, 'YYYY-MM-DD');
ALTER TABLE public.dispatch_sessions
  ALTER COLUMN dispatch_date SET DEFAULT TO_CHAR((NOW() AT TIME ZONE 'Asia/Kolkata')::date, 'YYYY-MM-DD');
ALTER TABLE public.inward_batches
  ALTER COLUMN batch_date SET DEFAULT TO_CHAR((NOW() AT TIME ZONE 'Asia/Kolkata')::date, 'YYYY-MM-DD');

-- 4. Fix get_inward_batch_items ORDER BY l.id (column does not exist; PK is batch_id, stock_id)
--    and pin search_path = pg_catalog.
CREATE OR REPLACE FUNCTION public.get_inward_batch_items(p_batch_id uuid)
RETURNS SETOF public.inventory_stock
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
BEGIN
  IF NOT public.scanner_can_edit_stock() THEN
    RAISE EXCEPTION 'Edit permission required.' USING ERRCODE = '42501';
  END IF;

  RETURN QUERY
  SELECT s.*
  FROM public.inward_receipt_lines l
  JOIN public.inventory_stock s ON s.id = l.stock_id
  WHERE l.batch_id = p_batch_id
  ORDER BY l.stock_id;
END;
$$;

REVOKE ALL ON FUNCTION public.get_inward_batch_items(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_inward_batch_items(uuid) TO authenticated;

-- 5. Guard commit_outward_dispatch_core against cross-party session merges
--    and stamp dispatch_date/outward_date using IST (Asia/Kolkata).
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
SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    v_today          TEXT := TO_CHAR((NOW() AT TIME ZONE 'Asia/Kolkata')::date, 'YYYY-MM-DD');
    v_now            TIMESTAMPTZ := NOW();
    v_panels         INTEGER := 0;
    v_inverters      INTEGER := 0;
    v_item           JSONB;
    v_stock_row      RECORD;
    v_session_id     TEXT := p_session_id;
    v_existing_party TEXT;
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
        v_session_id := 'DSP-' || TO_CHAR((v_now AT TIME ZONE 'Asia/Kolkata'), 'YYYYMMDD') || '-' || LPAD((EXTRACT(EPOCH FROM v_now)::BIGINT % 100000)::TEXT, 5, '0');
    END IF;

    -- Lock any existing session and reject cross-party merges.
    SELECT party_name INTO v_existing_party
    FROM public.dispatch_sessions
    WHERE id = v_session_id
    FOR UPDATE;
    IF FOUND AND LOWER(TRIM(v_existing_party)) <> LOWER(TRIM(p_party_name)) THEN
        RAISE EXCEPTION 'Cannot merge dispatch into a session belonging to another party.'
            USING ERRCODE = '22023';
    END IF;

    IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_items) i GROUP BY i->>'serial_raw', i->>'brand' HAVING count(*) > 1) THEN
        RAISE EXCEPTION 'Duplicate dispatch line' USING ERRCODE = '22023';
    END IF;

    -- 1. Validation loop: check existence and AVAILABLE status for all items before any writes
    FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
        SELECT * INTO v_stock_row
        FROM public.inventory_stock
        WHERE serial_raw = v_item->>'serial_raw'
          AND brand = v_item->>'brand'
          AND status <> 'DELETED'
          AND deleted_at IS NULL
        FOR UPDATE;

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
        WHERE s.serial_raw = v_item->>'serial_raw'
          AND s.brand = v_item->>'brand'
          AND s.status <> 'DELETED'
          AND s.deleted_at IS NULL;

        UPDATE public.inventory_stock
        SET
            status = 'DISPATCHED',
            outward_party = p_party_name,
            outward_date = v_today,
            outward_challan = p_challan_no,
            outward_vehicle = p_vehicle_no,
            updated_at = v_now
        WHERE serial_raw = v_item->>'serial_raw'
          AND brand = v_item->>'brand'
          AND status <> 'DELETED'
          AND deleted_at IS NULL;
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

-- 6. Count all non-AVAILABLE, non-DELETED items (including QUARANTINED/DAMAGED)
--    in v_skipped so batch headers stay visible in master_excel_snapshot.
CREATE OR REPLACE FUNCTION public.admin_update_inward_batch(
  p_batch_id uuid,
  p_brand text,
  p_item_type text,
  p_wattage_or_capacity text,
  p_dcr_type text,
  p_supplier_name text,
  p_challan_no text DEFAULT NULL,
  p_vehicle_no text DEFAULT NULL,
  p_remarks text DEFAULT NULL,
  p_reason text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_actor_email text;
  v_watts integer;
  v_batch public.inward_batches%ROWTYPE;
  v_old_spec jsonb;
  v_updated integer := 0;
  v_skipped integer := 0;
BEGIN
  IF NOT public.scanner_can_edit_stock() THEN
    RAISE EXCEPTION 'Edit permission required.' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_batch FROM public.inward_batches WHERE id = p_batch_id FOR UPDATE;
  IF NOT FOUND OR v_batch.deleted_at IS NOT NULL THEN
    RAISE EXCEPTION 'Inward batch not found or deleted.' USING ERRCODE = '22023';
  END IF;

  v_watts := public._validate_stock_catalog_watts(p_brand, p_item_type, p_wattage_or_capacity, p_dcr_type);
  SELECT email INTO v_actor_email FROM public.scanner_users WHERE id = v_actor;

  SELECT jsonb_build_object(
    'supplier_name', v_batch.supplier_name,
    'challan_no', v_batch.challan_no,
    'vehicle_no', v_batch.vehicle_no,
    'remarks', v_batch.remarks,
    'brand', min(s.brand),
    'item_type', min(s.item_type),
    'wattage_or_capacity', min(s.wattage_or_capacity),
    'dcr_type', min(s.dcr_type)
  ) INTO v_old_spec
  FROM public.inward_receipt_lines l
  JOIN public.inventory_stock s ON s.id = l.stock_id
  WHERE l.batch_id = p_batch_id AND s.status = 'AVAILABLE' AND s.deleted_at IS NULL;

  SELECT count(*) INTO v_skipped
  FROM public.inward_receipt_lines l
  JOIN public.inventory_stock s ON s.id = l.stock_id
  WHERE l.batch_id = p_batch_id AND s.status NOT IN ('AVAILABLE', 'DELETED') AND s.deleted_at IS NULL;

  UPDATE public.inventory_stock s
  SET
    brand = p_brand,
    item_type = p_item_type,
    wattage_or_capacity = p_wattage_or_capacity,
    wattage_wp = v_watts,
    dcr_type = p_dcr_type,
    inward_supplier = coalesce(nullif(trim(p_supplier_name), ''), v_batch.supplier_name),
    inward_challan = nullif(trim(coalesce(p_challan_no, '')), ''),
    last_edited_at = now(),
    last_edited_by = v_actor,
    last_edited_by_email = v_actor_email,
    updated_at = now()
  FROM public.inward_receipt_lines l
  WHERE l.batch_id = p_batch_id
    AND l.stock_id = s.id
    AND s.status = 'AVAILABLE'
    AND s.deleted_at IS NULL;
  GET DIAGNOSTICS v_updated = ROW_COUNT;

  UPDATE public.inward_receipt_lines l
  SET
    brand = s.brand,
    item_type = s.item_type,
    capacity = s.wattage_or_capacity,
    dcr_type = s.dcr_type
  FROM public.inventory_stock s
  WHERE l.batch_id = p_batch_id
    AND l.stock_id = s.id
    AND s.status = 'AVAILABLE'
    AND s.deleted_at IS NULL;

  UPDATE public.inward_batches
  SET
    supplier_name = coalesce(nullif(trim(p_supplier_name), ''), supplier_name),
    challan_no = nullif(trim(coalesce(p_challan_no, '')), ''),
    vehicle_no = nullif(trim(coalesce(p_vehicle_no, '')), ''),
    remarks = nullif(trim(coalesce(p_remarks, '')), ''),
    edit_count = edit_count + 1,
    last_edited_at = now(),
    last_edited_by = v_actor,
    last_edited_by_email = v_actor_email
  WHERE id = p_batch_id;

  INSERT INTO public.stock_audit_logs (
    action, batch_id, affected_count, skipped_dispatched_count,
    old_values, new_values, reason, actor_id, actor_email
  ) VALUES (
    'BATCH_EDIT',
    p_batch_id,
    v_updated,
    v_skipped,
    v_old_spec,
    jsonb_build_object(
      'supplier_name', coalesce(nullif(trim(p_supplier_name), ''), v_batch.supplier_name),
      'challan_no', nullif(trim(coalesce(p_challan_no, '')), ''),
      'vehicle_no', nullif(trim(coalesce(p_vehicle_no, '')), ''),
      'remarks', nullif(trim(coalesce(p_remarks, '')), ''),
      'brand', p_brand,
      'item_type', p_item_type,
      'wattage_or_capacity', p_wattage_or_capacity,
      'dcr_type', p_dcr_type
    ),
    nullif(trim(coalesce(p_reason, '')), ''),
    v_actor,
    v_actor_email
  );

  RETURN jsonb_build_object(
    'updated_count', v_updated,
    'skipped_dispatched_count', v_skipped
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_update_inward_batch(uuid, text, text, text, text, text, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_inward_batch(uuid, text, text, text, text, text, text, text, text, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_soft_delete_stock(
  p_batch_id uuid DEFAULT NULL,
  p_stock_id uuid DEFAULT NULL,
  p_reason text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_actor_email text;
  v_reason text := nullif(trim(coalesce(p_reason, '')), '');
  v_deleted integer := 0;
  v_skipped integer := 0;
  v_remaining integer := 0;
  v_serial text;
  v_batch_id uuid := p_batch_id;
BEGIN
  IF NOT public.scanner_can_edit_stock() THEN
    RAISE EXCEPTION 'Delete permission required.' USING ERRCODE = '42501';
  END IF;
  IF (p_batch_id IS NULL AND p_stock_id IS NULL) OR (p_batch_id IS NOT NULL AND p_stock_id IS NOT NULL) THEN
    RAISE EXCEPTION 'Provide either batch_id or stock_id.' USING ERRCODE = '22023';
  END IF;

  SELECT email INTO v_actor_email FROM public.scanner_users WHERE id = v_actor;

  IF p_stock_id IS NOT NULL THEN
    SELECT serial_raw INTO v_serial FROM public.inventory_stock WHERE id = p_stock_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Stock item not found or already deleted.' USING ERRCODE = '22023';
    END IF;
    UPDATE public.inventory_stock
    SET
      status = 'DELETED',
      deleted_at = now(),
      deleted_by = v_actor,
      deleted_by_email = v_actor_email,
      delete_reason = v_reason,
      updated_at = now()
    WHERE id = p_stock_id AND status = 'AVAILABLE' AND deleted_at IS NULL;
    GET DIAGNOSTICS v_deleted = ROW_COUNT;
    IF v_deleted = 0 THEN
      RAISE EXCEPTION 'Only AVAILABLE items can be soft-deleted.' USING ERRCODE = '22023';
    END IF;
    SELECT batch_id INTO v_batch_id FROM public.inward_receipt_lines WHERE stock_id = p_stock_id LIMIT 1;
    IF v_batch_id IS NOT NULL THEN
      SELECT count(*) INTO v_remaining
      FROM public.inward_receipt_lines l
      JOIN public.inventory_stock s ON s.id = l.stock_id
      WHERE l.batch_id = v_batch_id AND s.status <> 'DELETED' AND s.deleted_at IS NULL;
      IF v_remaining = 0 THEN
        UPDATE public.inward_batches
        SET deleted_at = now(), deleted_by = v_actor, deleted_by_email = v_actor_email, delete_reason = v_reason
        WHERE id = v_batch_id AND deleted_at IS NULL;
      END IF;
    END IF;

    INSERT INTO public.stock_audit_logs (
      action, batch_id, stock_id, serial_raw, affected_count, reason, actor_id, actor_email
    ) VALUES (
      'ITEM_SOFT_DELETE', v_batch_id, p_stock_id, v_serial, 1, v_reason, v_actor, v_actor_email
    );
    RETURN jsonb_build_object('deleted_count', 1, 'skipped_dispatched_count', 0);
  END IF;

  SELECT count(*) INTO v_skipped
  FROM public.inward_receipt_lines l
  JOIN public.inventory_stock s ON s.id = l.stock_id
  WHERE l.batch_id = p_batch_id AND s.status NOT IN ('AVAILABLE', 'DELETED') AND s.deleted_at IS NULL;

  UPDATE public.inventory_stock s
  SET
    status = 'DELETED',
    deleted_at = now(),
    deleted_by = v_actor,
    deleted_by_email = v_actor_email,
    delete_reason = v_reason,
    updated_at = now()
  FROM public.inward_receipt_lines l
  WHERE l.batch_id = p_batch_id
    AND l.stock_id = s.id
    AND s.status = 'AVAILABLE'
    AND s.deleted_at IS NULL;
  GET DIAGNOSTICS v_deleted = ROW_COUNT;

  IF v_skipped = 0 THEN
    UPDATE public.inward_batches
    SET
      deleted_at = now(),
      deleted_by = v_actor,
      deleted_by_email = v_actor_email,
      delete_reason = v_reason
    WHERE id = p_batch_id AND deleted_at IS NULL;
  END IF;

  INSERT INTO public.stock_audit_logs (
    action, batch_id, affected_count, skipped_dispatched_count, reason, actor_id, actor_email
  ) VALUES (
    'BATCH_SOFT_DELETE', p_batch_id, v_deleted, v_skipped, v_reason, v_actor, v_actor_email
  );

  RETURN jsonb_build_object('deleted_count', v_deleted, 'skipped_dispatched_count', v_skipped);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_soft_delete_stock(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_soft_delete_stock(uuid, uuid, text) TO authenticated;

-- 7. Pin search_path = pg_catalog on remaining SECURITY DEFINER functions from migration 032.
ALTER FUNCTION public.scanner_can_edit_stock() SET search_path = pg_catalog;
ALTER FUNCTION public.set_operator_edit_permission(uuid, boolean) SET search_path = pg_catalog;
ALTER FUNCTION public._validate_stock_catalog_watts(text, text, text, text) SET search_path = pg_catalog;
ALTER FUNCTION public.get_inward_batches_summary(boolean, integer) SET search_path = pg_catalog;
ALTER FUNCTION public.get_stock_audit_logs(uuid, integer) SET search_path = pg_catalog;
ALTER FUNCTION public.admin_update_stock_item(uuid, text, text, text, text, text, text, text, text) SET search_path = pg_catalog;
ALTER FUNCTION public.admin_restore_stock(uuid, uuid, text) SET search_path = pg_catalog;

-- 8. Fix master_excel_snapshot max_rows off-by-one (1048576 - 13 = 1048563)
--    and align verified_from with WHERE verified.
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
           greatest(coalesce((SELECT max(qty) FROM matching_receipts),0),
                    coalesce((SELECT max(qty) FROM matching_dispatches),0),
                    coalesce((SELECT max(qty) FROM unlinked_groups),0)) AS max_rows
  )
  SELECT jsonb_build_object(
    'inward_columns',inward_columns,'outward_columns',outward_columns,
    'over_limit',greatest(inward_columns,outward_columns)>16383 OR max_rows>1048563,
    'estimated_bytes',8192+serials*12+(inward_columns+outward_columns)*180,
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
      ) ORDER BY m.date,m.id) FROM matching_dispatches m),'[]'::jsonb) END
  ) INTO v_result FROM limits;
  RETURN v_result;
END;
$$;

COMMIT;
