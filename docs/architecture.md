# Sunvine Renewable Energy — Architecture Specification
**Document Version:** 1.0 | **Date:** 2026-11-13 | **System:** Scanner Bridge

---

## 1. System Overview

**Migration status at `58d8f11`.** This specification describes the target architecture. The current browser has both an Express client and a Supabase client that can commit inward batches and outward dispatches directly. Dexie stores local records. The API supports pg and PGlite, and its database initialization code includes migration and seed execution. Check the configured database before starting it. The Drive worker below is planned; this checkout contains a reconciliation proof of concept and no apps/worker workspace.

Before moving writes between backends, identify the active writer for each operation and reconcile pending events by client event ID. Validate a retry and rollback against disposable inventory before switching traffic. See [the implementation baseline](tech-stack.md) for source locations.

Sunvine Renewable Energy Scanner Bridge links mobile barcode scanners directly to an authoritative central PostgreSQL inventory database, keeping a canonical `SUNVINE_MASTER_STOCK.xlsx` workbook on Google Drive continuously synchronized.

```text
[Bluetooth HID Gun (Paired with Android OS)]
                 │
                 ▼ (Keystroke buffer + Enter)
[Android Chrome PWA (React + Vite + Tailwind)]
        ├── Audio/Haptic Feedback (Web Audio API synthetic beeps)
        ├── Auto-focus & Soft-keyboard suppression (inputmode="none")
        └── IndexedDB Durable Outbox (Dexie)
                 │
                 ▼ (HTTPS /api/v1/scan-events/batch)
[Node.js / TypeScript API (Express / Fastify)]
        ├── Authentication & RBAC (Admin, Operator, Viewer, Inspector)
        ├── Org & Brand Serial Uniqueness Enforcement
        └── Atomic Stock Ledger Transactions (SELECT FOR UPDATE)
                 │
                 ▼
[PostgreSQL Database (Transactional Source of Truth)]
        ├── Serial Inventory & Stock Movement Ledger
        ├── Transactional Outbox for Excel Sync Jobs
        └── Audit Logs & Reconciliation History
                 │
                 ▼ (Durable Sync Worker with Exclusive File Lock)
[Google Drive API v3]
        ├── Canonical Workbook: SUNVINE_MASTER_STOCK.xlsx (by fileId)
        ├── Drive ETag & headRevisionId Conflict Detection
        └── Automatic Timestamped Version Backups
                 ▲
                 │ (Controlled Office Edits via "Excel Actions" Sheet)
[Office Staff: Windows MS Excel / Google Sheets]
```

---

## 2. Component Design

### Proposed API migration and rollout

| Target path | Responsibility |
| --- | --- |
| `apps/api/src/bootstrap/` | Validate configuration, initialize approved services, configure Helmet, logging and telemetry, and handle graceful shutdown. |
| `apps/api/src/modules/<feature>/` | Group routes, controllers, services, repositories and a dedicated `<feature>.types.ts` by feature. Candidate boundaries include authentication, inventory and scan events. |
| `apps/api/src/shared/` | API-wide error handling, request context and common schemas. Cross-workspace contracts belong in `packages/shared`. |

Start with one existing feature on the current database. Preserve its endpoint, authorization, request and response contracts. Before cutover, trace the active writer and test acknowledgement, replay of the same client event ID and queued scans from an installed client using disposable data. Keep the previous endpoint implementation available for rollback. Reconcile event IDs and stock state before resuming traffic on the prior writer.

MongoDB adoption requires a separate storage decision covering tenant-scoped uniqueness, atomic dispatch, migration, reconciliation and rollback. Define the purpose and failure behavior of Redis before adding it. For PM2 clustering, separate migrations and seeds from worker startup and verify stateless request handling across workers. Place Nginx in front of the API for TLS, trusted proxy headers and Gzip. Verify health checks and graceful reload before rollout.

