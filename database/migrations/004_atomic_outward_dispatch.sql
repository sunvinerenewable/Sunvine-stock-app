-- ====================================================================
-- Sunvine Scanner Bridge — Migration 004: Atomic Outward Dispatch RPC
-- Ensures atomicity: Validates stock availability, logs dispatch session & items,
-- and updates inventory_stock to DISPATCHED in a single database transaction.
-- ====================================================================

CREATE OR REPLACE FUNCTION public.commit_outward_dispatch_atomic(
    p_party_name   TEXT,
    p_challan_no   TEXT,
    p_vehicle_no   TEXT,
    p_session_id   TEXT,
    p_items        JSONB   -- Array of objects: [{ "serial_raw": "...", "brand": "..." }]
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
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

    -- 1. Validation loop: check existence and AVAILABLE status for all items before any writes
    FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
        -- Normalize serial: uppercase, remove spaces, hyphens, underscores
        v_norm := UPPER(REGEXP_REPLACE(TRIM(v_item->>'serial_raw'), '[\s\-_]', '', 'g'));

        SELECT * INTO v_stock_row
        FROM public.inventory_stock
        WHERE serial_normalized = v_norm;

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

    -- 2. Insert dispatch session
    INSERT INTO public.dispatch_sessions (
        id,
        party_name,
        dispatch_date,
        challan_no,
        vehicle_no,
        total_panels,
        total_inverters,
        created_at
    ) VALUES (
        v_session_id,
        p_party_name,
        v_today,
        p_challan_no,
        p_vehicle_no,
        v_panels,
        v_inverters,
        v_now
    );

    -- 3. Insert dispatch items and update inventory_stock to DISPATCHED
    FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
        v_norm := UPPER(REGEXP_REPLACE(TRIM(v_item->>'serial_raw'), '[\s\-_]', '', 'g'));

        SELECT * INTO v_stock_row
        FROM public.inventory_stock
        WHERE serial_normalized = v_norm;

        INSERT INTO public.dispatch_items (
            session_id,
            serial_normalized,
            serial_raw,
            item_type,
            brand,
            wattage_or_capacity,
            dcr_type,
            scanned_at
        ) VALUES (
            v_session_id,
            v_stock_row.serial_normalized,
            v_stock_row.serial_raw,
            v_stock_row.item_type,
            v_stock_row.brand,
            v_stock_row.wattage_or_capacity,
            v_stock_row.dcr_type,
            v_now
        );

        UPDATE public.inventory_stock SET
            status          = 'DISPATCHED',
            outward_date    = v_today,
            outward_party   = p_party_name,
            outward_challan = p_challan_no,
            outward_vehicle = p_vehicle_no,
            updated_at      = v_now
        WHERE serial_normalized = v_stock_row.serial_normalized;
    END LOOP;

    RETURN jsonb_build_object(
        'id', v_session_id,
        'party_name', p_party_name,
        'dispatch_date', v_today,
        'challan_no', p_challan_no,
        'vehicle_no', p_vehicle_no,
        'total_panels', v_panels,
        'total_inverters', v_inverters,
        'created_at', v_now
    );
END;
$$;
