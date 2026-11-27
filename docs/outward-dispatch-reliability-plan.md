# Outward Dispatch Reliability Fix Plan

Date: 2026-11-27  
Baseline: `main`, `e3f4895` (working tree contains existing dispatch fixes and tests)  
Status: Core acknowledgement and recovery implementation in progress; release verification pending

## 1. Goal and constraints

Ensure that a successful PostgreSQL dispatch remains identifiable and recoverable regardless of mobile response decoding, local storage, network interruption, UI lifecycle, audio or Excel failures. Prevent duplicate stock movements and misleading retry prompts. Keep the existing authenticated Supabase write path, serial identity, verification rules, operator access policy and dispatch export behavior. Preserve all existing drafts and event IDs. Use disposable data for write-path tests.

## 2. Findings from the current checkout

| Evidence | Consequence | Confidence |
| --- | --- | --- |
| `database/migrations/020_outward_dispatch_remarks.sql` persists `scoped_dispatch_requests.result` in the same transaction as the stock movement, keyed by actor and event UUID. | The database already supports idempotent replay with the original request. | Confirmed in source; deployed definition must be verified. |
| Migration 026 returns `session_id` rather than the table row's `id` and omits `created_at`. | Older strict table-model parsing can produce the reported null cast. | Confirmed contract mismatch; original production stack trace unavailable. |
| `PendingSubmissionStore._persistAndSubmit` casts the RPC result, deletes the draft and deletes the pending journal before returning to `SupabaseService.commitOutwardDispatch`, which then parses the model. | A parsing exception can occur after inventory commits and after the original retry ID has been lost. Cleanup itself can also fail after commit. | Confirmed. |
| `DispatchSessionModel.fromJson` currently substitutes empty required strings, zero counts and a local timestamp; numeric and bool casts remain. | Malformed responses can appear successful or throw during parsing. | Confirmed. |
| `StockSubmission.saveOutward` sets `committed = true` only after `commitOutwardDispatch` returns a parsed model. | Response decoding and cleanup exceptions are reported in the same branch as an unsuccessful database call. | Confirmed. |
| `AppLogger.errorCode` falls back to `unexpected_error`; `record` omits error text and stack trace. Passing a formatted error/stack string also loses the exception class. | Current production logs cannot establish the exception line. | Confirmed. |
| `_buildDashboard` replays a journal, discards the boolean result, and then restores the draft; `toDraft` omits the outward dispatch code. | Startup recovery cannot explicitly acknowledge a previous successful dispatch; reconstructing a request can change its session ID. | Confirmed. |
| Current `P0001` / `22023` handling deletes the journal; 22023 also covers event-ID/request mismatch. | A mismatch can erase evidence of an earlier committed request. | Confirmed risk. |
| Current tests mock the service above the pending store and accept an empty model. | They do not exercise actual RPC decoding, durable acknowledgement or replay. | Confirmed. |
| Background Excel export catches ordinary asynchronous exceptions separately. | Native sharing failures require process-level verification; the observed Android system log is insufficient to establish causation. | Confirmed isolation in Dart source. |

Dart AOT retains runtime type checks. A JSONB object is expected to decode as a map by the installed PostgREST client; verify the pinned dependency and actual response at the RPC boundary. Treat unexpected shapes (list, string, null, non-string keys) as protocol errors pending reconciliation. Do not infer an AOT-specific map representation bug from `unexpected_error`.

## 3. Phase 0 — Establish the production failure point

- Preserve the current uncommitted changes and inspect the exact installed APK build, matching source revision and pending journal format. Confirm the deployed RPC signature and result shape using authorized read-only inspection.
- Correlate one incident using the original operator, event ID if available, dispatch session and exact brand/serial set, request ledger result and committed dispatch lines. Use restricted evidence handling; do not log customer names, serial lists, credentials or tokens.
- Add structured stages for draft persistence, journal persistence, RPC started, RPC returned, receipt validated, receipt persisted, tray acknowledged, UI emitted and export started/completed. Record exception class, SQLSTATE, response shape/key presence, and sanitized stack frames with correlation IDs. Preserve original exceptions. Diagnostics must never affect transaction outcomes.
- Reproduce with seven disposable verified panels using the actual RPC boundary. Capture both server receipt and release-mode client outcome. Separately test the prior unverified QR race.

Exit: identify the failing stage and stack frame, or explicitly document why the historical failure cannot be reproduced. The acknowledged source defects remain actionable.

## 4. Phase 1 — Typed acknowledgement and durable journal

Files: `lib/data/services/pending_submission_store.dart`, `lib/data/services/supabase_service.dart`, `lib/data/models/dispatch_session_model.dart`, and a dedicated dispatch receipt model if needed.

