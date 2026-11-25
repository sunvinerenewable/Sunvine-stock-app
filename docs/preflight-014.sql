-- Read-only and safe to run. Run before 014 in the target project.
SELECT to_regclass('public.inward_receipt_lines') AS receipt_lines_required,
       to_regclass('public.inward_receipt_requests') AS receipt_retries_required,
       to_regprocedure('public.scanner_project_stock_page(uuid)') AS dashboard_required,
       to_regprocedure('public.master_excel_snapshot(uuid,boolean,date,date,text,text)') AS previous_export,
       to_regclass('public.scoped_dispatch_requests') AS existing_dispatch_retries_optional,
       to_regprocedure('public.record_stock_return(uuid,text,text,text)') AS installed_014;
SELECT tablename,policyname,roles,cmd,qual,with_check FROM pg_policies
 WHERE schemaname='public' ORDER BY tablename,policyname;
SELECT conname,pg_get_constraintdef(oid) FROM pg_constraint
 WHERE conrelid='public.inventory_stock'::regclass AND contype IN ('u','p');
SELECT brand,serial_raw,count(*) FROM public.inventory_stock
 GROUP BY brand,serial_raw HAVING count(*)>1;
SELECT p.oid::regprocedure AS function, p.prosecdef AS security_definer,
       has_function_privilege('anon',p.oid,'EXECUTE') AS anon_execute
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname='public' AND p.prokind='f' AND NOT EXISTS (
 SELECT 1 FROM pg_depend d WHERE d.classid='pg_proc'::regclass AND d.objid=p.oid AND d.deptype='e')
 ORDER BY 1;
