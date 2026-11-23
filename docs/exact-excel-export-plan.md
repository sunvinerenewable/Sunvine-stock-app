# Exact Master Excel export

## Goal and current state

Use a signed-in user's authorized Supabase warehouse data to download a
workbook matching the reference `SOLAR STOCK_VERTICAL(1).xlsm`. The same
account-based flow must work on the debug build and the existing signed
Android release build. Preserve the current Android signing configuration
and use the existing authorized Stock Dashboard for database viewing.

The demo fallback is removed. Master Excel fills a bundled template using
the approved Android ZIP/XML APIs. The separate single-file export actions
still use their existing Dart package. The inspected local workbook
`SOLAR STOCK_VERTICAL.xlsm` has a hidden STOCK sheet, visible INWARD
and OUTWARD sheets, and an embedded VBA project. The screenshot agrees with
its visible INWARD row layout. Verify the exact attached revision by hash
before treating the local file as canonical.

## Implementation sequence

1. **Confirm the reference.** The Android writer pins the SHA-256 of the
   bundled template prepared from the inspected local reference.
   Keep the source workbook private. Preparing the asset clears old visible movement
   data, unused shared strings, and hidden dashboard counts. The VBA project
   is preserved without execution. Review VBA and document metadata before
   distributing generated files.
2. **Validate access in both builds.** Reuse the existing Supabase Auth and
   warehouse picker. Build dev and release with their existing signing
   configuration. Use a verified warehouse membership and server-enforced
   organization scope. Test installation, sign-in, dashboard visibility,
   expired sessions and cross-warehouse denial. Treat the current staging
   project as development until cutover. Check schema drift first. Use a new
   numbered migration if a database contract must change.
3. **Map every reference cell to its stored value.** Read a consistent
   snapshot of confirmed movements for the requested date or date range,
   warehouse and active filters. Keep each original movement date as stored.
   Use the template's stored text date format `dd-MMM-yyyy`. Keep literal
   serial case and leading zeros. Keep verified receipt links and dispatch
   reconciliation rules. Never substitute demo records, today's date,
   assumed warehouse ownership or inferred historical links. Leave unknown
   fields blank and report gaps outside the workbook.
4. **Fill a fresh template copy.** Modify only approved data ranges. Preserve
   sheet names, visibility, positions, formula logic and cell types. Clear
   prior movement data and cached values from the distribution template.
   Verify recalculation in Excel. The reference fits 14 batches per sheet
   and 85 serials per batch. Reject overflow before generating the file. Download
   the completed workbook directly to Downloads on Android 10 and newer.
   Earlier Android versions use the share sheet. Retain XLSM if
   the VBA project is approved and required. Changing the format requires
   approval.
5. **Verify and release.** Compare the exact approved template and output
   structurally and in desktop Excel. Validate dev and signed release with
   the same authorized records. Keep exports read-only and leave scanner
   writes, outbox, retry IDs and acknowledgements on the existing path.

Set `SCOPED_MODE=true` and `ENABLE_MASTER_EXCEL=true` in both Android
builds. The dashboard uses the signed-in user's warehouse membership.
Rehearse `009_master_excel_template_metadata.sql` after reconciling 005–007.
It provides stored optional fields and uniform outward brand and capacity
through the existing read-only snapshot RPC.

## Observed reference layout

| Sheet | Rows 2–11 in order | Totals and serials |
| --- | --- | --- |
| INWARD | Inward Date, Supplier / Vendor, Invoice No., Item Type, Brand, Wattage, DCR / NON-DCR, Pallet ID, Warehouse, Remarks | Total Received on row 12, serials start at row 13 |
| OUTWARD | Dispatch Date, Customer Name, Challan / Bill No., Order / File ID, Dealer / Installer, Vehicle No., Item Type, Brand, Wattage, Remarks | Total Dispatched on row 12, serials start at row 13 |

In the inspected copy, the freeze boundary is B9 and column widths are 30
for A and 24 for batch columns. Preserve the workbook's actual style IDs,
theme, custom number formats, row heights, panes, borders, alignment,
conditional formatting, print settings and formula references verbatim
where possible. Do not infer duplicate highlighting from screenshot pixels.
Read the template's conditional rules.

## Acceptance checklist

- [ ] Debug build installs on a phone, signs in, shows the authorized stock,
  downloads the workbook and opens it in Excel.
- [ ] Existing signed production build passes the same checks.
- [ ] Filtered and full exports reconcile to verified source totals and
  serials. Dates, text, blanks, order and all mapped metadata match.
- [ ] No sample data, stale template records, external links or unapproved
  workbook content appear in exported files.
- [ ] Dependencies and runtime confirm only the approved native writer is
  used for this export.
- [ ] Template comparison shows no formatting changes outside approved
  data cells. Font sizes, colors, widths, heights, merged regions, number
  formats, borders, panes and conditional formatting match.
- [ ] Desktop Excel opens the workbook without a repair prompt. Compare
  screenshots with the same zoom, fonts and rendering environment.
- [ ] An export failure or retry makes no stock writes.
