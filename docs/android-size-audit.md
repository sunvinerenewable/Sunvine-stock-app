# Android release size audit and implementation plan

Date: 27 November 2026. Branch: `main`. Base commit: `5ec8f8e2459fc3f2d0ea0a57fc01df9712ea6c3f`.
The checkout was clean before the audit. This report was written before changing application packaging.
All MB values below are decimal (1 MB = 1,000,000 bytes); Flutter's console labels binary MiB as MB.

## Phase 2: current baseline

The existing signed production candidate `Sunvine-Scanner-15.apk` is **75,716,184 bytes / 75.716184 MB**.
Its signer passed apksigner verification and matches the updater's pinned production certificate.
Fresh release builds from the base commit, using the existing public-client defines without editing the environment file:

| Artifact | Bytes | MB | Build method |
| --- | ---: | ---: | --- |
| Universal APK, unsigned | 75,677,907 | 75.677907 | `flutter build apk --release --dart-define-from-file=.env` |
| arm64 APK, unsigned | 28,441,638 | 28.441638 | `flutter build apk --release --split-per-abi --dart-define-from-file=.env` |
| armeabi-v7a APK, unsigned | 24,671,940 | 24.671940 | Same split build |
| x86_64 APK, unsigned | 30,784,625 | 30.784625 | Same split build |
| AAB, unsigned | 67,258,900 | 67.258900 | `flutter build appbundle --release --dart-define-from-file=.env` |

Baseline artifacts are preserved in `build/size-audit/before/`. These are file sizes, not installed sizes or Play download estimates.
The fresh APK uses package `com.sunvine.scanner`, version `1.0.1`, versionCode 12, minSdk 24, targetSdk 36.
The split arm64 build has versionCode **2012**, because Flutter adds an ABI offset. It must not be substituted into the existing publisher, which expects the APK's embedded code to equal the filename's build number.

### Largest components

ZIP-entry compressed sizes from the existing signed APK (alignment, ZIP directory and signing overhead excluded). Native libraries are currently stored, not deflated.

| Component | Current MB | Potential saving | Risk / decision |
| --- | ---: | --- | --- |
| Flutter engine, all three ABIs | 32.271844 | Compression only; measure | Required binaries; retain |
| Dart AOT, all three ABIs | 24.529400 | Compression only; measure | Required code; retain |
| Scanner native binaries and bundled ML Kit models | 14.981328 | Compression only; measure | Removing/replacing is high risk; retain |
| Other native libraries | 0.461520 | Compression only; measure | JNI/plugin runtime; retain |
| Fonts | 1.469673 | About 1.457 MB of unused weight fonts, subject to a separate implementation | Package customization risk; defer |
| Other assets | 0.347325 | Negligible safe deletion identified | Branding, sounds and workbook required |
| Other Android content | 1.374636 | No material low-risk candidate | DEX/resources already shrunk |

Native ABI totals are arm64 24.265864 MB, ARM32 20.481900 MB, x86_64 26.615440 MB: **71.363204 MB** in total.
This explains almost all of the approximately 75 MB APK. It is a release AOT build, not a mistakenly distributed debug build.

## ABI and distribution decision

An arm64 APK suits devices whose Android OS lists `arm64-v8a` in `ro.product.cpu.abilist`. Modern phones are the stated primary audience, but no fleet inventory or connected device establishes that every installed client is arm64-capable. A 64-bit CPU running a 32-bit OS is insufficient.

Arm64-only would stop working on ARM32-only phones/tablets, 32-bit Android installations, older handheld warehouse terminals, and x86/x86_64 devices or emulators without a compatible translation layer. ARM32-only would exclude arm64-only devices. Keep all current architectures in the production update artifact.

| Strategy | Suitability |
| --- | --- |
| One universal APK | Selected for private GitHub release and existing in-app updater; preserves existing device support |
| Separate per-ABI APKs | Useful for controlled manual distribution; requires ABI inventory and coordinated updater migration before automatic selection |
| arm64 production APK | Smallest practical fleet package only after proving the entire supported fleet can run it; not selected now |
| AAB | Appropriate for a future Play release; Play generates device-specific APKs. The current in-app installer cannot install an AAB. |

Do not upload several files matching `Sunvine-Scanner-<build>.apk`. The deployed source requires exactly one such asset. Optional manual ABI assets would need distinct names, matching signing and version rules, and an explicit distribution policy. No release publication is part of this audit.

