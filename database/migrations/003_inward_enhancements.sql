-- ====================================================================
-- Sunvine Scanner Bridge — Migration 003: Inward Enhancements
-- Adds dynamic brands management and enhances inward batch tracking
-- ====================================================================

-- 1. BRANDS TABLE
CREATE TABLE IF NOT EXISTS public.brands (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name TEXT NOT NULL UNIQUE,
    product_type TEXT NOT NULL DEFAULT 'PANEL' CHECK (product_type IN ('PANEL', 'INVERTER', 'BOTH')),
    default_capacity TEXT NOT NULL DEFAULT '550W',
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- SEED COMMON SOLAR PANEL & INVERTER BRANDS
INSERT INTO public.brands (name, product_type, default_capacity)
VALUES
    ('Sunvine Solar', 'PANEL', '550W'),
    ('Waaree', 'PANEL', '540W'),
    ('Adani Solar', 'PANEL', '545W'),
    ('Rayzon Solar', 'PANEL', '550W'),
    ('Vikram Solar', 'PANEL', '550W'),
    ('Goldi Solar', 'PANEL', '540W'),
    ('Tata Power Solar', 'PANEL', '545W'),
    ('Sunvine Power', 'INVERTER', '5kW'),
    ('Growatt', 'INVERTER', '5kW'),
    ('Deye', 'INVERTER', '5kW'),
    ('Solis', 'INVERTER', '5kW'),
    ('Sungrow', 'INVERTER', '10kW')
ON CONFLICT (name) DO NOTHING;

-- 2. ENHANCE INWARD BATCHES TABLE
ALTER TABLE public.inward_batches 
    ADD COLUMN IF NOT EXISTS batch_code TEXT UNIQUE,
    ADD COLUMN IF NOT EXISTS vehicle_no TEXT,
    ADD COLUMN IF NOT EXISTS remarks TEXT,
    ADD COLUMN IF NOT EXISTS product_type TEXT DEFAULT 'PANEL',
    ADD COLUMN IF NOT EXISTS brand TEXT,
    ADD COLUMN IF NOT EXISTS dcr_type TEXT;

-- 3. INDEXES
CREATE INDEX IF NOT EXISTS idx_brands_type_active ON public.brands(product_type, is_active);
CREATE INDEX IF NOT EXISTS idx_inward_batches_code ON public.inward_batches(batch_code);

-- 4. RLS POLICIES FOR BRANDS
ALTER TABLE public.brands ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Public access for brands" ON public.brands;
CREATE POLICY "Public access for brands" ON public.brands FOR ALL USING (true) WITH CHECK (true);
