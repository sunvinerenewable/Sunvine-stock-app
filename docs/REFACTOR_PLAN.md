# Flutter-only repository refactor

Execution baseline: `staging`, `a8a4aeb8e280c6f329a380ce4ba43dce9735756b`. This document is the only deliverable of planning. Stage 1 changes repository contents, Stage 2 changes Dart paths, Stage 3 splits libraries and enables lints. **Stop after each stage.** Database files, migration history, RPC contracts and installed-client data are outside implementation scope. The three optional plain-Node tools, CI, database and project documentation remain alongside the Flutter package. Owner retirement of a backend in this repository does not authorize shutting down a deployed service.

**Resolve the physical key location before Stage 1.** Git tracks the release key inside the directory the owner wants removed. Untracking alone cannot remove its parent while keeping the key at the same absolute path. Proposed resolution: untrack only in Git, then preserve the original file by relocating its parent directory to a private location outside the checkout. Verify the same hash before and after. This needs owner agreement on the destination; otherwise stop before Stage 1. The independent signing key path already used by the release script is in the user profile. Do not replace either key.

## Audit

Tracked source inventory: 40 production Dart files. Analyzed Dart in mobile/lib, test and tool, platform entry points, Gradle, manifests, pubspec, Node scripts, workflows and project documents. Direct installed SDK analyzer (`dart analyze --format=machine` in mobile, existing package config) exited 0 with no diagnostics, including no unused_import or unused_element findings. No dependency fetch, test, APK build or device trial during planning. Static usage covers the checked-in project only. Repeat on the execution checkout.

- Mobile → Express/shared: `git grep -n -I -E 'apps/api|packages/shared|@sunvine/|API_BASE_URL|/api/v1' -- mobile` returned no text references. Pubspec has no local path dependency. main initializes Supabase and restores operator state. Camera, HID and manual capture feed ContinuousScannerCubit; SupabaseService saves the operator draft and pending submission before authenticated RPC, reuses the event identity on replay, then handles acknowledgement and file cleanup. Inward uses commit_inward_batch, outward uses commit_scoped_outward_dispatch. Preserve compatibility with historical queued payloads, all pending/draft names, operator/warehouse scope, locks, retry ordering, leading zeros/case and quarantine. Dashboard cache is separate from the submission journal.
- Master Excel: StockDashboardView → MasterExcelDownload → authenticated master_excel_snapshot preview/full → ExcelExportService.populateMaster → sunvine/master-workbook → MainActivity → MasterWorkbook.populate with master_stock_template.xlsx → save via Android or share fallback. Evidence: master_excel_download.dart:27,164–169; MainActivity.kt:32–33. Keep native Java, template and share code.
- Other live Excel: continuous_scanner_cubit.dart:794,803,990,999 generates/shares inward and dispatch workbooks using Dart excel; main_navigation_screen.dart:163,172 re-exports dispatch. Neither replaces the master path.
- Unreachable from production: ApkMasterExport has no import/constructor call elsewhere; its installation-key channel is still registered in MainActivity.kt:54 and a gateway is proposed in docs/apk-only-master-excel-fix-plan.md:85. PalletProgressBar has no caller. The debug-only master_excel_spike.dart has a dedicated Gradle target. The ExcelJS/Drive Node proof of concept and Express workspaces are owner-retired; the baseline tag retains their history.
- Direct dependency evidence (first Dart importer across production, tests and tool):

| Package | Witness |
| --- | --- |
| flutter | `mobile/lib/blocs/dashboard/dashboard_cubit.dart` |
| flutter_bloc | `mobile/lib/blocs/dashboard/dashboard_cubit.dart` |
| equatable | `mobile/lib/blocs/dashboard/dashboard_state.dart` |
| supabase_flutter | `mobile/lib/blocs/scanner/continuous_scanner_cubit.dart` |
| material_ui | `mobile/lib/config/theme.dart` |
| mobile_scanner | `mobile/lib/services/app_logger.dart` |
| path_provider | `mobile/lib/services/dashboard_cache_service.dart` |
| excel | `mobile/lib/services/excel_export_service.dart` |
| share_plus | `mobile/lib/services/excel_export_service.dart` |
| audioplayers | `mobile/lib/services/sound_feedback_service.dart` |
| vibration | `mobile/lib/services/sound_feedback_service.dart` |
| lucide_icons_flutter | `mobile/lib/views/dashboard/stock_dashboard_view.dart` |
| intl | `mobile/lib/views/dashboard/stock_dashboard_view.dart` |
| collection | `mobile/lib/views/dashboard/widgets/master_excel_download.dart` |
| flutter_test | `mobile/test/app_dropdown_test.dart` |
| provider | `mobile/test/continuous_scanner_gun_focus_test.dart` |

provider is transitive and imported by a test. Keep the test working. google_fonts has zero Dart imports and the local package graph lists only the scanner as a consumer. flutter_lints has no tracked analysis_options.yaml or include. Retain flutter_lints and enable it only in the final phase.
- Android resource graph: manifest lines 20,28,35 → ic_launcher, LaunchTheme and NormalTheme. Preserve all density/night/API variants; v26 adaptive icon → sunvine_launcher_foreground, theme → launch_background → sunvine_splash_mark and sunvine_launch_background. Flutter splash_screen.dart:24 uses the same launcher foreground. Home:225 uses assets/branding/sunvine-logo.png. sound_feedback_service.dart:27,50,70,80,94 uses all five WAV files. Native template is opened by literal name. One orphan drawable in A.
- A textual zero does not prove a Flutter override dead: hashCode, updateShouldNotify and didChangeMetrics are framework callbacks. Keep them. For the only custom ProGuard rule see C. For public symbols, analyzer silence alone cannot establish non-use.


## Table A — DELETE

Zero references apply to unused declarations. Rows marked **retire** have known consumers and are removed together by explicit owner decision.

| Action | Path / element | Reason | Zero-reference evidence |
| --- | --- | --- | --- |
| DELETE | mobile/lib/views/scanner/widgets/pallet_progress_bar.dart | Unreachable standalone widget | git grep -n -w PalletProgressBar -- mobile shows only its declaration/constructor; no import of pallet_progress_bar.dart |
| DELETE | mobile/android/app/src/main/res/drawable-mdpi/sunvine_launch_mark.png | Orphan drawable | git grep -I -n sunvine_launch_mark -- mobile returns zero; drawable XML references sunvine_splash_mark instead; no getIdentifier lookup in app sources |
| DELETE | mobile/assets/.env.example | Duplicate sample outside bundle | git grep -I -n -F assets/.env.example returns zero in baseline; same lines as mobile/.env.example, pubspec:47–49 lists other assets only |
| DELETE | mobile/pubspec.yaml:35 google_fonts | Unused direct dependency | git grep -I -n google_fonts -- mobile (excluding lockfiles/generated metadata) finds only declaration; no lint-options include |
| DELETE | mobile/lib/blocs/scanner/continuous_scanner_cubit.dart:157 setProductType | Unused declaration in private app package | git grep -n -w setProductType -- mobile shows only declaration; retain _cachedBrands and live setters |
| DELETE | mobile/lib/blocs/scanner/continuous_scanner_cubit.dart:173 setDcrType | Unused declaration in private app package | git grep -n -w setDcrType -- mobile shows only declaration; retain _cachedBrands and live setters |
| DELETE | mobile/lib/blocs/scanner/continuous_scanner_cubit.dart:197 setRemarks | Unused declaration in private app package | git grep -n -w setRemarks -- mobile shows only declaration; retain _cachedBrands and live setters |
| DELETE | mobile/lib/services/brand_service.dart:36 cachedBrands | Unused declaration in private app package | git grep -n -w cachedBrands -- mobile shows only declaration; retain _cachedBrands and live setters |
| RETIRE | apps/, packages/, package.json, package-lock.json, tests/integration/, tests/poc/ including output workbooks | Entire Node product and its QA fixtures | No Flutter import; npm scripts and CI were real consumers. Replace CI and wrapper invocation in Stage 1. |
| RETIRE | node_modules/ | Local dependency install; optional tools import only Node built-ins and local siblings | No surviving runtime needs npm install. Remove only verified local directory. |
| DELETE | mobile/lib/services/apk_master_export.dart; mobile/android/app/src/main/kotlin/com/sunvine/scanner/InstallationKey.kt; MainActivity.kt:52–70 registration | Remove dormant gateway as one unit | No external Dart reference to ApkMasterExport. The installation channel registration instantiates InstallationKey; remove the whole registration, preserve adjacent workbook and keyboard channels. |
| RETIRE | original root .env.example, mobile/.env.example | Replace server template with two public fields at root | README and helper are updated in the same stage. Secret-bearing real files follow a separate backup procedure. |