## Development-only functionality and dependencies

- `tool/master_excel_spike.dart` is an isolated debug-only main, not imported by `lib/`. Gradle disables non-debug variants when that target is selected. Removing it saves effectively zero production APK bytes.
- `tool/safari_dropdown_preview.dart` is a separate preview main, with fixture brands outside the production import graph. Tests and Node tooling are not declared Flutter assets. Deleting these saves effectively zero APK bytes.
- The update popup preview menu is guarded by `kDebugMode`; release compilation eliminates that menu. Its dialog implementation is also required by the real updater.
- `AppLogger` defaults verbose logging to `kDebugMode`; production warnings/errors and sanitized failure diagnostics remain necessary. No logging behavior will change for size.
- Scanner guide overlays are production aiming UI, not debug overlays. Keep them.
- Every declared production dependency has a live importer. `excel` generates batch exports; `archive`, `xml` and `crypto` support iOS workbook generation; `collection` is used by camera matching. The native Android master writer is a different required path, not an unused duplicate.
- Flutter already subsets the regular Lucide font from 986,208 to 15,148 bytes and Material Icons from 1,645,184 to 5,724 bytes. Six package-declared Lucide weight fonts still occupy about 1.457 MB compressed. Removing them cleanly requires a maintained package change or vendoring; do not edit the shared Pub cache or delete files after building/signing.
- All branding and five sound files have production usage. The workbook template is used natively and through Flutter on iOS. Preserve its hash and both required lookup paths.

## Optimization candidates and second review

| Candidate | Current behavior / proposed change | Expected saving | Confidence | Regression risk | Files / verification | Decision |
| --- | --- | --- | --- | --- | --- | --- |
| Compress native APK libraries | Stored `.so` entries; enable Gradle `packaging.jniLibs.useLegacyPackaging` so Android extracts the same binaries | Material, tens of MB possible; build to measure | High for file reduction | Low code risk; installation/extraction needs physical verification | `android/app/build.gradle.kts`; release builds, compare every native SHA-256, merged manifest, ZIP alignment, device upgrade gate | LOW RISK: implement incrementally |
| ABI restriction | Keep only arm64 | Baseline difference 47.236269 MB before compression | High for size | High compatibility risk without fleet evidence; existing updater has no ABI negotiation | Build variants for measurement only | Do not remove support |
| Enable R8/resource shrinking | Already enabled by Flutter's installed Gradle plugin; it also includes existing app ProGuard rules | Zero additional saving from restating defaults | High | Reflective ML Kit registration must remain | Inspect SDK plugin and release outputs | No change |
| Remove unused font weights | Package bundles six unused weight families | Approximately 1.457 MB | Medium | Package/font-manifest maintenance, possible icon regressions | Separate package-level change and visual icon tests | Defer; avoid a fragile post-build deletion hook |
| Remove unused dependencies/assets | No verified unused production package or bundled app asset found | No justified saving | High | Dynamic/plugin registration and export functionality | Pubspec and source usage audit | No removal |
| Remove benchmark/preview/logging | Already excluded, guarded, or needed for diagnostics | Negligible | High | Diagnostics loss for no material gain | Import graph and release guards | No removal |
| Switch to unbundled ML Kit | Download model on demand instead of bundled scanner | Several MB possible | Medium | High: first-run/offline scanning reliability | Scanner plugin/configuration | HIGH RISK: rejected |
| Replace camera, Excel, Supabase or scanner validation | Remove essential code | Unjustified | Low | High functional and operational risk | Production workflows | HIGH RISK: rejected |

Second review: the selected optimization changes storage encoding, not library contents, model files, plugin registration, Dart logic, permissions, minimum SDK, or ABI support. Existing Android shrinking and Dart tree shaking mean cleanup offers little benefit. Android's supported library-extraction path is used; ELF alignment still needs checking. Do not claim installed-space savings: the APK becomes smaller but native extraction consumes additional installation space. AAB size may remain unchanged because APK compression and bundle ZIP storage are different concerns.

## Updater compatibility contract

