# Sunvine Scanner Bridge

Start with the documentation index in [README.md](README.md). Read every project Markdown document and applicable agent instruction in full before implementation. Identify the goal, current stack, relevant write path and any conflict with the task. Surface conflicts for owner resolution.

## Working agreement for all coding agents

- Keep replies short in Hindi, Hinglish or English. Use bullets for steps and tables for comparisons. Write code, identifiers, comments and project documentation in English.
- Reuse existing shared components, contracts and utilities for repeated behavior. Keep single-use logic local. Edit only the files needed for the requested outcome. Avoid duplicated snippets, dead code, unused helpers and unrelated cleanup.
- The term “polytiling” awaits an owner definition. Leave this item open until clarified.

## Canonical repository layout

- `lib/`: Root Flutter source tree. Owned features in `lib/features/<name>/`, models and data in `lib/data/`, cross-cutting helpers in `lib/core/`, top-level bootstrap in `lib/app/` and `lib/main.dart`.
- Import files in `lib/` using `package:sunvine_scanner/...`. Relative imports are allowed between test files only.
- `lib/shared/widgets/`: Shared widgets only when evidenced across two or more distinct features. Keep single-feature widgets local to their feature folder.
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
