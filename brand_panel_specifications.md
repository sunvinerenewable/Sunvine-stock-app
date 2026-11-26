# Solar Panel Brand Specifications & Dynamic Rules

The five panel brands below are the approved initial catalog. Supabase `public.brands` is authoritative for active brands, wattages, capacities, defaults, and DCR eligibility. Additional catalog entries use the same rules without a new Android or iOS release.

---

## 1. Approved Panel Brands & Wattage Specification Matrix

| Brand Name | Default Wp | DCR Wattages (Wp) | Non-DCR Wattages (Wp) | Operational Rule & Classification |
| :--- | :---: | :--- | :--- | :--- |
| **Adani Solar** | `545W` | 535W, 540W, 545W, 550W, 620W, 625W, 630W | 620W, 625W, 630W | • **535W – 550W**: Locked DCR (Mono PERC subsidy).<br>• **620W, 625W, 630W (TOPCon)**: DCR & Non-DCR both options available. |
| **Waaree** | `540W` | 535W, 540W, 545W, 580W, 585W, 610W, 615W, 620W | 580W, 585W, 610W, 615W, 620W | • **535W – 545W**: Locked DCR (Mono PERC subsidy).<br>• **580W, 585W, 610W, 615W, 620W (TOPCon)**: DCR & Non-DCR both options available. |
| **APS** | `550W` | 550W, 600W | 600W | • **550W**: Locked DCR.<br>• **600W (TOPCon)**: DCR & Non-DCR both options available. |
| **Rayzon Solar** | `545W` | 545W, 550W | *(None)* | • **545W, 550W**: Locked DCR only (No Non-DCR). |
| **Avaada** | `720W` | *(None)* | 720W | • **720W**: Locked Non-DCR only (Utility / Commercial scale). |

---

## 2. Inverter Brands & Capacities

Active inverter catalog verified against the supplied Supabase query result on 2026-11-26.

| Brand Name | Default Capacity | Non-DCR Supported Capacities | DCR Capacities |
| :--- | :---: | :--- | :---: |
| **Deye** | `5kW` | 3.6kW, 4kW, 4.2kW, 5kW, 6kW | *(N/A)* |
| **Vsole** | `2.2kW` | 2.2kW, 3.3kW, 3.6kW, 4.2kW, 4.7kW, 5.4kW, 6.0kW | *(N/A)* |
| **Polycab** | `2.2kW` | 2.2kW, 3.3kW, 3.6kW, 4kW, 4.6kW, 5kW, 5.5kW, 6kW | *(N/A)* |
| **APS Inverter** | `3.6kW` | 3.6kW, 4kW, 5.2kW, 6kW | *(N/A)* |

---

## 3. UI & Business Logic Behavior

1. **Sub-Batch Pill Selection (`DCR Pallet` vs `Non-DCR Pallet`)**:
   - Enabled dynamically based on the selected wattage's membership in the brand's database arrays.
   - A wattage present in only one array automatically selects and locks its category.
   - A wattage present in both arrays allows switching categories while preserving the selected wattage.
2. **Watt Pick Dropdown**:
   - For panels, lists the union of `brand.dcrWattages` and `brand.nonDcrWattages`.
   - For inverters, lists `brand.nonDcrWattages`.
3. **Continuous Scanner & Staging**:
   - Preserves scanned serials with exact case and leading zeros.
   - Validates inward pallets against these database-driven wattage lists before RPC submission.

---

## 4. Database Migrations

- **`021_brand_wattages_and_dcr_rules.sql`**: Added `dcr_wattages` and `non_dcr_wattages` arrays, seeded initial 5 brands, purged generic brands.
- **`029_waaree_topcon_dcr_and_non_dcr.sql`**: Configured Waaree TOPCon wattages (`580W, 585W, 610W, 615W, 620W`) in both `dcr_wattages` and `non_dcr_wattages`.
- **`030_restore_inward_catalog_validation.sql`**: Restored the catalog-aware inward RPC from migration 022. The deployed definition was verified against the owner-supplied query result.

## 5. Updating the Catalog

An authorized administrator can add or update a row in `public.brands` using `name`, `product_type`, `default_capacity`, `dcr_wattages`, `non_dcr_wattages`, and `is_active`. The default capacity must be present in the applicable array. Add a wattage to both arrays for dual eligibility, or to one array for a compulsory category. Set `is_active` to false to hide retired brands while preserving historical records.

The scanner refreshes the catalog when visible, on Realtime updates, and periodically while signed in. Its last successful catalog is cached for offline use. The inward RPC validates new receipts against the current database catalog. Catalog edits within this schema require no APK rebuild.