- Decode the RPC result once at its boundary. Accept the verified JSON object contract, including legacy `session_id`/`id` aliases; reject conflicting aliases. Validate success status, required session ID, party/date, non-negative integral batch counts and expected total. Allow nullable challan, vehicle and remarks. Keep receipt parsing separate from table-row parsing, and require actual server timestamps only where the contract provides them.
- Extend the existing operator-keyed journal with a versioned state and the immutable RPC payload, event UUID, and validated receipt when available. Read existing `{id, request}` files without rewriting their identity. Freeze all dispatch metadata before network submission, including the session ID and export preference where appropriate.
- Persist the journal atomically before network execution. Fail locally without submitting if durable persistence fails. Keep the in-flight guard and serialize journal transitions with draft writes.
- After a successful response, persist the receipt before deleting any journal or draft. If validation or receipt persistence fails, preserve the original request and classify the operation as confirmation pending. Never generate a new event ID to resolve an ambiguous outcome.
- Clear or replace only the corresponding committed draft and make cleanup idempotent. Keep sufficient receipt state to resume after interruption between acknowledgement, draft cleanup and journal retirement. Prevent late draft writes from restoring dispatched items.
- Distinguish explicit server rejection from uncertain transport/protocol outcomes and local post-commit failures. Do not discard an existing event on a request mismatch. Preserve other inventory operations' existing successful and rejection behavior while making shared journal changes.

Exit: failure injection at every persistence/decoding boundary preserves the event identity and cannot generate an extra dispatch.

## 5. Phase 2 — Server reconciliation and compatibility

Files: `database/migrations/031_outward_dispatch_acknowledgement.sql` (next available number at baseline), `docs/architecture.md`, and the existing rollback runbook if needed.

- Verify deployed `scoped_dispatch_requests` schema, security grants and replay behavior. Reuse the existing atomic ledger rather than introduce a second inventory writer or distributed two-phase commit.
- Add an authenticated, read-only receipt lookup using the original event UUID, restricted to the calling active actor and applicable stock scope. Return committed receipt or not-found; preserve previous result JSON. Keep the internal core inaccessible to direct client calls.
- Use a new migration to make any additive receipt fields backward compatible. If canonical session totals are needed, distinguish cumulative session totals from acknowledged batch counts. Preserve the original RPC signature and legacy receipt compatibility. Verify that the current shared-stock deployment policy is respected; resolve any owner policy discrepancy before changing authorization.
- On uncertain completion, look up the receipt. When it exists, acknowledge that exact dispatch. When absent, an in-flight transaction is still possible; retry only the original immutable payload and event UUID with bounded backoff. Repeated requests serialize on the existing ledger row and must return the stored result.
- For historical incidents where the original journal/event ID is missing, have an authorized owner reconcile request records and exact dispatch lines. Ambiguous, partial or conflicting matches remain unresolved; do not reverse inventory or silently mark a different dispatch successful.

Exit: repeated/concurrent requests, dropped responses and historical replay produce one stock movement per event; unauthorized receipt lookup is denied.

## 6. Phase 3 — Scanner state and recovery UX

Files: `lib/features/scanner/state/stock_submission.dart`, `continuous_scanner_state.dart`, `continuous_scanner_cubit.dart`, `lib/main.dart`, and existing scanner summary/tray widgets where necessary.

| State | Operator message / action |
| --- | --- |
| Draft | Ready to dispatch; editing permitted. |
| Submitting | Saving dispatch…; disable duplicate submission. |
| Confirmation pending | Checking whether dispatch was saved…; keep the original request locked and offer status retry. |
| Committed | Dispatch saved — show canonical session ID and quantity; clear the matching tray. |
| Rejected | Dispatch rejected — show actionable reason; allow corrections after definitive rejection. |
| Saved, export failed | Dispatch saved. Excel could not be shared; allow export retry. |

- Drive state from the typed journal/receipt outcome rather than a boolean set after model parsing. Show a persistent recovery notice while confirmation is pending and keep it across restart.
- Route both manual retry and startup recovery through the same reconciliation path. Restore unresolved drafts in a locked confirmation state. If receipt recovery succeeds, suppress the consumed draft and show the actual saved dispatch. Allow dashboard access during recoverable storage/network errors.
- Keep verifying/provisional serial guards, verified brand/raw serial values, and duplicate-save protection. Preserve user-selected Excel merge behavior and existing inventory movement semantics. Freeze session identity across retries; audit the current time-derived session ID collision risk and use a collision-resistant ID for new sessions under the existing format/compatibility constraints.
- Emit success based on the durable receipt before best-effort sound, refresh and Excel work. Guard closed Cubits and ensure any UI lifecycle exception leaves recoverable committed state. Report cleanup issues separately from transaction rejection.
- Start optional export from the validated session IDs, deduplicate them, verify fetched line completeness and allow retry from committed history. Treat platform exceptions, cancellation and native process interruption as export outcomes. Never invoke the stock commit to retry an export.