### 2.1 Frontend PWA (`apps/web`)
- **Framework:** React 19 + TypeScript + Vite + Tailwind CSS.
- **Hardware Integration:** Standard HID keyboard events. The barcode scanner types alphanumeric characters followed by a carriage return / `Enter`.
- **Mobile UX Safeguards:**
  - `inputmode="none"` active during scanning prevents the Android virtual soft keyboard from popping up and obscuring the screen.
  - Manual toggle button allows switching to `inputmode="text"` when typing serials or references manually.
  - Periodic focus watchdog and blur re-focusing guarantees the scan input stays active.
  - Audio and haptic cues generated locally via Web Audio API (sine tone at 1800Hz for accept, sawtooth at 320Hz for duplicate/error) without external sound file network latency.
- **Offline Persistence:**
  - Scans are written to IndexedDB first (`LOCAL_SAVED`).
  - Background sync manager flushes queued scan events in idempotent batches to the API upon network availability.
  - Offline inward is queued pending server confirmation (`PENDING`).
  - Offline outward is explicitly marked **PROVISIONAL**; never marked dispatched until verified by the central server.

### 2.2 Central API (`apps/api`)
- **Runtime:** Node.js v24 + TypeScript + Express.
- **Security & Authorization:**
  - Strict organization scoping on every query.
  - Role-Based Access Control (`ADMIN`, `OPERATOR`, `VIEWER`, `INSPECTOR`).
  - Formula injection defense: untrusted text starting with `=`, `+`, `-`, `@` is escaped with a leading single quote before spreadsheet serialization.
  - OAuth credentials and sensitive tokens encrypted at rest via AES-256-GCM.
- **Concurrency & Concurrency Control:**
  - Serial row-level locks (`SELECT ... FOR UPDATE`) prevent double-dispatch across simultaneous scanner requests.
  - Idempotency keys prevent duplicate transaction posting on network retry.

### 2.3 Excel Synchronization Worker (`apps/worker`)
- **Engine:** ExcelJS.
- **Canonical File:** Single workbook `SUNVINE_MASTER_STOCK.xlsx` tracked by persistent Google Drive `fileId`.
- **Sheet Architecture:**
  1. `Master Stock`: Read-only overview of current serial inventory. Conditional formatting highlights `DISPATCHED` in soft red (`#FFC7CE` / `#9C0006`), `AVAILABLE` in green, and `QUARANTINED` in amber.
  2. `Excel Actions`: The only operational input sheet for office staff. Actions supported: `INWARD`, `OUTWARD`, `RETURN`.
  3. `Inward Log`: Append-only historical log of all inwards.
  4. `Outward Log`: Append-only historical log of dispatches.
  5. `Returns Log`: Append-only quarantine and inspection log.
  6. `Sync & Error Log`: Trace of rejected actions and sync warnings.
- **Drive Conflict Mitigation:**
  - Coalesces rapid scans; avoids regenerating XLSX on every single barcode.
  - Downloads latest revision, reconciles pending actions, updates sheets, verifies `headRevisionId`, and uploads atomically.
  - Preserves backup copy before every rewrite.

---

## 3. Core Business Rules

1. **Serial Uniqueness:** Unique per `(organization_id, brand_id, normalized_serial)`. Model and wattage belong to the brand. Same serial across different brands is permitted with a warning, but strictly prohibited within the same brand.
2. **Serial Normalization:** Preserves exact case and leading zeros. Strips non-printable ASCII control characters, newlines, and trailing/leading spaces.
3. **Outward Validation:** Serials must exist in `AVAILABLE` status within the specified source warehouse.
4. **Returns & Quarantine:** Returned panels must reference a previously dispatched serial and immediately enter `QUARANTINED` status until an authorized inspector disposition is performed.

## Flutter production release gates

As reviewed on November 18, 2026, the Flutter inventory path captures camera, manual and Bluetooth HID input into the same in-memory tray. Inward and outward operations write directly to Supabase. The tray is cleared after a successful database response. There is no durable Flutter outbox or stable event ID for replay after an ambiguous acknowledgement.

