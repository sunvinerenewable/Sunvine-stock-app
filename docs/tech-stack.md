# Scanner Bridge implementation baseline

Based on commit `58d8f11`. Workspace manifests specify dependency ranges and package-lock.json records resolved versions.

| Area | Implementation | Entry points |
| --- | --- | --- |
| Web and handheld | React 19, TypeScript, Vite, Tailwind, html5-qrcode, PWA service worker | apps/web/src, apps/web/public/sw.js |
| Android | Capacitor 8, native Gradle project | apps/web/capacitor.config.ts, apps/web/android |
| Offline persistence | Dexie over IndexedDB | apps/web/src/db.ts |
| Network | Browser Supabase client for inventory operations and an Express REST client under /api/v1 | apps/web/src/supabaseClient.ts, apps/web/src/api.ts |
| API and storage | Node.js, Express, JWT, PostgreSQL via pg, PGlite adapter | apps/api/src |
| Data contracts | TypeScript and Zod, with browser-side definitions also present | packages/shared/src, apps/web/src/shared.ts |
| Spreadsheets | ExcelJS and xlsx, with Drive reconciliation explored in a proof of concept | apps/web/src/excelUtils.ts, tests/poc |
| Toolchain | npm workspaces, shared lockfile, TypeScript builds and Vite bundling | package.json and workspace package manifests |

Use Node 24 for repository checks. Build shared before consumers. The root lint and test commands delegate only to workspaces defining those scripts. Run `npm run poc:scanner` for the scanner buffer check used in CI.

## Proposed toolchain

| Area | Target and acceptance condition |
| --- | --- |
| TypeScript | The API manifest declares `^5.7.3` with strict mode enabled. Verify TypeScript 7 compatibility with workspaces, Node, Vite and lint tooling before pinning or upgrading. |
| Linting | Use Oxlint for fast checks and ESLint for selected type-aware and module-boundary rules. Verify coverage with the pilot feature. |
| API documentation | Publish OpenAPI through Swagger. Document authentication, inputs, success responses and errors for every route. Verify route coverage and contract drift in CI. |
| Operations | Evaluate Helmet, structured logging and telemetry at bootstrap. PM2 clustering and Nginx compression require the readiness checks in the [architecture specification](architecture.md). |
