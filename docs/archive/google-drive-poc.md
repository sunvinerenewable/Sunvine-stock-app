# Historical Google Drive Proof of Concept (Retired)

> [!NOTE]
> This proof of concept was retired during the Flutter-only repository refactor. The canonical source and historical implementation are archived at tag `pre-flutter-only`.

# Sunvine Renewable Energy — Google Drive & ExcelJS Feasibility Report
**Component:** Canonical XLSX Workbook, ExcelJS Engine, & Google Drive Synchronization
**Date:** 2026-11-13 | **Status:** Feasibility Verified

---

## 1. Test Objectives

1. Verify generation of the canonical `SUNVINE_MASTER_STOCK.xlsx` workbook containing the exact 6 required sheets:
   - `Master Stock`
   - `Excel Actions`
   - `Inward Log`
   - `Outward Log`
   - `Returns Log`
   - `Sync & Error Log`
2. Test Excel conditional formatting rules:
   - Highlight `DISPATCHED` rows in soft red (`#FFC7CE` background with `#9C0006` text).
   - Format `AVAILABLE` rows in soft green (`#C6EFCE` / `#006100`).
   - Format `QUARANTINED` rows in amber (`#FFEB9C` / `#9C6500`).
3. Verify formula injection prevention on untrusted spreadsheet input (values starting with `=`, `+`, `-`, `@`).
4. Validate operational processing of the `Excel Actions` sheet:
   - Valid `INWARD`
   - Duplicate `INWARD` rejection (`DUPLICATE_SERIAL`)
   - Valid `OUTWARD` dispatch
   - Invalid `OUTWARD` rejection (`SERIAL_NOT_FOUND` / `STOCK_UNAVAILABLE`)
   - Audit log generation across Inward, Outward, Returns, and Sync logs.
5. Confirm idempotency: re-running processing on an already-reconciled workbook produces zero duplicate transactions.
6. Analyze round-trip compatibility between Microsoft Excel on Windows and Google Sheets on Google Drive.

---

## 2. Test Execution & Results

### 2.1 Automated Test Suite (`tests/poc/excel_drive_roundtrip_test.mjs`)
Ran automated test harness under Node.js:

| Test Case | Condition Tested | Result | Details |
|---|---|---|---|
| Sheet Structure | 6 canonical sheets created | **PASS** | Exact names match specification |
| Header Styling | Sunvine Green (`#16803C`) | **PASS** | Frozen top header rows verified |
| Conditional Formatting | Red highlight for `DISPATCHED` | **PASS** | Excel formula rule `=$F2="DISPATCHED"` applied |
| CSV / Formula Sanitization | Malicious `=CMD`, `+1`, `-5`, `@SUM` | **PASS** | Prefixed with single apostrophe `'` |
| Valid Inward Action | New serial `SV-W550-00102` | **PASS** | Created `AVAILABLE` record & logged |
| Duplicate Inward Action | Existing serial `SV-W550-00101` | **PASS** | Rejected with `DUPLICATE_SERIAL` in status cell |
| Valid Outward Action | Available serial to party | **PASS** | Updated to `DISPATCHED` & logged |
| Non-existent Outward Action | Serial `SV-NON-EXISTENT` | **PASS** | Rejected with `SERIAL_NOT_FOUND` in status cell |
| Idempotent Processing | Re-run on reconciled file | **PASS** | 0 pending actions reprocessed |

**Overall Result:** 23 passed, 0 failed.

---

## 3. Microsoft Excel vs Google Sheets Interoperability Analysis

### Critical Findings & Mitigation:
1. **Google Drive File Types:**
   - When an `.xlsx` file is opened in Google Drive, Google Drive can either open it in **Office Compatibility Mode (OCM)**, which retains the native `.xlsx` format, or prompt the user to **"Save as Google Sheets"**, which creates a separate Google Sheets file (`application/vnd.google-apps.spreadsheet`).
   - **Mitigation:** The sync worker exclusively queries and updates the canonical file by its Google Drive `fileId`, verifying the MIME type `application/vnd.openxmlformats-officedocument.spreadsheetml.sheet`. Staff must be instructed to open the file directly in Office Compatibility Mode or via Windows Excel synced via Google Drive for Desktop.
2. **Concurrent Office Edits & Collision Defense:**
   - Google Drive does not offer row-level locking for desktop XLSX files. If office staff have the file open in Windows Excel while the server uploads an update, an upload collision or version fork can occur.
   - **Mitigation Strategy:**
     - The sync worker maintains an exclusive in-process lock per canonical `fileId`.
     - The worker fetches the file's `headRevisionId` and `modifiedTime` prior to downloading.
     - Scans are coalesced into micro-batches (e.g. 3–5 seconds delay) rather than rewriting the workbook on every individual barcode.
     - If the file's `modifiedTime` on Drive changed while the worker was processing, the worker re-fetches the latest revision, merges pending Actions, and preserves a timestamped safety backup before committing the write.
     - The central database remains the authoritative single source of truth; master stock rows are never inferred from manual edits to the `Master Stock` sheet.

---

## 4. Test Artifacts Generated
- Master Stock Test Workbook: `tests/poc/output/SUNVINE_MASTER_STOCK_TEST.xlsx`
- Reconciled Output Workbook: `tests/poc/output/SUNVINE_MASTER_STOCK_RECONCILED.xlsx`
