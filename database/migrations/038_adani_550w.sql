-- ====================================================================
-- Sunvine Scanner Bridge — Migration 038: Add 550W and 555W to Adani Solar Panels
-- ====================================================================

BEGIN;

UPDATE public.brands
SET
  dcr_wattages = (
    SELECT array_agg(w ORDER BY substring(w FROM '\d+')::int)
    FROM (
      SELECT DISTINCT w
      FROM unnest(COALESCE(dcr_wattages, '{}') || ARRAY['550W', '555W']) AS w
    ) t
  ),
  non_dcr_wattages = (
    SELECT array_agg(w ORDER BY substring(w FROM '\d+')::int)
    FROM (
      SELECT DISTINCT w
      FROM unnest(COALESCE(non_dcr_wattages, '{}') || ARRAY['550W', '555W']) AS w
    ) t
  )
WHERE name = 'Adani Solar' AND product_type = 'PANEL';

COMMIT;
