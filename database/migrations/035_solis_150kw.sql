-- ====================================================================
-- Sunvine Scanner Bridge — Migration 035: Add 150kW to Solis Inverters
-- ====================================================================

BEGIN;

INSERT INTO public.brands
  (name, product_type, default_capacity, dcr_wattages, non_dcr_wattages, is_active)
VALUES
  ('Solis', 'INVERTER', '150kW', ARRAY[]::text[], ARRAY['150kW'], true)
ON CONFLICT (name) DO UPDATE SET
  is_active = true,
  default_capacity = '150kW',
  non_dcr_wattages = ARRAY['150kW']
WHERE public.brands.product_type = 'INVERTER';

COMMIT;