## Table B — MOVE

For every mobile source below the Stage 1 destination is the old path with its first directory removed. Stage 2 moves only lib files whose intermediate path differs from the final column. The retained debug spike is conditional as described in C. No feature imports are rewritten until Stage 2.

| Action | Old path | New path |
| --- | --- | --- |
| MOVE | `mobile/android/app/build.gradle.kts` | `android/app/build.gradle.kts` |
| MOVE | `mobile/android/app/proguard-rules.pro` | `android/app/proguard-rules.pro` |
| MOVE | `mobile/android/app/src/main/AndroidManifest.xml` | `android/app/src/main/AndroidManifest.xml` |
| MOVE | `mobile/android/app/src/main/assets/master_stock_template.xlsx` | `android/app/src/main/assets/master_stock_template.xlsx` |
| MOVE | `mobile/android/app/src/main/java/com/sunvine/scanner/MasterWorkbook.java` | `android/app/src/main/java/com/sunvine/scanner/MasterWorkbook.java` |
| MOVE | `mobile/android/app/src/main/kotlin/com/sunvine/scanner/MainActivity.kt` | `android/app/src/main/kotlin/com/sunvine/scanner/MainActivity.kt` |
| MOVE | `mobile/android/app/src/main/res/drawable-nodpi/sunvine_launcher_foreground.png` | `android/app/src/main/res/drawable-nodpi/sunvine_launcher_foreground.png` |
| MOVE | `mobile/android/app/src/main/res/drawable-v21/launch_background.xml` | `android/app/src/main/res/drawable-v21/launch_background.xml` |
| MOVE | `mobile/android/app/src/main/res/drawable-xxxhdpi/sunvine_splash_mark.png` | `android/app/src/main/res/drawable-xxxhdpi/sunvine_splash_mark.png` |
| MOVE | `mobile/android/app/src/main/res/drawable/launch_background.xml` | `android/app/src/main/res/drawable/launch_background.xml` |
| MOVE | `mobile/android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml` | `android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml` |
| MOVE | `mobile/android/app/src/main/res/mipmap-hdpi/ic_launcher.png` | `android/app/src/main/res/mipmap-hdpi/ic_launcher.png` |
| MOVE | `mobile/android/app/src/main/res/mipmap-mdpi/ic_launcher.png` | `android/app/src/main/res/mipmap-mdpi/ic_launcher.png` |
| MOVE | `mobile/android/app/src/main/res/mipmap-xhdpi/ic_launcher.png` | `android/app/src/main/res/mipmap-xhdpi/ic_launcher.png` |
| MOVE | `mobile/android/app/src/main/res/mipmap-xxhdpi/ic_launcher.png` | `android/app/src/main/res/mipmap-xxhdpi/ic_launcher.png` |
| MOVE | `mobile/android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png` | `android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png` |
| MOVE | `mobile/android/app/src/main/res/values-night-v31/launch_theme.xml` | `android/app/src/main/res/values-night-v31/launch_theme.xml` |
| MOVE | `mobile/android/app/src/main/res/values-night/styles.xml` | `android/app/src/main/res/values-night/styles.xml` |
| MOVE | `mobile/android/app/src/main/res/values-v31/launch_theme.xml` | `android/app/src/main/res/values-v31/launch_theme.xml` |
| MOVE | `mobile/android/app/src/main/res/values/launch_colors.xml` | `android/app/src/main/res/values/launch_colors.xml` |
| MOVE | `mobile/android/app/src/main/res/values/styles.xml` | `android/app/src/main/res/values/styles.xml` |
| MOVE | `mobile/android/build.gradle.kts` | `android/build.gradle.kts` |
| MOVE | `mobile/android/gradle.properties` | `android/gradle.properties` |
| MOVE | `mobile/android/gradle/wrapper/gradle-wrapper.jar` | `android/gradle/wrapper/gradle-wrapper.jar` |
| MOVE | `mobile/android/gradle/wrapper/gradle-wrapper.properties` | `android/gradle/wrapper/gradle-wrapper.properties` |
| MOVE | `mobile/android/gradlew` | `android/gradlew` |
| MOVE | `mobile/android/gradlew.bat` | `android/gradlew.bat` |
| MOVE | `mobile/android/settings.gradle.kts` | `android/settings.gradle.kts` |
| MOVE | `mobile/assets/branding/sunvine-logo.png` | `assets/branding/sunvine-logo.png` |
| MOVE | `mobile/assets/sounds/batch_saved.wav` | `assets/sounds/batch_saved.wav` |
| MOVE | `mobile/assets/sounds/item_remove.wav` | `assets/sounds/item_remove.wav` |
| MOVE | `mobile/assets/sounds/save_error.wav` | `assets/sounds/save_error.wav` |
| MOVE | `mobile/assets/sounds/scan_duplicate.wav` | `assets/sounds/scan_duplicate.wav` |
| MOVE | `mobile/assets/sounds/scan_success.wav` | `assets/sounds/scan_success.wav` |
| MOVE | `mobile/lib/blocs/dashboard/dashboard_cubit.dart` | `lib/features/dashboard/state/dashboard_cubit.dart` |
| MOVE | `mobile/lib/blocs/dashboard/dashboard_state.dart` | `lib/features/dashboard/state/dashboard_state.dart` |
| MOVE | `mobile/lib/blocs/party/party_cubit.dart` | `lib/features/party/state/party_cubit.dart` |
| MOVE | `mobile/lib/blocs/party/party_state.dart` | `lib/features/party/state/party_state.dart` |
| MOVE | `mobile/lib/blocs/scanner/continuous_scanner_cubit.dart` | `lib/features/scanner/state/continuous_scanner_cubit.dart` |
| MOVE | `mobile/lib/blocs/scanner/continuous_scanner_state.dart` | `lib/features/scanner/state/continuous_scanner_state.dart` |
| MOVE | `mobile/lib/config/supabase_config.dart` | `lib/core/config/supabase_config.dart` |
| MOVE | `mobile/lib/config/theme.dart` | `lib/app/theme.dart` |
| MOVE | `mobile/lib/main.dart` | `lib/main.dart` |
| MOVE | `mobile/lib/models/brand_model.dart` | `lib/data/models/brand_model.dart` |
| MOVE | `mobile/lib/models/dispatch_item_model.dart` | `lib/data/models/dispatch_item_model.dart` |
| MOVE | `mobile/lib/models/dispatch_session_model.dart` | `lib/data/models/dispatch_session_model.dart` |
| MOVE | `mobile/lib/models/inventory_item_model.dart` | `lib/data/models/inventory_item_model.dart` |
| MOVE | `mobile/lib/models/party_model.dart` | `lib/data/models/party_model.dart` |
| MOVE | `mobile/lib/services/app_logger.dart` | `lib/core/logging/app_logger.dart` |
| MOVE | `mobile/lib/services/brand_service.dart` | `lib/data/services/brand_service.dart` |
| MOVE | `mobile/lib/services/dashboard_cache_service.dart` | `lib/data/services/dashboard_cache_service.dart` |
| MOVE | `mobile/lib/services/excel_export_service.dart` | `lib/data/services/excel_export_service.dart` |
| MOVE | `mobile/lib/services/sound_feedback_service.dart` | `lib/core/feedback/sound_feedback_service.dart` |
| MOVE | `mobile/lib/services/supabase_service.dart` | `lib/data/services/supabase_service.dart` |
| MOVE | `mobile/lib/views/dashboard/stock_dashboard_view.dart` | `lib/features/dashboard/stock_dashboard_view.dart` |
| MOVE | `mobile/lib/views/dashboard/widgets/brand_matrix_table.dart` | `lib/features/dashboard/widgets/brand_matrix_table.dart` |
| MOVE | `mobile/lib/views/dashboard/widgets/dashboard_skeleton_loader.dart` | `lib/features/dashboard/widgets/dashboard_skeleton_loader.dart` |
| MOVE | `mobile/lib/views/dashboard/widgets/kpi_card.dart` | `lib/features/dashboard/widgets/kpi_card.dart` |
| MOVE | `mobile/lib/views/dashboard/widgets/master_excel_download.dart` | `lib/features/dashboard/widgets/master_excel_download.dart` |
| MOVE | `mobile/lib/views/dashboard/widgets/serial_inspector.dart` | `lib/features/dashboard/widgets/serial_inspector.dart` |
| MOVE | `mobile/lib/views/home/main_navigation_screen.dart` | `lib/features/home/main_navigation_screen.dart` |
| MOVE | `mobile/lib/views/home/widgets/bottom_nav_dock.dart` | `lib/features/home/widgets/bottom_nav_dock.dart` |
| MOVE | `mobile/lib/views/scanner/camera_scan_page.dart` | `lib/features/scanner/camera_scan_page.dart` |
| MOVE | `mobile/lib/views/scanner/continuous_scanner_view.dart` | `lib/features/scanner/continuous_scanner_view.dart` |
| MOVE | `mobile/lib/views/scanner/modals/inward_batch_summary_sheet.dart` | `lib/features/scanner/modals/inward_batch_summary_sheet.dart` |
| MOVE | `mobile/lib/views/scanner/modals/outward_dispatch_summary_sheet.dart` | `lib/features/scanner/modals/outward_dispatch_summary_sheet.dart` |
| MOVE | `mobile/lib/views/scanner/modals/outward_merge_dialog.dart` | `lib/features/scanner/modals/outward_merge_dialog.dart` |
| MOVE | `mobile/lib/views/scanner/scanner_manual_page.dart` | `lib/features/scanner/scanner_manual_page.dart` |
| MOVE | `mobile/lib/views/scanner/widgets/staging_tray_list.dart` | `lib/features/scanner/widgets/staging_tray_list.dart` |
| MOVE | `mobile/lib/views/splash/splash_screen.dart` | `lib/features/splash/splash_screen.dart` |
| MOVE | `mobile/lib/views/widgets/app_dropdown.dart` | `lib/shared/widgets/app_dropdown.dart` |
| MOVE | `mobile/lib/views/widgets/physical_keyboard_fallback.dart` | `lib/shared/widgets/physical_keyboard_fallback.dart` |
| MOVE | `mobile/pubspec.lock` | `pubspec.lock` |
| MOVE | `mobile/pubspec.yaml` | `pubspec.yaml` |
| MOVE | `mobile/test/app_dropdown_test.dart` | `test/app_dropdown_test.dart` |
| MOVE | `mobile/test/app_logger_test.dart` | `test/app_logger_test.dart` |
| MOVE | `mobile/test/camera_scan_page_test.dart` | `test/camera_scan_page_test.dart` |
| MOVE | `mobile/test/continuous_scanner_gun_focus_test.dart` | `test/continuous_scanner_gun_focus_test.dart` |
| MOVE | `mobile/test/continuous_scanner_test.dart` | `test/continuous_scanner_test.dart` |
| MOVE | `mobile/test/master_excel_export_test.dart` | `test/master_excel_export_test.dart` |
| MOVE | `mobile/test/physical_keyboard_fallback_test.dart` | `test/physical_keyboard_fallback_test.dart` |
| MOVE | `mobile/test/responsive_layout_test.dart` | `test/responsive_layout_test.dart` |
| MOVE | `mobile/test/scoped_submit_mode_test.dart` | `test/scoped_submit_mode_test.dart` |
| MOVE | `mobile/tool/master_excel_spike.dart` | `tool/master_excel_spike.dart` |
| MOVE | `scripts/android-app.mjs` | `tool/android-app.mjs` |
| MOVE | `scripts/android-log-view.mjs` | `tool/android-log-view.mjs` |
| MOVE | `scripts/android-log-view.test.mjs` | `tool/android-log-view.test.mjs` |

