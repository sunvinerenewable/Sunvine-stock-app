# Sunvine Stock Scanner logging plan

**Status** - Approved. Structured logging and terminal views are implemented locally. Device validation is pending.

**Audit baseline** — Branch `main`, HEAD `7d23d0256f9281119384525ee3850ce02229ef25`, plus existing staged changes. Findings describe the working tree. No device timings were collected.

## Initial audit

| Finding | Evidence and likely source | Proposed diagnostic |
| --- | --- | --- |
| Application errors disappear or appear twice | `mobile/lib/services/app_logger.dart` replaces Flutter's global `debugPrint` with substring filtering. Camera queue errors and separate stack lines can be dropped. Error messages go to both `debugPrint` and `developer.log`. Actual duplication depends on the viewer. | Use one application sink, structured severity and a dedicated marker. Keep Flutter's default printing available. |
| Errors can expose operational data | `supabase_service.dart` interpolates raw serials, dispatch IDs and PostgREST message/details. Cubit verification logs include normalized serials. Startup and framework hooks forward arbitrary exception strings. UI alerts can include serials. | Replace free-text emissions with allowlisted event fields and typed, sanitized error descriptors. |
| First scan delay cannot be localized | `camera_scan_page.dart` queues controller operations. Preview readiness, first eligible decode, local staging, queue wait and Supabase lookup are different milestones. The cubit already stages items as `VERIFYING` and checks them asynchronously. | Time milestones separately. Define exactly what the plugin lets us measure. |
| Repeated feedback cannot be attributed | The camera has a 1,500 ms intake gap and tracks held labels. The cubit also handles business duplicates and calls audio/haptics for local staging or later verification errors. `sound_feedback_service.dart` invokes the native player and vibrator. | Distinguish camera suppressions, capture acknowledgements and asynchronous verification rejections. Log the feedback request and result with the originating scan ID. |
| Supabase failures are ambiguous in the console | `checkSerialStatus` collapses exceptions to `LOOKUP_ERROR`. Other paths include direct table calls, scoped RPCs, legacy compatibility branches and dispatch acknowledgement reconciliation. | Log request duration and typed outcome at the awaited call boundary. Preserve the existing result, fallback, timeout and retry behavior. |
| Startup and lifecycle lack milestones | `main.dart` initializes Supabase, restores drafts and releases the first frame. The camera observes app lifecycle and queues start/stop. Existing hooks mainly log failures and do not relate a failure to a startup or camera operation. | Trace startup/draft restore and camera lifecycle. Audit Flutter framework and uncaught async handlers as separate sources. Preserve handler behavior during the logging rollout. |
| Android output obscures application events | `scripts/android-app.mjs` uses PID-scoped logcat for the release package. Native graphics, camera and audio libraries can share the same PID, so PID filtering retains their output. | Add an opt-in readable application log stream with a debug/release target and a raw native view for comparison. |

### Interpreting the reported logs and common failures

| Message or outcome | Meaning and likely source |
| --- | --- |
| `SyncRtSurfaceTransactionApplier`, `VRI … HdrRenderState`, `qdgralloc … defaulting` | Android rendering or vendor graphics diagnostics. The excerpt does not establish a Flutter failure or prove frame drops. Use Flutter frame timing and correlate with the camera transition if the UI actually stutters. |
| `MediaPlayer … setLooping 0` followed by repeated setup/start records | Native player looping is disabled. Repeated starts show separate playback activity. These lines do not identify which barcode or which feedback branch requested it. |
| `VibratorInfo … Invalid frequency profile` | Android vibration hardware metadata warning. It cannot establish whether Flutter requested multiple vibrations. Correlate vibration request events before attributing the symptom. |
| Camera initialization failure | Controller/plugin or Android camera path. Classify permission, unavailable camera and unknown plugin error separately using safe codes. A successful start result may still precede the first visible frame. |
| `LOOKUP_ERROR`, timeout, connection failure | Supabase client configuration or request/transport failure. Distinguish missing client, timeout, connectivity and known database rejection. A completed query returning no rows is a separate outcome. Client timing alone cannot separate transport from server execution. |
| SQLSTATE `23505` or `23502`, when observed | Unique constraint conflict or missing required database value. Log the allowlisted code and operation. Leave raw constraint details, values and database responses out of logs. |
| Dispatch acknowledgement uncertain | The request failed to return a usable confirmation. The write may have committed. Record reconciliation attempted/found/not found/failed as separate milestones and leave existing dispatch handling intact. |

