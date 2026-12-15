BEGIN;

-- 1. Granular edit/soft-delete permission on scanner_users
ALTER TABLE public.scanner_users
  ADD COLUMN IF NOT EXISTS can_edit_stock BOOLEAN NOT NULL DEFAULT FALSE;

UPDATE public.scanner_users
SET can_edit_stock = TRUE
WHERE role = 'super_admin';

ALTER TABLE public.scanner_users
  DROP CONSTRAINT IF EXISTS chk_super_admin_edit_perm;

ALTER TABLE public.scanner_users
  ADD CONSTRAINT chk_super_admin_edit_perm
  CHECK (role <> 'super_admin' OR can_edit_stock = TRUE);

CREATE OR REPLACE FUNCTION public.scanner_can_edit_stock()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_catalog
AS $$
  SELECT public.scanner_signed_in()
    AND EXISTS (
      SELECT 1
      FROM public.scanner_users u
      WHERE u.id = auth.uid()
        AND u.active = TRUE
        AND (u.role = 'super_admin' OR u.can_edit_stock = TRUE)
    );
$$;

REVOKE ALL ON FUNCTION public.scanner_can_edit_stock() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.scanner_can_edit_stock() TO authenticated;

CREATE OR REPLACE FUNCTION public.set_operator_edit_permission(
  p_operator_id uuid,
  p_can_edit boolean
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
  WHERE id = auth.uid() AND active = TRUE;

  IF v_caller_role IS DISTINCT FROM 'super_admin' THEN
    RAISE EXCEPTION 'Administrator access required.' USING ERRCODE = '42501';
  END IF;

  UPDATE public.scanner_users
  SET can_edit_stock = p_can_edit
  WHERE id = p_operator_id AND role <> 'super_admin';

  RETURN TRUE;
END;
$$;

REVOKE ALL ON FUNCTION public.set_operator_edit_permission(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_operator_edit_permission(uuid, boolean) TO authenticated;

-- 2. Soft-delete and edit-tracking columns
ALTER TABLE public.inventory_stock
  ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS deleted_by UUID REFERENCES auth.users(id),
  ADD COLUMN IF NOT EXISTS deleted_by_email TEXT,
  ADD COLUMN IF NOT EXISTS delete_reason TEXT,
  ADD COLUMN IF NOT EXISTS last_edited_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS last_edited_by UUID REFERENCES auth.users(id),
  ADD COLUMN IF NOT EXISTS last_edited_by_email TEXT;

ALTER TABLE public.inward_batches
  ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS deleted_by UUID REFERENCES auth.users(id),
  ADD COLUMN IF NOT EXISTS deleted_by_email TEXT,
  ADD COLUMN IF NOT EXISTS delete_reason TEXT,
  ADD COLUMN IF NOT EXISTS edit_count INTEGER NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS last_edited_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS last_edited_by UUID REFERENCES auth.users(id),
  ADD COLUMN IF NOT EXISTS last_edited_by_email TEXT;

-- Partial unique index so soft-deleted serials can be re-scanned cleanly
DROP INDEX IF EXISTS public.inventory_stock_brand_serial_normalized_key;
CREATE UNIQUE INDEX inventory_stock_brand_serial_normalized_key
  ON public.inventory_stock (brand, serial_normalized)
  WHERE status <> 'DELETED' AND deleted_at IS NULL;

-- 3. Audit log table
CREATE TABLE IF NOT EXISTS public.stock_audit_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  action TEXT NOT NULL CHECK (
    action IN (
      'BATCH_EDIT',
      'ITEM_EDIT',
      'BATCH_SOFT_DELETE',
      'ITEM_SOFT_DELETE',
      'BATCH_RESTORE',
      'ITEM_RESTORE'
    )
  ),
  batch_id UUID REFERENCES public.inward_batches(id),
  stock_id UUID REFERENCES public.inventory_stock(id),
  serial_raw TEXT,
  affected_count INTEGER NOT NULL DEFAULT 1,
  skipped_dispatched_count INTEGER NOT NULL DEFAULT 0,
  old_values JSONB,
  new_values JSONB,
  reason TEXT,
  actor_id UUID NOT NULL REFERENCES auth.users(id),
  actor_email TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_stock_audit_logs_created_at
  ON public.stock_audit_logs (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_stock_audit_logs_batch_id
  ON public.stock_audit_logs (batch_id)
  WHERE batch_id IS NOT NULL;

ALTER TABLE public.stock_audit_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS stock_audit_logs_select_editors ON public.stock_audit_logs;
CREATE POLICY stock_audit_logs_select_editors
  ON public.stock_audit_logs
  FOR SELECT
  TO authenticated
  USING (public.scanner_can_edit_stock());

-- 4. Exclude soft-deleted rows from stock page & master Excel snapshot
CREATE OR REPLACE FUNCTION public.scanner_project_stock_page(p_after uuid DEFAULT NULL)
RETURNS SETOF public.inventory_stock
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
BEGIN
  IF NOT public.scanner_signed_in() THEN
    RAISE EXCEPTION 'Active scanner account required' USING ERRCODE = '42501';
  END IF;
  RETURN QUERY
  SELECT s.*
  FROM public.inventory_stock s
  WHERE s.status <> 'DELETED'
    AND s.deleted_at IS NULL
    AND (p_after IS NULL OR s.id > p_after)
  ORDER BY s.id
  LIMIT 500;
END;
$$;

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
    SELECT s.id,s.dispatch_date AS date, s.remarks AS remarks,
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
    GROUP BY s.id,s.dispatch_date,s.party_name,s.challan_no,s.vehicle_no,s.remarks,to_jsonb(s)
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
    'verified_from',(SELECT min(batch_date) FROM receipts b WHERE verified),
    'unverified_batches',(SELECT count(*) FROM receipts WHERE NOT verified)+(SELECT count(*) FROM dispatches WHERE NOT verified),
    'inward_groups',CASE WHEN p_preview THEN '[]'::jsonb ELSE coalesce(
      (SELECT jsonb_agg(row_to_json(g) ORDER BY g.date,g.sort_id) FROM (
        SELECT b.date,b.id::text AS sort_id,b.metadata,b.warehouse_name,b.qty,b.remarks,
          (SELECT jsonb_agg(l.serial_raw ORDER BY l.id)
           FROM public.inward_receipt_lines l
           JOIN public.inventory_stock s ON s.id = l.stock_id
           WHERE l.batch_id=b.id
             AND s.status <> 'DELETED'
             AND s.deleted_at IS NULL
             AND (p_brand IS NULL OR l.brand=p_brand)
             AND (p_serial IS NULL OR l.serial_raw=p_serial)) AS serials
        FROM matching_receipts b
        UNION ALL
        SELECT u.date,u.sort_id,u.metadata,u.warehouse_name,u.qty,NULL::text AS remarks,to_jsonb(u.serials) AS serials
        FROM unlinked_groups u
      ) g),'[]'::jsonb) END,
    'outward_groups',CASE WHEN p_preview THEN '[]'::jsonb ELSE coalesce(
      (SELECT jsonb_agg(row_to_json(g) ORDER BY g.date,g.id) FROM (
        SELECT s.id,s.date,s.metadata,s.brand,s.capacity,s.qty,s.remarks,
          (SELECT jsonb_agg(i.serial_raw ORDER BY i.id) FROM public.dispatch_items i
           WHERE i.session_id=s.id AND (p_brand IS NULL OR i.brand=p_brand) AND (p_serial IS NULL OR i.serial_raw=p_serial)) AS serials
        FROM matching_dispatches s
      ) g),'[]'::jsonb) END
  ) INTO v_result FROM limits;
  RETURN v_result;
END;
$$;

-- 5. Internal helper to validate catalog & compute wattage_wp
CREATE OR REPLACE FUNCTION public._validate_stock_catalog_watts(
  p_brand text,
  p_item_type text,
  p_wattage_or_capacity text,
  p_dcr_type text
) RETURNS integer
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_catalog
AS $$
DECLARE
  v_capacity text[];
  v_watts numeric;
BEGIN
  v_capacity := regexp_match(
    lower(trim(coalesce(p_wattage_or_capacity, ''))),
    '^([0-9]+(?:[.][0-9]+)?)[[:space:]]*(kw|wp|w)?$'
  );
  v_watts := v_capacity[1]::numeric * CASE
    WHEN v_capacity[2] = 'kw' OR (v_capacity[2] IS NULL AND p_item_type = 'INVERTER') THEN 1000
    ELSE 1
  END;

  IF v_watts IS NULL OR v_watts NOT BETWEEN 1 AND 2147483647 OR NOT EXISTS (
    SELECT 1 FROM public.brands b
    WHERE b.is_active
      AND b.name = p_brand
      AND (b.product_type = p_item_type OR (b.product_type = 'BOTH' AND p_item_type = 'INVERTER'))
      AND CASE p_dcr_type
        WHEN 'DCR' THEN p_item_type = 'PANEL' AND p_wattage_or_capacity = ANY(b.dcr_wattages)
        WHEN 'NON_DCR' THEN p_wattage_or_capacity = ANY(b.non_dcr_wattages)
        ELSE FALSE
      END
  ) THEN
    RAISE EXCEPTION 'Select a valid brand, capacity or wattage, and pallet type.'
      USING ERRCODE = '22023', HINT = 'inward_catalog_mismatch';
  END IF;

  RETURN round(v_watts)::integer;
END;
$$;

REVOKE ALL ON FUNCTION public._validate_stock_catalog_watts(text, text, text, text) FROM PUBLIC, anon, authenticated;

-- 6. Admin Batch & Audit Read RPCs
CREATE OR REPLACE FUNCTION public.get_inward_batches_summary(
  p_include_deleted boolean DEFAULT FALSE,
  p_limit integer DEFAULT 60
)
RETURNS TABLE (
  batch_id uuid,
  batch_date text,
  supplier_name text,
  challan_no text,
  vehicle_no text,
  batch_code text,
  remarks text,
  operator_email text,
  total_items integer,
  available_count bigint,
  dispatched_count bigint,
  deleted_count bigint,
  brand text,
  item_type text,
  wattage_or_capacity text,
  dcr_type text,
  edit_count integer,
  last_edited_at timestamptz,
  last_edited_by_email text,
  deleted_at timestamptz,
  deleted_by_email text,
  delete_reason text,
  created_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_catalog
AS $$
BEGIN
  IF NOT public.scanner_can_edit_stock() THEN
    RAISE EXCEPTION 'Edit permission required.' USING ERRCODE = '42501';
  END IF;

  RETURN QUERY
  SELECT
    b.id AS batch_id,
    b.batch_date,
    b.supplier_name,
    b.challan_no,
    b.vehicle_no,
    b.batch_code,
    b.remarks,
    b.operator_email,
    b.total_items,
    count(s.id) FILTER (WHERE s.status = 'AVAILABLE' AND s.deleted_at IS NULL) AS available_count,
    count(s.id) FILTER (WHERE s.status = 'DISPATCHED' AND s.deleted_at IS NULL) AS dispatched_count,
    count(s.id) FILTER (WHERE s.status = 'DELETED' OR s.deleted_at IS NOT NULL) AS deleted_count,
    coalesce(min(s.brand) FILTER (WHERE s.deleted_at IS NULL), min(s.brand)) AS brand,
    coalesce(min(s.item_type) FILTER (WHERE s.deleted_at IS NULL), min(s.item_type)) AS item_type,
    coalesce(min(s.wattage_or_capacity) FILTER (WHERE s.deleted_at IS NULL), min(s.wattage_or_capacity)) AS wattage_or_capacity,
    coalesce(min(s.dcr_type) FILTER (WHERE s.deleted_at IS NULL), min(s.dcr_type)) AS dcr_type,
    b.edit_count,
    b.last_edited_at,
    b.last_edited_by_email,
    b.deleted_at,
    b.deleted_by_email,
    b.delete_reason,
    b.created_at
  FROM public.inward_batches b
  LEFT JOIN public.inward_receipt_lines l ON l.batch_id = b.id
  LEFT JOIN public.inventory_stock s ON s.id = l.stock_id
  WHERE (p_include_deleted OR b.deleted_at IS NULL)
  GROUP BY b.id
  ORDER BY b.created_at DESC
  LIMIT greatest(1, least(coalesce(p_limit, 60), 200));
END;
$$;

REVOKE ALL ON FUNCTION public.get_inward_batches_summary(boolean, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_inward_batches_summary(boolean, integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_inward_batch_items(p_batch_id uuid)
RETURNS SETOF public.inventory_stock
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_catalog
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
  ORDER BY l.id;
END;
$$;

REVOKE ALL ON FUNCTION public.get_inward_batch_items(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_inward_batch_items(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_stock_audit_logs(
  p_batch_id uuid DEFAULT NULL,
  p_limit integer DEFAULT 100
)
RETURNS SETOF public.stock_audit_logs
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_catalog
AS $$
BEGIN
  IF NOT public.scanner_can_edit_stock() THEN
    RAISE EXCEPTION 'Edit permission required.' USING ERRCODE = '42501';
  END IF;

  RETURN QUERY
  SELECT a.*
  FROM public.stock_audit_logs a
  WHERE p_batch_id IS NULL OR a.batch_id = p_batch_id
  ORDER BY a.created_at DESC
  LIMIT greatest(1, least(coalesce(p_limit, 100), 300));
END;
$$;

REVOKE ALL ON FUNCTION public.get_stock_audit_logs(uuid, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_stock_audit_logs(uuid, integer) TO authenticated;

-- 7. Admin Batch Edit RPC (updates AVAILABLE items only; DISPATCHED items stay untouched)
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
SET search_path = public, pg_catalog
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
  WHERE l.batch_id = p_batch_id AND s.status = 'DISPATCHED' AND s.deleted_at IS NULL;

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

-- 8. Admin Single-Item Edit RPC
CREATE OR REPLACE FUNCTION public.admin_update_stock_item(
  p_stock_id uuid,
  p_serial_raw text,
  p_brand text,
  p_item_type text,
  p_wattage_or_capacity text,
  p_dcr_type text,
  p_inward_supplier text DEFAULT NULL,
  p_inward_challan text DEFAULT NULL,
  p_reason text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_catalog
AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_actor_email text;
  v_watts integer;
  v_item public.inventory_stock%ROWTYPE;
  v_clean_serial text;
  v_norm_serial text;
  v_batch_id uuid;
BEGIN
  IF NOT public.scanner_can_edit_stock() THEN
    RAISE EXCEPTION 'Edit permission required.' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_item FROM public.inventory_stock WHERE id = p_stock_id FOR UPDATE;
  IF NOT FOUND OR v_item.deleted_at IS NOT NULL THEN
    RAISE EXCEPTION 'Stock item not found.' USING ERRCODE = '22023';
  END IF;
  IF v_item.status <> 'AVAILABLE' THEN
    RAISE EXCEPTION 'Only AVAILABLE items can be edited (current status: %).', v_item.status USING ERRCODE = '22023';
  END IF;

  v_clean_serial := nullif(trim(regexp_replace(coalesce(p_serial_raw, ''), '[[:cntrl:]]', '', 'g')), '');
  v_norm_serial := upper(regexp_replace(coalesce(v_clean_serial, ''), '[[:space:]_-]', '', 'g'));
  IF v_clean_serial IS NULL OR v_norm_serial = '' THEN
    RAISE EXCEPTION 'Valid serial number is required.' USING ERRCODE = '22023';
  END IF;

  v_watts := public._validate_stock_catalog_watts(p_brand, p_item_type, p_wattage_or_capacity, p_dcr_type);
  SELECT email INTO v_actor_email FROM public.scanner_users WHERE id = v_actor;

  UPDATE public.inventory_stock
  SET
    serial_raw = v_clean_serial,
    serial_normalized = v_norm_serial,
    brand = p_brand,
    item_type = p_item_type,
    wattage_or_capacity = p_wattage_or_capacity,
    wattage_wp = v_watts,
    dcr_type = p_dcr_type,
    inward_supplier = coalesce(nullif(trim(coalesce(p_inward_supplier, '')), ''), inward_supplier),
    inward_challan = nullif(trim(coalesce(p_inward_challan, '')), ''),
    last_edited_at = now(),
    last_edited_by = v_actor,
    last_edited_by_email = v_actor_email,
    updated_at = now()
  WHERE id = p_stock_id;

  UPDATE public.inward_receipt_lines
  SET
    serial_raw = v_clean_serial,
    brand = p_brand,
    item_type = p_item_type,
    capacity = p_wattage_or_capacity,
    dcr_type = p_dcr_type
  WHERE stock_id = p_stock_id
  RETURNING batch_id INTO v_batch_id;

  IF v_batch_id IS NOT NULL THEN
    UPDATE public.inward_batches
    SET
      edit_count = edit_count + 1,
      last_edited_at = now(),
      last_edited_by = v_actor,
      last_edited_by_email = v_actor_email
    WHERE id = v_batch_id;
  END IF;

  INSERT INTO public.stock_audit_logs (
    action, batch_id, stock_id, serial_raw, affected_count,
    old_values, new_values, reason, actor_id, actor_email
  ) VALUES (
    'ITEM_EDIT',
    v_batch_id,
    p_stock_id,
    v_clean_serial,
    1,
    jsonb_build_object(
      'serial_raw', v_item.serial_raw,
      'brand', v_item.brand,
      'item_type', v_item.item_type,
      'wattage_or_capacity', v_item.wattage_or_capacity,
      'dcr_type', v_item.dcr_type,
      'inward_supplier', v_item.inward_supplier,
      'inward_challan', v_item.inward_challan
    ),
    jsonb_build_object(
      'serial_raw', v_clean_serial,
      'brand', p_brand,
      'item_type', p_item_type,
      'wattage_or_capacity', p_wattage_or_capacity,
      'dcr_type', p_dcr_type,
      'inward_supplier', coalesce(nullif(trim(coalesce(p_inward_supplier, '')), ''), v_item.inward_supplier),
      'inward_challan', nullif(trim(coalesce(p_inward_challan, '')), '')
    ),
    nullif(trim(coalesce(p_reason, '')), ''),
    v_actor,
    v_actor_email
  );

  RETURN jsonb_build_object('updated_count', 1, 'serial_raw', v_clean_serial);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_update_stock_item(uuid, text, text, text, text, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_stock_item(uuid, text, text, text, text, text, text, text, text) TO authenticated;

-- 9. Admin Soft-Delete & Restore RPCs (Never hard deletes)
CREATE OR REPLACE FUNCTION public.admin_soft_delete_stock(
  p_batch_id uuid DEFAULT NULL,
  p_stock_id uuid DEFAULT NULL,
  p_reason text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_catalog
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
  WHERE l.batch_id = p_batch_id AND s.status = 'DISPATCHED' AND s.deleted_at IS NULL;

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

CREATE OR REPLACE FUNCTION public.admin_restore_stock(
  p_batch_id uuid DEFAULT NULL,
  p_stock_id uuid DEFAULT NULL,
  p_reason text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_catalog
AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_actor_email text;
  v_reason text := nullif(trim(coalesce(p_reason, '')), '');
  v_restored integer := 0;
  v_serial text;
  v_batch_id uuid := p_batch_id;
BEGIN
  IF NOT public.scanner_can_edit_stock() THEN
    RAISE EXCEPTION 'Restore permission required.' USING ERRCODE = '42501';
  END IF;
  IF (p_batch_id IS NULL AND p_stock_id IS NULL) OR (p_batch_id IS NOT NULL AND p_stock_id IS NOT NULL) THEN
    RAISE EXCEPTION 'Provide either batch_id or stock_id.' USING ERRCODE = '22023';
  END IF;

  SELECT email INTO v_actor_email FROM public.scanner_users WHERE id = v_actor;

  IF p_stock_id IS NOT NULL THEN
    SELECT serial_raw INTO v_serial FROM public.inventory_stock WHERE id = p_stock_id AND (status = 'DELETED' OR deleted_at IS NOT NULL) FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Deleted stock item not found.' USING ERRCODE = '22023';
    END IF;
    UPDATE public.inventory_stock
    SET
      status = 'AVAILABLE',
      deleted_at = NULL,
      deleted_by = NULL,
      deleted_by_email = NULL,
      delete_reason = NULL,
      updated_at = now()
    WHERE id = p_stock_id;
    SELECT batch_id INTO v_batch_id FROM public.inward_receipt_lines WHERE stock_id = p_stock_id LIMIT 1;
    IF v_batch_id IS NOT NULL THEN
      UPDATE public.inward_batches
      SET deleted_at = NULL, deleted_by = NULL, deleted_by_email = NULL, delete_reason = NULL
      WHERE id = v_batch_id;
    END IF;

    INSERT INTO public.stock_audit_logs (
      action, batch_id, stock_id, serial_raw, affected_count, reason, actor_id, actor_email
    ) VALUES (
      'ITEM_RESTORE', v_batch_id, p_stock_id, v_serial, 1, v_reason, v_actor, v_actor_email
    );
    RETURN jsonb_build_object('restored_count', 1);
  END IF;

  UPDATE public.inventory_stock s
  SET
    status = 'AVAILABLE',
    deleted_at = NULL,
    deleted_by = NULL,
    deleted_by_email = NULL,
    delete_reason = NULL,
    updated_at = now()
  FROM public.inward_receipt_lines l
  WHERE l.batch_id = p_batch_id
    AND l.stock_id = s.id
    AND (s.status = 'DELETED' OR s.deleted_at IS NOT NULL);
  GET DIAGNOSTICS v_restored = ROW_COUNT;

  UPDATE public.inward_batches
  SET deleted_at = NULL, deleted_by = NULL, deleted_by_email = NULL, delete_reason = NULL
  WHERE id = p_batch_id;

  INSERT INTO public.stock_audit_logs (
    action, batch_id, affected_count, reason, actor_id, actor_email
  ) VALUES (
    'BATCH_RESTORE', p_batch_id, v_restored, v_reason, v_actor, v_actor_email
  );

  RETURN jsonb_build_object('restored_count', v_restored);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_restore_stock(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_restore_stock(uuid, uuid, text) TO authenticated;

COMMIT;
