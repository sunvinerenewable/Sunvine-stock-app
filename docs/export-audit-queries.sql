-- Read-only and safe to run in the Supabase SQL editor. All statements are SELECTs.
-- The monthly comparison is diagnostic. Matching totals do not prove batch membership.

-- A missing registry leaves applied migration history unknown.
SELECT 'migration registry unavailable' AS check_result,
       NULL::text AS version, NULL::text AS name
WHERE NOT has_table_privilege(
  coalesce(to_regclass('supabase_migrations.schema_migrations')::oid, 0::oid),
  'SELECT'
) IS TRUE
UNION ALL
SELECT 'applied migration', entry.version, entry.name
FROM XMLTABLE('/table/row' PASSING
  CASE WHEN has_table_privilege(
    coalesce(to_regclass('supabase_migrations.schema_migrations')::oid, 0::oid),
    'SELECT'
  ) THEN query_to_xml(
    'SELECT version, to_jsonb(m)->>''name'' AS name FROM supabase_migrations.schema_migrations m',
    false, false, ''
  ) ELSE '<table/>'::xml END
  COLUMNS version text PATH 'version', name text PATH 'name'
) AS entry
ORDER BY version;

SELECT p.oid::regprocedure AS signature, pg_get_functiondef(p.oid) AS definition
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public' AND p.proname = 'commit_inward_batch'
  AND p.prokind = 'f'
ORDER BY p.oid::regprocedure::text;

SELECT table_name
FROM information_schema.tables
WHERE table_schema = 'public' AND table_type = 'BASE TABLE'
ORDER BY table_name;

WITH batches AS (
  SELECT left(batch_date::text, 7) AS month, count(*) AS receipt_headers,
         sum(total_items) AS recorded_receipt_serials
  FROM public.inward_batches
  GROUP BY 1
), stock AS (
  SELECT left(inward_date::text, 7) AS month, count(*) AS stock_serials
  FROM public.inventory_stock
  GROUP BY 1
)
SELECT coalesce(b.month, s.month) AS month,
       coalesce(b.receipt_headers, 0) AS receipt_headers,
       coalesce(b.recorded_receipt_serials, 0) AS recorded_receipt_serials,
       coalesce(s.stock_serials, 0) AS stock_serials
FROM batches b FULL JOIN stock s ON s.month = b.month
ORDER BY 1;

SELECT s.id, s.dispatch_date, s.total_panels + s.total_inverters AS recorded_total,
       count(i.id) AS saved_lines
FROM public.dispatch_sessions s
LEFT JOIN public.dispatch_items i ON i.session_id = s.id
GROUP BY s.id, s.dispatch_date, s.total_panels, s.total_inverters
HAVING s.total_panels + s.total_inverters IS DISTINCT FROM count(i.id)
ORDER BY s.dispatch_date, s.id;

-- Inspect explicit links and available scope/filter columns before running coverage queries.
SELECT table_name, column_name, data_type
FROM information_schema.columns
WHERE table_schema = 'public'
  AND (table_name IN ('inward_batches', 'inventory_stock', 'dispatch_sessions', 'dispatch_items')
       OR table_name LIKE '%receipt%' OR table_name LIKE '%inward%')
ORDER BY table_name, ordinal_position;

-- Candidate discovery only. Shared candidates and matching totals prove no links.
-- Compare each list against an original batch export or invoice before any separate backfill.
WITH candidates AS (
  SELECT b.id, s.id AS stock_id, s.serial_raw,
         count(*) OVER (PARTITION BY s.id) AS matching_headers
  FROM public.inward_batches b
  JOIN public.inventory_stock s ON s.inward_date = b.batch_date
    AND s.inward_supplier = b.supplier_name
    AND nullif(btrim(s.inward_challan), '') IS NOT DISTINCT FROM nullif(btrim(b.challan_no), '')
)
SELECT b.id AS batch_id, b.supplier_name, b.batch_date, b.total_items AS recorded_total,
       to_jsonb(b)->>'invoice_no' AS invoice_number, b.challan_no,
       b.brand, b.product_type AS item_type, b.created_at,
       coalesce(to_jsonb(b)->>'client_event_id',to_jsonb(b)->>'retry_id') AS retry_id,
       coalesce(jsonb_agg(jsonb_build_object('serial',c.serial_raw,
         'test_looking', c.serial_raw ~ '^(0*[1-9]|0*[12][0-9]|0*30)$|[[:space:]]')
         ORDER BY c.serial_raw)
         FILTER (WHERE c.stock_id IS NOT NULL), '[]'::jsonb) AS candidate_stock_serials,
       CASE WHEN b.total_items > 0 AND count(c.stock_id) = b.total_items
              AND bool_and(c.matching_headers = 1) THEN 'unambiguous candidate set; proof required'
            ELSE 'ambiguous; proof required' END AS candidate_assessment
FROM public.inward_batches b LEFT JOIN candidates c ON c.id = b.id
WHERE b.batch_date BETWEEN '2026-11-19' AND '2026-11-20'
GROUP BY b.id
ORDER BY b.batch_date, b.id;

-- Owner-only aggregate. NULL or absent warehouse means no verified attribution.
SELECT count(*) AS unassigned_dispatches, min(dispatch_date) AS first_dispatch_date,
       max(dispatch_date) AS last_dispatch_date
FROM public.dispatch_sessions s
WHERE to_jsonb(s)->>'warehouse_id' IS NULL;
