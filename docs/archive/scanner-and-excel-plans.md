# Scanner and Excel Plans Archive

This document synthesizes and archives the historical scanner goals, master snapshot, exact workbook layout, and validation history from the retired plans:
- `docs/master-excel-export-plan.md`
- `docs/exact-excel-export-plan.md`
- `docs/apk-only-master-excel-fix-plan.md`
- `plan.md`

Unabridged original text remains accessible at Git tag `pre-flutter-only`.

---

## 1. Original Scanner Goals

- **Continuous and responsive Android intake**: Decouple camera intake, manual barcode input, and Bluetooth HID gun capture from network verification.
- **Durable local queue**: Persist captured operator scans to local SQLite/disk draft storage immediately upon intake.
- **Bounded verification queue**: Asynchronously verify staged serials without blocking camera intake frames (250 ms detector cadence).
- **Atomic inventory commit**: Ensure inward receipts and outward dispatches execute atomically against Supabase with immutable client event IDs and idempotent replay semantics.
- **Quarantine and status lifecycle**: Preserve serial casing, leading zeros, brand scoping, and keep returned inventory strictly quarantined until inspection.

---

## 2. Master Snapshot & Excel Architecture

- **Format and Layout**: Master Excel workbook matching the vertical layout specification (`SOLAR STOCK_VERTICAL.xlsm`).
- **Two Worksheets**: Exactly two worksheets: **INWARD** followed by **OUTWARD**.
- **Sheet Architecture**:
  - **INWARD**: Inward Date, Supplier / Vendor, Invoice No., Item Type, Brand, Wattage, DCR / NON-DCR, Pallet ID, Warehouse, Remarks. Serials start at row 13 below totals.
  - **OUTWARD**: Dispatch Date, Customer Name, Challan / Bill No., Order / File ID, Dealer / Installer, Vehicle No., Item Type, Brand, Wattage, Remarks. Serials start at row 13 below totals.
- **Native Android Generation**: Master Excel populates the bundled template (`master_stock_template.xlsx`) via native Android Java/Kotlin APIs (`MasterWorkbook.java`), streaming directly to the device Downloads folder on Android 10+ or invoking the system share sheet.
- **Batch Export**: Separate inward and outward single-session exports continue to use the Dart `excel` package.

---

## 3. Validation & Acceptance Criteria

- **Serial Integrity**: Literal text formatting with leading zeros and letter casing preserved without scientific notation corruption.
- **Device Checks**: Verified across cold launch, authenticated Supabase session, Bluetooth HID gun input, camera barcode scan, offline queuing, and replay upon reconnection.
- **Access Controls**: Scoped to authenticated user warehouse membership. Cross-warehouse and cross-tenant reads denied at database RLS boundary.
- **No Residual Gateway**: Retired the prototype APK export gateway and hardware key attestation in favor of direct authenticated Supabase client access.
