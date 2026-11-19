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

Start with one existing feature on the current database. Preserve its endpoint, authorization, request and response contracts. Before cutover, trace the active writer and test acknowledgement, replay of the same client event ID and queued scans from an installed client using disposable data. Keep the previous endpoint implementation available for rollback. Reconcile event IDs and stock state before resuming traffic on the prior writer. Obtain owner agreement on any writer, database or sync change before implementation.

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
