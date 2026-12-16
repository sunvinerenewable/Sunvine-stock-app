-- ====================================================================
-- Sunvine Scanner Bridge — Migration 034: Add 150kW to Vsole Inverters
-- ====================================================================

BEGIN;

UPDATE public.brands
SET non_dcr_wattages = array_append(non_dcr_wattages, '150kW')
WHERE name = 'Vsole'
  AND product_type = 'INVERTER'
  AND NOT ('150kW' = ANY(non_dcr_wattages));

COMMIT;