`MainNavigationScreen` checks the installed/required build through `sunvine/app-update`, calls authenticated `scanner-update` for check and download, and forwards version, size and SHA-256 to Android. The Edge Function selects exactly one `Sunvine-Scanner-<build>.apk`, validates GitHub digest/size, and returns a temporary GitHub release-assets HTTPS URL. The native updater streams download progress, verifies length and SHA-256, verifies package/version and the pinned signing certificate, then invokes the installer through the private FileProvider and APK MIME type.

Keep package ID, filename regex, build-number progression, certificate, digest verification, URL origin, MIME type, FileProvider paths, install permission, progress channel and install retry behavior unchanged. Compression changes the final file hash and length; the existing publisher uploads the final signed APK and GitHub supplies its actual metadata automatically. No hardcoded checksum or size needs changing. All three ABIs remain available to older clients. Never repackage an APK after signing.

The original signed artifact passed certificate verification. Fresh audit artifacts are unsigned and use source build 12; they are not ready for an in-place update over newer installed releases. The normal publisher computes a greater build number, signs with the established private key, checks package/code/certificate/alignment, then publishes. Do not publish these audit artifacts or use the split ABI-offset codes in that pipeline.

## Initial gates and limits

`flutter pub get`: passed without dependency upgrades. `flutter analyze`: no issues. `flutter test --reporter expanded`: 63 passed. `node --test tool/android-log-view.test.mjs`: 3 passed. Fresh universal, split-ABI and AAB release builds succeeded.

ADB returned no connected devices. Physical startup/navigation, actual QR/1D camera decode, camera close/reopen and lifecycle, Bluetooth/HID, Android keyboard, inward/outward completion, live Supabase/auth/RPC, file save/share, and update installation/relaunch cannot be certified from host unit tests. Do not write production stock for validation. Device verification must use a disposable account/data environment, preserve installed app data and queued drafts, and install a correctly signed higher build number. Test old universal to new universal with download progress, hash validation, unknown-sources permission, installer completion and relaunch; include network interruption and retry.

Existing Kotlin-plugin deprecation warnings are outside this size change; upgrading scanner dependencies solely to silence them would add unrelated risk.

## References

