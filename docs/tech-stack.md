# Scanner Bridge implementation baseline

Current architecture is a root Flutter application communicating directly with Supabase PostgreSQL and utilizing native Android channels for high-performance master workbook generation. Historical components (Express API, React PWA, npm workspaces, Google Drive sync) are archived at git tag `pre-flutter-only`.

| Area | Implementation | Entry points |
| --- | --- | --- |
| Mobile & Scanner | Flutter, BLoC (`ContinuousScannerCubit`), Camera and hardware Bluetooth HID gun input, audio/haptic feedback | `lib/main.dart`, `lib/features/scanner/`, `lib/core/` |
| Android Host | Native Kotlin/Java Android project, SDK 36 (target 35, min 24) | `android/app/src/main/kotlin/`, `android/app/src/main/java/` |
| Offline persistence | Local device journal and pending scan drafts stored in application storage | `lib/data/services/draft_storage_service.dart`, `lib/data/services/pending_submission_service.dart` |
| Network & Storage | Authenticated Supabase RPC endpoints (`commit_inward_batch`, `commit_scoped_outward_dispatch`), Row-Level Security (RLS) | `lib/data/services/supabase_service.dart`, `database/` |
| Master Spreadsheets | Native Android Java engine (`MasterWorkbook.java`) via Flutter MethodChannel `com.sunvine.scanner/master_workbook` | `android/app/src/main/java/com/sunvine/scanner/MasterWorkbook.java`, `lib/data/services/master_excel_service.dart` |
| Toolchain | Standalone Node.js utility scripts without external npm dependencies | `tool/android-app.mjs`, `tool/android-log-view.mjs` |

## Toolchain & Verification

Use Flutter SDK 3.x and Dart 3.x for application development. Run repository checks:

```powershell
flutter analyze
flutter test
node tool/android-app.mjs dev
```

## Historical baseline (Retired)

The following components from earlier prototypes were retired during the Flutter-only refactor:

| Historical Area | Prior Implementation | Status |
| --- | --- | --- |
| Web PWA | React 19, TypeScript, Vite, Tailwind, Dexie | Retired; archived at tag `pre-flutter-only` |
| Central API | Node.js, Express, JWT, PostgreSQL via pg/PGlite (`apps/api`) | Retired; archived at tag `pre-flutter-only` |
| Data contracts | TypeScript / Zod in `packages/shared` | Retired; contracts consolidated into Dart models & database RPC schemas |
| Drive Sync | ExcelJS and Google Drive API v3 sync worker (`tests/poc`) | Retired; replaced by on-device native `MasterWorkbook.java` |
| Workspaces | npm workspaces with shared lockfile | Retired; plain Node tools in `tool/` require no package.json |
