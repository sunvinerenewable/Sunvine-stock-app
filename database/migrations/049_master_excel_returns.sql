-- ====================================================================
-- Sunvine Scanner Bridge — Migration 049: Add Returns to master_excel_snapshot
-- Extends master_excel_snapshot JSON with a 'returns' array from
-- public.stock_return_events joined with public.inventory_stock.
-- Preserves 'inward' and 'outward' exactly as in migration 044.
-- ====================================================================

BEGIN;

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
  ), matching_returns AS (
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
           (SELECT count(*) FROM matching_returns) AS return_rows,
           (SELECT coalesce(sum(qty),0) FROM matching_receipts) + (SELECT coalesce(sum(qty),0) FROM unlinked_groups)
           + (SELECT coalesce(sum(qty),0) FROM matching_dispatches) AS serials,
           greatest(coalesce((SELECT max(qty) FROM matching_receipts),0),
                    coalesce((SELECT max(qty) FROM matching_dispatches),0),
                    coalesce((SELECT max(qty) FROM unlinked_groups),0)) AS max_rows
  )
  SELECT jsonb_build_object(
    'inward_columns',inward_columns,'outward_columns',outward_columns,
    'return_rows',return_rows,
    'over_limit',greatest(inward_columns,outward_columns)>16383 OR max_rows>1048563,
    'estimated_bytes',8192+serials*12+return_rows*180+(inward_columns+outward_columns)*180,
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
      ) ORDER BY r.created_at DESC, r.serial_raw) FROM matching_returns r),'[]'::jsonb) END
  ) INTO v_result FROM limits;
  RETURN v_result;
END;
$$;

COMMIT;
