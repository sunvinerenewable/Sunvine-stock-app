-- ====================================================================
-- Sunvine Scanner Bridge — Migration 021: Brand Wattages and DCR Rules
-- Strictly seeds only the 5 approved solar panel brands and their wattages
-- ====================================================================

-- 1. ADD WATTAGE SPECIFICATION COLUMNS TO BRANDS TABLE
ALTER TABLE public.brands
    ADD COLUMN IF NOT EXISTS dcr_wattages TEXT[] DEFAULT '{}',
    ADD COLUMN IF NOT EXISTS non_dcr_wattages TEXT[] DEFAULT '{}';

-- 2. CLEAR ALL OTHER PANEL BRANDS SO ONLY THE 5 APPROVED BRANDS EXIST
DELETE FROM public.brands
WHERE product_type = 'PANEL'
  AND name NOT IN ('Adani Solar', 'Waaree', 'APS', 'Rayzon Solar', 'Avaada');

-- 3. SEED ONLY THE 5 APPROVED PANEL BRANDS WITH THEIR EXACT WATTAGE RULES

-- Adani Solar: 535-550W Compulsory DCR, 620-630W DCR & Non-DCR both
INSERT INTO public.brands (name, product_type, default_capacity, dcr_wattages, non_dcr_wattages, is_active)
VALUES (
    'Adani Solar',
    'PANEL',
    '545W',
    ARRAY['535W', '540W', '545W', '550W', '620W', '625W', '630W'],
    ARRAY['620W', '625W', '630W'],
    TRUE
)
ON CONFLICT (name) DO UPDATE SET
    default_capacity = EXCLUDED.default_capacity,
    dcr_wattages = EXCLUDED.dcr_wattages,
    non_dcr_wattages = EXCLUDED.non_dcr_wattages,
    is_active = TRUE;

-- Waaree: 535-545W DCR, 580-620W Compulsory Non-DCR (TOPCon)
INSERT INTO public.brands (name, product_type, default_capacity, dcr_wattages, non_dcr_wattages, is_active)
VALUES (
    'Waaree',
    'PANEL',
    '540W',
    ARRAY['535W', '540W', '545W'],
    ARRAY['580W', '585W', '610W', '615W', '620W'],
    TRUE
)
ON CONFLICT (name) DO UPDATE SET
    default_capacity = EXCLUDED.default_capacity,
    dcr_wattages = EXCLUDED.dcr_wattages,
    non_dcr_wattages = EXCLUDED.non_dcr_wattages,
    is_active = TRUE;

-- APS: 550W Compulsory DCR, 600W DCR & Non-DCR both
INSERT INTO public.brands (name, product_type, default_capacity, dcr_wattages, non_dcr_wattages, is_active)
VALUES (
    'APS',
    'PANEL',
    '550W',
    ARRAY['550W', '600W'],
    ARRAY['600W'],
    TRUE
)
ON CONFLICT (name) DO UPDATE SET
    default_capacity = EXCLUDED.default_capacity,
    dcr_wattages = EXCLUDED.dcr_wattages,
    non_dcr_wattages = EXCLUDED.non_dcr_wattages,
    is_active = TRUE;

-- Rayzon Solar: 545W, 550W Compulsory DCR
INSERT INTO public.brands (name, product_type, default_capacity, dcr_wattages, non_dcr_wattages, is_active)
VALUES (
    'Rayzon Solar',
    'PANEL',
    '545W',
    ARRAY['545W', '550W'],
    ARRAY[]::TEXT[],
    TRUE
)
ON CONFLICT (name) DO UPDATE SET
    default_capacity = EXCLUDED.default_capacity,
    dcr_wattages = EXCLUDED.dcr_wattages,
    non_dcr_wattages = EXCLUDED.non_dcr_wattages,
    is_active = TRUE;

-- Avaada: 720W Compulsory Non-DCR
INSERT INTO public.brands (name, product_type, default_capacity, dcr_wattages, non_dcr_wattages, is_active)
VALUES (
    'Avaada',
    'PANEL',
    '720W',
    ARRAY[]::TEXT[],
    ARRAY['720W'],
    TRUE
)
ON CONFLICT (name) DO UPDATE SET
    default_capacity = EXCLUDED.default_capacity,
    dcr_wattages = EXCLUDED.dcr_wattages,
    non_dcr_wattages = EXCLUDED.non_dcr_wattages,
    is_active = TRUE;

-- 4. INVERTER CAPACITIES
UPDATE public.brands
SET non_dcr_wattages = ARRAY['3kW', '5kW', '8kW', '10kW', '15kW', '20kW']
WHERE product_type = 'INVERTER';