- **Dispatch transaction.** The current Flutter writer inserts the session, inserts its lines, then upserts stock through separate requests. The stock payload omits the non-null `serial_raw` required by migration 002. Earlier writes can persist after a stock update fails. Availability observed during capture can also change before save.
- **Authorization and serial identity.** Migration 002 defines unrestricted policies and a globally unique normalized serial. The Flutter client uses anonymous Supabase access and folds case and separators for lookup. Verify the deployed policies and reconcile legacy serial keys before changing this behavior.
- **Express compatibility.** The Express bootstrap runs both numbered SQL files even though they expect different `parties` schemas. It also runs demo seeds and can switch to embedded storage after a configured remote connection fails. Some older Android clients store pending event IDs in Dexie and submit them to Express. Inventory and pending scans from installed versions require reconciliation.

### Supabase cutover and rollback

The default Android build opens the scanner without sign-in and expects migration 002. Migration 003 is deferred for that build because it removes the direct table access the build uses. The authenticated warehouse client is available with `--dart-define=SCANNER_REQUIRE_SIGN_IN=true` for coordinated staging validation against migration 003.

The owner approved Supabase PostgreSQL as the authoritative Flutter writer. Express remains a separate legacy database during reconciliation. Migration 003 scopes authenticated reads and routes inventory movements through database functions. Rows from migration 002 start unassigned and remain invisible to operators until reconciled. The migration intentionally does not infer an organization or warehouse from a party name or scan.

For a disposable rehearsal, run `node tests/poc/supabase_inventory_test.mjs`. This creates a temporary in-memory database with synthetic identities. Exercise hosted authentication and independent connections in staging before pilot use.

1. On a disposable database, verify the installed client versions and deployed Supabase schema. Snapshot inventory, dispatch sessions and lines. Reconcile partial dispatches and legacy event IDs before writing.
2. Define the authoritative writer and introduce authenticated organization, role and warehouse scoping. Use a new numbered migration to add an atomic, idempotent dispatch operation that locks each serial, checks availability in the selected warehouse, records the session and lines, and acknowledges a stable client event ID. Preserve serial case and leading zeros and scope uniqueness to organization and brand.
3. Validate durable queue replay, lost acknowledgements, two-device contention, quarantine, serial collisions, export retry and access denial. Separate Express and Supabase migration targets and exercise installed-client compatibility before enabling writes on the new path.
4. Roll out to a controlled device group. If rollback is needed, stop new writes and retain all queued events. Reconcile server acknowledgements by client event ID and compare inventory with the dispatch ledger before allowing writes through the restored client and endpoint pair.

Provision organizations, warehouses, authenticated users, memberships and scoped party records in the target environment before enrolling devices. Reconcile old rows using their actual organization, warehouse, brand and original serial. Check collisions before assigning stock and use the preserved raw serial as the exact lookup key. Quarantine rows with uncertain history for review. Export pending legacy-client events before changing their server endpoint or removing the app.

Flutter stores the tray and prepared movement requests by operator and warehouse. A verified warehouse list can be reopened offline with an existing session. Outward scans retained without connectivity are provisional and require online stock verification before submission. Prepared requests keep their UUID across retries and replay when the same operator reopens the warehouse. The warehouse screen supports quarantine intake, inspection and re-export of the 50 most recent saved dispatches. Serial-only scans that match several brands require operator resolution before dispatch. Applying migration 003 to a live project disables the legacy direct-table write path on that project, so the authenticated client rollout and data reconciliation must be coordinated.
## Scoped receipt and master export cutover

The deployed legacy scanner uses the Supabase publishable/anon key without a
user login in the default build. The optional signed-in build already has
Supabase Auth and a warehouse picker. Use that build for scoped receipts. A
trusted administrator must provision warehouse memberships and assign each
supplier to its organization using verified administrative records.

Review and rehearse the existing Supabase baseline (002, 003 inward
enhancements, and 004 atomic outward). On a matching schema, apply
`005_scoped_inward_receipts.sql`, `006_master_excel_snapshot.sql`, then
`007_scoped_outward_dispatch.sql`. Apply these only after owner review.
New receipts use the
existing persisted retry UUID and record stock, header, and receipt lines
in one transaction. Legacy rows receive no inferred warehouse or receipt
membership. The legacy outward RPC still uses a single global normalized
stock key. Keep that key during this cutover for compatibility. Deploying
organization-and-brand stock identities requires a coordinated outward change.