All three .mjs files are native ES modules. android-app imports node:child_process/events/fs/path/readline/url and its sibling log viewer; the viewer imports node:events; its tests import node:test, assert/strict, stream and the viewer. The wrapper invokes installed Flutter/ADB/Android signing tools for its Android actions. No npm dependency or manifest is needed.

**Merge rather than merely relocate the four plans.** Read docs/master-excel-export-plan.md, docs/exact-excel-export-plan.md, docs/apk-only-master-excel-fix-plan.md and plan.md. Write one `docs/archive/scanner-and-excel-plans.md` with sections for original scanner goals, master snapshot, exact workbook layout and validation history. Deduplicate requirements, label historical status, preserve applicable device/Excel acceptance criteria and baseline SHA. Omit all retired gateway/attestation configuration, instructions and links, including from archive prose. The tag is the source for unabridged historical text. Replace inbound links (including fragment targets), then retire the four originals. Keep unrelated documents and all SQL files.

## Table C — UNSURE / manual checks

| Path | Evidence and decision |
| --- | --- |
| tool/master_excel_spike.dart | **Recommend retain** as an isolated benchmark. It has its own main; Gradle lines 8–16,30–31,41 select a debug-only benchmark label/ID. It has no production import. No need to remove it to retire the gateway. |
| android/app/proguard-rules.pro:3–5 | Reflective ML Kit registrar. No explicit proguardFiles reference. Retain until actual release R8 configuration and signed-device scanner evidence establish redundancy. |
| Other public functions/overrides | No additional deletion justified by the baseline analyzer; text alone misses dynamic calls. Preserve framework callbacks and verify unresolved candidates with Find All References in lib/test/tool. |
| Local residuals | Baseline has ignored mobile/assets/.env, flutter_05.png, SDK state and build caches, and root local_data/postgres. Preserve private/unknown data outside the checkout. Never bundle the asset env. A separate **untracked root REFACTOR_PLAN.md** appeared after the first audit. Leave it untouched and report it separately. |
| Key custody | Hash proves unchanged bytes, not authority to relocate. Owner names protected same-volume destination before the stage begins. |

## Target lib tree

