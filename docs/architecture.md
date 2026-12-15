# Sunvine Renewable Energy — Architecture Specification
**Document Version:** 2.0 | **Date:** 2026-11-24 | **System:** Scanner Bridge

---

## 1. System Overview

Sunvine Renewable Energy Scanner Bridge links mobile barcode scanners directly to an authoritative central PostgreSQL inventory database in Supabase, generating canonical `SUNVINE_MASTER_STOCK.xlsx` workbooks directly on Android devices via native high-performance streaming channels.

```text
[Bluetooth HID Gun / Camera / Keyboard]
                 │
                 ▼ (Keystroke buffer + Enter / Scan Stream)
[Flutter Android Scanner (lib/)]
        ├── ContinuousScannerCubit (Tray, Inward/Outward state)
        ├── Audio & Haptic Feedback (SoundFeedbackService)
        ├── Soft-keyboard management & HID focus
        ├── Local Device Journal & Offline Drafts (Application Documents)
        ├── MethodChannel: com.sunvine.scanner/master_workbook
        │        └── Native MasterWorkbook.java (Direct streaming XLSX generation)
        └── SupabaseClient (Direct Authenticated RPCs)
                 │
                 ▼ (HTTPS / PostgreSQL RPCs)
[Supabase PostgreSQL (Transactional Source of Truth)]
        ├── Authentication & Scoped RBAC (Admin, Operator, Viewer)
        ├── Scoped Inward RPC (commit_inward_batch)
        ├── Scoped Outward Dispatch RPC (commit_scoped_outward_dispatch)
        ├── Master Excel Snapshot RPC (master_excel_snapshot)
        ├── Serial Uniqueness & Quarantine Enforcement
        └── Database Migrations (database/001..014)
```

---

## 2. Component Design

### 2.1 Handheld Android Scanner (`lib/`)
- **Framework:** Flutter (Dart 3.x) with BLoC state management (`ContinuousScannerCubit`).
- **Hardware Integration:**
  - Standard HID barcode scanner gun input (keystroke buffer + Enter).
  - Native Android CameraX `PreviewView` (`PERFORMANCE` / `SurfaceView` mode, 60 FPS target range, tap-to-focus, hardware zoom) paired with decoupled `ImageAnalysis` + ML Kit (`sunvine/native-camera`), with `mobile_scanner` retained as the fallback for non-Android/test targets.
- **Mobile UX Safeguards:**
  - Soft-keyboard suppression during barcode gun scanning (`inputmode="none"` behavior).
  - Automatic focus watchdog keeps scan input field active without manual tapping.
  - Audio and haptic cues via `SoundFeedbackService` (`audioplayers` and `vibration`) on accept, duplicate, and error events.
- **Offline Persistence & Device Journal:**
  - Scans are written to a durable local draft and submission journal in application storage before network submission.
  - Durable submission preserves client event IDs across retries to prevent duplicate commits.
  - Offline inward is queued pending server confirmation.
  - Offline outward is explicitly marked **PROVISIONAL**; never marked dispatched until verified by the central server.

### 2.2 Native Android Host (`android/`)
- **Native Channels:** MethodChannel `com.sunvine.scanner/master_workbook` links Flutter to `MasterWorkbook.java`.
- **Engine:** Direct streaming ZIP/XML workbook writer executed on background threads.
- **Canonical File:** Single workbook `SUNVINE_MASTER_STOCK.xlsx` matching verified physical stock layout across multiple sheets (`Master Stock`, `Inward Log`, `Outward Log`, `Returns Log`).
- **Security:** Keystores and private properties remain strictly externalized.

### 2.3 Central Database & RPCs (`database/`)
- **Engine:** PostgreSQL in Supabase with Row-Level Security (RLS).
- **Security & Authorization:**
  - Strict tenant and warehouse scoping enforced at database RPC boundaries.
  - Role-Based Access Control (`ADMIN`, `OPERATOR`, `VIEWER`).
- **Concurrency & Transaction Control:**
  - Serial row-level locks prevent double-dispatch across simultaneous scanner requests.
  - Idempotent transactions keyed by stable client event ID.

### 2.4 Historical Components (Retired)
- **Node.js / Express API (`apps/api`):** Retired during the Flutter-only refactor; all active write paths connect directly to Supabase authenticated RPCs.
- **React PWA (`apps/web`):** Replaced by the standalone Flutter Android application.
- **Shared Contracts (`packages/shared`):** Retired; contracts consolidated into Dart data models and database schemas.
- **Google Drive Sync Worker (`apps/worker` / `tests/poc`):** Retired; replaced by on-device native workbook generation. Preserved for reference in `docs/archive/google-drive-poc.md`.
- Historical sources are preserved at git tag `pre-flutter-only`.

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
- **Express compatibility (Historical).** The historical Express bootstrap ran both numbered SQL files even though they expected different `parties` schemas. It also ran demo seeds and could switch to embedded storage after a configured remote connection failed. Some older Android clients stored pending event IDs in Dexie and submitted them to Express. Inventory and pending scans from installed versions require reconciliation.

