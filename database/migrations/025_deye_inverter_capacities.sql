BEGIN;

INSERT INTO public.brands
  (name, product_type, default_capacity, dcr_wattages, non_dcr_wattages, is_active)
VALUES
  ('Deye', 'INVERTER', '5kW', ARRAY[]::text[],
    ARRAY['3.6kW', '4kW', '4.2kW', '5kW', '6kW'], true)
ON CONFLICT (name) DO UPDATE SET
  default_capacity = EXCLUDED.default_capacity,
  non_dcr_wattages = EXCLUDED.non_dcr_wattages
WHERE brands.product_type = 'INVERTER';

COMMIT;
