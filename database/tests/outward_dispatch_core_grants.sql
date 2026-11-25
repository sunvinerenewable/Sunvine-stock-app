-- Run after migrations on a disposable Supabase database.
BEGIN;

DO $$
DECLARE
    core regprocedure;
    client_role text;
BEGIN
    FOREACH core IN ARRAY ARRAY[
        'public.commit_outward_dispatch_core(text,text,text,text,jsonb)'::regprocedure,
        'public.commit_outward_dispatch_core(text,text,text,text,jsonb,text)'::regprocedure
    ] LOOP
        FOREACH client_role IN ARRAY ARRAY['anon', 'authenticated'] LOOP
            IF has_function_privilege(client_role, core, 'EXECUTE') THEN
                RAISE EXCEPTION 'Unexpected EXECUTE grant for % on %', client_role, core;
            END IF;
        END LOOP;
    END LOOP;
END;
$$;

DO $$
DECLARE
    actor uuid;
    event_id uuid := gen_random_uuid();
    session_id text := 'AUDIT-' || event_id::text;
    raw_serial text := '00-audit-' || event_id::text;
    normalized_serial text := upper(replace(raw_serial, '-', ''));
    stock_id uuid;
    items jsonb;
    initial_result jsonb;
    replay_result jsonb;
BEGIN
    SELECT id INTO actor FROM public.scanner_users WHERE active LIMIT 1;
    IF actor IS NULL THEN
        RAISE EXCEPTION 'Seed an active scanner account in the disposable database first.';
    END IF;
    PERFORM set_config('request.jwt.claim.sub', actor::text, true);
    PERFORM set_config('request.jwt.claims',
        jsonb_build_object('sub', actor, 'role', 'authenticated')::text, true);

    INSERT INTO public.inventory_stock (serial_raw, serial_normalized, brand)
    VALUES (raw_serial, normalized_serial, 'Audit Fixture')
    RETURNING id INTO stock_id;
    items := jsonb_build_array(jsonb_build_object(
        'serial_raw', raw_serial, 'brand', 'Audit Fixture'));

    initial_result := public.commit_scoped_outward_dispatch(
        event_id, 'Audit Customer', NULL, NULL, items, session_id, 'Fixture');
    replay_result := public.commit_scoped_outward_dispatch(
        event_id, 'Audit Customer', NULL, NULL, items, session_id, 'Fixture');

    IF initial_result IS DISTINCT FROM replay_result OR
       (SELECT count(*) FROM public.dispatch_items d
        WHERE d.session_id = 'AUDIT-' || event_id::text) <> 1 OR
       NOT EXISTS (SELECT 1 FROM public.dispatch_items d
                   WHERE d.session_id = 'AUDIT-' || event_id::text
                     AND d.serial_raw = raw_serial
                     AND d.serial_normalized = normalized_serial) OR
       NOT EXISTS (SELECT 1 FROM public.inventory_stock s
                   WHERE s.id = stock_id AND s.status = 'DISPATCHED') THEN
        RAISE EXCEPTION 'Dispatch identity or retry regression.';
    END IF;
END;
$$;

ROLLBACK;