## Proposed file structure

| Path | Role |
| --- | --- |
| `mobile/lib/services/app_logger.dart` | Central level/category filtering, event creation, safe field schema, and one injectable output sink. Reuse the existing logging entry point. |
| `mobile/lib/services/logging/log_event.dart` | Immutable event record, severity/category enums, known outcomes and human/JSONL formatting. |
| `mobile/lib/services/logging/log_operation.dart` | Opaque operation and parent IDs, monotonic elapsed time and completion helpers. |
| `mobile/lib/services/logging/log_error.dart` | Typed error mapping and allowlisted public codes. Generic fallback for unmapped exceptions. |
| `scripts/android-app.mjs` and, if needed, `scripts/android-log-view.mjs` | Attach to the chosen app target, stream tagged records, and format terminal colors or JSONL. Keep raw logcat as an explicit option. |
| `mobile/test/` and focused Node tests | Deterministic logger tests and regression coverage for correlation, suppression and terminal parsing. Extend existing scanner tests. |

## Event contract and output

- Each event carries schema version, UTC timestamp, severity, category, stable event name and outcome. Add operation ID, parent ID and elapsed milliseconds where applicable. Use monotonic timing for durations. Use short process-scoped opaque IDs generated independently of barcode and business identifiers. Never reuse a telemetry ID as a client event ID or idempotency key.
- Levels are DEBUG, INFO, WARNING and ERROR. Categories are CAMERA, SCANNER, NETWORK, DATABASE, PERFORMANCE, UI and LIFECYCLE. Use DEBUG for normal detailed milestones, INFO for useful state changes, WARNING for degraded/recoverable conditions and ERROR for failed operations that need investigation. Expected duplicates and cooldown suppressions are diagnostics, not application errors.
- Only accept enumerated labels, known safe codes, counts and bounded timings. Omit full or partial barcode values, derived hashes, party/session IDs, personal details, URLs, headers, SQL, payloads, arbitrary exception messages and raw stacks from normal output. Filter before forming either output. For unknown errors emit a safe classification and a static likely-source or next-check hint. Keep analytics and transport results out of the diagnostic payloads unless explicitly allowlisted.
- Emit one versioned, sanitized event per record behind an application marker. All renderer modes consume the same event data. Release defaults to WARNING/ERROR with verbose tracing off. Explicit diagnostic builds opt into INFO/DEBUG. No remote sink, dependency, barcode fingerprint or database schema change is needed.

## Development terminal UI

| Mode | Rendering and defaults |
| --- | --- |
| `pretty` | Default for interactive development. Show the white heading `Sunvine • Development Logs` once. Use aligned two-line blocks for important events with a recognizable icon, timestamp, colored title, concise English description and subtle dividers. Show diagnostic details only when they help explain an outcome. |
| `compact` | One aligned line per event for high-volume debugging. Use plain compact output by default when the stream is redirected or the host cannot support an interactive layout. |
| `json` | One sanitized JSON object per line. No headings, dividers, terminal controls or ANSI. Keep command diagnostics on stderr so stdout can feed automated analysis. |
| Raw Android Logcat | Separate opt-in native stream for rendering, graphics, camera drivers, audio and vendor diagnostics. Clearly label native traffic in interactive output. Raw Android output has its own data-handling boundary. |

