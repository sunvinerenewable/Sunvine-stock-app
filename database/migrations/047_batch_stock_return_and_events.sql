-- ====================================================================
-- Sunvine Scanner Bridge — Migration 047: Batch Stock Return & Events
-- Adds atomic batch RPC record_stock_return_batch and stock_return_events
-- audit table (stores outward party/date/challan and manual remarks).
-- Keeps existing record_stock_return untouched for compatibility.
-- ====================================================================

BEGIN;

CREATE TABLE IF NOT EXISTS public.stock_return_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_id uuid NOT NULL,
  actor uuid NOT NULL,
  serial_raw text NOT NULL,
  brand text NOT NULL,
  from_status text NOT NULL,
  to_status text NOT NULL,
  outward_party text,
  outward_date text,
  outward_challan text,
  remarks text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS stock_return_events_event_id_idx
  ON public.stock_return_events (event_id);

CREATE INDEX IF NOT EXISTS stock_return_events_brand_serial_idx
  ON public.stock_return_events (brand, serial_raw, created_at DESC);

ALTER TABLE public.stock_return_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.stock_return_events FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.record_stock_return_batch(
  p_client_event_id uuid,
  p_items jsonb,
  p_disposition text DEFAULT NULL,
  p_remarks text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_remarks text := nullif(btrim(p_remarks), '');
  v_request jsonb;
  v_saved public.stock_return_requests%ROWTYPE;
  v_from_status text;
  v_to_status text;
  v_item jsonb;
  v_serial text;
  v_brand text;
  v_outward_party text;
  v_outward_date text;
  v_outward_challan text;
  v_seen text[] := ARRAY[]::text[];
  v_key text;
  v_count integer := 0;
  v_result jsonb;
BEGIN
  IF NOT public.scanner_signed_in() THEN
    RAISE EXCEPTION 'Sign in required' USING ERRCODE = '42501';
  END IF;

  IF p_disposition IS NOT NULL AND p_disposition NOT IN ('AVAILABLE', 'DAMAGED') THEN
    RAISE EXCEPTION 'Invalid inspection disposition' USING ERRCODE = '22023';
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'At least one serial is required' USING ERRCODE = '22023';
  END IF;

  v_request := jsonb_build_object(
    'op', 'batch_return',
    'items', p_items,
    'disposition', p_disposition,
    'remarks', v_remarks
  );

  INSERT INTO public.stock_return_requests (actor, event_id, request)
  VALUES (auth.uid(), p_client_event_id, v_request)
  ON CONFLICT DO NOTHING;

  SELECT * INTO STRICT v_saved
  FROM public.stock_return_requests
  WHERE actor = auth.uid() AND event_id = p_client_event_id
  FOR UPDATE;

  IF v_saved.request <> v_request THEN
    RAISE EXCEPTION 'Retry ID conflict' USING ERRCODE = '22023';
  END IF;

  IF v_saved.result IS NOT NULL THEN
    RETURN v_saved.result;
  END IF;

  v_from_status := CASE WHEN p_disposition IS NULL THEN 'DISPATCHED' ELSE 'QUARANTINED' END;
  v_to_status := coalesce(p_disposition, 'QUARANTINED');

  FOR v_item IN SELECT value FROM jsonb_array_elements(p_items)
  LOOP
    v_serial := btrim(coalesce(v_item ->> 'serial_raw', ''));
    v_brand := btrim(coalesce(v_item ->> 'brand', ''));

    IF v_serial = '' OR v_brand = '' THEN
      RAISE EXCEPTION 'Each return item must include serial_raw and brand'
        USING ERRCODE = '22023';
    END IF;

    v_key := lower(v_brand) || '::' || v_serial;
    IF v_key = ANY(v_seen) THEN
      RAISE EXCEPTION 'Duplicate serial % (%) in return batch', v_serial, v_brand
        USING ERRCODE = '22023';
    END IF;
    v_seen := array_append(v_seen, v_key);

    UPDATE public.inventory_stock
    SET status = v_to_status,
        updated_at = now()
    WHERE serial_raw = v_serial
      AND brand = v_brand
      AND deleted_at IS NULL
      AND status = v_from_status
    RETURNING outward_party, outward_date, outward_challan
    INTO v_outward_party, v_outward_date, v_outward_challan;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Serial % (%) is not in % status', v_serial, v_brand, v_from_status
        USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.stock_return_events (
      event_id,
      actor,
      serial_raw,
      brand,
      from_status,
      to_status,
      outward_party,
      outward_date,
      outward_challan,
      remarks
    ) VALUES (
      p_client_event_id,
      auth.uid(),
      v_serial,
      v_brand,
      v_from_status,
      v_to_status,
      v_outward_party,
      v_outward_date,
      v_outward_challan,
      v_remarks
    );

    v_count := v_count + 1;
  END LOOP;

  v_result := jsonb_build_object(
    'count', v_count,
    'status', v_to_status
  );

  UPDATE public.stock_return_requests
  SET result = v_result
  WHERE actor = auth.uid() AND event_id = p_client_event_id;

  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.record_stock_return_batch(uuid, jsonb, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_stock_return_batch(uuid, jsonb, text, text) TO authenticated;

COMMIT;
