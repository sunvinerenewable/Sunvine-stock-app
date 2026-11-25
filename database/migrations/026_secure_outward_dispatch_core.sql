BEGIN;

CREATE OR REPLACE FUNCTION public.commit_outward_dispatch_core(
    p_party_name   TEXT,
    p_challan_no   TEXT,
    p_vehicle_no   TEXT,
    p_session_id   TEXT,
    p_items        JSONB,   -- Array of objects: [{ "serial_raw": "...", "brand": "..." }]
    p_remarks      TEXT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER SET search_path=pg_catalog
AS $$
DECLARE
    v_today        TEXT := TO_CHAR(CURRENT_DATE, 'YYYY-MM-DD');
    v_now          TIMESTAMPTZ := NOW();
    v_panels       INTEGER := 0;
    v_inverters    INTEGER := 0;
    v_item         JSONB;
    v_norm         TEXT;
    v_stock_row    RECORD;
    v_session_id   TEXT := p_session_id;
BEGIN
    IF NOT public.scanner_signed_in() THEN
        RAISE EXCEPTION 'Sign in required' USING ERRCODE = '42501';
    END IF;

    IF p_party_name IS NULL OR TRIM(p_party_name) = '' THEN
        RAISE EXCEPTION 'Customer party name is required';
    END IF;

    IF p_items IS NULL OR jsonb_array_length(p_items) = 0 THEN
        RAISE EXCEPTION 'At least one item is required for outward dispatch';
    END IF;

    -- Fallback session ID if not provided
    IF v_session_id IS NULL OR TRIM(v_session_id) = '' THEN
        v_session_id := 'DSP-' || TO_CHAR(v_now, 'YYYYMMDD') || '-' || LPAD((EXTRACT(EPOCH FROM v_now)::BIGINT % 100000)::TEXT, 5, '0');
    END IF;

    IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_items) i GROUP BY i->>'serial_raw',i->>'brand' HAVING count(*)>1) THEN
        RAISE EXCEPTION 'Duplicate dispatch line' USING ERRCODE='22023';
    END IF;

    -- 1. Validation loop: check existence and AVAILABLE status for all items before any writes
    FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
        v_norm := UPPER(REGEXP_REPLACE(TRIM(v_item->>'serial_raw'), '[\s\-_]', '', 'g'));

        SELECT * INTO v_stock_row
        FROM public.inventory_stock
        WHERE serial_raw = v_item->>'serial_raw' AND brand = v_item->>'brand' FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Serial % is not found in inward inventory.', (v_item->>'serial_raw');
        END IF;

        IF v_stock_row.status != 'AVAILABLE' THEN
            RAISE EXCEPTION 'Serial % is already % (Dispatched to: %, Date: %). Cannot dispatch again.',
                v_stock_row.serial_raw,
                v_stock_row.status,
                COALESCE(v_stock_row.outward_party, 'Unknown'),
                COALESCE(v_stock_row.outward_date, 'Unknown');
        END IF;

        IF v_stock_row.item_type = 'PANEL' THEN
            v_panels := v_panels + 1;
        ELSE
            v_inverters := v_inverters + 1;
        END IF;
    END LOOP;

    -- 2. Insert dispatch session including remarks
    INSERT INTO public.dispatch_sessions (
        id,
        party_name,
        dispatch_date,
        challan_no,
        vehicle_no,
        total_panels,
        total_inverters,
        remarks,
        created_at
    ) VALUES (
        v_session_id,
        p_party_name,
        v_today,
        p_challan_no,
        p_vehicle_no,
        v_panels,
        v_inverters,
        p_remarks,
        v_now
    ) ON CONFLICT (id) DO UPDATE SET
        total_panels = public.dispatch_sessions.total_panels + EXCLUDED.total_panels,
        total_inverters = public.dispatch_sessions.total_inverters + EXCLUDED.total_inverters,
        is_merged = TRUE,
        remarks = COALESCE(EXCLUDED.remarks, public.dispatch_sessions.remarks);

    -- 3. Write dispatch items and update inventory_stock
    FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
        INSERT INTO public.dispatch_items (
            session_id,
            serial_raw,
            serial_normalized,
            brand,
            item_type,
            wattage_or_capacity,
            dcr_type,
            scanned_at
        )
        SELECT
            v_session_id,
            s.serial_raw,
            s.serial_normalized,
            s.brand,
            s.item_type,
            s.wattage_or_capacity,
            s.dcr_type,
            v_now
        FROM public.inventory_stock s
        WHERE s.serial_raw = v_item->>'serial_raw' AND s.brand = v_item->>'brand';

        UPDATE public.inventory_stock
        SET
            status = 'DISPATCHED',
            outward_party = p_party_name,
            outward_date = v_today,
            outward_challan = p_challan_no,
            outward_vehicle = p_vehicle_no,
            updated_at = v_now
        WHERE serial_raw = v_item->>'serial_raw' AND brand = v_item->>'brand';
    END LOOP;

    RETURN jsonb_build_object(
        'session_id', v_session_id,
        'party_name', p_party_name,
        'dispatch_date', v_today,
        'challan_no', p_challan_no,
        'vehicle_no', p_vehicle_no,
        'total_panels', v_panels,
        'total_inverters', v_inverters,
        'remarks', p_remarks,
        'status', 'SUCCESS'
    );
END;
$$;

REVOKE ALL ON FUNCTION public.commit_outward_dispatch_core(text,text,text,text,jsonb,text)
    FROM PUBLIC, anon, authenticated;

COMMIT;
