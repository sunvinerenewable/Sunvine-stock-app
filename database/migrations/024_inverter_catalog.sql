BEGIN;

-- APS already identifies the panel catalog row. Brand names are unique.
INSERT INTO public.brands
  (name, product_type, default_capacity, dcr_wattages, non_dcr_wattages, is_active)
VALUES
  ('Vsole', 'INVERTER', '2.2kW', ARRAY[]::text[],
    ARRAY['2.2kW', '3.3kW', '3.6kW', '4.2kW', '4.7kW', '5.4kW', '6.0kW'], true),
  ('Polycab', 'INVERTER', '2.2kW', ARRAY[]::text[],
    ARRAY['2.2kW', '3.3kW', '3.6kW', '4kW', '4.6kW', '5kW', '5.5kW', '6kW'], true),
  ('APS Inverter', 'INVERTER', '3.6kW', ARRAY[]::text[],
    ARRAY['3.6kW', '4kW', '5.2kW', '6kW'], true)
ON CONFLICT (name) DO UPDATE SET
  product_type = EXCLUDED.product_type,
  default_capacity = EXCLUDED.default_capacity,
  dcr_wattages = EXCLUDED.dcr_wattages,
  non_dcr_wattages = EXCLUDED.non_dcr_wattages,
  is_active = EXCLUDED.is_active;

COMMIT;
