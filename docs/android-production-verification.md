# Optimized Android production verification

Date: 27 November 2026. Branch: main. Source HEAD: 5ec8f8e2459fc3f2d0ea0a57fc01df9712ea6c3f.

**Production decision: NO-GO.** Signed build 16 is installed successfully. Packaging, ADB upgrade, repeated startup, camera lifecycle and storage checks have positive evidence. Required barcode/HID, write-dependent, populated export and native updater acceptance is incomplete. Installation is measurably slower.

## 1. Exact files changed

The application diff remains eight added lines in android/app/build.gradle.kts: android.packaging.jniLibs.useLegacyPackaging = true and comments. No additional application change was made during verification.

Complete working-tree change list:

| File | Purpose |
| --- | --- |
| android/app/build.gradle.kts | Existing native-library compression setting |
| docs/android-size-audit.md | Existing audit and unsigned artifact measurements |
| tool/measure-android-package.ps1 | Existing ZIP size/hash comparison utility |
| tool/scanner-update.test.mjs | Existing six fixture-based updater tests |
| docs/android-production-verification.md | This report |

Local APKs, JSON, screenshots, XML and verification helpers are under ignored build/production-verification/. These include measure-device.ps1, measure-camera.ps1, read-ui.ps1, tap-ui.ps1, sign-local.ps1 and isolated-updater.mjs. They are not bundled application assets.

No further optimization, cleanup, dependency/database/environment edit, uninstall, data clear, production inventory write, commit, push, publication, forced production update or npm run app:push occurred. No staged changes exist. Existing scan drafts were not submitted or cleared by the agent.

## 2. Original signed APK

Pulled read-only from the installed Galaxy S24:

- File: build/production-verification/installed-build-15.apk.
- Size: **75,716,184 bytes / 75.716184 MB** (decimal).
- Package com.sunvine.scanner; versionName 1.0.1; versionCode 15.
- SHA-256: b92cd9d5c1a3afd031cae730b328374a664f9b94418f4dcca5e1756ad80a2e1b.
- apksigner verification passed: one signer, v2/v3 signatures.

## 3. Optimized signed APK and 4. Size reduction

Locally built with --build-name=1.0.1 --build-number=16 without editing pubspec or environment files. The user entered the production signing password locally; no credential was supplied in chat or stored in the helper.

| Signed universal APK | Exact bytes | Decimal MB |
| --- | ---: | ---: |
| Original build 15 | 75,716,184 | 75.716184 |
| Optimized build 16 | 36,283,992 | 36.283992 |
| Saved | **39,432,192** | **39.432192 / 52.078948%** |

Candidate: build/production-verification/Sunvine-Scanner-16.apk.
SHA-256: cf5de4d6f0ad98d983c3867f47eeeeba0cf0a7b033c0f2fed009d38f04dbbf00.

Independent apksigner verification passed. Both APKs use certificate SHA-256 92ff7d8586f0b30314ad6079f8c0d854516536b3867ec1fe28af6db5d725c407, matching the updater/publisher pin. AAPT confirms com.sunvine.scanner, minSdk 24, targetSdk 36, all three ABIs (arm64-v8a, armeabi-v7a, x86_64) and all 21 native libraries. Signing changed no existing entry content and removed none. Native hashes and ZIP alignment passed.

These are APK file/download-payload sizes, excluding the optional .idsig sidecar and transfer overhead. They are not Play delivery estimates or installed sizes.

## 5. Installed storage

Same device, same Android Settings > App info > Storage view. These are rounded Settings readings, not exact filesystem bytes. Storage readings are point-in-time snapshots, not medians. Data/cache were not cleared to manufacture an empty state.

| Settings category | Build 15 | Build 16 | Observed change |
| --- | ---: | ---: | ---: |
| App | 78.03 MB | 62.87 MB | 15.16 MB lower |
| Data | 86.02 KB | 102 KB | Increased during use |
| Cache | 672 KB | 705 KB | Increased during use |
| Total | 78.79 MB | 63.67 MB | 15.12 MB lower |

Evidence: before-storage.xml and after-settings-lower.xml.

After upgrade, device enumeration found **7 extracted arm64 libraries totaling 24,265,864 bytes**. Directory allocation from du -sk was **23,743 KiB**, including overhead. The baseline lib directory reported **7 KiB** of directory allocation; its extracted-file payload was not separately enumerated. Directory allocation is not library content size.

