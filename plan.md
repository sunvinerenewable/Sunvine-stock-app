# Sunvine Scanner Bridge implementation plan

Base: `main` at `ad5be894294a626fbdeffda8c6b1dea66fbae1d2`
Status: Proposal for review. Findings come from source inspection. Performance measurements, deployed schema, emulator behavior and physical scanner behavior are pending.

## Goal and scope

Make scanning continuous and responsive on Android. Keep the operator focused on the camera, latest result and batch count. Make setup, review and export explicit steps with clear feedback. Keep the existing Flutter, BLoC, mobile_scanner, Supabase and XLSX stack. Preserve compatibility with the installed no-login app and its drafts. Use disposable inventory for all write tests.

## Problems and how to address them

| Priority | Behavior seen in code | Fix direction | Completion check |
| --- | --- | --- | --- |
| P1 | `camera_scan_page.dart` drops detector callbacks while `_busy` is set. The awaited cubit path includes Supabase lookup and may also wait for local draft persistence and audio. The controller already throttles detections at 250 ms. | Decouple local capture from network verification. Keep explicit overload feedback. Measure detector cadence separately before tuning it. | A slow lookup leaves the next distinct serial eligible for capture. |
| P1 | Camera resume depends on `_active`, which is set false on app pause. The same flag is used for intentional pause and idle timeout. Camera work is serialized across page instances. | Track route visibility, app lifecycle, permission and operator intent separately. Coalesce obsolete start/stop requests and retain serialized teardown. | Background/resume, back/reopen and permissions recover predictably with one active camera. |
| P1 | The dispatch service tries `commit_outward_dispatch_atomic` and can fall through to a different write path on errors. The legacy writer uses separate table requests. A timeout can leave the commit outcome unknown. | Map errors to typed outcomes and reconcile ambiguous acknowledgements. Select a supported write path explicitly before submission. | A lost response or retry produces one confirmed dispatch and one stock transition. |
| P2 | The cubit scans the tray for duplicates. Capture, alert, counters and tray updates are candidates for excess work as batches grow. | Index duplicates with the active identity rules. Profile widget rebuilds and subscribe each region to the state it displays. | Camera frame timing and input responsiveness stay stable during a large batch. |
| P2 | Dispatch save awaits export-generation and share work. The inner export catch logs failures and the success alert can still imply the flow finished. | Treat saved dispatch and workbook export as independent states. Export from committed data and allow retry by dispatch ID. | A share cancellation or workbook failure keeps the confirmed dispatch visible and allows another export without writing stock. |
| Open | Earlier Gradle output includes Kotlin plugin migration warnings. The supplied excerpt does not include the fatal task or exception. | Capture a complete failing log and identify the first fatal error and its task before changing configuration. | The exact failing command can be reproduced and then passes after a targeted fix. |

## Phase 1 — Establish a baseline

1. Record Flutter and Java versions, Gradle wrapper version, Android device/build mode, app build flags and staging schema version. Capture the first Gradle error and relevant cause chain if launch fails. Test a clean rerun using the existing command from `mobile/`. Keep dependency and build changes out of UI work unless the reproduced failure requires them.
2. Use the emulator for routing, layout and keyboard flows. Use a physical Android phone in profile mode for camera and frame performance. Use the actual Bluetooth HID gun for input timing. Avoid logging serials or customer details.
3. Add scoped timing during implementation for tap to first preview, detector callback to local capture, capture to durable draft, capture to verification, confirm to server acknowledgement and export generation. Compare p50/p95 before and after on the same phone and label set. Test normal, throttled and disconnected networks, plus 10-, 100- and 500-item batches. Track missed and duplicate scans separately from frame drops.

## Phase 2 — Design the operator flow

| Screen | Layout and behavior |
| --- | --- |
| Scanner setup | One Inward and one Outward entry with distinct labels and destinations or visible mode context. Show relevant required fields. Select common values before entering the camera. Move secondary fields into review. Keep manual/HID access available. |
| Camera | Full-screen preview inside safe areas. Put back, mode and torch in predictable positions. Use a fixed guide and a fixed result region that shows the latest serial and status without shifting the preview. Place count and Review in a thumb-reachable row. Use brief visual/haptic feedback with accessible text. |
| Review | Show totals, pending/rejected entries and necessary supplier or customer details. Use one scrollable screen for long batches with a stable confirm action. Use a short sheet for a simple choice and inline messages for routine errors. Keep ambiguous-brand selection and destructive confirmation focused on one decision. |
| Saved result | Show the confirmed batch/dispatch ID and count, with an explicit Export Excel action or existing opt-in flow. Show export progress and retry independently. Preserve useful back navigation and the user's current session. |

- Reuse the current Flutter theme, navigation components and review widgets. Keep the navigation bar standard-height with the active indicator and safe-area spacing contained within its bounds. Hide app navigation in the dedicated camera route.
- Preserve readable type and at least 48 dp tap targets. On narrow screens, wrap text, allow vertical scrolling, and move low-frequency actions behind a clearly labeled menu. Test at 320 dp width, enlarged system text, keyboard open and bottom gesture insets. Keep the primary button visible or reachable by scrolling.
- Avoid stacked sheets, full-screen loading for a single scan, persistent duplicate banners and heavy camera overlays. Make statuses legible without color. Keep a long serial accessible in review if the camera overlay truncates it.

## Phase 3 — Refactor capture and verification

