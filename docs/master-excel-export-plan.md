# Master Excel export plan

Status: Proposed for implementation.
Baseline: `main` at `d1c1f518f002a2570d841027a585e7a0c03a7f74`.

## Outcome

Add **Download Master Excel** to the Flutter Stock Dashboard for regular users and admins. Download one `.xlsx` workbook with exactly two worksheets, **INWARD** followed by **OUTWARD**. Offer **Export Filtered** and **Export Full Master**. Keep the existing individual inward-batch and outward-dispatch exports available.

## Workbook layout

Use `SOLAR STOCK_VERTICAL.xlsm` as the visual reference. Each batch or dispatch occupies one column, with its details at the top and its serials listed vertically below. Use green title bands (`#92D050`), light-gray row labels, bordered cells, and monospace serials. Freeze column A and rows 1–8 where supported by the current Flutter Excel package. Choose column widths that fit the headings and common serial lengths. Put the exported quantity total on each sheet.

| Worksheet | Header fields | Count |
| --- | --- | --- |
| INWARD | Inward date, supplier/vendor, invoice number, item type, brand, wattage, DCR/non-DCR | Confirmed receipt serial entries in scope |
| OUTWARD | Dispatch date, customer, challan/bill number, order/file ID, dealer/installer, vehicle number, item type | Confirmed dispatch serial entries in scope |

Dates use typed Excel date cells where supported. Write serials and document IDs as literal text to preserve case and leading zeros. Leave unavailable optional metadata blank. When a sheet has no matching records, retain the header and show a total of zero. Counts represent movements, so a confirmed redispatch after a return can contribute a separate outward movement.

## Implementation steps

1. **Verify the history sources.** Trace the Flutter Supabase read and write paths in `supabase_service.dart`, including legacy data. Verify which saved inward records retain batch-to-serial links after dispatch and which dispatch sessions and line items represent confirmed movements. Reconcile disposable sample data against stored totals. If legacy serial history is incomplete, identify the affected period and resolve whether to backfill or label the export's coverage before releasing it. A stock balance cannot reconstruct historical movements.
2. **Define the scoped export query.** Reuse existing Supabase reads where they preserve history and access. Query a consistent confirmed history snapshot, using stable ordering and pagination without silent row limits or duplicate movements. Apply tenant and warehouse scope at the server/database boundary for regular users and admins. Verify how the deployed no-login mode establishes scope before exposing bulk export to it. If a database change is needed, use a new numbered migration and rehearse it with disposable data.
3. **Map filters to historical fields.** Date applies to the movement date on each sheet. Use the historical warehouse, brand, serial, and saved status where available. A serial search should find both movement types and preserve organization and brand identity. Use saved customer, PO, and invoice fields and verified links when matching across sheets. Treat PO, order/file ID, invoice, and challan as separate fields unless the data model explicitly equates them. Document unavailable filter mappings before shipping. Filtered output includes all matching records across pages. Full export ignores active filters for that download and uses the caller's full authorized scope.
4. **Generate and share the workbook.** Extend `excel_export_service.dart` using the existing Dart Excel library and Android share/save flow. Reuse compatible styling and file handling. Show progress, prevent overlapping export requests, and allow retry on failure. Share the file after both sheets have been populated and encoded successfully. Benchmark a representative large history, and move encoding off the UI isolate if it causes visible stalls. If Excel limits would prevent a full export, report the limit explicitly and offer a narrower filtered export.
5. **Keep export read-only.** Capture, local drafts, queued scans, retry IDs, Supabase submission, and confirmation continue through their existing paths. Count only confirmed stock movements. Opening or retrying an export must create zero stock writes.

## Acceptance checks

| Scenario | Expected result |
| --- | --- |
| Full export | A single workbook opens in desktop Excel with exactly two tabs. A fixture with 500 confirmed inward serial movements and 320 confirmed outward movements reconciles to 500 and 320. |
| Filtered export | Each supported filter and combined filters return the expected serials and update both totals. Full export through the same screen still contains all authorized history. |
| History and legacy data | A dispatched panel appears in its original receipt batch and its dispatch. Separate valid movements appear once each. Missing optional metadata leaves blank cells. |
| Serial formatting | Leading zeros, letter case, and formula-like text survive export and reopen. Date cells sort chronologically where typed dates are supported. |
| Access | Regular users and admins can export within their authorized scope. Cross-tenant and unauthorized warehouse rows are excluded. Verify the deployed no-login configuration. |
| Reliability | Empty results, interrupted fetch, failed generation, retry, and a history larger than one query page behave correctly. Partial files are never shared. |
| Android and Excel | Verify dashboard progress, share/save and existing single exports on Android. Inspect colors, widths, freeze panes, serials and totals in desktop Excel. Run Flutter analysis and applicable existing tests. |

Planning is based on repository inspection and the workbook's saved formatting. Deployed data coverage, access policies, Excel rendering and Android behavior will be verified during implementation.