ADB could not read the package oat directory, so incomplete du package totals were excluded. Settings provides the whole-app display reading.

Compression requires extraction of the chosen ABI. On this universal APK the measured installed total still fell. Do not generalize this result to single-ABI packages or other devices. See [Android packaging guidance](https://developer.android.com/guide/practices/page-sizes) and [library extraction](https://developer.android.com/guide/topics/manifest/application-element#extractNativeLibs).

## 6. Performance comparison

Samsung Galaxy S24 SM-S921E, ADB RZGYA0LA25E, OS ABI arm64-v8a, **4,096-byte pages**. Thermal service status was **1** before and after. Same existing device configuration and network; no cache clear or reboot. Background OS/network/thermal conditions cannot be perfectly identical.

Protocol:

- Three installations per build using adb install --no-incremental -r, streamed. Build 15 trials are same-version reinstalls. Build 16 trial 1 is the actual 15-to-16 upgrade; trials 2/3 are same-version reinstalls. Host wall time includes transfer, verification, extraction and OS installation; extraction time alone is not isolated.
- Three process-cold launches per build: am force-stop followed by am start -W. OS/page caches remain warm. Android activity TotalTime is not live-dashboard-ready time.
- RAM sampled after five seconds plus a foreground-window check per launch. Dashboard inspected separately. PSS/RSS are snapshots, not a leak/stress profile.
- Three camera route open/close trials per build. Host ADB tap to first camera-service active-client observation; hold two seconds, close, verify release. This includes ADB/polling overhead and is **not first-preview-frame or detector-ready latency**.
- Interrupted/non-equivalent attempts were rejected. Earlier 10,233 ms installation and 431/183/191 ms startup observations are excluded from these medians.

| Metric | Build 15 trials | Build 16 trials | Median before | Median after |
| --- | --- | --- | ---: | ---: |
| Streamed installation, ms | 9508 / 14890 / 13681 | 22305 / 21670 / 20836 | **13681** | **21670** |
| Activity process-cold launch, ms | 322 / 248 / 203 | 278 / 240 / 207 | **248** | **240** |
| Dashboard process PSS, KiB | 186284 / 199231 / 197753 | 211105 / 198899 / 193282 | **197753** | **198899** |
| Dashboard process RSS, KiB | 277280 / 290180 / 288532 | 314412 / 288988 / 283128 | **288532** | **288988** |
| Camera-service connection proxy, ms | 243 / 123 / 117 | 580 / 186 / 143 | **123** | **186** |
| Actual camera initialization/detector readiness | Not measured | Not measured | — | — |
| Controlled QR/1D detection latency | Not measured | Not measured | — | — |

**Measured tradeoff:** median installation increased **7,989 ms / 58.39%**. All six installs succeeded; actual 15-to-16 upgrade took **22,305 ms**. Extra extraction is a plausible contributor, but the measurement does not isolate causation.

Activity startup was 8 ms lower, within trial variation: no speed improvement established. PSS increased 1,146 KiB (about 0.58%); RSS increased 456 KiB (about 0.16%); no material RAM or leak conclusion follows. Camera connection proxy increased 63 ms; small sample, first-use effects and host polling prevent calling this a detector-initialization regression. Follow-up instrumentation is needed for that claim.

Evidence: controlled-before-install.json, controlled-after-install.json, before-metrics.json, after-metrics.json, before-camera.json, after-camera.json, comparison.json.

## 7. Automated tests and static checks

| Class | Executed result | Limit |
| --- | --- | --- |
| Flutter automated | Fresh analyze: zero issues; 63 Flutter tests passed | Signing-preparation run; application code unchanged afterward |
| Node automated | 9 tests passed, rerun during controlled verification | Logger/Edge contracts with fixtures |
| Release build | Universal build 16 passed and was production-key signed | Separate from functional acceptance |
| Static artifact | Certificate/package/version/ABIs/native hashes/ZIP alignment passed | Does not prove camera or installer UI behavior |
| Static 16 KB | All 14 ELF64 libraries have PT_LOAD alignment at least 16 KB | No 16 KB runtime device test |
| Scope | git diff --check passed | No application change beyond existing packaging setting |

Node TypeScript stripping emits an experimental warning. Existing Kotlin-plugin deprecation warnings remain; no unrelated dependency upgrade was performed.

## 8. Physical device results

| Flow | Executed evidence | Remaining limit |
| --- | --- | --- |
| In-place upgrade | **Passed via ADB**, build 15 to signed 16, no uninstall/data clear | In-app installer path is a separate gate |
| Startup/session/navigation | Signed-in Dashboard after upgrade and repeated starts without entering credentials; Scanner/camera routes open | Token-refresh edge cases, account switches/offline recovery untested |
| Visible local draft | Prior serial with Adani Solar / 535W / DCR details observed in post-upgrade camera tray; later restart showed two pending items | No full private journal/event-ID/queue comparison. Phone also had interactive use; transiently absent dashboard badge did not establish loss |
| Camera open/close | Three connected open/close trials per build; live preview observed after upgrade | Controlled decode accuracy/latency untested |
| Camera lifecycle | One background/resume smoke: no camera client after Home, client and preview restored after relaunch | Extended stress/permission/vendor cases untested |
| Outward Sale | Expected warning observed: Pending Inward items (2) in tray! Save batch or clear tray to switch modes. Existing source blocks mode change with pending items | Empty-tray outward flow and dispatch pending; existing tray not cleared/submitted |
| QR/1D, cooldown, duplicates | **Physical acceptance pending** | No controlled fixture presentation, accuracy scoring, duplicate run or detection timing |
| Keyboard/text input | SIZEVERIFY-READONLY visibly entered into empty Stock Search field using ADB injection, then removed; Samsung keyboard visibly displayed | ADB input is not physical HID/human soft-keyboard typing; scanner manual submission pending |
| Stock search | Search-input smoke on current empty stock | Populated positive-match/history correctness not certified |
| Catalog | Adani Solar / 535W / DCR displayed before/after | Live catalog-change synchronization and all product/category selections untested; no catalog writes |
| Supabase/export RPC | Authenticated master_excel_snapshot reached the on-device No stock movements to export. guard | Demonstrates the request/empty-result path, not all RPCs |
| Excel generation/save/share | **Pending:** snapshot has no movements; no new workbook generated | Older Downloads workbooks do not validate this build. Populated/filtered/full exports and share sheet untested |
| Bluetooth HID | **Pending:** input inventory showed internal devices and Virtual, all IsExternal: false | No physical Bluetooth scanner identified or tested |
| Inward/outward writes | **Deliberately pending** | No disposable backend supplied; no production receipt/dispatch/return writes |

Evidence includes controlled-before-dashboard.xml, controlled-after-dashboard.xml, before-camera.png, after-camera.png, after-camera-lifecycle.json, after-outward.xml, after-stock-search-entered.xml and after-export-result.png.

UI-dump failures were not accepted as fresh evidence. An initial stale scanner dump is excluded. Test input was only placed in the read-only search field; no stock-save control was confirmed.

## 9. Isolated updater testing

An isolated **host-only loopback HTTP harness** was established and executed: build/production-verification/isolated-updater.mjs. It binds 127.0.0.1 on an ephemeral port and shuts down after assertions. It executes the actual scanner-update Edge Function source with synthetic auth/profile/GitHub transport, serving the actual signed APK. No real credentials, production endpoint changes, GitHub uploads or production API calls.

Passed host assertions:

- Metadata: versionCode 16, exact 36,283,992 bytes and actual SHA-256.
- Download pinned to fixture version 15 rejected with HTTP 409 when current fixture release is 16.
- Approved logical GitHub release-assets URL origin preserved.
- Actual signed file stream: **0–100%, 101 monotonic progress samples**, full length and SHA-256 match; deliberately wrong digest fails comparison.
- **Zero production network calls.** Evidence: isolated-updater-results.json.

The host client maps the approved logical URL to loopback. This does **not** configure the installed app or bypass/exercise its native HTTPS-origin pinning. The host's explicit 0% event does not prove an initial 0% event in the release UI.

**Still unexecuted:** installed-app forced-update UI, native download/progress/retry, native checksum rejection, install-permission/FileProvider/Android installer UI, and post-installer relaunch/session retention. ADB upgrade proves package/signature/installability and post-ADB launch only.

Build 16 cannot update to itself under the existing target > installed rule. A further signed test version or separately installed isolated Android test host with a supported isolated HTTPS source is needed for complete native updater testing. No downgrade or production endpoint change was attempted.

The publisher was reviewed, not run. It rebuilds using the current Gradle setting, signs the final universal APK, checks certificate/package/build/alignment, and uploads that file. No option disables compression. Existing commit/push/dirty-tree checks and publication steps remain intact.

## 10. Remaining blockers and 11. GO/NO-GO

**NO-GO for production release under the requested complete acceptance criteria.** The verified signed build and positive device checks are not a substitute for:

1. Controlled QR/1D, duplicate suppression/cooldown, accuracy/detection-latency trials and physical Bluetooth HID.
2. Disposable/staging data for inward/outward completion, live catalog synchronization and populated stock/export tests. Do not submit existing production drafts for testing.
3. Populated workbook generation, file save and share-sheet checks.
4. Actual native updater/forced UI/installer/relaunch testing using an isolated Android host/source or higher signed test version. The host harness is contract/stream coverage only.
5. Runtime 16 KB Android verification for a readiness claim covering those devices; this S24 uses 4 KB.
6. Acceptance of **7.989 s slower median installation**, and finer camera instrumentation if detector-ready performance must be certified.

Build **16 remains installed** on the S24 with visible session/draft evidence. No credentials were exposed, no inventory was written, and no commit, push, publication or forced production update occurred.

## 12. Extended verification: disposable environments and larger camera-study prerequisites

This section records the subsequent requested extension. Its newer evidence qualifies the earlier pending statuses; backend integration passes do not imply Android UI passes.

### Camera comparison boundary

The requested **20 comparable trials per build**, camera-ready/detector-ready P50/P95 and successful physical barcode latency have **not been executed**. Build 15 is no longer installed on the only physical test phone. Build 16 and its data were preserved: no downgrade, uninstall or data clear was attempted. A second equivalent device retaining build 15, or separately approved controlled baseline reconstruction, is required for that physical comparison. New fixture builds are not equivalent to the original three-trial production-artifact sample.

The 123/186 ms measurements remain camera-service connection proxies only. Release logging does not expose a first-preview-frame or detector-ready timestamp. Successful detection latency also needs a timestamped, controlled physical label presentation. No physical Bluetooth HID device was listed; QR/1D fixture runs, accuracy, repeats, duplicates and HID acceptance remain pending. No median/P95 was invented from the earlier three observations.

A future accepted study must record at least 20 valid comparable trials per artifact, both APK hashes, device/OS/page size, thermal state, camera facing/settings, first preview frame, first analyzer result and fixture presentation/decode timestamps. Preserve timeout/failure counts and exact expected serials. Report median and nearest-rank P95 (19th ordered observation for N=20), separately for each defined latency. Controller start, camera-service connection, analyzer readiness and successful decode must not share one label.

### Disposable staging established

Docker was started and Supabase CLI 3.4.0 initialized a new **local-only** project under build/production-verification/staging. Project/container label: **sunvine-verification-20261127**; API port **55431**, PostgreSQL port **55432**. Container identity/workdir labels were checked before SQL execution. No hosted project was linked or modified; no existing database was reused. Environment files were not created or edited.

The active scanner migration sequence **002 through 030** replayed successfully, using a synthetic bootstrap administrator override. Migration 001 is the retired Express schema and was intentionally excluded. Source migration files were not changed. An additional disposable Auth user/profile was explicitly provisioned locally; no production account or signing credential was used as backend test data.

Executed integration results:

- Existing PostgreSQL brand_catalog_contract.sql: passed, transaction rolled back.
- Existing PostgreSQL outward_dispatch_core_grants.sql: passed, transaction rolled back.
- Real local Auth password login and authenticated PostgREST: passed.
- Three-item inward receipt and identical-event retry: passed.
- One-item outward dispatch and identical-event retry: passed.
- Populated full and serial-filtered master_excel_snapshot: passed; each returned one inward and one outward group.
- Production requests: zero in the integration harness. These writes exist only in the newly created disposable local database.

Evidence: staging/migration-replay.log, staging/brand_catalog_contract.log, staging/outward_dispatch_core_grants.log, staging/integration-results.json, staging/snapshot.json and staging/filtered-snapshot.json. Local account/status files contain disposable test credentials and are ignored, not included in this report.

### 16 KB runtime setup

Installed the official API 35 google_apis_ps16k/x86_64 system image and created a separate headless AVD **Sunvine_Verification_16K_20261127**, ADB emulator-5580. The S24 was not reconfigured. Runtime getconf PAGE_SIZE returned **16384**. The untouched production-signed build 16 installed and launched; the sign-in screen was observed without entering production credentials.

The first emulator host process stopped unexpectedly, with no captured cause. A second boot with Vulkan disabled again returned 16384 and reached the sign-in screen. This establishes an installation/engine/sign-in smoke on x86_64 16 KB, **not** a complete scanner/ML Kit/arm64 runtime pass. Evidence: SDK install/emulator logs and runtime16k-production16.xml.

### Separate integration fixture, signing and scope

The production-signed candidate **17** was built and verified locally: 36,283,992 bytes, SHA-256 **0a134667a12d4aca2c212d395602d0d9b08e57a582a279649cf67f088ee828ab**, same pinned production certificate. It was not installed on the S24 or published.

A separate copied fixture project and instrumentation APK were prepared under the ignored verification directory. Fixture application ID is **com.sunvine.scanner.verification**. Test-only differences: staging API defines, cleartext access to the local emulator gateway, minification/resource shrinking disabled for native instrumentation, and the updater's installed-package guard adjusted to this separate package ID. The production certificate pin and updater verification/download logic are retained. No production source/configuration was changed. Fixture results must not be described as tests of untouched build 16's exact DEX/AOT.

The local gateway on port **55441** forwards only to the disposable API and substitutes GitHub release responses for the actual updater Edge Function. No production updater endpoint is changed. Emulator-only instrumentation is guarded against real hardware and can supply a synthetic HTTPS connection to the unchanged native updater logic. That transport is not real GitHub/TLS delivery.

Fixture APKs and instrumentation were compiled and signed after the user completed local password entry. Their certificates were independently verified against the production pin. The separate fixture APK hashes are recorded in fixture-signing-results.json; those test artifacts are not production release candidates. No signing credential was written to a file or command-line argument.

The 16 KB emulator's second host failure was captured as exit code **-1073741819 / 0xC0000005**, a Windows access violation in qemu-system-x86_64-headless.exe. A newly created disposable 4 KB emulator, Sunvine_Verification_4K_20261127 (ADB emulator-5582), encountered the same host failure during a large candidate-file push. Evidence is in emulator-host-crashes.json and the emulator logs. This is a host-environment blocker, not evidence establishing an app-level crash or a 16 KB-specific regression. No S24 data or existing AVD was cleared. The disposable 4 KB AVD was restarted without wiping data, and the fixture APKs were reinstalled with -r.

**Android native export execution passed on the 4 KB emulator fixture:** instrumentation invoked the actual copied native MasterWorkbook writer and MainActivity publishAndShare code with the populated disposable RPC snapshot. It generated a **17,377-byte** workbook, saved it to Downloads, read back identical bytes, and launched the Android share chooser. The instrumentation output reported nativeWriter=passed, nativeDownloadsSave=passed and nativeShareChooserLaunched=true. Generated filename: Sunvine_Master_Stock_1795757452936.xlsx. This is native Android fixture evidence, not a claim that the untouched production APK's full Flutter export UI or recipient delivery passed. The last successful instrumentation output was returned immediately before the user stopped execution; it had not yet been copied into a separate JSON evidence file. Retrieve the emulator-side verification-export.json if still available.

Native checksum rejection, interrupted-download recovery, actual forced-update UI, installer completion and post-installer session/data retention remain **unexecuted**. The candidate push failed before those instrumentation modes ran. The separate production build 17 remains locally signed but unpublished and uninstalled on the S24.

Additional executed workbook check: the unchanged MasterWorkbook.java source compiled and ran on the host JVM against the real disposable RPC snapshots. It generated full-master.xlsx (**17,402 bytes**) and filtered-master.xlsx (**17,388 bytes**). ZIP/XML inspection found all three literal fixture serials in the full workbook and exactly one selected serial in the filtered workbook. This is native-writer source/format evidence on the host JVM, **not** Android MediaStore save, chooser, share-target delivery or Flutter UI acceptance. Evidence: staging/WorkbookFixture.java, staging/prepare-workbook-test.mjs, staging/full-master.xlsx and staging/filtered-master.xlsx.

The S24 remains on build 16. No 20-trial production-artifact camera P50/P95 or physical decode/HID result is available. The production decision remains **NO-GO** until the remaining physical, signed-fixture native Android and end-to-end gates pass.

### Handoff checkpoint

The user stopped verification and assigned remaining tests to Antigravity, then explicitly authorized committing and pushing the optimization and reports. Do not infer permission to publish an APK or force a production update from that Git authorization. No further device testing was performed during Git handoff. Docker staging services, the loopback gateway and the disposable 4 KB emulator may remain running; inspect current state before starting or stopping anything. All local evidence, fixture projects, credentials and signed APKs under build/production-verification are ignored and must not be added to Git. The final production decision is still NO-GO pending the recorded acceptance gates.

## 13. Production Build 16 Update & Issue Audit (27 Nov 2026)

### 1. Build 16 Startup Blocker Resolution
- **Symptom:** Physical Galaxy S24 (`RZGYA0LA25E`) launched into an unhandled error screen: *"Stock could not be opened. Check your connection and retry."*
- **Root Cause:** A prior outward dispatch failure generated PostgreSQL exception `P0001` (*Serial ... is not found in inward inventory*). `PendingSubmissionStore.submit()` whitelist did not include `P0001`, leaving `scanner-<operatorId>-.json` stuck on disk. On restart, `_buildDashboard` invoked `replayPendingSubmission()`, which re-threw `P0001` unhandled, crashing dashboard initialization.
- **Code Fix:**
  - `lib/data/services/pending_submission_store.dart`: Added `'P0001'` to terminal error codes that delete the pending file and mapped it to `ScopedStockException`.
  - `lib/main.dart`: `_buildDashboard` wrapped replay in defensive error handling (captures `ScopedStockException` as scanner alerts and logs warnings instead of failing dashboard init).
  - `lib/core/logging/app_logger.dart`: SQLSTATE regex updated to `r'^(?:[0-9A-Z]{5}|PGRST[0-9]{3})$'` to properly log `P0001` as `business_rule_violation`.
- **Verification on Device:** Rebuilt `versionCode 16` (`36,283,992 bytes`), user locally signed via `sign-local.ps1`, installed on `RZGYA0LA25E` with `adb install -r`. App cold-started in 1445 ms directly into the live Stock Dashboard (`5 DCR Subsidy`, `0 Inverters`, `Scanner` dock active).

### 2. Multi-Serial QR Inward/Outward & Retry Audit
- **Scenario:** 12-serial master QR scanned for inward receipt, then same QR scanned for outward dispatch with 7 panels selected. Outward failed with *"Serial ... is not found in inward inventory"*, and retrying displayed prior dispatches for the customer without completing outward.
- **Root Causes Identified:**
  1. **Race Condition in Outward Verification:** Multi-serial QR intake unpacks 12 items into staging tray with `'brand': 'Checking...'` and `'status': 'VERIFYING'`, verified 3-at-a-time. `beginOutwardSave` and `confirmAndExecuteOutwardDispatch` check `hasProvisionalItems` but NOT `hasVerifyingItems`. Tapping Dispatch before verification finishes sends `'brand': 'Checking...'` to Supabase, triggering `P0001` ("Serial ... is not found in inward inventory").
  2. **Exact vs Normalized String Match in SQL:** `commit_outward_dispatch_core` calculates `v_norm` but performs `SELECT ... WHERE serial_raw = v_item->>'serial_raw' AND brand = v_item->>'brand'`. Any case or whitespace mismatch between QR scan and inward record causes a false negative.
  3. **Amber History Banner on Retry:** Opening outward summary queries `getExistingDispatchesForPartyToday()`. Any prior dispatch today displays the `"Party has X dispatch(es) today / Multiple Dispatches Today!"` merge banner, which is an informational UI feature, not a server rejection.
  4. **Retry ID Conflict on Modified Payload:** If an operator edits items or details after an error, sending a different payload with the same `p_client_event_id` triggers `RAISE EXCEPTION 'Retry ID already used for another dispatch' USING ERRCODE='22023'`.