```text
lib/
  app/
    theme.dart
  core/
    config/
      supabase_config.dart
    feedback/
      sound_feedback_service.dart
    logging/
      app_logger.dart
  data/
    models/
      brand_model.dart
      dispatch_item_model.dart
      dispatch_session_model.dart
      inventory_item_model.dart
      party_model.dart
    services/
      brand_service.dart
      dashboard_cache_service.dart
      excel_export_service.dart
      pending_submission_store.dart
      stock_queries.dart
      supabase_service.dart
  features/
    dashboard/
      state/
        dashboard_cubit.dart
        dashboard_state.dart
      stock_dashboard_view.dart
      widgets/
        brand_matrix_table.dart
        dashboard_skeleton_loader.dart
        kpi_card.dart
        master_excel_download.dart
        serial_inspector.dart
    home/
      main_navigation_screen.dart
      widgets/
        bottom_nav_dock.dart
    party/
      state/
        party_cubit.dart
        party_state.dart
    scanner/
      camera_scan_page.dart
      camera_session.dart
      continuous_scanner_view.dart
      modals/
        dispatch_summary_fields.dart
        inward_batch_summary_sheet.dart
        outward_dispatch_summary_sheet.dart
        outward_merge_dialog.dart
      scan_guide.dart
      scanner_body.dart
      camera_panels.dart
      scanner_input.dart
      scanner_manual_page.dart
      scanner_mode_controls.dart
      scanner_setup_codes.dart
      scanner_stock_fields.dart
      setup_barcode_painter.dart
      state/
        barcode_verification.dart
        continuous_scanner_cubit.dart
        continuous_scanner_state.dart
        stock_submission.dart
      widgets/
        staging_tray_list.dart
    splash/
      splash_screen.dart
  main.dart
  shared/
    widgets/
      stock_card.dart
      anchored_menu_dialog.dart
      app_dropdown.dart
      fallback_keyboard_panel.dart
      physical_keyboard_fallback.dart
```

Shared widgets: app_dropdown is imported by home and scanner. physical_keyboard_fallback is imported by app bootstrap, dashboard serial inspector, home, camera/continuous scanner and both scanner summary sheets. Dashboard-only components stay in dashboard; scanner-only sheets stay in scanner.


## Shared UI audit

| Candidate | Concrete evidence (paths below views/) | Stage 2 disposition |
| --- | --- | --- |
| Stock card surface, color and padding | dashboard/widgets/kpi_card.dart:33–44 and scanner/continuous_scanner_view.dart:845–856,1070–1082 use white, inset 16, radius 20, cardBorder at 1.2 and a y=4 shadow. Blur/opacity differ. | Extract shared/widgets/stock_card.dart used by dashboard and scanner. Pass child, optional width and original shadow; preserve each variant. Centralize those constants only inside the real shared surface. |
| Sheets and action pair | scanner/modals/inward_batch_summary_sheet.dart:228,248 and outward_dispatch_summary_sheet.dart:337,357 pair cancel/confirm controls. Scanner opens them with showDialog in continuous_scanner_view.dart:240,273. | One feature. Keep scanner-local, preserve keyboard inset/scrolling, busy-state and differing submit validation. |
| Buttons and dialogs | dashboard/widgets/master_excel_download.dart:40,50,73,232 uses export dialogs; home/main_navigation_screen.dart:50,99,137 returns structured selection; scanner/camera_scan_page.dart:217,242,273,289 edits or deletes. | Existing Material controls already shared. Different result types, validation and submit handlers. Keep locally composed; no generic dialog/button API. |
| Pills | scanner/continuous_scanner_view.dart:1427,1460,1521 contains count/mode/sub-batch presentation; home/widgets/bottom_nav_dock.dart:126 is a navigation control. | Distinct semantics and state. Keep pills scanner-local. |
| Snackbars | home/main_navigation_screen.dart:128,175 and scanner/modals/outward_dispatch_summary_sheet.dart:363 use ScaffoldMessenger; outward handles missing customer inline. | Reuse SDK SnackBar. A helper for one call expression saves no application behavior. |
| Colors/spacing elsewhere | dashboard/widgets/brand_matrix_table.dart:22–25, dashboard/widgets/serial_inspector.dart:49–52 and scanner/continuous_scanner_view.dart:845–852. | Keep AppTheme palette. Reuse the stock card only where visuals/constraints match; no global spacing rewrite. |
| Existing app dropdown / physical keyboard | main_navigation_screen.dart:15–16, continuous_scanner_view.dart:21–22; dashboard/widgets/serial_inspector.dart:5 also uses keyboard. | Move both to shared/widgets. Their private split files remain part of the same shared widgets. |

## Import trace from the production entry point

Normalized project imports, counting production-reachable importers. Several checked-in relative URIs climb beyond lib when treated as filesystem paths (e.g. continuous_scanner_view.dart:7–15). Resolve these against package root and verify the target declarations; use canonical package imports during relocation. Tests and tool have independent entry points.

| Existing source | Production importer (one witness) |
| --- | --- |
| `mobile/lib/blocs/dashboard/dashboard_cubit.dart` | `mobile/lib/main.dart` |
| `mobile/lib/blocs/dashboard/dashboard_state.dart` | `mobile/lib/blocs/dashboard/dashboard_cubit.dart` |
| `mobile/lib/blocs/party/party_cubit.dart` | `mobile/lib/main.dart` |
| `mobile/lib/blocs/party/party_state.dart` | `mobile/lib/blocs/party/party_cubit.dart` |
| `mobile/lib/blocs/scanner/continuous_scanner_cubit.dart` | `mobile/lib/main.dart` |
| `mobile/lib/blocs/scanner/continuous_scanner_state.dart` | `mobile/lib/blocs/scanner/continuous_scanner_cubit.dart` |
| `mobile/lib/config/supabase_config.dart` | `mobile/lib/main.dart` |
| `mobile/lib/config/theme.dart` | `mobile/lib/main.dart` |
| `mobile/lib/main.dart` | Flutter entry point |
| `mobile/lib/models/brand_model.dart` | `mobile/lib/services/brand_service.dart` |
| `mobile/lib/models/dispatch_item_model.dart` | `mobile/lib/services/excel_export_service.dart` |
| `mobile/lib/models/dispatch_session_model.dart` | `mobile/lib/blocs/scanner/continuous_scanner_cubit.dart` |
| `mobile/lib/models/inventory_item_model.dart` | `mobile/lib/blocs/dashboard/dashboard_cubit.dart` |
| `mobile/lib/models/party_model.dart` | `mobile/lib/blocs/party/party_cubit.dart` |
| `mobile/lib/services/apk_master_export.dart` | Zero reachable importers |
| `mobile/lib/services/app_logger.dart` | `mobile/lib/blocs/dashboard/dashboard_cubit.dart` |
| `mobile/lib/services/brand_service.dart` | `mobile/lib/views/scanner/continuous_scanner_view.dart` |
| `mobile/lib/services/dashboard_cache_service.dart` | `mobile/lib/blocs/dashboard/dashboard_cubit.dart` |
| `mobile/lib/services/excel_export_service.dart` | `mobile/lib/blocs/scanner/continuous_scanner_cubit.dart` |
| `mobile/lib/services/sound_feedback_service.dart` | `mobile/lib/blocs/scanner/continuous_scanner_cubit.dart` |
| `mobile/lib/services/supabase_service.dart` | `mobile/lib/blocs/dashboard/dashboard_cubit.dart` |
| `mobile/lib/views/dashboard/stock_dashboard_view.dart` | `mobile/lib/views/home/main_navigation_screen.dart` |
| `mobile/lib/views/dashboard/widgets/brand_matrix_table.dart` | `mobile/lib/views/dashboard/stock_dashboard_view.dart` |
| `mobile/lib/views/dashboard/widgets/dashboard_skeleton_loader.dart` | `mobile/lib/views/dashboard/stock_dashboard_view.dart` |
| `mobile/lib/views/dashboard/widgets/kpi_card.dart` | `mobile/lib/views/dashboard/stock_dashboard_view.dart` |
| `mobile/lib/views/dashboard/widgets/master_excel_download.dart` | `mobile/lib/views/dashboard/stock_dashboard_view.dart` |
| `mobile/lib/views/dashboard/widgets/serial_inspector.dart` | `mobile/lib/views/dashboard/stock_dashboard_view.dart` |
| `mobile/lib/views/home/main_navigation_screen.dart` | `mobile/lib/main.dart` |
| `mobile/lib/views/home/widgets/bottom_nav_dock.dart` | `mobile/lib/views/home/main_navigation_screen.dart` |
| `mobile/lib/views/scanner/camera_scan_page.dart` | `mobile/lib/views/scanner/continuous_scanner_view.dart` |
| `mobile/lib/views/scanner/continuous_scanner_view.dart` | `mobile/lib/views/home/main_navigation_screen.dart` |
| `mobile/lib/views/scanner/modals/inward_batch_summary_sheet.dart` | `mobile/lib/views/scanner/continuous_scanner_view.dart` |
| `mobile/lib/views/scanner/modals/outward_dispatch_summary_sheet.dart` | `mobile/lib/views/scanner/continuous_scanner_view.dart` |
| `mobile/lib/views/scanner/modals/outward_merge_dialog.dart` | `mobile/lib/views/scanner/continuous_scanner_view.dart` |
| `mobile/lib/views/scanner/scanner_manual_page.dart` | `mobile/lib/views/home/main_navigation_screen.dart` |
| `mobile/lib/views/scanner/widgets/pallet_progress_bar.dart` | Zero reachable importers |
| `mobile/lib/views/scanner/widgets/staging_tray_list.dart` | `mobile/lib/views/scanner/continuous_scanner_view.dart` |
| `mobile/lib/views/splash/splash_screen.dart` | `mobile/lib/main.dart` |
| `mobile/lib/views/widgets/app_dropdown.dart` | `mobile/lib/views/home/main_navigation_screen.dart` |
| `mobile/lib/views/widgets/physical_keyboard_fallback.dart` | `mobile/lib/main.dart` |

