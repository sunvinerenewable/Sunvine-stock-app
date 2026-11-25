# Sunvine Scanner Bridge

Start with the documentation index in [README.md](README.md). Read every project Markdown document and applicable agent instruction in full before implementation. Identify the goal, current stack, relevant write path and any conflict with the task. Surface conflicts for owner resolution.

## Working agreement for all coding agents

- Keep replies short in Hindi, Hinglish or English. Use bullets for steps and tables for comparisons. Write code, identifiers, comments and project documentation in English.
- Reuse existing shared components, contracts and utilities for repeated behavior. Keep single-use logic local. Edit only the files needed for the requested outcome. Avoid duplicated snippets, dead code, unused helpers and unrelated cleanup.
- The term “polytiling” awaits an owner definition. Leave this item open until clarified.

## Canonical repository layout

- `lib/`: Root Flutter source tree. Owned features in `lib/features/<name>/`, models and data in `lib/data/`, cross-cutting helpers in `lib/core/`, top-level bootstrap in `lib/app/` and `lib/main.dart`.
  - `lib/app/`: `theme.dart`
  - `lib/core/`: `config/supabase_config.dart`, `feedback/sound_feedback_service.dart`, `logging/app_logger.dart`
  - `lib/data/`: `models/` (`brand_model.dart`, `dispatch_item_model.dart`, `dispatch_session_model.dart`, `inventory_item_model.dart`, `party_model.dart`), `services/` (`brand_service.dart`, `dashboard_cache_service.dart`, `excel_export_service.dart`, `pending_submission_store.dart`, `stock_queries.dart`, `supabase_service.dart`)
  - `lib/features/`:
    - `dashboard/`: `state/` (`dashboard_cubit.dart`, `dashboard_state.dart`), `stock_dashboard_view.dart`, `widgets/` (`brand_matrix_table.dart`, `dashboard_skeleton_loader.dart`, `kpi_card.dart`, `master_excel_download.dart`, `serial_inspector.dart`)
    - `home/`: `main_navigation_screen.dart`, `widgets/bottom_nav_dock.dart`
    - `party/`: `state/` (`party_cubit.dart`, `party_state.dart`)
    - `scanner/`:
      - Views & bodies: `continuous_scanner_view.dart`, `scanner_body.dart`, `scanner_input.dart`, `scanner_mode_controls.dart`, `scanner_stock_fields.dart`
      - Camera: `camera_scan_page.dart`, `camera_session.dart`, `scan_guide.dart`, `camera_panels.dart`
      - Manual & codes: `scanner_manual_page.dart`, `scanner_setup_codes.dart`, `setup_barcode_painter.dart`
      - State: `continuous_scanner_cubit.dart`, `continuous_scanner_state.dart`, `barcode_verification.dart`, `stock_submission.dart`
      - Modals & widgets: `modals/` (`dispatch_summary_fields.dart`, `inward_batch_summary_sheet.dart`, `outward_dispatch_summary_sheet.dart`, `outward_merge_dialog.dart`), `widgets/staging_tray_list.dart`
    - `splash/`: `splash_screen.dart`
  - `lib/shared/widgets/`: Shared widgets only when evidenced across two or more distinct features (`anchored_menu_dialog.dart`, `app_dropdown.dart`, `fallback_keyboard_panel.dart`, `physical_keyboard_fallback.dart`, `stock_card.dart`). Keep single-feature widgets local to their feature folder.
  - `lib/main.dart`: Root entry point and top-level bootstrap.
- Lints: `flutter_lints` rules are active via root `analysis_options.yaml`. Every diagnostic must be resolved with 0 analyzer issues permitted; no folder-wide or file-wide suppressions.
- Import files in `lib/` using `package:sunvine_scanner/...`. Relative imports are allowed between test files only.
- `tool/`: Plain-Node scripts (`android-app.mjs`, `android-log-view.mjs`). Invoked directly via `node tool/...` without npm dependencies or package.json.
- `android/`: Root Android native host project with Gradle wrapper. Keystores and private properties remain outside the checkout.
- Keep privileged database credentials and server secrets out of Flutter code, assets, defines, logs, and fixtures.

## Migration and inventory invariants

- Trace affected scans from intake through local draft, queue persistence, network RPC submission, and acknowledgement. All stock movements write directly to Supabase authenticated RPCs.
- Preserve queued scans, client event IDs, retry semantics, and compatibility with installed Android clients during cutover.
- Preserve serial case and leading zeros. Scope serial uniqueness to organization and brand. Confirm source warehouse and availability before dispatch. Treat offline outward scans as provisional. Keep returned stock quarantined until inspection.
- Validate authorization and tenant scope at the database RPC / RLS policy boundary.
- Add a new numbered SQL migration for schema changes. Keep existing numbered migrations intact. Use disposable data for validation.
- For a change of database, framework, authoritative write path or sync strategy, record the decision and cutover/rollback plan in docs/architecture.md.
- Keep changes within the requested scope. Report branch, base commit, checks run, failures and untested device or migration paths. Preserve unrelated edits.
