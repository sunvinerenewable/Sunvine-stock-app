-- ====================================================================
-- Sunvine Scanner Bridge — Migration 029: Waaree TOPCon Dual DCR & Non-DCR
-- ====================================================================

-- Update Waaree panel brand to permit both DCR and Non-DCR for TOPCon wattages (580W-620W)
-- while keeping 535W-545W locked to DCR only.
UPDATE public.brands
SET dcr_wattages = ARRAY['535W', '540W', '545W', '580W', '585W', '610W', '615W', '620W'],
    non_dcr_wattages = ARRAY['580W', '585W', '610W', '615W', '620W']
WHERE name = 'Waaree' AND product_type = 'PANEL';
