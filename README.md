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
   cp .env.example .env.public
   ```
   Populate `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` in `.env.public`.
   - **Never** put `service_role` keys, Razorpay secrets, or AI provider keys in `.env.public` or Flutter code.
   - `.env.public` is excluded by `.gitignore`. Pass it at build/run time using:
     ```bash
     flutter run --dart-define-from-file=.env.public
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
  flutter run --dart-define-from-file=.env.public
  ```
- **Local Supabase Stack (Android Emulator):**
  - Set `SUPABASE_URL=http://10.0.2.2:54321` in your local env file (the Android emulator maps `10.0.2.2` to host `127.0.0.1`).
  - Pass `--dart-define-from-file=.env.local` (never commit `.env.public` or `.env.local`).
- **Static Analysis & Automated Tests:**
  ```bash
  flutter analyze
  flutter test
  npx supabase test db
  ```

### Android emulator after sleep

If QuickCart reports a secure connection or account loading error after a
long pause, compare `adb -s emulator-5554 shell date -u` with the host's UTC
clock. On the API 35 emulator, the following refreshes Android's existing
network time source without changing certificate checks.

```bash
adb -s emulator-5554 shell cmd network_time_update_service force_refresh
```

Use the device ID from `adb devices` if yours differs. Check the time again
and use **Retry** on the account screen before attempting a new sign-in.

### Hosted development phone tests

For a no-SMS login, first check the exact test number and expiration in
Supabase Auth → Sign In / Providers → Phone. Use the normal login form.
Once the override expires, requesting a code can send a paid SMS again.
Keep test phone numbers and codes out of the app and version control.

## Phase 6 · Razorpay test checkout

Flutter uses only the public Supabase URL and publishable key in
`.env.public`. Never pass a general-purpose `.env` to Flutter. The operator
sets `RAZORPAY_KEY_ID` and `RAZORPAY_KEY_SECRET` for the hosted dev project
using Supabase Edge Function Secrets. Select Test Mode and automatic capture
in Razorpay. Live key IDs are rejected. The app receives the test key ID only
when the server has prepared a payable order.

1. Sign in with a dev buyer and select an in-stock item for a serviceable address.
2. Place the order and check its total. Select **Pay now**. Confirm that Razorpay
   shows Test Mode. Use a [Razorpay test card](https://razorpay.com/docs/payments/payments/test-card-details/)
   and the simulated bank success or failure controls. Never enter real payment details.
3. Close checkout or choose failure. Reopen **Orders** after restarting the app.
   Retry should use the existing provider order. **Cancel order** requires confirmation.
4. A successful capture must show **Payment confirmed**. Compare the receipt
   and INR total in Razorpay Test Mode. Expect one captured payment and one
   pending-to-confirmed transition. A late capture is flagged for refund review.

Run `flutter analyze`, `flutter test`, `deno test --no-lock supabase/functions/tests`
and `deno lint supabase/functions`. The Deno tests use synthetic data and mocked
HTTP. Run `npx supabase test db` only against the local seeded database.
The hosted schedule in `supabase/dev-scripts/hosted_phase6_expiry.sql` sweeps
every minute. The server enforces the 15-minute deadline even between sweeps.
