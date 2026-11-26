# Sunvine Scanner Bridge

Warehouse operators use handheld scanners to record inward stock, dispatch panels and track returns by serial number. The Flutter Android scanner talks directly to authenticated Supabase RPC endpoints, maintaining offline queue drafts and durable serial journals. Master Excel workbooks are generated on-device matching the verified physical layout.

## Project map

| Location | Responsibility |
| --- | --- |
| `lib/` | Flutter Android scanner application, BLoC state, Supabase client, and models |
| `android/` | Native Android wrapper, APK build config, and native Excel template writer |
| `assets/` | Branding and audio feedback assets |
| `tool/` | Standalone Node dev and log viewer utilities |
| `database/` | Numbered PostgreSQL / Supabase migrations |
| `test/` | Unit and widget test suite |

For local development, create `.env` from `.env.example` with your public Supabase URL and anon client key:

```bash
cp .env.example .env
flutter run --dart-define-from-file=.env
```

Or use the standalone Node tool:

```bash
node tool/android-app.mjs dev
```

## Documentation index

See [AGENTS.md](AGENTS.md) for canonical architectural rules, directory ownership, and invariants.

- [Technology stack](docs/tech-stack.md)
- [Architecture](docs/architecture.md)
- [Command reference](docs/command-reference.md)
- [Android signing](docs/android-signing.md)
- [Scanner hardware tests](docs/scanner-hardware-tests.md)
- [Scanner & Excel plans archive](docs/archive/scanner-and-excel-plans.md)
- [Historical Google Drive PoC](docs/archive/google-drive-poc.md)
- [iPad device testing](docs/ios-testing.md)