## Configuration edits (line numbers refer to the tagged baseline)

| File and lines | Direct edit by executor |
| --- | --- |
| android/app/build.gradle.kts:8–16,29–31,41,44 | Preserve benchmark selection, applicationId, suffixes and intermediate debug signing. No release keystore path exists here; tool/android-app.mjs:204 uses the external profile key for final signing. |
| MainActivity.kt:52–70 | Remove only the complete MethodChannel block whose name ends in installation-key, through the closing handler brace. Keep all workbook, keyboard and other registrations. |
| tool/android-app.mjs:9,33,60,64,186,189,191,244,248 | Rename directory binding mobile to projectRoot everywhere; resolve new URL('../', import.meta.url). Resolve root pubspec.yaml, .env and build/. Correct setup message to root .env.example. Keep --dart-define-from-file=.env only after env cutover. |
| tool/android-app.mjs:87,108,126,197,224,253 | Replace npm examples with node tool/android-app.mjs ACTION [options], passing options without npm's extra -- separator. Keep sibling import paths. |
| .gitignore:1–9,11–22,40–51 | Retain .env, *.keystore, key.properties and generic build/gradle/tool ignores. Add *.jks, .flutter-plugins-dependencies, /android/local.properties, .kotlin/, /android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java. Remove obsolete mobile-prefixed entries after relocation. Keep node_modules/ ignored to prevent accidental staging. |
| .env.example:1–23 | Replace all server variables with only SUPABASE_URL= and SUPABASE_ANON_KEY= plus public-client comment. Do not merge server values. Remove duplicate mobile example once docs consume root sample. Never add .env to Flutter assets. |
| pubspec.yaml:35,42,47–49 | Delete google_fonts only. Keep flutter_lints, branding/launcher and audio assets. Stage 3 enables the lint package. |
| README.md:3,9–17,19–28 | Describe the root Flutter app and authenticated Supabase writer, direct Node tool invocation, public-only .env and native Excel; remove retired workspace map and live Drive target. Link to AGENTS.md for canonical layout instead of duplicating it. |
| AGENTS.md:3 onward | Make this the single authoritative structure guide: root app/android/assets/test/tool, data, features, app/core/shared ownership, two-feature shared rule, no server secrets in Flutter, plain-Node tool invocation, lint/test gates, migration and queue/identity invariants. Replace instruction to get the authoritative rules from README with a pointer to its documentation index. Keep existing working agreements and unresolved polytiling item. |
| CLAUDE.md:1, GEMINI.md:1, .github/copilot-instructions.md:1 | Exactly one line each: `@AGENTS.md`, `@AGENTS.md`, and `Follow [AGENTS.md](../AGENTS.md).` respectively. |
| docs/android-signing.md:16,27 | Use "$env:USERPROFILE\sunvine-release.jks" to inspect the signer key; use build\app\outputs\flutter-apk. |
| docs/command-reference.md:5–100,103–104,162 | Replace npm app wrappers with plain Node equivalents including all examples, describe root cwd, remove trailing mobile from Set-Location, use .env/.env.example and root pubspec/build. Remove lines/examples for retired Node backend, PoC and workspace QA. Preserve working device, signing, ELF and APK verification instructions. |
| docs/architecture.md:53–55,75 onward,182–186; docs/tech-stack.md:7–16; docs/scanner-hardware-tests.md:21,47–48 | Remove active instructions for deleted code, pilot and stale path links. Describe current Flutter, signed-in Supabase, device journal, master channel and preserved DB. Keep legacy migration/installed-client constraints. |
| docs/archive/google-drive-poc.md:34,71–72; LOGGING_PLAN.md:11,17,35–40 | Mark retired Drive experiment historical, replace dead local links/commands with baseline tag references, update existing Flutter paths and tool invocation. Distinguish proposed logging files from existing ones. |
| .github/workflows/scanner.yml:1–21 | Replace whole workflow with YAML below. One Flutter job, no npm, both branches on push and PR. |

```yaml
name: Scanner Flutter checks
on:
  push:
    branches: [main, staging]
  pull_request:
    branches: [main, staging]
permissions:
  contents: read
jobs:
  flutter:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with:
          distribution: temurin
          java-version: '17'
      - uses: subosito/flutter-action@v2
        with:
          channel: stable
          flutter-version: '3.50.1'
      - run: flutter pub get
      - run: flutter analyze
      - run: flutter test
      - run: flutter build apk --debug
```

## Execution protocol

Commands below are for the later executor in PowerShell. Apply specified text edits directly with the executor's file editor. No deployment, publishing, database commands, key rotation, history rewrite or remote tag push. Use a clean dedicated branch; preserve the two known untracked plan files. Stop if other changes overlap. Never stage the unrelated root plan. Record checkpoint SHA after each owner-reviewed stage before continuing. An already completed stage must resume from that checkpoint; never rerun relocation on a half-moved tree.

### Stage 1 — retirement, root promotion, dead code and configuration

**1A. Preflight, tag and baseline.** Have the owner provision a new empty, access-restricted backup directory on the same local volume as the checkout, outside any repository or sync folder. Obtain explicit agreement for relocation of the untracked original key there. Close Flutter, Gradle, Node and IDE jobs using the old directories. Do not echo either env, key bytes, headers or JWT payloads. For a fresh clone missing local files, obtain them from trusted owner custody; do not substitute server values.

```powershell
$ErrorActionPreference = 'Stop'
function Check { if ($LASTEXITCODE -ne 0) { throw "Command failed ($LASTEXITCODE)" } }
function Gate($dir) {
  Push-Location -LiteralPath $dir
  try { flutter pub get; Check; flutter analyze; Check; flutter test; Check } finally { Pop-Location }
}
function Untrack($p) {
  $tracked = @(git ls-files -- "$p"); Check
  if ($tracked -ccontains $p) { git rm --cached -- "$p"; Check }
}
$base = 'a8a4aeb8e280c6f329a380ce4ba43dce9735756b'
$root = (Resolve-Path (git rev-parse --show-toplevel)).Path
Set-Location -LiteralPath $root
git status --short --branch
if ((git rev-parse HEAD).Trim() -ne $base) { throw 'Baseline changed; refresh inventory' }
$vault = (Resolve-Path -LiteralPath (Read-Host 'Owner-approved private backup directory')).Path
if ($vault -eq $root -or $vault.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase) -or
    [IO.Path]::GetPathRoot($root) -ne [IO.Path]::GetPathRoot($vault) -or
    @(Get-ChildItem -LiteralPath $vault -Force).Count) { throw 'Use empty private same-volume directory outside checkout' }
$changed=@(git status --porcelain=v1 --untracked-files=all); Check
if (@($changed | Where-Object { $_ -notin @('?? docs/REFACTOR_PLAN.md','?? REFACTOR_PLAN.md') }).Count) { throw 'Review unexpected working-tree changes' }
git switch -c refactor/flutter-only; Check
$existing = @(git tag --list pre-flutter-only); Check
if (!$existing) { git tag pre-flutter-only $base; Check }
if ((git rev-parse 'pre-flutter-only^{commit}').Trim() -ne $base) { throw 'Tag collision; do not overwrite' }
$keyHash = (Get-FileHash -LiteralPath mobile/sunvine-release.jks).Hash
Gate mobile
```

