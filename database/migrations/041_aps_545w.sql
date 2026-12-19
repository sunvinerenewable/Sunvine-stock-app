-- ====================================================================
-- Sunvine Scanner Bridge — Migration 041: Add 545W to APS Panels
-- ====================================================================

BEGIN;

UPDATE public.brands
SET
  dcr_wattages = (
    SELECT array_agg(w ORDER BY substring(w FROM '\d+')::int)
    FROM (
      SELECT DISTINCT w
      FROM unnest(COALESCE(dcr_wattages, '{}') || ARRAY['545W']) AS w
    ) t
  ),
  non_dcr_wattages = (
    SELECT array_agg(w ORDER BY substring(w FROM '\d+')::int)
    FROM (
      SELECT DISTINCT w
      FROM unnest(COALESCE(non_dcr_wattages, '{}') || ARRAY['545W']) AS w
    ) t
  )
WHERE name = 'APS' AND product_type = 'PANEL';

COMMIT;
