-- Read-only and safe to run in the Supabase SQL editor. Run before 005–007.
-- A missing baseline object or a type mismatch blocks rollout. Planned objects
-- should be absent on a clean deploy. Inspect definitions for changed objects.

WITH expected(table_name, column_name, type_name, phase) AS (
  SELECT v.table_name, c.key, c.value, v.phase
  FROM (VALUES
    ('auth.users','{"id":"uuid"}'::jsonb,'baseline'),
    ('public.parties','{"id":"uuid","name":"text","type":"text"}','baseline'),
    ('public.inventory_stock','{"id":"uuid","serial_normalized":"text","serial_raw":"text","item_type":"text","brand":"text","wattage_or_capacity":"text","wattage_wp":"integer","dcr_type":"text","status":"text","inward_date":"text","inward_supplier":"text","inward_challan":"text","outward_date":"text","outward_party":"text","outward_challan":"text","outward_vehicle":"text","updated_at":"timestamp with time zone"}','baseline'),
    ('public.inward_batches','{"id":"uuid","supplier_name":"text","challan_no":"text","batch_date":"text","total_items":"integer","created_at":"timestamp with time zone","batch_code":"text","vehicle_no":"text","remarks":"text","product_type":"text","brand":"text","dcr_type":"text"}','baseline'),
    ('public.dispatch_sessions','{"id":"text","party_name":"text","dispatch_date":"text","challan_no":"text","vehicle_no":"text","total_panels":"integer","total_inverters":"integer","is_merged":"boolean","created_at":"timestamp with time zone"}','baseline'),
    ('public.dispatch_items','{"id":"uuid","session_id":"text","serial_normalized":"text","serial_raw":"text","item_type":"text","brand":"text","wattage_or_capacity":"text","dcr_type":"text","scanned_at":"timestamp with time zone"}','baseline'),
    ('public.scanner_warehouses','{"id":"uuid","organization_id":"uuid","name":"text"}','005'),
    ('public.scanner_memberships','{"user_id":"uuid","warehouse_id":"uuid","can_receive":"boolean"}','005'),
    ('public.parties','{"organization_id":"uuid"}','005'),
    ('public.inventory_stock','{"warehouse_id":"uuid"}','005'),
    ('public.inward_batches','{"warehouse_id":"uuid"}','005'),
    ('public.dispatch_sessions','{"warehouse_id":"uuid"}','005'),
    ('public.inward_receipt_lines','{"batch_id":"uuid","stock_id":"uuid","serial_raw":"text","brand":"text","item_type":"text","capacity":"text","dcr_type":"text"}','005'),
    ('public.inward_receipt_requests','{"actor":"uuid","event_id":"uuid","request":"jsonb","batch_id":"uuid"}','005'),
    ('public.scanner_memberships','{"can_dispatch":"boolean"}','007'),
    ('public.scoped_dispatch_requests','{"actor":"uuid","event_id":"uuid","request":"jsonb","warehouse_id":"uuid","result":"jsonb"}','007')
  ) v(table_name,cols,phase)
  CROSS JOIN LATERAL jsonb_each_text(v.cols) c
)
SELECT e.*, format_type(a.atttypid,a.atttypmod) AS actual_type,
       CASE WHEN a.attname IS NULL THEN 'missing'
            WHEN format_type(a.atttypid,a.atttypmod) <> e.type_name THEN 'type mismatch'
            ELSE 'present' END AS result
FROM expected e LEFT JOIN pg_attribute a ON a.attrelid=to_regclass(e.table_name)
  AND a.attname=e.column_name AND a.attnum>0 AND NOT a.attisdropped
ORDER BY phase, table_name, column_name;

WITH expected(signature, return_type, phase) AS (VALUES
  ('auth.uid()','uuid','baseline'),
  ('public.commit_outward_dispatch_atomic(text,text,text,text,jsonb)','jsonb','baseline'),
  ('public.commit_inward_batch(uuid,uuid,uuid,text,jsonb)','jsonb','005'),
  ('public.master_excel_snapshot(uuid,boolean,date,date,text,text)','jsonb','006'),
  ('public.commit_scoped_outward_dispatch(uuid,text,text,text,jsonb,text)','jsonb','007'),
  ('public.commit_outward_dispatch_core(text,text,text,text,jsonb)','jsonb','007')
)
SELECT e.*, p.oid IS NOT NULL AS present,
  pg_get_function_result(p.oid) AS actual_result, p.prosecdef AS security_definer,
  p.proacl AS grants,
  CASE WHEN p.oid IS NOT NULL THEN pg_get_functiondef(p.oid) END AS definition
