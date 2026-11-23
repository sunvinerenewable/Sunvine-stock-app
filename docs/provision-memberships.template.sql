BEGIN;

INSERT INTO public.scanner_warehouses(id, organization_id, name)
VALUES ('<WAREHOUSE_UUID>'::uuid, '<ORGANIZATION_UUID>'::uuid, '<WAREHOUSE_NAME>');

INSERT INTO public.scanner_memberships(user_id, warehouse_id, can_receive, can_dispatch)
VALUES ('<SUPABASE_AUTH_USER_UUID>'::uuid, '<WAREHOUSE_UUID>'::uuid, false, false);

COMMIT;
