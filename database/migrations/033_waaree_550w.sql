-- ====================================================================
-- Sunvine Scanner Bridge — Migration 033: Add 550W to Waaree Panels
-- ====================================================================

BEGIN;

UPDATE public.brands
SET
  dcr_wattages = CASE
    WHEN '550W' = ANY(dcr_wattages) THEN dcr_wattages
    ELSE ARRAY['535W', '540W', '545W', '550W', '580W', '585W', '610W', '615W', '620W']
  END,
  non_dcr_wattages = CASE
    WHEN '550W' = ANY(non_dcr_wattages) THEN non_dcr_wattages
    ELSE ARRAY['550W', '580W', '585W', '610W', '615W', '620W']
  END
WHERE name = 'Waaree' AND product_type = 'PANEL';

COMMIT;