FROM expected e LEFT JOIN pg_proc p ON p.oid=to_regprocedure(e.signature)
ORDER BY phase,signature;

WITH expected(table_name, policy_name) AS (VALUES
  ('parties','Public access for parties'),
  ('inventory_stock','Public access for inventory_stock'),
  ('inward_batches','Public access for inward_batches'),
  ('dispatch_sessions','Public access for dispatch_sessions'),
  ('dispatch_items','Public access for dispatch_items')
)
SELECT e.*, c.relrowsecurity AS rls_enabled, p.policyname IS NOT NULL AS present,
       p.cmd,p.roles,p.qual,p.with_check
FROM expected e
LEFT JOIN pg_class c ON c.oid=to_regclass('public.'||e.table_name)
LEFT JOIN pg_policies p ON p.schemaname='public' AND p.tablename=e.table_name AND p.policyname=e.policy_name
ORDER BY table_name;

-- Extra policies and constraints can change the effect of the migration.
SELECT tablename,policyname,cmd,roles,qual,with_check
FROM pg_policies WHERE schemaname='public'
  AND tablename IN ('parties','inventory_stock','inward_batches','dispatch_sessions','dispatch_items')
ORDER BY tablename,policyname;

-- Effective table grants before row policies are evaluated.
SELECT rel::text AS table_name,
       has_table_privilege('anon',rel,'SELECT') AS anon_select,
       has_table_privilege('anon',rel,'INSERT') AS anon_insert,
       has_table_privilege('anon',rel,'UPDATE') AS anon_update,
       has_table_privilege('anon',rel,'DELETE') AS anon_delete
FROM (VALUES (to_regclass('public.inventory_stock')), (to_regclass('public.inward_batches')),
             (to_regclass('public.dispatch_sessions')), (to_regclass('public.dispatch_items'))) t(rel)
ORDER BY 1;

SELECT conrelid::regclass AS table_name,conname,pg_get_constraintdef(oid) AS definition
FROM pg_constraint
WHERE conrelid IN (to_regclass('public.inventory_stock'),to_regclass('public.dispatch_items'),
  to_regclass('public.dispatch_sessions'),to_regclass('public.inward_batches'),to_regclass('public.parties'),
  to_regclass('auth.users'))
ORDER BY conrelid::regclass::text,conname;

-- Compare the checked-in legacy public schema (002 + 003 inward enhancements)
-- to deployment, before any new migrations. The absent scoped 003 cannot be
-- reconstructed from its filename. Review its expected objects separately below.
WITH checkout(name) AS (VALUES ('brands'),('dispatch_items'),('dispatch_sessions'),
 ('inventory_stock'),('inward_batches'),('parties')),
 deployed(name) AS (SELECT table_name::text FROM information_schema.tables
   WHERE table_schema='public' AND table_type='BASE TABLE')
SELECT coalesce(c.name,d.name) AS table_name,
  CASE WHEN c.name IS NULL THEN 'deployed only' ELSE 'checkout only' END AS difference
FROM checkout c FULL JOIN deployed d ON c.name=d.name
WHERE c.name IS NULL OR d.name IS NULL ORDER BY 1;

WITH checkout(name) AS (VALUES ('commit_outward_dispatch_atomic')),
 deployed(name) AS (SELECT DISTINCT p.proname::text FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
   WHERE n.nspname='public' AND p.prokind='f' AND NOT EXISTS (
     SELECT 1 FROM pg_depend d WHERE d.classid='pg_proc'::regclass
       AND d.objid=p.oid AND d.deptype='e'))
SELECT coalesce(c.name,d.name) AS function_name,
  CASE WHEN c.name IS NULL THEN 'deployed only' ELSE 'checkout only' END AS difference
FROM checkout c FULL JOIN deployed d ON c.name=d.name
WHERE c.name IS NULL OR d.name IS NULL ORDER BY 1;

SELECT 'database/migrations/003_supabase_inventory_operations.sql' AS missing_checkout_file,
       ARRAY(SELECT v.name FROM (VALUES ('scanner_organizations'),('scanner_warehouses'),('scanner_memberships')) v(name)
             WHERE to_regclass('public.'||v.name) IS NOT NULL) AS deployed_scoped_tables,
       ARRAY(SELECT p.oid::regprocedure::text FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
             WHERE n.nspname='public' AND p.proname IN ('commit_inward_batch','commit_outward_dispatch',
               'commit_inventory_return','inspect_inventory_return') ORDER BY 1) AS deployed_scoped_functions;