1. In `camera_scan_page.dart`, make the camera state depend on route visibility, foreground state, permission and intended run/pause state. Keep idle pause separate from backgrounding. Stop or gate capture when review/manual entry covers the camera. Recheck the desired state after an awaited controller operation and ignore stale completions when the route changes.
2. In `continuous_scanner_cubit.dart`, route camera, manual and HID inputs through the existing shared processing entry. Capture the current mode and batch context at intake. Snapshots and stable local IDs prevent a delayed response from updating a different batch or reviving a removed/replaced item.
3. At intake validate syntax and deduplicate locally. Keep raw serial case and leading zeros. Preserve the deployed lookup representation until old keys are reconciled. Store a draft entry and represent persistence failure separately. Only report “saved on device” after the write succeeds. Keep the persistence path ordered and visible if it falls behind.
4. Verify pending scans off the camera callback with a bounded queue and controlled concurrency. Treat repeated detector frames separately from operator-visible duplicates. A full queue must pause intake visibly or ask for a rescan. A network failure must remain distinguishable from confirmed “not found.” Drop obsolete results after edits, removal or mode changes. Evaluate batch lookup only after measuring demand and confirming a compatible scoped query.
5. Use separate status transitions for captured, locally saved, verifying, ready, provisional, rejected and server-confirmed. Route outward scans with no reliable stock result to provisional review when the supported workflow permits it. Resolve brand ambiguity before committing. Keep pending verification from enabling a premature success action.
6. Isolate camera texture, result strip, counters and tray into narrow subscriptions. Keep tray rows lazily built with stable keys. Profile before lowering the 250 ms detector interval or changing resolution/barcode formats. Trial tuning on real labels under glare, blur and low light.

## Phase 4 — Preserve writes, drafts and compatibility

- Trace the whole operation before changing it: camera/manual/HID → cubit → local draft file → `SupabaseService` → Supabase write → acknowledgement → draft cleanup → optional export. Flutter currently talks to Supabase. Express is a separate legacy path, and installed Capacitor clients may still hold Dexie events.
- Inspect both no-login and `SCANNER_REQUIRE_SIGN_IN=true` configurations and verify hosted capabilities in staging. The checkout contains migrations 002, 003 and 004. Migration 004 declares the atomic outward RPC. Repository files alone do not establish which migrations are deployed or which policies are effective. Existing architecture docs include earlier baselines.
- For a writer change, agree on the supported client/schema pairs first. A missing function can be handled during explicit compatibility selection. Timeouts, permission errors and unexpected responses must never trigger an implicit second writer. For ambiguous timeouts, query the outcome by stable event ID and retry the same immutable payload only on an idempotent path. Preserve existing draft formats and stable IDs across app restart and rollback. Verify behavior for installs without equivalent durable request IDs before rollout.
- The authoritative commit must enforce authorization, organization and brand identity, source warehouse and available stock. Lock and validate inventory in the same transaction as dispatch recording. Two devices trying to dispatch the same item must yield one success. Keep returns quarantined until authorized inspection. Verify the privileged function's authorization and grants before any expanded rollout.
- Keep all numbered migrations intact. A needed schema change gets a new numbered migration and a staged compatibility rehearsal. A write-path or sync change also gets a decision and rollback procedure in `docs/architecture.md` during implementation. If rollback is necessary, hold new writes, preserve pending data, reconcile acknowledgements and resume only after ledger and stock agree. Leave “polytiling” open for the owner.

## Phase 5 — Excel workflow

Keep the built-in app export flow in `excel_export_service.dart`, using the existing Dart `excel` package and Android file sharing to produce a workbook that opens in Microsoft Excel. Export from confirmed dispatch IDs, preserving any supported merge scope and reconciling the number of exported rows with committed data. Keep serials as literal text with leading zeros, preserve case, and verify formula-like input opens as text. Measure workbook generation at large batch sizes before moving encoding off the UI isolate.

The README lists a synchronized Google Drive workbook as a target. This plan uses direct Excel export as requested. Replacing the documented shared-workbook target or adding Microsoft 365 synchronization requires a separate owner decision. The scanner plan adds no Drive integration.

## Acceptance and review order

1. Approve the screen flow and small-screen layout first. Then fix and measure camera lifecycle and scan throughput before touching stock writes.
2. Run `flutter analyze` and existing Flutter tests. Add targeted regression tests for duplicate intake, stale async results, draft recovery and ambiguous acknowledgement where existing coverage is missing.
3. On the emulator verify route changes, manual entry, keyboard insets, large text, pending and failure states. On a physical Android phone verify camera permission grant/denial, torch, pause/resume, rapid reopen, different label conditions and a sustained scan batch. Test rapid HID input and empty Enter with the real scanner.
4. Use disposable staging data for duplicate/cross-brand serials, case and zero preservation, unavailable or wrong-warehouse items, offline outward, concurrent dispatch, network loss after commit, process termination, replay and Excel re-export. Verify an in-place upgrade retains a pending batch. Check older Express/Capacitor clients if rollout affects them.
5. Proposed performance goals to validate against the baseline: p95 detector callback to visible local feedback under 100 ms, p95 warm preview under 700 ms on the agreed phone, and no silent loss in a controlled 100-label run at the operator's working pace. Report verification latency separately and validate that “saved” reflects persistence or an authoritative acknowledgement as labeled.
6. Report branch, base SHA, actual before/after times, checks, failures, unverified device/migration paths and rollout blockers before release.