Build with `SCOPED_MODE=false` (the default) to retain legacy writes and
hide Master Excel. With `SCOPED_MODE=true`, sign-in is required. Receipts
and dispatches use RPCs with server-side membership checks. The scoped
dispatch RPC resolves one warehouse from the caller's authorized
memberships and stock records. Mixed-warehouse dispatches are rejected.
The legacy dispatch entry point accepts unscoped stock only.

Rollout order: back up the database and verify recovery access, run
`preflight-005-006.sql`, apply 005–007, provision verified memberships
and suppliers, verify both modes and exports in staging, then enable
`SCOPED_MODE=true` and `ENABLE_MASTER_EXCEL=true` for the controlled rollout.
The dashboard probes the scoped export RPC before displaying the action.
Runtime counts cover the caller's selected warehouse and omit unassigned
legacy rows. The owner SQL audit reports the unassigned legacy cohort.
Reconcile warehouse attribution separately using verified records.

Supported export filters are movement date, brand, exact raw serial, and
warehouse through the signed-in warehouse picker. Customer, PO, invoice,
and historical status filters are hidden. Inward invoice, outward order/file
ID, and dealer/installer cells remain blank because confirmed storage fields
are unavailable. The stock row's mutable status is unsuitable for historical
filtering. Full export covers the selected authorized warehouse.

For rollback, disable the export flag and halt new scoped receipts if the
server contract must be withdrawn. Preserve pending files and retry UUIDs.
Keep receipt records and RPC available to reconcile acknowledged and pending
commits before changing clients. Downgrading to the legacy writer would lose
receipt links. Rehearse rollback and scoped access in a disposable project
before release.

The APK export pilot uses a server-held Supabase operator scoped to a single
warehouse. A verified Android installation signs one-time challenges bound to
each snapshot request. See [APK-only rollout](apk-only-master-excel-fix-plan.md)
for the trust configuration and the remaining scanner and legacy access cutover.

## Shared stock on sign-in

Migration 010 configures one internal stock pool and lets the database owner
approve staff without assigning warehouses individually. Set the one
`scanner_shared_stock_config.warehouse_id` to the verified shared stock pool
and use `scanner_set_shared_staff_access(user_id, true)` to approve each
auth account. Use `false` to revoke its shared access. Signed-in Flutter
opens this pool directly via `scanner_shared_stock()`. Existing memberships
on that pool remain valid. The internal warehouse key still scopes stock,
drafts and request replay. Unassigned legacy stock stays outside the pool.

Deploy 010 and configure the pool before rolling out the direct dashboard
client. Keep the same pool ID when rolling back the client to the previous
warehouse picker and reconcile pending requests before any scope change.

## Project stock viewer

Migration 012 replaces the initial project viewer approval list with
account sign-in for a dedicated, single-company Supabase project.
Every signed-in non-anonymous account can read all project stock, including
stock with no warehouse, and export verified movement history via the
Master Excel RPC. Manage who can sign in through Supabase Auth account
provisioning. Disable public self-sign-up for a staff-only project.

Existing warehouse-scoped scanner operators keep their write flow. Every
signed-in account can open Dashboard, Scanner and Scanner Manual. A stock
submission still requires the configured server-side scanner scope.
Unlinked receipts remain excluded from the workbook. Deploy 012 after
checking the receipt and dispatch schema, then deploy the client. To reverse
access policy, restore the prior RPC definitions, explicitly restore any
needed viewer grants and deploy a compatible client.

## Signed-in stock operations (014)

The Flutter scanner opens one company-wide dashboard after Supabase password authentication. PostgreSQL enforces authenticated reads and atomic submissions. Historical warehouse metadata is retained for old exports. New receipts and dispatches do not require a warehouse. See [rollout and rollback](rollout-runbook.md).
