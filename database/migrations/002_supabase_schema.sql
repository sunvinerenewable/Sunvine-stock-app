-- ====================================================================
-- Sunvine Scanner Bridge — Supabase Schema & Initial Data
-- Run this script in: Supabase Dashboard -> SQL Editor -> New query
-- ====================================================================

-- 1. PARTIES TABLE
CREATE TABLE IF NOT EXISTS public.parties (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name TEXT NOT NULL,
    type TEXT NOT NULL CHECK (type IN ('CUSTOMER', 'SUPPLIER', 'DEALER')),
    phone TEXT,
    city TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 2. INVENTORY STOCK TABLE
CREATE TABLE IF NOT EXISTS public.inventory_stock (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    serial_normalized TEXT NOT NULL UNIQUE,
    serial_raw TEXT NOT NULL,
    item_type TEXT NOT NULL DEFAULT 'PANEL' CHECK (item_type IN ('PANEL', 'INVERTER')),
    brand TEXT NOT NULL DEFAULT 'Sunvine Solar',
    wattage_or_capacity TEXT NOT NULL DEFAULT '550W',
    wattage_wp INTEGER NOT NULL DEFAULT 550,
    dcr_type TEXT NOT NULL DEFAULT 'DCR' CHECK (dcr_type IN ('DCR', 'NON_DCR')),
    status TEXT NOT NULL DEFAULT 'AVAILABLE' CHECK (status IN ('AVAILABLE', 'DISPATCHED', 'QUARANTINED', 'DAMAGED')),
    inward_date TEXT NOT NULL DEFAULT TO_CHAR(CURRENT_DATE, 'YYYY-MM-DD'),
    inward_supplier TEXT,
    inward_challan TEXT,
    outward_date TEXT,
    outward_party TEXT,
    outward_challan TEXT,
    outward_vehicle TEXT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 3. DISPATCH SESSIONS TABLE
CREATE TABLE IF NOT EXISTS public.dispatch_sessions (
    id TEXT PRIMARY KEY,
    party_name TEXT NOT NULL,
    dispatch_date TEXT NOT NULL DEFAULT TO_CHAR(CURRENT_DATE, 'YYYY-MM-DD'),
    challan_no TEXT,
    vehicle_no TEXT,
    total_panels INTEGER NOT NULL DEFAULT 0,
    total_inverters INTEGER NOT NULL DEFAULT 0,
    is_merged BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 4. DISPATCH ITEMS TABLE
CREATE TABLE IF NOT EXISTS public.dispatch_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    session_id TEXT NOT NULL REFERENCES public.dispatch_sessions(id) ON DELETE CASCADE,
    serial_normalized TEXT NOT NULL,
    serial_raw TEXT NOT NULL,
    item_type TEXT NOT NULL DEFAULT 'PANEL',
    brand TEXT NOT NULL,
    wattage_or_capacity TEXT NOT NULL,
    dcr_type TEXT NOT NULL DEFAULT 'DCR',
    scanned_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 5. INWARD BATCHES TABLE
CREATE TABLE IF NOT EXISTS public.inward_batches (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    supplier_name TEXT NOT NULL,
    challan_no TEXT,
    batch_date TEXT NOT NULL DEFAULT TO_CHAR(CURRENT_DATE, 'YYYY-MM-DD'),
    total_items INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- INDEXES FOR INSTANT BARCODE SEARCH & PERFORMANCE
CREATE INDEX IF NOT EXISTS idx_stock_serial_norm ON public.inventory_stock(serial_normalized);
CREATE INDEX IF NOT EXISTS idx_stock_status ON public.inventory_stock(status);
CREATE INDEX IF NOT EXISTS idx_stock_brand ON public.inventory_stock(brand);
CREATE INDEX IF NOT EXISTS idx_dispatch_party_date ON public.dispatch_sessions(party_name, dispatch_date);
CREATE INDEX IF NOT EXISTS idx_dispatch_items_session ON public.dispatch_items(session_id);

-- ENABLE ROW LEVEL SECURITY (RLS)
ALTER TABLE public.parties ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inventory_stock ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.dispatch_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.dispatch_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inward_batches ENABLE ROW LEVEL SECURITY;

-- ALLOW ANON / AUTHENTICATED ACCESS FOR SCANNER BRIDGE
DROP POLICY IF EXISTS "Public access for parties" ON public.parties;
CREATE POLICY "Public access for parties" ON public.parties FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Public access for inventory_stock" ON public.inventory_stock;
CREATE POLICY "Public access for inventory_stock" ON public.inventory_stock FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Public access for dispatch_sessions" ON public.dispatch_sessions;
CREATE POLICY "Public access for dispatch_sessions" ON public.dispatch_sessions FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Public access for dispatch_items" ON public.dispatch_items;
CREATE POLICY "Public access for dispatch_items" ON public.dispatch_items FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Public access for inward_batches" ON public.inward_batches;
CREATE POLICY "Public access for inward_batches" ON public.inward_batches FOR ALL USING (true) WITH CHECK (true);

-- SAMPLE INITIAL PARTIES
INSERT INTO public.parties (name, type, phone, city)
VALUES 
    ('Premier Solar Energy Ltd', 'CUSTOMER', '+91 98765 43210', 'Ahmedabad'),
    ('Navratan Green Energy', 'CUSTOMER', '+91 98220 11223', 'Jaipur'),
    ('Adani Solar Distribution', 'SUPPLIER', '+91 94110 55667', 'Mundra'),
    ('Waaree Energies Depot', 'SUPPLIER', '+91 99887 76655', 'Surat')
ON CONFLICT DO NOTHING;
