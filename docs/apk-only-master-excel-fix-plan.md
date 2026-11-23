# APK-only Master Excel fix plan

Status: APK export gateway and Android integration are implemented locally.
Staging deployment, real device verification, scanner API cutover and legacy
lockdown remain open. Staging changes require a reviewed migration and a
disposable rehearsal.

## Single-project cutover

The existing Supabase project serves development during maintenance and
becomes production after acceptance. Use the same project URL across the
cutover. Give development and release builds separate package and signing
identities at the verification service. Remove development trust before
the project starts storing production stock. Test the final signed APK
against the production trust settings before distribution.

Reset test movement data only after owner approval of the exact tables,
backup and verified restore. Pause clients and reconcile or explicitly
retire pending test scans and retry IDs before the reset. Preserve schema,
functions, grants, and verified warehouse and supplier configuration.
Retire development registrations and prevent old development clients from
replaying test activity into production. Table reset is a separate
cutover operation.

## Outcome

Every supported device with the genuine Sunvine release APK can use the scanner and download one real Excel workbook with INWARD and OUTWARD tabs. The app opens directly to the scanner interface. Staff do not enter credentials, request device approval, or pick a warehouse. The server identifies the approved app and selects its warehouse scope. Anyone who receives the genuine signed APK can use this access on a supported device, including someone who receives a forwarded copy.

## Staging findings

- The four legacy movement tables grant anonymous SELECT. Their RLS policies allow unassigned legacy rows. Direct write grants remain to be verified.
- The deployed inward RPC matches the receipt-linking logic in 005. The deployed export RPC is an earlier 006 definition and requires authenticated warehouse membership. The scoped outward objects checked for 007 are missing. Applied migration history is unverified.
- Five historical inward receipts dated 19–20 Nov 2026 recorded 146 serials without verified batch links. Five dispatches dated 18–20 Nov 2026 have no trusted warehouse attribution. Keep them excluded and report the coverage. No guessed links or backfill.

## 1. Prove APK verification on disposable infrastructure

- Use the Sunvine release signing certificate and package name as the server allowlist. Confirm who owns the release signing key and use a separate staging identity for tests.
- Prototype Android hardware-backed key attestation with a short-lived server challenge. On a trusted server, validate the certificate chain, revocation status, security level, app package, signing certificate digest, and device boot state against the agreed policy.
- Register the verified installation key automatically. Require a fresh proof of possession for scoped requests, binding the signature to the request and rejecting expired or reused challenges. Keep privileged database credentials on the server.
- Rehearse a signed sideload on the target phones and check that an unsigned or re-signed build and a request with only the publishable key receive a denial. Confirm the behavior on phones without supported attestation before committing to a rollout.

## 2. Reconcile staging and build the scoped data path

- Take a staging backup and compare the deployed tables, full RPC definitions, grants and policies to the repo. Use a new migration for the reconciled schema. Keep deployed 005/006 objects intact where they already match.
- Assign tenant and warehouse on the server through trusted deployment configuration. Confirm the intended mapping before implementation. If multiple warehouses require different access, establish a trusted assignment rule before enabling exports.
- Route scan operations and the Excel snapshot through verified server endpoints. Preserve local drafts, queued scans, retry IDs, and acknowledgement behavior. Keep receipt and dispatch recording atomic. Verify the scope at the server or database boundary on every request.
- Keep export read-only. Show runtime coverage, full and filtered exports, and the existing two-tab Excel layout. Preserve literal serials, typed dates, and existing single-batch exports. Share only completed workbooks.

## 3. Switch the app and close legacy access

1. Install the signed pilot APK on target phones. Verify automatic access, the real dashboard download, and clear errors for offline or unsupported devices.
2. Reconcile staging movement totals and confirm read-only retries. Test scanner capture, pending replay, both Excel tabs, and Android share/save. Test the actual workbook in desktop Excel.
3. After all supported devices use the verified path, review a staging-specific lockdown migration based on the 008 draft. Remove anonymous direct access and legacy RPC grants only after replacement endpoints pass. Verify that the publishable key alone cannot read movement rows or request snapshots.
4. Remove interactive sign-in, the warehouse picker, and the debug-only unavailable popup from the app once the verified path replaces them. Confirm references and tests before deleting code used for pending requests.
5. Keep verified server endpoints and pending IDs available during rollback. Pause exports and reconcile pending movements before replacing clients. Rehearse recovery on the disposable database.

## Release criteria

- Genuine signed sideloaded APK opens without staff login and downloads real INWARD/OUTWARD history.
- Direct anonymous reads, APKs signed by another key, and replayed requests cannot retrieve movement data.
- Existing scans, drafts, retries, confirmed counts and single exports pass regression checks.
- Runtime coverage identifies excluded histories. Staging migration reconciliation and rollback are owner-reviewed.

Android reference: https://developer.android.com/privacy-and-security/security-key-attestation

## Export pilot configuration

Run the Express gateway behind HTTPS. The current challenge store is in
memory, so run one process per pilot origin and rate-limit the
`/api/v1/apk-export` prefix at the proxy. Use a shared atomic challenge store
before scaling it across replicas. Configure these variables on the server:

| Variable | Value |
| --- | --- |
| `APK_EXPORT_ENABLED` | `true` |
| `APK_EXPORT_PACKAGE` | Exact Android package. The standard debug app is `com.sunvine.scanner.dev`, and the release app is `com.sunvine.scanner`. |
| `APK_EXPORT_SIGNER_SHA256` | Actual signing certificate SHA-256 for that APK, taken from the signed artifact. |
| `APK_EXPORT_ATTESTATION_ROOTS_FILE` | PEM bundle with current Google Android attestation roots from the official Android documentation. |
| `APK_EXPORT_SUPABASE_URL` | Existing Supabase project URL. |
| `APK_EXPORT_SUPABASE_PUBLISHABLE_KEY` | Project publishable key. |
| `APK_EXPORT_WAREHOUSE_ID` | Verified assigned warehouse UUID. |
| `APK_EXPORT_OPERATOR_EMAIL` and `APK_EXPORT_OPERATOR_PASSWORD` | Server-only credentials for a dedicated Supabase Auth account with export warehouse membership and stock write rights disabled. |

Configure the Flutter build with
`APK_EXPORT_URL=https://<gateway>/api/v1/apk-export` and `SCOPED_MODE=false`.
This runs the scanner without staff login. The dashboard uses the APK gateway
for downloads. Hosted Supabase must have the compatible warehouse export RPC
and verified warehouse data before the pilot can return real stock. Keep
separate signed APK identities and gateway configuration for dev and release.

The export pilot uses the existing Express process as an HTTPS service behind
the proxy. Keep `SUNVINE_LOCAL_MIGRATE` and `SUNVINE_LOCAL_SEED` disabled against
hosted databases. Leave legacy grants in place during the scanner transition.
The export gateway protects its own endpoint. Supabase's legacy anonymous
table access still needs the separate scanner cutover and lockdown.