- Use ANSI only for a capable interactive terminal. Check stdout TTY, terminal capability and explicit color opt-outs such as `NO_COLOR`. Support Windows Terminal and PowerShell. When Unicode is unavailable or explicitly disabled, use `Sunvine - Development Logs`, `[OK]`, `[!]`, `[X]` and ASCII dividers. Keep readable spacing without color. Never emit ANSI into JSONL, files or non-TTY output.
- Choose color by observed outcome. Green means success, including successful network operations. Cyan or blue means camera, scan or network work in progress. Yellow means measured slow success, recoverable warning or degraded behavior. Red means actual failure or exception. Gray means debug detail, expected cooldown, suppressed duplicates or routine lifecycle information. White is for headings and general information. A slow success retains its successful outcome in the structured record.
- Each important event should state what happened and the outcome. Show measured elapsed time when available, include the operation ID when it helps follow a trace, and offer a next step or static investigation hint where useful. Label stock lookup results accurately. Omit unknown measurements and avoid suggesting that a slow request proves the network is the cause. Use documented diagnostic thresholds to classify slow operations.
- The application-only view filters unrelated Android rendering, graphics and vendor output at the viewer. Aggregate held-label, duplicate and cooldown suppression diagnostics. Keep errors visible with verbose logging disabled. Route Flutter framework failures through the sanitized application error path and preserve access to the framework's default reporting. Identify framework and native events as such when surfaced.
- Render terminal blocks and ANSI in the host viewer rather than inside camera callbacks. Keep event sizes, buffering and output bounded. Treat viewer failure as a diagnostics failure with no effect on scanning. Preserve operation IDs across camera, scanner, network and database events, and keep barcodes, credentials, bodies and sensitive database fields out of every application view.

### Mode comparison with the same synthetic events

These three events are fixtures. Their timing values demonstrate rendering only. Pretty colors are annotated by outcome above and are applied on a supported TTY.

Pretty:

```text
Sunvine • Development Logs
──────────────────────────────────────────────
✓ 14:20:04 · STOCK LOOKUP SUCCESS
  Stock verified in 280 ms · Operation s-18
──────────────────────────────────────────────
⚠ 14:20:07 · STOCK LOOKUP SLOW
  Stock verified in 2,500 ms · Operation s-19 · Check connection and Supabase latency
──────────────────────────────────────────────
✕ 14:20:09 · REQUEST FAILED
  Network timeout after 3,000 ms · Operation s-20 · Check connection
```

Compact:

```text
14:20:04 INFO    NETWORK stock.lookup.completed success   280ms   s-18
14:20:07 WARNING NETWORK stock.lookup.completed slow      2500ms  s-19
14:20:09 ERROR   NETWORK stock.lookup.completed timeout   3000ms  s-20  transport_timeout
```

JSON (sample terminal clock is Asia/Kolkata, JSON timestamps are UTC):

```jsonl
{"v":1,"ts":"2026-11-20T08:50:04Z","level":"INFO","category":"NETWORK","event":"stock.lookup.completed","outcome":"success","op_id":"s-18","elapsed_ms":280}
{"v":1,"ts":"2026-11-20T08:50:07Z","level":"WARNING","category":"NETWORK","event":"stock.lookup.completed","outcome":"success","slow":true,"op_id":"s-19","elapsed_ms":2500}
{"v":1,"ts":"2026-11-20T08:50:09Z","level":"ERROR","category":"NETWORK","event":"stock.lookup.completed","outcome":"timeout","op_id":"s-20","elapsed_ms":3000,"error_code":"transport_timeout"}
```

## Implementation sequence after approval

1. Add the event types, safe error mapping, injectable clock and output sink. Replace existing logger call sites and the global print override together so legacy raw values cannot bypass the new contract. Keep current error propagation and operator messages.
2. Instrument camera route entry, queued start, controller-ready, stop, permission/unavailability and first eligible detection. Report route-to-controller-ready and controller-ready-to-first-candidate separately. The latter includes label presentation and is not decoder-only latency. For repeatable decode measurements use a preset barcode fixture and a controlled presentation timestamp. Do not call controller-ready the first visible frame unless a supported signal or measured external fixture verifies it.
3. Pass a scan ID from camera admission through the cubit and verification queue. Create IDs in the shared entry for Manual/HID when the source is known. For multi-serial QR, keep a parent operation with child verification IDs and a final outcome or counts. Record validation, tray duplicates, queue-full, local staging, queue wait, request, result application, and terminal verified/rejected/provisional/stale outcomes. Count held-label, cooldown and busy suppressions by route/window and flush at most once per configured interval or at route exit. Suppression counters operate only in diagnostics mode. They do not generate a log per frame.
4. Wrap awaited Supabase client calls at existing boundaries. Record known operation names, outcome, request duration and safe status/SQLSTATE when available. Use DATABASE for semantic decisions, RPC selection and write/reconciliation results. Use NETWORK for client request timing and transport failure. Report draft restore/persistence, commit acknowledgement and export as separate operations. Do not add traffic, retry, or timeouts for instrumentation.
5. Trace scan feedback ownership and trigger reason at the service boundary, with independent sound and vibration dispatch outcomes and optional completion where the plugin exposes it. Log request/fallback outcomes without claiming the device physically produced a sound or vibration. Record selected lifecycle and UI events and opt-in aggregated Flutter frame timings. Avoid frame-level logs.
6. Add pretty, compact and JSON terminal views plus raw Android Logcat. Preserve current dev/install/publishing workflows and existing device selector. Support explicit debug/release process targeting and a clean stream for application events. Keep the original Android build/Flutter tool output and native diagnosis available independently. Verify Ctrl+C cleanup and document reattachment after a process restart if required.