The tag points to the exact original tree, including its already tracked key. Keep the tag local unless separately authorized. Risk: baseline differences or pre-existing test failures. Stop and report; no retirement until baseline and tag match.

**1B. Protect configuration first.** Accept exactly two assignments, both nonempty; require a Supabase project URL verified by the owner and either a publishable key or a legacy JWT with role anon. Abort on extra assignments, unknown key formats, comments appended to values, duplicates, a service_role JWT, or any mismatch. Never use the server env as a Flutter define file. The comparison below does not print any content.

```powershell
if (@(git ls-files -- .env mobile/.env mobile/assets/.env).Count) { throw 'Secret env unexpectedly tracked' }
$expectedUrl = (Read-Host 'Expected public Supabase project URL').TrimEnd('/')
$v = @{}
foreach ($line in [IO.File]::ReadAllLines((Join-Path $root 'mobile/.env'))) {
  if ($line -match '^\s*(#.*)?$') { continue }
  if ($line -cnotmatch '^\s*(SUPABASE_URL|SUPABASE_ANON_KEY)\s*=\s*([^\s#"'';]+)\s*$') { throw 'Unexpected scanner env format; review privately' }
  $k=$Matches[1]; if ($v.ContainsKey($k)) { throw 'Duplicate key' }; $v[$k]=$Matches[2]
}
if ($v.Count -ne 2 -or $expectedUrl -notmatch '^https://[^/?#@]+$' -or $v.SUPABASE_URL.TrimEnd('/') -cne $expectedUrl) { throw 'Public project URL mismatch' }
$publicKey=$v.SUPABASE_ANON_KEY
if ($publicKey -cnotmatch '^sb_publishable_[A-Za-z0-9_-]+$') {
  try {
    $jwt=$publicKey.Split('.'); if ($jwt.Count -ne 3) { throw 'format' }
    $payload=$jwt[1].Replace('-','+').Replace('_','/')
    $payload=$payload.PadRight($payload.Length + ((4-$payload.Length%4)%4),'=')
    $role=([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($payload)) | ConvertFrom-Json).role
    if ($role -cne 'anon') { throw 'role' }
  } catch { throw 'Expected a public Supabase client key' }
}
$serverBackup=Join-Path $vault 'server.env'
$serverHash=(Get-FileHash -LiteralPath .env).Hash
$clientHash=(Get-FileHash -LiteralPath mobile/.env).Hash
Copy-Item -LiteralPath .env -Destination $serverBackup
if ((Get-FileHash -LiteralPath $serverBackup).Hash -ne $serverHash) { throw 'Backup verification failed' }
Move-Item -LiteralPath .env -Destination (Join-Path $vault 'server-original.env')
Move-Item -LiteralPath mobile/.env -Destination (Join-Path $root '.env')
if ((Get-FileHash -LiteralPath .env).Hash -ne $clientHash) { throw 'Client env mismatch' }
```

Risk: interrupted swap. Abort builds, inspect existence and hashes only. Restore scanner env to its source and restore server-original.env to root **only after reverting to the old mobile layout**. Keep the external verified backup.

**1C. Remove retired paths and promote the flat package first.** Table B is machine-readable. Re-run proof for Table A. Directly remove only the four listed unused method/getter declarations, the google_fonts dependency, and the installation channel registration. Apply config and archive edits above. Never delete or recursively overwrite a folder with unknown local files. Inspect ignored/untracked names in apps/packages/tests before removal. git rm removes tracked contents only. Explicitly quarantine residuals using the helper below. It rejects unexpected direct targets or junctions.

```powershell
function Park($rel,$name) {
  $p=Get-Item -LiteralPath (Join-Path $root $rel) -Force
  if ($p.FullName -ne [IO.Path]::GetFullPath((Join-Path $root $rel)) -or
      !$p.FullName.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase) -or
      ($p.Attributes -band [IO.FileAttributes]::ReparsePoint) -or (Test-Path (Join-Path $vault $name))) { throw 'Unsafe backup path' }
  Move-Item -LiteralPath $p.FullName -Destination (Join-Path $vault $name)
}
$map=foreach ($line in Get-Content docs/REFACTOR_PLAN.md) {
  if ($line -match '^\| MOVE \| `([^`]+)` \| `([^`]+)` \|$') { [pscustomobject]@{old=$Matches[1]; final=$Matches[2]} }
}
if (@($map).Count -ne 87) { throw 'Incomplete map' }
foreach ($m in $map) {
  $dest=if ($m.old.StartsWith('mobile/')) {$m.old.Substring(7)} else {$m.final}
  if (!(Test-Path -LiteralPath $m.old -PathType Leaf) -or (Test-Path -LiteralPath $dest)) { throw "Move collision: $dest" }
}
git rm -r -- apps packages package.json package-lock.json tests/integration tests/poc; Check
foreach ($d in @('apps','packages','tests/integration','tests/poc')) {
  if (Test-Path -LiteralPath $d) { Park $d ($d.Replace('/','-')+'-residual') }
}
if (Test-Path local_data) { Park 'local_data' 'preserved-server-data' }
if (Test-Path node_modules) {
  $nm=Get-Item -LiteralPath node_modules -Force
  if ($nm.FullName -ne (Join-Path $root 'node_modules') -or ($nm.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unexpected node_modules target' }
  if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'Use PowerShell 7 for link-safe directory removal' }
  Remove-Item -LiteralPath $nm.FullName -Recurse -Force
}
git rm -- mobile/lib/services/apk_master_export.dart mobile/android/app/src/main/kotlin/com/sunvine/scanner/InstallationKey.kt mobile/lib/views/scanner/widgets/pallet_progress_bar.dart mobile/android/app/src/main/res/drawable-mdpi/sunvine_launch_mark.png mobile/assets/.env.example; Check
# Owner executes the key command through this guarded helper; index only.
Untrack 'mobile/sunvine-release.jks'
Untrack 'mobile/android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java'
Untrack 'mobile/.flutter-plugins-dependencies'
Untrack 'mobile/android/local.properties'
foreach ($m in $map) {
  $dest=if ($m.old.StartsWith('mobile/')) {$m.old.Substring(7)} else {$m.final}
  $null=[IO.Directory]::CreateDirectory((Split-Path (Join-Path $root $dest)))
  git mv -- $m.old $dest; Check
}
git rm -- mobile/.env.example; Check
git update-index --chmod=+x -- android/gradlew; Check
if (Test-Path android/local.properties) { throw 'Host-path collision' }
Copy-Item -LiteralPath mobile/android/local.properties -Destination android/local.properties
# Directly complete config edits, write docs/archive/scanner-and-excel-plans.md and fix links before removing its four sources.
git rm -- docs/master-excel-export-plan.md docs/exact-excel-export-plan.md docs/apk-only-master-excel-fix-plan.md plan.md; Check
if (@(git ls-files -- mobile).Count) { throw 'Tracked mobile files remain' }
if (!(Test-Path -LiteralPath mobile/sunvine-release.jks) -or @(git ls-files -- mobile/sunvine-release.jks).Count) { throw 'Check original key before relocation' }
Park 'mobile' 'original-mobile-residual'
if ((Get-FileHash -LiteralPath (Join-Path $vault 'original-mobile-residual/sunvine-release.jks')).Hash -ne $keyHash) { throw 'Key hash mismatch' }
if (Test-Path mobile) { throw 'Root promotion incomplete' }
Gate .
node --test tool/android-log-view.test.mjs; Check
flutter build apk --debug --dart-define-from-file=.env; Check
foreach ($p in @('android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java','.env')) { git check-ignore -- $p; Check }
git diff $base --exit-code -- database; Check
```

