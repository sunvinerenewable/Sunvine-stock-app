# Sunvine Scanner Bridge

Warehouse operators use handheld scanners to record inward stock, dispatch panels and track returns by serial number. The migration must preserve scans captured offline and keep dispatch decisions consistent across devices. A synchronized Google Drive workbook for office staff is a target deliverable. Its reconciliation workflow currently exists as a proof of concept.

## Project map

| Location | Responsibility |
| --- | --- |
| `mobile/` | Flutter Android scanner, inventory dashboard, Supabase client and dispatch exports |
| `apps/api/src` | Express routes in `server.ts`, authentication in `auth.ts`, database initialization in `db.ts` |
| `packages/shared/src` | Shared TypeScript contracts and Zod schemas |
| `tests/poc` | Simulation and integration proofs of concept |
| `.githooks`, `scripts`, `.github/workflows` | Local Git checks, policy scripts and CI |

Earlier installed Capacitor clients may have IndexedDB scan records. See the [Flutter release gates](docs/architecture.md#flutter-production-release-gates) before replacing them.

For local Flutter development, create `mobile/.env` from `mobile/.env.example` with the project URL and public Supabase client key. Run `flutter run --dart-define-from-file=.env` from `mobile/`. Build definitions are embedded in the client. Keep privileged credentials on the server.

## Start here

This README is the project entry point and source of truth for the documentation map. Before the first task, read these documents in full, along with the applicable agent entry file and any task brief.

- [Agent rules](AGENTS.md) govern approvals, communication, change scope and inventory invariants.
- [Repository controls](docs/guardrails.md) define critical operations, enforcement owners and verification status.
- [Technology stack](docs/tech-stack.md) identifies implemented dependencies and proposed upgrades.
- [Architecture](docs/architecture.md) describes inventory flows, the target module layout and migration gates.
- [Drive proof of concept](docs/google-drive-poc.md) and [scanner hardware tests](docs/scanner-hardware-tests.md) describe integration assumptions and device validation.

The project owner manages development branches and submits changes for review into `main`. Confirm the target environment before running the API: database startup can execute migrations and seeds.