## Performance overhead and trade-offs

- Disabled diagnostics should return before constructing event fields, allocating IDs for unused traces, serializing JSON or invoking output sinks. Sample or aggregate optional frame measurements. Bound per-session counters, event size, and output history. Logging or sink failure must never delay, drop or fail stock operations.
- Exact per-frame trace would create noise and add work on the hot path. Aggregated suppression counts preserve reason and volume while individual admitted scans retain full diagnostic-mode correlation.
- An explicit trace context takes more plumbing than implicit global state, but preserves IDs across parallel lookups and stale completions. Thin instrumentation around the existing queue and request functions avoids changing ordering or contracts.
- Application-only output is easier to read but can hide camera driver, audio and graphics evidence. Retain a separate native stream and compare by timestamps where needed.
- Measure in profile mode on the same Samsung and fixture before/after. Compare release-default and opt-in DEBUG across a 100-label run plus offline and delayed-network cases. Record event volume, bytes, camera ready timing, first candidate, staging p50/p95, verification p95, skipped frame count and memory growth. Proposed acceptance targets are zero per-frame log records, zero additional network requests, stable bounded memory, and no greater than 5% p95 staging or frame-time regression against repeated baseline runs. Targets are proposals, not measured results.

## Verification and approval

| Test area | Expected result |
| --- | --- |
| Human and JSONL format | Render identical synthetic events in all three modes. Assert stable names, timestamp conversion, schema parity, safe multiline handling, and ANSI-free redirected and JSON outputs. Check that slow success and expected suppression render with the correct outcome and color. |
| Sanitization | Test fake barcodes, tokens, URLs, headers, emails, PostgREST details and exceptions with embedded newlines. No original values or fragments supplied as metadata escape either renderer. Unknown error becomes a generic safe event. |
| Correlation | Concurrent scans and multi-serial QR retain correct parents through out-of-order lookup, terminal outcome and feedback. Closure, deletion and mode change log stale work without introducing state changes. |
| Suppression diagnostics | Fake-clock tests for held label, another label inside/outside the 1,500 ms gap, tray duplicates and verification rejection. Verify suppressed detections create no verification request or feedback and produce only bounded summary counts. |
| Lifecycle and transport | Permission denied, camera reopen, background/resume, missing client, offline, database rejection and lost dispatch acknowledgement. Assert parity with existing behavior using fakes or disposable data. |
| Terminal and device | Mock platform tools for parsing, Unicode and ASCII fallback, colors, JSONL, native mode and signal cleanup. In Windows Terminal and PowerShell compare heading, spacing, icons, colors and separators against the Sunvine screenshot. Reproduce a scan failure and follow its operation ID across the app stream. Confirm scanner behavior and compare on-device profile measurements on the Samsung. |

### Implementation validation

- Dart analysis, JavaScript syntax checking, whitespace checking and three terminal renderer tests passed. A standalone Flutter-engine smoke test passed for immediate framework error reporting, sanitization and parent/root correlation with verbose logging off.
- The standard Flutter suite reached the engine, but all three suites failed to load because the test engine could not connect to the Windows runner over localhost. The test cases did not execute in that runner.
- In one local host-only run, parsing and formatting 10,000 synthetic records took 50.6 ms in Pretty, 42.5 ms in Compact and 24.3 ms in JSONL with terminal writes excluded. This does not measure Flutter scanner overhead.
- ADB failed to start. Physical barcode processing, Windows Terminal/PowerShell visual comparison, recovery through raw Android logs, and before/after camera and scan timings are pending.
- The staged index matched the recorded baseline. No commit, push, branch switch or schema changes were made.