**Stage 1 STOP — physical Android smoke test and owner review.** Use a disposable operator/project on a test device. Use the matching old and new debug package IDs. Install old debug version before the stage if testing pending-data upgrade, then install the new APK with `adb -s DEVICE install -r build/app/outputs/flutter-apk/app-debug.apk`. Never uninstall the operational scanner. Check cold launch, sign-in, dashboard, HID/manual/camera, offline draft + replay with the same event ID, receipt ordering, both batch exports, master preview/save/share, keyboard channel, and exactly one accepted movement. Compare mixed-case/zero-prefixed serials, warehouse and returns. If no device, record **blocked** and stop here. Risk: source-path/credential/registration regressions. Keep previous distributed APK. Recover the tracked tree from the tag in a protected separate checkout, restore local files from the vault only to verified empty original destinations. Do not revert/delete the backup or overwrite a key with a Git copy. No Stage 2 until sign-off.


### Path audit immediately after Stage 1 and again at handoff

List **every** match, including historical references. Record each path, line, matched text and disposition in the stage handoff. Use tracked working-tree text, staged additions and relevant untracked documents. Do not read env files, key files or local data. The plan itself intentionally contains many old paths as evidence. A post-move result cannot be supplied in this planning turn.

```powershell
function AuditPaths {
  git grep --untracked -n -I -F -e 'mobile/' -e 'mobile\' -- '*.md' 'scripts/*.mjs' 'tool/*.mjs' '.github/workflows/*'
  if ($LASTEXITCODE -gt 1) { throw 'Documentation/script grep failed' }
  git grep -n -I -F 'mobile/' -- ':!*.md' ':!database/**'
  if ($LASTEXITCODE -gt 1) { throw 'Runtime grep failed' }
}
AuditPaths
```

Known baseline hits to reconcile: README.md:9,17; docs/android-signing.md:16,27; docs/command-reference.md:13,51,69,72,100,103,162; docs/scanner-hardware-tests.md:48; LOGGING_PLAN.md:11,35–40; plan.md:23; scripts/android-app.mjs:9,191,244. The move manifest and the other untracked REFACTOR_PLAN.md are additional baseline-path records. Fix live commands and links. For historical files use a baseline tag/path citation where appropriate. List remaining entries even when intentionally historical. Do not edit the unrelated root plan. For the retired gateway also grep code and documentation for ApkMasterExport, InstallationKey, installation-key, APK_EXPORT_, attestation and the retired document filename; remove operational mentions including the archived merge. Expected historical proof mentions inside this execution plan are exempt. Check every other match manually.

### Stage 2 — Dart relocation and shared UI

Start only from the accepted Stage 1 checkpoint. Re-read Table B into $map using Stage 1C if opening a new terminal; reinitialize Check, Gate, root and AuditPaths. Only lib paths in Table B change here. Compute all rewritten directives in memory before moving files. Preserve package name, test entry points and bootstrap lib/main.dart. Source the package prefix from the actual root pubspec. Leave external imports intact. Audit every rewritten URI.

```powershell
$nameLine=@(Select-String -LiteralPath pubspec.yaml -Pattern '^name:\s*([a-z][a-z0-9_]*)\s*$')
if ($nameLine.Count -ne 1) { throw 'Expected one package name' }
$pkg=$nameLine[0].Matches[0].Groups[1].Value
$prefix="package:$pkg/"
$destinations=@{}
foreach ($m in $map) {
  if ($m.old.StartsWith('mobile/')) { $destinations[$m.old.Substring(7)]=$m.final }
}
$utf8=[Text.UTF8Encoding]::new($false)
$rewrites=@{}
foreach ($f in @(git ls-files -- 'lib/*.dart' 'test/*.dart' 'tool/*.dart')) {
  $src=[IO.File]::ReadAllText((Join-Path $root $f))
  $next=[regex]::Replace($src,'(?m)^(\s*(?:import|export|part)\s+)([''"])([^''"]+)\2',{
    param($hit)
    $u=$hit.Groups[3].Value
    if ($u.StartsWith($prefix)) { $target='lib/'+$u.Substring($prefix.Length) }
    elseif ($u -match '^[a-z]+:') { return $hit.Value }
    else {
      # Normalize package-relative segments with the package URI as root; some old imports overshoot lib/.
      if ($f.StartsWith('lib/')) {
        $uri=[uri]::new([uri]('https://package.invalid/'+$f.Substring(4)),$u)
        $target='lib/'+$uri.AbsolutePath.TrimStart('/')
      } else {
        $uri=[uri]::new([uri]('https://repo.invalid/'+$f),$u)
        $target=$uri.AbsolutePath.TrimStart('/')
      }
    }
    if (!$destinations.ContainsKey($target)) { throw "Unmapped directive in $f to $target" }
    $to=$destinations[$target]
    if (!$to.StartsWith('lib/')) {
      if ($target -eq $to -and $f -eq $destinations[$f]) { return $hit.Value }
      throw "Review non-lib reference $f -> $to"
    }
    return $hit.Groups[1].Value + "'" + $prefix + $to.Substring(4) + "'"
  })
  if ($next -cne $src) { $rewrites[$destinations[$f]]=$next }
}
foreach ($from in $destinations.Keys) {
  $to=$destinations[$from]; if ($from -eq $to) { continue }
  if (Test-Path -LiteralPath $to) { throw "Destination exists: $to" }
}
foreach ($from in $destinations.Keys) {
  $to=$destinations[$from]; if ($from -eq $to) { continue }
  $null=[IO.Directory]::CreateDirectory((Split-Path (Join-Path $root $to)))
  git mv -- $from $to; Check
}
foreach ($f in $rewrites.Keys) { [IO.File]::WriteAllText((Join-Path $root $f),$rewrites[$f],$utf8) }
# Implement StockCard at the two evidenced feature call sites and update canonical AGENTS.md paths.
Gate .
git diff --check; Check
git diff --cached --check; Check
git diff $base --exit-code -- database; Check
```

**Stage 2 STOP.** Compare old and new symbol/constructor usage. Run responsive-layout, dropdown, keyboard and scanner tests through the full gate. Check dashboard/scanner card width, shadow and padding at narrow width and large text. Report any unverified device path. Risk: duplicate library identities, broken relative imports, shadow/focus regressions. Roll back the Stage 2 source/layout changes to the accepted Stage 1 checkpoint. Owner reviews before Stage 3.

### Stage 3 — named splits, then separate final lint phase

**3A. Split manifest.** New files live alongside the original owner, as shown in the target tree. Baseline function names below identify the source even after line shifts. A Dart part file cannot reopen a class. Move entire private widgets where possible. For instance methods on an owner that persists, extract a private collaborator or a private named extension on that owner, use forwarding methods for public contracts/overrides, and keep protected emit/setState calls in private owner callbacks. Never replace overridable SupabaseService methods with extension-only public APIs; tests subclass the service. Keep fields, queue locks, subscriptions, focus nodes, timers and disposal owned by exactly one instance.