- [Android native-library packaging configuration](https://developer.android.com/guide/topics/manifest/application-element#extractNativeLibs)
- [Android page-size compatibility and compressed-library storage tradeoff](https://developer.android.com/guide/practices/page-sizes)
- [Flutter APK ABI splits and Android release distribution](https://docs.flutter.dev/deployment/android)

## Phase 3 and final measurements

One packaging experiment was implemented and retained. There were no other size changes.

### 1. Root cause

The original approximately 75 MB APK contains three complete native architecture sets, totaling 71.36 MB stored without compression. Assets and development utilities are not the main cause. Keeping the binaries and compressing their APK representation materially reduces the private download.

### 2. Changes made

Enabled `packaging.jniLibs.useLegacyPackaging = true` in `android/app/build.gradle.kts`. Added `tool/measure-android-package.ps1` to record exact ZIP-entry sizes/hashes and compare artifacts, plus six in-memory tests of the actual update Edge Function in `tool/scanner-update.test.mjs`. The tests require Node with `node:module.stripTypeScriptTypes` (verified on Node 24.22.0); no npm dependencies were added. This report records the audit, decision and results.

### 3. Files removed

None. Comparing universal APKs found **zero added entries and zero removed entries**.

### 4. Dependencies removed

None. No unused production dependency was established. `pubspec.yaml` and `pubspec.lock` remain unchanged.

### 5. Android build changes

The single Gradle setting enables deflated native entries and causes the generated release manifest's `android:extractNativeLibs` to change from false to true. AAPT's decoded manifest comparison confirms that this is the only manifest difference. No source manifest, ProGuard rules, signing code, version, SDK level, ABI list, scanner constraint, permission, FileProvider, or publishing change was made.

### 6. Size results

Fresh unsigned release artifacts compared with fresh unsigned baseline artifacts from identical sources/defines/build number:

| Artifact | Before bytes | After bytes | Saved bytes | Before MB | After MB | Saved MB | Reduction |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Universal APK | 75,677,907 | 36,246,659 | 39,431,248 | 75.677907 | 36.246659 | 39.431248 | 52.1040% |
| arm64 APK | 28,441,638 | 14,837,946 | 13,603,692 | 28.441638 | 14.837946 | 13.603692 | 47.8302% |
| armeabi-v7a APK | 24,671,940 | 14,209,560 | 10,462,380 | 24.671940 | 14.209560 | 10.462380 | 42.4060% |
| x86_64 APK | 30,784,625 | 15,431,081 | 15,353,544 | 30.784625 | 15.431081 | 15.353544 | 49.8741% |
| AAB | 67,258,900 | 67,258,899 | 1 | 67.258900 | 67.258899 | 0.000001 | 0.0000% |

The AAB has **no meaningful size reduction**. Its only changed entry contents are `base/manifest/AndroidManifest.xml` and `BundleConfig.pb`; no binary/resource/asset entry changed. Do not report the one-byte metadata variation as an optimization.

The existing signed APK's 75.716184 MB includes signature/alignment overhead. The optimized 36.246659 MB artifact is unsigned. The 52.1040% result deliberately compares like-for-like unsigned release builds; final signed bytes must be measured by the release operator after signing. Do not claim that an unsigned APK is installable or that an old source build number can upgrade a newer installed build.

Artifacts: `build/size-audit/after/{universal,arm64-v8a,armeabi-v7a,x86_64}.apk` and `build/size-audit/after/app.aab`. The normal universal output remains `build/app/outputs/flutter-apk/app-release.apk`. Reports: `build/size-audit/results.json`, `before/universal.json`, `after/*.json`, and `elf-alignment.json`.

Optimized universal unsigned SHA-256: `87faeed1ad27506fb7e7d1ae2352834916654101fe807509c407c46b9baaa745`. This is an audit identity, **not** the checksum for a future signed/published release.

### 7. Savings breakdown

All savings come from one configuration change. Grouping the resulting compressed ZIP entries:

| Component | Universal APK saving MB |
| --- | ---: |
| Flutter engine compression | 16.521224 |
| Dart AOT compression | 14.630263 |
| ML Kit native library compression | 7.764890 |
| Other native library compression | 0.319119 |
| Reduced ZIP/alignment overhead, net | 0.195752 |
| Total | 39.431248 |

ML Kit model assets and all executable library bytes remain unchanged. This is compression, not removal of functionality.

### 8. Regression testing

| Check | Result and limits |
| --- | --- |
| `flutter pub get` | Passed, existing lockfile retained |
| `flutter analyze` | Passed before and after: zero issues |
| `flutter test --reporter expanded` | Passed before and after: 63 tests |
| `node --test tool/android-log-view.test.mjs tool/scanner-update.test.mjs` | 9 passed, including 6 new updater tests; all HTTP calls are in-memory fixtures |
| `flutter build apk --release --dart-define-from-file=.env` | Passed before and after |
| `flutter build apk --release --split-per-abi --dart-define-from-file=.env` | All three ABIs passed before and after |
| `flutter build appbundle --release --dart-define-from-file=.env` | Passed before and after |
| `tool/measure-android-package.ps1 -Path ... -CompareWith ... -OutputPath ...` | Universal: all 21 native libraries identical by SHA-256; every entry identical except manifest; split variants: same result for their native libraries |
| AAPT package and manifest inspection | Same package, version, minSdk 24, targetSdk 36, all three ABIs; only extraction flag changed |
| `zipalign -c -P 16 4 build/size-audit/after/universal.apk` | Passed |
| ELF64 program-header inspection | All PT_LOAD alignments of all 14 arm64/x86_64 libraries are at least 16 KB (16 KB or 64 KB) |
| Original signed APK `apksigner verify --print-certs` | Passed, matching pinned production certificate |
| `git diff --check` | Passed |
| Scope check | `lib/`, pubspec/lockfile, native host source, database, Edge Functions and publishing scripts unchanged |

The Flutter tests cover immediate intake, multi-serial QR parsing, duplicates, preserved serials, bounded queue, stale response suppression, outward lookup/provisional state, camera widget/manual-dialog/lifecycle behavior with mocked channels, barcode guide geometry, panel and inverter catalog/DCR rules, keyboard focus/fallback, master export forwarding/save calls, iOS template content and authentication rejection. These do not establish actual hardware decode, successful live database writes, or Android installation behavior.

New updater tests execute the actual Edge Function with mocked auth/profile/GitHub responses: exact checksum and file-size forwarding, build number extraction from the filename, approved download origin, download headers, changed-release rejection, multiple-APK rejection, missing-digest rejection, ABI-suffixed-only rejection, authentication and active-user checks. Native updater and Flutter updater source remain unchanged and compiled into the release DEX/AOT, which are byte-identical to the baseline. No live release was published or installed.

#### Required physical and backend checks still pending

| Flow | Current evidence | Required device/environment check |
| --- | --- | --- |
| Startup, navigation, Dashboard, Stock Search | Existing source/AOT unchanged; widget/layout tests pass | Cold start and navigate on signed release; refresh and inspect stock |
| Camera opens/closes, QR and 1D, duplicate suppression, cooldown, lifecycle | Camera/channel mocks and intake tests pass | Actual camera permission/preview/decode, held/duplicate labels, cooldown, background/resume and repeated close/reopen |
| Inward: batch, Panel/Inverter, DCR/Non-DCR, brands, capacity, serial/manual | Catalog, draft and intake tests pass | Complete disposable inward receipt using both scanner and manual entry |
| Outward: party, challan, vehicle, serials, completion | Outward lookup and offline provisional tests pass | Complete disposable dispatch and check acknowledgement/history |
| HID and normal keyboard | Focus and keyboard fallback tests pass | Bluetooth HID gun, Android keyboard and text field entry on device |
| Supabase, RPC, auth/session, inventory queries and writes | Stubbed tests and unchanged backend code only | Disposable hosted environment; no production records used for test writes |
| Master Excel: filtered/full, save, share sheet | Template/native-channel tests pass | Generate actual files, validate contents in Excel, save and share on Android |
| Updater download 0-100%, verify, permission, installer, relaunch | Edge contract tests, identical updater executable code, package checks | Production-key signed higher version; full old-to-new in-app update on a test phone, interrupt/retry and successful relaunch |

ADB listed no attached devices. No credentials were requested, no environment file was edited, and no database operation or production test write was executed. The original updater starts progress on receipt of the first chunk; this audit preserves its existing behavior and does not claim a separately observed initial 0% UI event. The final signed-package and physical regression gates remain open.

### 9. Remaining large components

The optimized universal APK still contains 15.750620 MB of compressed Flutter engines, 9.899137 MB of compressed Dart AOT, 6.335550 MB of compressed barcode native libraries, approximately 0.881 MB of bundled ML Kit models, 1.470 MB of fonts and the remaining Android/assets/packaging content. The engines, AOT, scanner model, native plugins, workbook and feedback assets support required functionality.

APK file size is measured above. **Play Store download size is not measured**: it requires device-specific bundletool/Play delivery analysis, and the AAB ZIP file size is not that number. **Installed app size is not measured**: it depends on device ABI, extracted libraries, OS compilation and app data/cache. Compression requires extraction of the selected ABI's original native binaries (arm64 totals 24,265,864 bytes). Keep sufficient free installation space. Do not infer installed-space savings or a regression from APK file sizes alone.

### 10. Additional possible optimizations

- About **1.46 MB** could potentially be saved by a maintained upstream/forked Lucide font manifest that omits unused weight families. This is a candidate, not an already verified safe reduction; avoid vendoring a large generated icon package or maintaining a post-build mutation hook for this audit.
- Arm64-only now measures 14.837946 MB versus universal 36.246659 MB, an additional **21.408713 MB** reduction for a proven compatible fleet. It was deliberately not selected because existing ARM32/x86_64 support and installed updater compatibility must remain. A fleet inventory and staged ABI-aware updater migration are prerequisites.
- A Play AAB could reduce per-device downloads through delivery splits, but introducing Play distribution/signing and a different update route is outside this private-APK optimization.
- Unbundled ML Kit, scanner replacement, dependency upgrades, validation removal and camera lifecycle changes were rejected because reliability risk exceeds the unproven benefit.

**Original production-mode universal size:** 75.677907 MB unsigned (existing signed artifact: 75.716184 MB).
**Optimized production-mode universal size:** 36.246659 MB unsigned, retaining all ABIs.
**Total measured reduction:** 39.431248 MB / 52.1040% on comparable artifacts.
**Largest optimization:** Native-library compression, with no binary changes.
**Further verified safe reduction:** 0 MB established in this audit; about 1.46 MB of fonts remains a candidate requiring validation.

The package-size and automated gates pass. The user's complete production-success criteria are **not yet certified**, because production signing, physical scanner/camera/HID/backend/export testing, and full in-app installation/relaunch were not observed. Keep this as a measured release candidate until those gates pass.
