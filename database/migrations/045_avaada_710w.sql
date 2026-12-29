-- ====================================================================
-- Sunvine Scanner Bridge — Migration 045: Add 710W to Avaada Panels
-- Preserves Avaada's Compulsory Non-DCR rule (see migration 021)
-- ====================================================================

BEGIN;

UPDATE public.brands
SET
  non_dcr_wattages = (
    SELECT array_agg(w ORDER BY substring(w FROM '\d+')::int)
    FROM (
      SELECT DISTINCT w
      FROM unnest(COALESCE(non_dcr_wattages, '{}') || ARRAY['710W']) AS w
    ) t
  )
WHERE name = 'Avaada' AND product_type = 'PANEL';

COMMIT;