### Supabase cutover and rollback

The default Android build opens the scanner without sign-in and expects migration 002. Migration 003 is deferred for that build because it removes the direct table access the build uses. The authenticated warehouse client is available with `--dart-define=SCANNER_REQUIRE_SIGN_IN=true` for coordinated staging validation against migration 003.

The owner approved Supabase PostgreSQL as the authoritative Flutter writer. Historical Express remained a separate legacy database during reconciliation. Migration 003 scopes authenticated reads and routes inventory movements through database functions. Rows from migration 002 start unassigned and remain invisible to operators until reconciled. The migration intentionally does not infer an organization or warehouse from a party name or scan.

For a disposable rehearsal in the historical baseline (git tag `pre-flutter-only`), `node tests/poc/supabase_inventory_test.mjs` was used. This created a temporary in-memory database with synthetic identities. Exercise hosted authentication and independent connections in staging before pilot use.

1. On a disposable database, verify the installed client versions and deployed Supabase schema. Snapshot inventory, dispatch sessions and lines. Reconcile partial dispatches and legacy event IDs before writing.
2. Define the authoritative writer and introduce authenticated organization, role and warehouse scoping. Use a new numbered migration to add an atomic, idempotent dispatch operation that locks each serial, checks availability in the selected warehouse, records the session and lines, and acknowledges a stable client event ID. Preserve serial case and leading zeros and scope uniqueness to organization and brand.
3. Validate durable queue replay, lost acknowledgements, two-device contention, quarantine, serial collisions, export retry and access denial. Separate historical Express and Supabase migration targets and exercise installed-client compatibility before enabling writes on the new path.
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

## Scanner account lifecycle (016)

Supabase Auth verifies passwords and issues sessions. The scanner_users table associates each Auth UUID with its role and access status. User Management calls the manage-scanner-user Edge Function. The function verifies the caller and reads their current role before invoking the Auth admin API. An Auth trigger updates the profile in the same database transaction as provisioning, an email change or a ban. The protected administrator retains the original UUID. Deactivation blocks stock access even for an existing token. The stock RPCs and operator-keyed pending submission files retain their existing contracts.

## Clean GoTrue Authentication & Scanner Role Management (018)

### Architecture
- **Authentication Source:** Supabase Auth (GoTrue) verifies passwords, issues JWT access/refresh tokens, and restores sessions.
- **Authorization & Status Source of Truth:** `public.scanner_users` is the authoritative single source of truth for user roles (`operator` vs `super_admin`) and active status (`active` boolean).
- **Identity Link:** `auth.users.id` and `public.scanner_users.id` share identical UUIDs.
- **Deactivation Mechanism:** The `manage-scanner-user` Edge Function deactivates operators by setting `scanner_users.active = false` via Supabase REST. It avoids calling GoTrue `ban_duration`, ensuring that manual toggles of the `active` column in the Supabase Table Editor are immediately respected without lingering auth-level bans (`banned_until`).
- **Immediate Request Rejection:** All inventory RPCs (`commit_inward_batch`, `commit_scoped_outward_dispatch`, `scanner_project_stock_page`) and RLS policies evaluate `public.scanner_signed_in()`, which requires `scanner_users.active = true`. A deactivated account with an active token is immediately denied on its next request.
- **Admin Provisioning & Reset:** Super-admin accounts provision new operators and perform password resets via `manage-scanner-user` backed by the Supabase Auth Admin API (`/auth/v1/admin/users`).
- **Idempotency & Queues:** Local draft queues, client event IDs, and scan retry journals are preserved across app restarts and account reactivations.

### Rollout Procedure
1. Confirm migration 018 is active on staging. Ensure `UPDATE auth.users SET banned_until = NULL` has run so no legacy GoTrue bans block accounts.
2. Deploy the updated `manage-scanner-user` Edge Function to staging.
3. Deploy the Flutter client (GoTrue login, client-side deactivation rejection, password visibility toggle, super-admin drawer isolation).
4. Validate staging logins with super-admin (`sunvine@gmail.com`), operator (`nitin@sunvine.com`), and test deactivation/reactivation toggles.

### Rollback Procedure
- Client/Edge Function rollback: Revert Flutter client and Edge Function to commit `594e1ec`.
- Database rollback: Migration 018 remains backward-compatible with GoTrue auth; no schema rollback required. All stock history and queued client event IDs remain intact.

## In-App Stock & Series Explorer & Dynamic Operator Permissions (019)

### Architecture
- **Series-Wise Aggregation:** `StockSeriesGroup` algorithm detects common prefix-suffix numeric runs to group contiguous barcodes into single series cards (e.g. `SV-550-00100` → `SV-550-00199` [100 Panels]) with counts.
- **Full Lifecycle Traceability:**
  - **Inward:** Records supplier name, date, challan number, and operator identity (`operator_email`, `operator_id`).
  - **Technical Specs:** Item type (`PANEL` vs `INVERTER`), Brand, Wattage/Capacity (Wp/kW), and DCR vs Non-DCR.
  - **Status & Outward:** Available vs Dispatched; outward records customer/party, dispatch date, vehicle number, and challan.
  - **Inspection Drawer:** Modal bottom sheet allows inspecting and copying all individual serials in any batch.
