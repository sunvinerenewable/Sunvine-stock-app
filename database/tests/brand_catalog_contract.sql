-- Run only on a disposable Supabase database after the catalog migrations.
-- All fixture rows and receipt movements are rolled back.
BEGIN;

DO $$
DECLARE
    actor uuid;
    fixture_brand text := 'Catalog Fixture ' || gen_random_uuid()::text;
    event_id uuid := gen_random_uuid();
    rejected_event_id uuid := gen_random_uuid();
    serial text := '00-AbC-' || gen_random_uuid()::text;
    items jsonb;
    initial_result jsonb;
    replay_result jsonb;
    error_hint text;
BEGIN
    SELECT id INTO actor FROM public.scanner_users WHERE active LIMIT 1;
    IF actor IS NULL THEN
        RAISE EXCEPTION 'Seed an active scanner account in the disposable database first.';
    END IF;

    INSERT INTO public.brands (name, product_type, default_capacity,
        dcr_wattages, non_dcr_wattages, is_active)
    VALUES (fixture_brand, 'PANEL', '710W', ARRAY['700W', '710W'],
        ARRAY['710W', '730W'], true);

    PERFORM set_config('request.jwt.claim.sub', actor::text, true);
    PERFORM set_config('request.jwt.claims',
        jsonb_build_object('sub', actor, 'role', 'authenticated')::text, true);

    items := jsonb_build_array(jsonb_build_object(
        'serial_raw', serial, 'brand', fixture_brand, 'item_type', 'PANEL',
        'wattage_or_capacity', '710W', 'wattage_wp', 710, 'dcr_type', 'NON_DCR'));

    initial_result := public.commit_inward_batch(event_id, NULL, NULL, items);
    IF (initial_result->>'total_items')::integer IS DISTINCT FROM 1 THEN
        RAISE EXCEPTION 'New catalog brand receipt was not acknowledged.';
    END IF;

    -- Retire the selected eligibility after the first successful receipt.
    UPDATE public.brands SET non_dcr_wattages = ARRAY['730W']
    WHERE name = fixture_brand;

    replay_result := public.commit_inward_batch(event_id, NULL, NULL, items);
    IF replay_result IS DISTINCT FROM initial_result THEN
        RAISE EXCEPTION 'A catalog edit changed a previously accepted acknowledgement.';
    END IF;
    IF (SELECT count(*) FROM public.inventory_stock
        WHERE brand = fixture_brand AND serial_raw = serial) <> 1 THEN
        RAISE EXCEPTION 'Receipt retry duplicated stock or altered the raw serial.';
    END IF;

    items := jsonb_set(items, '{0,serial_raw}', to_jsonb(serial || '-Rejected'));
    BEGIN
        PERFORM public.commit_inward_batch(rejected_event_id, NULL, NULL, items);
        RAISE EXCEPTION 'Invalid catalog classification was accepted.';
    EXCEPTION WHEN SQLSTATE '22023' THEN
        GET STACKED DIAGNOSTICS error_hint = PG_EXCEPTION_HINT;
        IF error_hint IS DISTINCT FROM 'inward_catalog_mismatch' THEN
            RAISE;
        END IF;
    END;

    IF EXISTS (SELECT 1 FROM public.inventory_stock
        WHERE brand = fixture_brand AND serial_raw = serial || '-Rejected') THEN
        RAISE EXCEPTION 'Rejected receipt created stock.';
    END IF;
END;
$$;

ROLLBACK;