| Source (baseline lines) | Destination | Exact members or inline subtrees |
| --- | --- | --- |
| continuous_scanner_cubit.dart (1,035) | barcode_verification.dart | Move _ScanFeedback, _VerificationTask and implementations of _isWebLink, processBarcode, _processBarcode, _processBatchSerials, _processSingleSerial, _playVerifiedFeedback, _pumpVerificationQueue, _processVerificationTask. Keep processBarcode facade and queue lifecycle/counters on cubit. |
| same | stock_submission.dart | Move implementations of _generateBatchCode, openInwardSummaryModal, closeInwardSummaryModal, confirmAndSaveInwardBatch, saveInwardBatch, _generateDispatchId, beginOutwardSave, closeOutwardSummaryModal, confirmAndExecuteOutwardDispatch, executeOutwardSave, _saveOutward and dismissMergeDialog. Keep callable public methods on cubit. |
| supabase_service.dart (489) | pending_submission_store.dart | _operatorFile, _draftFile, loadDraft, saveDraft, _submit, _persistAndSubmit, replayPendingSubmission, _pendingPath, _newEventId implementations. Keep facade and authenticated client ownership. Preserve legacy filenames and exact ack/error cleanup branches. |
| same | stock_queries.dart | Implementations of getExistingDispatchesForPartyToday, getDispatchItemsForSessions, getRecentDispatches, getLiveStockSummary, getParties. Leave addParty and stock writes on service. |
| camera_scan_page.dart (1,013) | camera_session.dart | _queue, _syncCamera, _flushSuppression, _triggerFlash, _onDetect. State still owns initState, dispose, didChangeAppLifecycleState and static serialization across page instances. |
| same | scan_guide.dart | Entire _ScanGuidePainterWidget and _GuideOverlayPainter classes, including build, paint and shouldRepaint. |
| same | camera_panels.dart | _buildTopBar, _buildBottomPanel, _buildLatestScannedCard, _buildEmptyGuidance, _buildAlertStrip, _buildCameraError. Keep _editSerial, _confirmDelete, _openManualEntry in owner. |
| continuous_scanner_view.dart (1,606) | scanner_input.dart | _refocusManualInput, _handleHardwareKey, _openCamera, _buildCameraLauncher. Retain one focus node and registration lifecycle. |
| same | scanner_stock_fields.dart | _showAddBrandDialog, _buildInwardConfig, _buildOutwardConfig, _buildDocumentFields. Keep controller identity and brand future. |
| same | scanner_mode_controls.dart | _ModeSwitchButton and _SubBatchPill in full, and _buildCountPill. |
| same | scanner_body.dart | Extract existing BlocConsumer builder closure (baseline 308 onward) into _buildScannerBody and _buildAlertBanner into same file. Keep buildWhen, listenWhen, listener at 202, super.build and wantKeepAlive on original state. |
| outward_dispatch_summary_sheet.dart (439) | dispatch_summary_fields.dart | Move _summaryRow and the existing customer/remarks TextField subtrees (134,270) and Checkbox rows (240,307) into private builders _buildCustomerField, _buildRemarksField, _buildMergeOption and _buildExportOption, binding each option by its actual checked field. Keep build, initState, dispose, onConfirm and validation ownership. |
| scanner_manual_page.dart (490) | scanner_setup_codes.dart | _SetupCode typedef and complete _setupCodes const; preserve every barcode literal. |
| same | setup_barcode_painter.dart | Entire _SetupBarcodePainter including constants, widthInModules, paint and shouldRepaint. Keep ScannerManualPage and _SetupCodePage in original. |
| app_dropdown.dart (529) | anchored_menu_dialog.dart | Entire _AnchoredMenuDialog and _AnchoredMenuDialogState, including search/filter/controller, dispose and build. AppDropdown's _openMenu stays on its state. |
| physical_keyboard_fallback.dart (441) | fallback_keyboard_panel.dart | _row, _characterKey, _deleteKey, _key plus the TextFieldTapRegion/Material/SafeArea key-panel subtree from build as _buildKeyboardPanel. Keep _focusChanged, _checkKeyboard, _edit, _submit, _startDeleting, _stopDeleting, lifecycle and focus scope on original state. |

Apply direct edits one source group at a time. For each group run the following in PowerShell. Review output; count tests. Roll back just that group to the prior reviewed snapshot on regression. Device risks include duplicate callbacks, stale closure capture and accidental second queues.

```powershell
Gate .
git diff --check; Check
git diff --cached --check; Check
```

**3B. Final phase only — enable lints.** Create root analysis_options.yaml containing exactly `include: package:flutter_lints/flutter.yaml` initially. Keep flutter_lints at the baseline constraint. Where tests import package:provider directly, either use an equivalent flutter_bloc export if verified, or add provider to dev_dependencies at the compatible currently resolved version. Fix each diagnostic in its owning file. Do not suppress whole source folders or mass-apply unrelated rewrites. Verify current counts and build after lint activation.

```powershell
Gate .
flutter build apk --debug --dart-define-from-file=.env; Check
if (!(Test-Path build/app/outputs/flutter-apk/app-debug.apk)) { throw 'Debug APK missing' }
node --test tool/android-log-view.test.mjs; Check
AuditPaths
git grep -n -F 'applicationId = "com.sunvine.scanner"' -- android/app/build.gradle.kts; Check
git diff $base --exit-code -- database; Check
foreach ($p in @('mobile','apps','packages','package.json','package-lock.json','node_modules','tests/integration','tests/poc')) {
  if (Test-Path -LiteralPath $p) { throw "Unexpected surviving path: $p" }
}
if ((Get-FileHash -LiteralPath (Join-Path $vault 'original-mobile-residual/sunvine-release.jks')).Hash -ne $keyHash) { throw 'Original key changed' }
if (@(git ls-files -- '*.jks' '*GeneratedPluginRegistrant.java' '.env').Count) { throw 'Unexpected tracked local file' }
git status --short --branch
```

**Stage 3 STOP.** Acceptance requires zero analyzer issues with lints enabled, passing Flutter and helper tests, successful debug APK, correct release ID and existing .dev/.benchmark suffixes, unchanged signing fingerprint, no database diff and no stale active paths. Repeat Stage 1 device smoke after splits, including lifecycle, hardware keyboard, offline replay and all Excel flows. If lint fixes introduce behavioral changes, revert those edits independently; preserve the Stage 2 checkpoint. Report branch, baseline, final SHA, checks/counts, known historical grep hits and unverified device paths. Have the owner approve before any merge.

### Owner Git commands at each stop

Only the owner commits/stages new files unless delegated. Stage 1C's guarded Untrack function is the manual keystore removal command: `Untrack 'mobile/sunvine-release.jks'` must run before relocating its parent. It always checks git ls-files before git rm --cached. Review all changes first. With the clean-branch precondition, stage tracked changes, add only intended new paths that exist, then inspect staged names before committing. At Stage 1 this includes the revised plan only if the owner wants it versioned; the manifest must remain locally available for Stage 2 regardless.

```powershell
git status --short
git add -u; Check
foreach ($p in @('lib','test','tool','docs/archive/scanner-and-excel-plans.md','analysis_options.yaml')) {
  if (Test-Path -LiteralPath $p) { git add -- $p; Check }
}
# Optional, only the requested docs plan:
git add -- docs/REFACTOR_PLAN.md; Check
git diff --cached --name-status
git diff --cached --check; Check
git diff --cached --exit-code -- database; Check
if (@(git ls-files -- '*.jks' '*GeneratedPluginRegistrant.java' '.env').Count) { throw 'Unexpected indexed local file' }
$stage=Read-Host 'Accepted stage number (1, 2 or 3)'
if ($stage -notin @('1','2','3')) { throw 'Invalid stage' }
git commit -m "Complete Flutter-only refactor stage $stage"; Check
git rev-parse HEAD
```

### Remaining owner input

Name the private destination and approve the original key's relocation, or resolve the conflicting physical-path requirements another way. Identify the test Android device and disposable Supabase project for the Stage 1 smoke gate. The debug spreadsheet benchmark is retained by recommendation; no other retirement decision is pending.

