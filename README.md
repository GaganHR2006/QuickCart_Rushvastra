# QuickCart (Project RushVastra)

On-demand quick-commerce customer mobile application (Android & iOS) built with **Flutter**, **Riverpod**, **go_router**, and **Supabase** (`PostgreSQL + pgvector`, Auth, Storage, Realtime, Edge Functions).

## Architecture

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for the full system architecture, shared customer/seller backend design, folder structure, and phased roadmap.

## Prerequisites

- **Flutter SDK** `>= 3.47.x` (Dart `>= 3.13.x`)
- **Git**
- **Node.js / npx** (for `npx supabase` CLI)
- **Android Studio / Android SDK** (accept licenses with `flutter doctor --android-licenses`)
- **Xcode on macOS** (required for iOS builds/simulators)

## Local Setup

1. **Install Flutter dependencies:**
   ```bash
   flutter pub get
   ```

2. **Configure environment variables (public client keys only):**
   ```bash
   cp .env.example .env
   ```
   Populate `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` in `.env`.
   - **Never** put `service_role` keys, Razorpay secrets, or AI provider keys in `.env` or Flutter code.
   - `.env` is excluded by `.gitignore`. Pass it at build/run time using:
     ```bash
     flutter run --dart-define-from-file=.env
     ```

3. **Verify code & tests:**
   ```bash
   flutter analyze
   flutter test
   npx supabase --version
   ```

## Development Status

Tracked in [DEVELOPMENT_PROGRESS.md](DEVELOPMENT_PROGRESS.md).

## Database Migration Rule (Least Privilege)

Default privileges for `anon`, `authenticated`, and `PUBLIC` have been removed for future objects created by `postgres` in `public`. **Every new table, sequence, or function migration must include explicit `GRANT` statements and RLS policies** (where applicable).

## Phase 2 Run Commands

- **Hosted Dev Runtime:**
  ```bash
  flutter run --dart-define-from-file=.env
  ```
- **Local Supabase Stack (Android Emulator):**
  - Set `SUPABASE_URL=http://10.0.2.2:54321` in your local env file (the Android emulator maps `10.0.2.2` to host `127.0.0.1`).
  - Pass `--dart-define-from-file=.env.local` (never commit `.env` or `.env.local`).
- **Static Analysis & Automated Tests:**
  ```bash
  flutter analyze
  flutter test
  npx supabase test db
  ```