- **Dynamic Permission Control:**
  - Super-admins always have full access (`chk_super_admin_stock_perm` check constraint).
  - Operators require explicit administrative approval via `scanner_users.can_view_stock`.
  - When permission is denied, the dashboard and drawer omit the Explorer action. When granted via User Management, the button and drawer action dynamically appear.
  - Edge Function `manage-scanner-user` supports `action: "toggle_stock_permission"`.

### Rollout & Execution
1. Run `database/migrations/019_stock_explorer_and_operator_permissions.sql` in Supabase SQL Editor.
2. Deploy the updated `manage-scanner-user` Edge Function.
3. Build and test the Flutter client. Super-admin can grant or revoke "Stock Explorer Access" per operator in User Management.

## Inward catalog rollout (021–022)

Supabase owns the active brand catalog and its DCR and Non-DCR wattage lists.
The scanner keeps a project-specific copy of the last successful fetch for
offline use. An initial online fetch is required on a fresh installation.
Manage catalog entries through Supabase with administrative access.

Rehearse migrations 021 and 022 on a disposable copy. Before enforcing 022
on staging or production, sync pending receipts from installed clients and
review remaining drafts against the new catalog. Deploy 021, verify the
catalog with the updated app, then apply 022 once devices and queues are ready.
022 validates new receipts and returns the existing acknowledgement for
already-committed event IDs. If a pending receipt is definitively rejected,
its scan draft remains available for correction and resubmission.

To roll back enforcement, restore the receipt RPC definition from 019 in
a compensating migration. Preserve catalog columns and accepted receipt
records. Restore removed catalog rows from the pre-cutover snapshot if
the previous client needs them, then reconcile pending events before resuming.

## Outward dispatch acknowledgement (031)

PostgreSQL remains the authoritative writer. Migration 020 records the
request and receipt atomically with outward inventory movements. Migration
031 adds an actor-scoped read-only receipt lookup for active authenticated
operators. Existing commit signatures and ledger entries remain compatible.

The Flutter pending journal retains the original request and event UUID until
the receipt is validated, persisted, and acknowledged by the scanner. An
uncertain response leaves the journal and draft intact. Retry or startup
recovery uses the existing event UUID and request, checking the receipt first
and replaying the same RPC if the receipt lookup is unavailable or returns
no result. The operator sees confirmation pending while the outcome is
unresolved; editing remains locked. Successful acknowledgement clears the
corresponding draft and journal. Audio and export failures are independent.

Deploy 031 in a disposable staging database first, then test the revised
client and legacy clients against it. Keep the new lookup and ledger records
available during rollback. If a client downgrade cannot safely interpret a
pending journal, reconcile that journal before resuming dispatch. Production
deployment requires release-device interruption and replay verification.


## Admin stock edit, soft-delete, and audit history (032)

### Architecture
- **Authorization:** Controlled by `scanner_users.role = 'super_admin'` or `scanner_users.can_edit_stock = true`, enforced in PostgreSQL via `public.scanner_can_edit_stock()` across all admin read/write RPCs and `stock_audit_logs` RLS. Super-admins can toggle `can_edit_stock` for operators in `UserManagementScreen`.
- **Non-destructive Soft Delete:** Stock items and inward batches are never hard-deleted. `admin_soft_delete_stock` sets `status = 'DELETED'`, `deleted_at`, `deleted_by`, and `delete_reason`, while `inventory_stock_brand_serial_normalized_key` is a partial unique index (`WHERE status <> 'DELETED' AND deleted_at IS NULL`) so deleted serials can be re-scanned cleanly or restored via `admin_restore_stock`.
- **Dispatched Protection:** Batch and single-item edits/soft-deletes operate exclusively on `AVAILABLE` rows; `DISPATCHED` rows are skipped and reported in `skipped_dispatched_count`.
- **Audit Trail:** Every edit, soft-delete, and restore writes an immutable entry to `public.stock_audit_logs` (`action`, `batch_id`, `stock_id`, `serial_raw`, `affected_count`, `skipped_dispatched_count`, `old_values`, `new_values`, `reason`, `actor_id`, `actor_email`, `created_at`) and increments `inward_batches.edit_count`.

### Cutover & Rollback
1. Run `database/migrations/032_admin_stock_edit_soft_delete_audit.sql` in Supabase SQL Editor (after verifying on staging).
2. Deploy the updated Flutter client (`InwardBatchesScreen`, `SerialInspector` edit/soft-delete actions, `UserManagementScreen` edit toggle).
3. To roll back, revoke execute on the `032` admin RPCs and restore `scanner_project_stock_page` / `master_excel_snapshot` from `016`/`020` while keeping `stock_audit_logs` and soft-deleted rows intact.
