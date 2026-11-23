BEGIN;
-- Enable only for a dedicated, single-company Supabase project.
CREATE TABLE public.scanner_project_stock_viewers (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE
);
ALTER TABLE public.scanner_project_stock_viewers ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.scanner_project_stock_viewers FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.scanner_can_view_project_stock() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
  SELECT EXISTS (SELECT 1 FROM public.scanner_project_stock_viewers WHERE user_id = auth.uid());
$$;
REVOKE ALL ON FUNCTION public.scanner_can_view_project_stock() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.scanner_can_view_project_stock() TO authenticated;

CREATE FUNCTION public.scanner_project_stock_page(p_after uuid DEFAULT NULL)
RETURNS SETOF public.inventory_stock
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
BEGIN
  IF NOT public.scanner_can_view_project_stock() THEN
    RAISE EXCEPTION 'Project stock access denied' USING ERRCODE='42501';
  END IF;
  RETURN QUERY SELECT s.* FROM public.inventory_stock s
  WHERE p_after IS NULL OR s.id > p_after ORDER BY s.id LIMIT 500;
END;
$$;
REVOKE ALL ON FUNCTION public.scanner_project_stock_page(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.scanner_project_stock_page(uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.master_excel_snapshot(
  p_warehouse_id uuid, p_preview boolean, p_from date DEFAULT NULL,
  p_to date DEFAULT NULL, p_brand text DEFAULT NULL, p_serial text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
  v_result jsonb;
BEGIN
  IF p_warehouse_id IS NULL THEN
    IF NOT public.scanner_can_view_project_stock() THEN
      RAISE EXCEPTION 'Project stock access denied' USING ERRCODE='42501';
    END IF;
  ELSE
    IF NOT EXISTS (
      SELECT 1 FROM public.scanner_memberships
      WHERE user_id=auth.uid() AND warehouse_id=p_warehouse_id
    ) THEN RAISE EXCEPTION 'Export warehouse access denied' USING ERRCODE='42501'; END IF;
    IF to_regprocedure('public.commit_scoped_outward_dispatch(uuid,text,text,text,jsonb,text)') IS NULL THEN
      RAISE EXCEPTION 'Scoped outward migration is required before export' USING ERRCODE='55000';
    END IF;
  END IF;
  WITH receipts AS (
    SELECT b.*, EXISTS (SELECT 1 FROM public.inward_receipt_lines l WHERE l.batch_id=b.id) AS verified
    FROM public.inward_batches b WHERE p_warehouse_id IS NULL OR b.warehouse_id=p_warehouse_id
  ), dispatches AS (
    SELECT s.*, s.total_panels+s.total_inverters=(SELECT count(*) FROM public.dispatch_items i WHERE i.session_id=s.id) AS verified
    FROM public.dispatch_sessions s WHERE p_warehouse_id IS NULL OR s.warehouse_id=p_warehouse_id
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
    SELECT (SELECT count(*) FROM matching_receipts) AS inward_columns,
           (SELECT count(*) FROM matching_dispatches) AS outward_columns,
           (SELECT coalesce(sum(qty),0) FROM matching_receipts)
           + (SELECT coalesce(sum(qty),0) FROM matching_dispatches) AS serials,
           greatest(coalesce((SELECT max(qty) FROM matching_receipts),0),
                    coalesce((SELECT max(qty) FROM matching_dispatches),0)) AS max_rows
  )
  SELECT jsonb_build_object(
    'inward_columns',inward_columns,'outward_columns',outward_columns,
    'over_limit',greatest(inward_columns,outward_columns)>16383 OR max_rows>1048567,
    'estimated_bytes',8192+serials*12+(inward_columns+outward_columns)*180,
    'verified_from',(SELECT min(batch_date) FROM receipts b
      WHERE EXISTS (SELECT 1 FROM public.inward_receipt_requests r WHERE r.batch_id=b.id)),
    'verified_to',(SELECT max(batch_date) FROM receipts WHERE verified),
    'excluded_receipts',(SELECT count(*) FROM receipts WHERE NOT verified),
    'excluded_receipts_from',(SELECT min(batch_date) FROM receipts WHERE NOT verified),
    'excluded_receipts_to',(SELECT max(batch_date) FROM receipts WHERE NOT verified),
    'excluded_receipt_serials',(SELECT coalesce(sum(total_items),0) FROM receipts WHERE NOT verified),
    'excluded_dispatches',(SELECT count(*) FROM dispatches WHERE verified IS NOT TRUE),
    'inward',CASE WHEN NOT p_preview AND greatest(inward_columns,outward_columns)<=16383 AND max_rows<=1048567 THEN
      coalesce((SELECT jsonb_agg(jsonb_build_object('date',m.date,'metadata',ARRAY[m.supplier_name]||m.metadata,'remarks',m.remarks,'pallet_id',m.pallet_id,'warehouse_name',m.warehouse_name,
        'serials',(SELECT jsonb_agg(l.serial_raw ORDER BY l.stock_id) FROM public.inward_receipt_lines l
          WHERE l.batch_id=m.id AND (p_brand IS NULL OR l.brand=p_brand) AND (p_serial IS NULL OR l.serial_raw=p_serial)))
        ORDER BY m.date,m.id) FROM matching_receipts m),'[]'::jsonb) END,
    'outward',CASE WHEN NOT p_preview AND greatest(inward_columns,outward_columns)<=16383 AND max_rows<=1048567 THEN
      coalesce((SELECT jsonb_agg(jsonb_build_object('date',m.date,'metadata',m.metadata,'remarks',m.remarks,'brand',m.brand,'capacity',m.capacity,
        'serials',(SELECT jsonb_agg(i.serial_raw ORDER BY i.scanned_at,i.id) FROM public.dispatch_items i
          WHERE i.session_id=m.id AND (p_brand IS NULL OR i.brand=p_brand) AND (p_serial IS NULL OR i.serial_raw=p_serial)))
        ORDER BY m.date,m.id) FROM matching_dispatches m),'[]'::jsonb) END
  ) INTO v_result FROM limits;
  RETURN v_result;
END;
$$;
REVOKE ALL ON FUNCTION public.master_excel_snapshot(uuid,boolean,date,date,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.master_excel_snapshot(uuid,boolean,date,date,text,text) TO authenticated;
COMMIT;
