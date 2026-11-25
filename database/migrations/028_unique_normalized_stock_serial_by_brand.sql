BEGIN;

-- Preserve historical records. An existing collision must be reconciled
-- before the unique index can be installed.
CREATE UNIQUE INDEX inventory_stock_brand_serial_normalized_key
    ON public.inventory_stock (brand, serial_normalized);

COMMIT;
