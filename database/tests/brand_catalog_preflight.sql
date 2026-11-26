-- Read-only catalog and deployment audit. Run in the intended Supabase project.
BEGIN READ ONLY;

SELECT name, product_type, default_capacity, dcr_wattages,
       non_dcr_wattages, is_active
FROM public.brands
ORDER BY product_type, name;

-- Active catalog rows that require correction before adding stronger constraints.
SELECT name, product_type, default_capacity, dcr_wattages, non_dcr_wattages
FROM public.brands
WHERE is_active AND (
    nullif(btrim(name), '') IS NULL
    OR dcr_wattages IS NULL OR non_dcr_wattages IS NULL
    OR array_position(dcr_wattages, NULL::text) IS NOT NULL
    OR array_position(non_dcr_wattages, NULL::text) IS NOT NULL
    OR cardinality(dcr_wattages) <> (SELECT count(DISTINCT value) FROM unnest(dcr_wattages) AS value)
    OR cardinality(non_dcr_wattages) <> (SELECT count(DISTINCT value) FROM unnest(non_dcr_wattages) AS value)
    OR NOT coalesce(
        CASE WHEN product_type = 'PANEL'
             THEN default_capacity = ANY(dcr_wattages || non_dcr_wattages)
             ELSE default_capacity = ANY(non_dcr_wattages)
        END, false)
    OR EXISTS (
        SELECT 1 FROM unnest(dcr_wattages || non_dcr_wattages) AS value
        WHERE value !~* '^[0-9]+([.][0-9]+)?[[:space:]]*(kw|wp|w)?$'
    )
);

SELECT conname, pg_get_constraintdef(oid) AS definition
FROM pg_constraint
WHERE conrelid = 'public.brands'::regclass
ORDER BY conname;

SELECT grantee, privilege_type
FROM information_schema.role_table_grants
WHERE table_schema = 'public' AND table_name = 'brands'
ORDER BY grantee, privilege_type;

SELECT schemaname, tablename, policyname, roles, cmd, qual, with_check
FROM pg_policies
WHERE schemaname = 'public' AND tablename = 'brands';

SELECT pubname, schemaname, tablename
FROM pg_publication_tables
WHERE pubname = 'supabase_realtime'
  AND schemaname = 'public' AND tablename = 'brands';

SELECT pg_get_functiondef(
    to_regprocedure('public.commit_inward_batch(uuid,uuid,text,jsonb,text,text,text)')
) AS inward_rpc_definition;

ROLLBACK;
