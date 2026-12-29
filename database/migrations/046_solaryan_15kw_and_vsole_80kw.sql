-- ====================================================================
-- Sunvine Scanner Bridge — Migration 046: Add Solaryan 15kW & Vsole 80kW Inverters
-- ====================================================================

BEGIN;

-- 1. Add Solaryan inverter brand with 15kW capacity
INSERT INTO public.brands
  (name, product_type, default_capacity, dcr_wattages, non_dcr_wattages, is_active)
VALUES
  ('Solaryan', 'INVERTER', '15kW', ARRAY[]::text[], ARRAY['15kW'], true)
ON CONFLICT (name) DO UPDATE SET
  is_active = true,
  non_dcr_wattages = (
    SELECT array_agg(w ORDER BY substring(w FROM '\d+(?:\.\d+)?')::numeric)
    FROM (
      SELECT DISTINCT w
      FROM unnest(COALESCE(public.brands.non_dcr_wattages, '{}') || ARRAY['15kW']) AS w
    ) t
  )
WHERE public.brands.product_type = 'INVERTER';

-- 2. Add 80kW capacity to Vsole inverters (sorted numerically, preserving decimals)
UPDATE public.brands
SET non_dcr_wattages = (
  SELECT array_agg(w ORDER BY substring(w FROM '\d+(?:\.\d+)?')::numeric)
  FROM (
    SELECT DISTINCT w
    FROM unnest(COALESCE(non_dcr_wattages, '{}') || ARRAY['80kW']) AS w
  ) t
)
WHERE name = 'Vsole'
  AND product_type = 'INVERTER';

COMMIT;