Exit: operator cannot edit or resubmit an unresolved original batch; a successful receipt is visible after restart even if export or UI acknowledgement was interrupted.

## 7. Test matrix and release gates

| Scenario | Required result |
| --- | --- |
| 6 and 7 verified panels, nullable optional fields, no Excel | One receipt, exact counts, cleared tray, correct status. |
| Same batch with Excel, including existing-session export selection | Saved state first; correct workbook lines and share result. |
| Actual legacy RPC JSON and table row JSON | Correct typed parsing, no fabricated required values. |
| Malformed JSON shape / missing ID / invalid counts | Confirmation pending; retained journal; reconcile actual saved receipt. |
| Draft or journal write fails before RPC | Zero writes; retain usable draft. |
| Response lost after server commit, cleanup failure, app terminated during each journal transition | Same event recovered; no duplicate session, lines or counts. |
| P0001 unavailable stock and multi-item validation failure | Atomic rollback; actionable rejection; draft available for correction. |
| Event-ID mismatch, token expiration, cross-operator lookup | Preserve pending evidence; safe error/access denial. |
| Double tap, two concurrent identical event requests, two different requests for same stock | Exactly one inventory movement per stock item; consistent ledger. |
| Startup with older-format pending file and already committed legacy result | Replay same original payload and event ID; show recovered success. |
| Share failure, audio failure, closed Cubit, native process exit | Receipt recoverable; no duplicate commit or false rejection. |
| Inward, return, catalog rejection and queued draft regression | Existing behavior remains correct. |

Run `flutter analyze` (zero issues), `flutter test`, Android debug and release build. Add targeted tests in the existing test suite for the actual pending-store boundary and state transitions; the existing mocked controller test alone is insufficient. Exercise SQL migrations and concurrency in a disposable database. Verify the locally signed release candidate on the physical S24 with staging configuration and preserved app data using the normal confirmation UI. Compare ledger, session, dispatch line and inventory counts after each failure case. Record exact build/revision, logs and test outcomes. Any unresolved duplicate movement, ambiguous-success UX, or unrecoverable journal is a release blocker.

## 8. Rollout and rollback

1. Save an authorized database backup and reconcile existing production incidents read-only before further potentially duplicating dispatch attempts.
2. Apply additive migration in staging; verify old installed clients remain compatible.
3. Deploy staging client and run the full matrix, including restart recovery.
4. Review test evidence and production rollout decision with the owner. Apply the compatible database migration before releasing the new Android client.
5. Monitor confirmation-pending duration, receipt recovery, duplicate conflicts, and export failures separately during controlled rollout.
6. If rollout fails, pause new dispatch submissions while reconciling pending events. Preserve all ledger rows, event IDs and receipts. Roll back client delivery only to a version compatible with pending-journal recovery; use a forward compatibility fix if downgrade would lose receipt state. Do not roll back inventory movements or delete request records to resolve UI errors. Keep the additive receipt lookup available until reconciliation is complete.

## Definition of done

Every submitted outward batch receives one of three truthful outcomes: committed, definitively rejected, or awaiting confirmation. A committed batch remains recoverable after network loss, malformed acknowledgements, failed storage cleanup, app restart and Excel sharing failure. No retry of the same request deducts stock twice. All release gates pass and remaining production uncertainty is documented before deployment.

## Implementation checkpoint

- Implemented receipt validation, persisted receipts with legacy journal compatibility, recovery using the same request and event ID, actor-scoped receipt lookup migration, confirmation retry UI, startup recovery, and independent Excel error reporting. Recovered dispatches can be exported through the existing dispatch history. Automatic replay of the original combined Excel export selection remains pending.
- Added regression tests for malformed receipts, lost acknowledgements, restart before cleanup, request mismatch and fallback to an older RPC deployment.
- Direct Dart static analysis of `lib` and `test` completed with zero issues. A direct Dart receipt smoke check accepted a valid seven-panel receipt and rejected four malformed variants.
- Flutter test execution was blocked by SDK lockfile write access at `D:\src\flutter\bin\cache\lockfile`. Docker API access was denied, so disposable database migration and concurrency rehearsal could not run. Physical Android release tests and production incident reconciliation remain pending. Migration 031 has not been deployed.
