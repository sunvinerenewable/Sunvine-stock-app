-- ====================================================================
-- Sunvine Scanner Bridge — Migration 037: Add 710W to Waaree Panels
-- ====================================================================

BEGIN;

UPDATE public.brands
SET
  dcr_wattages = CASE
    WHEN '710W' = ANY(dcr_wattages) THEN dcr_wattages
    ELSE array_append(dcr_wattages, '710W')
  END,
  non_dcr_wattages = CASE
    WHEN '710W' = ANY(non_dcr_wattages) THEN non_dcr_wattages
    ELSE array_append(non_dcr_wattages, '710W')
  END
WHERE name = 'Waaree' AND product_type = 'PANEL';

COMMIT;
