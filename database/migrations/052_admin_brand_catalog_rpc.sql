-- ====================================================================
-- Sunvine Scanner Bridge — Migration 052: Admin Brand & Wattage Catalog RPCs
-- One-time migration allowing super_admin to add/update brands, DCR/Non-DCR
-- wattages, and inverter capacities directly from the app (realtime synced).
-- Brands are hidden/restored via is_active (no hard delete).
-- ====================================================================

BEGIN;

CREATE OR REPLACE FUNCTION public.admin_upsert_brand(
  p_name text,
  p_product_type text,
  p_dcr_wattages text[] DEFAULT ARRAY[]::text[],
  p_non_dcr_wattages text[] DEFAULT ARRAY[]::text[],
  p_default_capacity text DEFAULT NULL,
  p_is_active boolean DEFAULT true
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_name text := btrim(coalesce(p_name, ''));
  v_type text := upper(btrim(coalesce(p_product_type, '')));
  v_dcr text[];
  v_non_dcr text[];
  v_default text := nullif(btrim(coalesce(p_default_capacity, '')), '');
  v_row public.brands%ROWTYPE;
BEGIN
  IF NOT public.scanner_is_admin() THEN
    RAISE EXCEPTION 'Super admin access required' USING ERRCODE = '42501';
  END IF;

  IF v_name = '' THEN
    RAISE EXCEPTION 'Brand name is required' USING ERRCODE = '22023';
  END IF;

  IF v_type NOT IN ('PANEL', 'INVERTER') THEN
    RAISE EXCEPTION 'Product type must be PANEL or INVERTER' USING ERRCODE = '22023';
  END IF;

  -- Deduplicate and sort numerically (supports decimals like 2.2kW, 3.6kW).
  SELECT coalesce(
    array_agg(w ORDER BY substring(w FROM '\d+(?:\.\d+)?')::numeric, w),
    ARRAY[]::text[]
  )
  INTO v_dcr
  FROM (
    SELECT DISTINCT btrim(u) AS w
    FROM unnest(coalesce(p_dcr_wattages, ARRAY[]::text[])) AS u
    WHERE btrim(coalesce(u, '')) <> ''
      AND substring(btrim(u) FROM '\d+(?:\.\d+)?') IS NOT NULL
  ) t;

  SELECT coalesce(
    array_agg(w ORDER BY substring(w FROM '\d+(?:\.\d+)?')::numeric, w),
    ARRAY[]::text[]
  )
  INTO v_non_dcr
  FROM (
    SELECT DISTINCT btrim(u) AS w
    FROM unnest(coalesce(p_non_dcr_wattages, ARRAY[]::text[])) AS u
    WHERE btrim(coalesce(u, '')) <> ''
      AND substring(btrim(u) FROM '\d+(?:\.\d+)?') IS NOT NULL
  ) t;

  IF v_type = 'INVERTER' THEN
    v_dcr := ARRAY[]::text[];
  END IF;

  IF v_default IS NULL THEN
    v_default := coalesce(
      CASE WHEN array_length(v_dcr, 1) > 0 THEN v_dcr[1] END,
      CASE WHEN array_length(v_non_dcr, 1) > 0 THEN v_non_dcr[1] END,
      ''
    );
  END IF;

  INSERT INTO public.brands (
    name,
    product_type,
    default_capacity,
    dcr_wattages,
    non_dcr_wattages,
    is_active
  ) VALUES (
    v_name,
    v_type,
    v_default,
    v_dcr,
    v_non_dcr,
    coalesce(p_is_active, true)
  )
  ON CONFLICT (name) DO UPDATE SET
    product_type = EXCLUDED.product_type,
    default_capacity = CASE
      WHEN EXCLUDED.default_capacity <> '' THEN EXCLUDED.default_capacity
      ELSE public.brands.default_capacity
    END,
    dcr_wattages = EXCLUDED.dcr_wattages,
    non_dcr_wattages = EXCLUDED.non_dcr_wattages,
    is_active = EXCLUDED.is_active
  RETURNING * INTO v_row;

  RETURN to_jsonb(v_row);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_upsert_brand(text, text, text[], text[], text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_upsert_brand(text, text, text[], text[], text, boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_set_brand_active(
  p_name text,
  p_is_active boolean
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_name text := btrim(coalesce(p_name, ''));
  v_row public.brands%ROWTYPE;
BEGIN
  IF NOT public.scanner_is_admin() THEN
    RAISE EXCEPTION 'Super admin access required' USING ERRCODE = '42501';
  END IF;

  UPDATE public.brands
  SET is_active = coalesce(p_is_active, true)
  WHERE name = v_name
  RETURNING * INTO v_row;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Brand "%" not found', v_name USING ERRCODE = '22023';
  END IF;

  RETURN to_jsonb(v_row);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_brand_active(text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_brand_active(text, boolean) TO authenticated;

COMMIT;
