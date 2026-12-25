# QuickCart — Development Progress

## Phase 0: Project Setup & Architecture
**Status:** Complete & Verified — Awaiting Explicit User Approval for Phase 1

### Environment Inspection & Final Verification (2026-12-05)
- **Workspace:** `C:\Users\gagan\Desktop\QuickCart` (Git initialized on `master`, no commits yet)
- **Git:** `2.55.0.windows.5`
- **Flutter:** `3.47.9` (stable) / **Dart:** `3.13.7`
- **Flutter Doctor:** No issues found (Android SDK `36.0.0`, Java 21, all Android SDK licenses accepted, Chrome and Edge available, Windows, VS Build Tools, network resources available)
- **Supabase CLI:** `3.5.0` (via `npx supabase`)
- **Node / npm / npx:** Node `v24.18.0`, npx `11.16.0`
- **Python:** `3.14.7`
- **MCP Integrations:** `dart-mcp-server` (connected) and `StitchMCP` (connected)
- **QuickCart Verification (User-Verified):**
  - `flutter pub get`: PASSED
  - `flutter analyze`: PASSED — No issues found
  - `flutter test`: PASSED — All tests passed
  - `npx supabase --version`: `3.5.0`

### Completed in Phase 0
- Scaffolded Flutter project (`com.rushvastra.quickcart`, Android + iOS)
- Initialized local Supabase configuration (`supabase/config.toml`)
- Created feature-based layered directory structure (`lib/core/`, `lib/features/`, `lib/shared/`, `test/{unit,widget,integration}/`, `supabase/{migrations,functions}/`, `services/visual_search/`)
- Added foundational Flutter dependencies (`supabase_flutter`, `flutter_riverpod`, `go_router`)
- Created/updated `README.md`, `.gitignore`, `docs/ARCHITECTURE.md`, `DEVELOPMENT_PROGRESS.md`, `.env.example`

### Non-Blocking Maintenance Notes
- Flutter SDK Git metadata reports a missing commit object and an incorrect framework date (`1970-01-01`), though `flutter doctor` reports no issues. Non-blocking SDK maintenance item.

### Pending User Actions / External Prerequisites
- Create local `.env` from `.env.example` when ready for Phase 2+.
- Explicitly approve starting **Phase 2 (Authentication and Customer Profiles)**.

---

## Phase 1: Supabase Database & Security
**Status:** Complete & Locally Verified — Awaiting Explicit User Approval for Phase 2

### Generated in Phase 1
- `supabase/migrations/20261205000001_extensions.sql` (`postgis`, `vector`, `pg_trgm` in `extensions`)
- `supabase/migrations/20261205000002_tables.sql` (Exact 17 application tables; INR integer paise; 512-dim embeddings; `customer_requests` path prefix check)
- `supabase/migrations/20261205000003_indexes.sql` (B-tree, FK indexes, GiST spatial, GIN FTS & trigram, HNSW cosine vector)
- `supabase/migrations/20261205000004_functions_triggers.sql` (`set_updated_at`, `handle_new_user`, `prevent_profile_role_escalation`, `get_serviceable_stores`, `validate_coupon`, `match_product_embeddings`, `enforce_order_status_transition`, `log_order_status_history`)
- `supabase/migrations/20261205000005_rls_policies.sql` (RLS on all 17 tables + store-owner `inventory` `SELECT` + private `visual-search-queries` storage bucket)
- `supabase/migrations/20261205234500_corrective_least_privilege_rls.sql` (Least-privilege table & column grants, `postgres` default ACL hardening, `customer_requests` UPDATE/DELETE removal, `match_product_embeddings` `SECURITY DEFINER` conversion)
- `supabase/seed.sql` (1 dev seller, 5 Bengaluru stores, 5 categories, 40 products, 148 variants, 40 images, varied store inventory, 3 `test-fixture` 512-dim embeddings, 3 coupons)
- `supabase/tests/database/rls_prototype_slice.test.sql` (76 pgTAP assertions covering Customer A, Customer B, Seller, `anon`, column grants, default ACLs, triggers, and vector search)
- `docs/DATABASE_SCHEMA.md`, `docs/RLS_SECURITY_REVIEW.md`, & `README.md`

### Verification Status
- **Local Supabase (`127.0.0.1:54322`):** `npx supabase start`, `npx supabase db reset`, and `npx supabase test db` **PASSED** (`Files=1, Tests=76, Result: PASS`).
- **Remote Supabase:** Not touched (awaiting explicit deployment approval).

---

## Phase 2: Authentication & Profile Foundation
**Status:** Complete & Verified Locally — Awaiting Explicit User Approval for Phase 3

### Implemented in Phase 2
- **Core:** `AppConfig` (`--dart-define-from-file`), `AppException` & `ErrorMapper`, neutral `AppTheme` & `AppSpacing`, `Validators` (`+91` phone normalization, OTP, name, PIN code), `appRouterProvider` & `resolveAuthRedirect` (`go_router` auth/onboarding guards).
- **Authentication:** `SupabaseAuthRepository` & `GoogleSignInService` (`google_sign_in` 7.2.0 `initialize`/`authenticate` + `signInWithIdToken`), `AuthController`, `SplashScreen`, `LoginScreen`, `OtpVerificationScreen` (with 30s resend cooldown).
- **Profile & Onboarding:** `Profile`, `SupabaseProfileRepository` (updates only `full_name` and `avatar_url`), `ProfileNameScreen`.
- **Addresses:** `Address`, `AddressDraft`, `SupabaseAddressRepository` (enforces single default address), `LocationService` (`geolocator` optional GPS), `AddressFormScreen`, `AddressesScreen`, `HomeScreen`.
- **Tests:** 20 unit & widget tests (`validators_test.dart`, `auth_repository_test.dart`, `auth_routing_test.dart`, `login_otp_widget_test.dart`).

### Verification Results (2026-12-06)
- `flutter analyze`: **PASSED** — `No issues found! (ran in 20.4s)`
- `flutter test`: **PASSED** — `All tests passed!` (`20` tests)
- **Deferred Launch Security Items:** Rate limiting for `validate_coupon`, rate limiting/resource controls for `match_product_embeddings`, and abuse monitoring for authenticated RPCs (documented in `docs/RLS_SECURITY_REVIEW.md`).

### Phase 2 Focused Correction Pass (2026-12-06)
- **Router & Error Handling:** Added `/onboarding/error` (`OnboardingErrorScreen`) with Retry/Log Out so profile/address fetch errors never misroute existing users into onboarding; added `SignOutReason.sessionExpired` and `AuthFailure` local session cleanup with user-readable `/login` notice.
- **Logout Reliability:** `SupabaseAuthRepository.signOut()` independently handles Google SDK sign-out and Supabase local sign-out errors. Local session cleanup is attempted even if Google sign-out fails, and the repository verifies that the local Supabase session is cleared.
- **Address Defaults:** `defaultAddressProvider` strictly returns only `isDefault == true` (never falls back to `addresses.first`); `deleteAddress` no longer silently relabels another address as default; `AddressesScreen` and `HomeScreen` display explicit no-default ("Choose a default address"), loading, empty, and error/retry states; `addressesProvider` refreshes on both success and failure.
- **Deferred Production Item:** Transactional `set_default_address` database RPC with explicit `REVOKE`/`GRANT` (documented in `docs/DATABASE_SCHEMA.md`).

---

## Phase 3: Product Catalogue, Categories, Search & Availability
**Status:** Complete & Deployed to Hosted Dev (`vzbtmnqmbbewcvtyctrp`)

### Implemented in Phase 3
- **Migrations:**
  - `supabase/migrations/20261220000001_phase3_search_and_storage.sql` (`search_catalog_products` RPC + `product-images` public-read Storage bucket)
  - `supabase/migrations/20261220000002_drop_product_images_list_policy.sql` (removes bucket listing `SELECT` policy on `storage.objects`)
  - `supabase/migrations/20261220000003_improve_search_catalog_products.sql` (partial `ILIKE`, `simple` word-prefix `tsquery`, and `word_similarity >= 0.3` typo tolerance)
- **Seed & Tooling:** `supabase/seed.sql` (Gifts & Festival categories, 10 new products + variants, popular flags, Storage paths, store `...0001` placed within 1 km of MG Road Metro public demo pin `12.9756, 77.6066`), `supabase/dev-scripts/hosted_phase3_refresh.sql`, `docs/PRODUCT_IMAGES.md`, `scripts/convert_product_images.py`.
- **Flutter:** Centralized Phase 3 theme (`#7A1F3D`, `#C9A24B`, `#FFF9F2`, `12 px` radius), `CatalogRepository` & `SupabaseCatalogRepository`, Riverpod catalogue/availability/search providers, `HomeScreen` (with 4-state delivery banner & Add location prompt for null coordinates), `CategoriesScreen` (variant-level price/size/colour/availability filters + sort), `SearchScreen` (300 ms debounce, 2-char minimum), `ProductDetailScreen` (gallery, variant selectors, `In stock`/`Out of stock` + fulfilling store, never showing raw stock counts).
- **Tests:** 120 pgTAP assertions (`npx supabase test db`), `flutter analyze` (0 issues), 54 Flutter unit/widget tests (`flutter test`).

### Deferred Production Items (Phase 3)
- **Search scaling (`word_similarity`):** Calling `extensions.word_similarity(v_query, p.name) >= 0.3` directly as a function cannot use the GIN trigram index and performs a sequential scan. Fine for the ~50-product prototype; revisit with a custom operator/threshold or indexed prefix/FTS strategy if the catalogue grows to thousands of items.
- **Inventory stock quantity visibility:** `inventory.stock_quantity` is hidden in the Flutter UI (`In stock` / `Out of stock` only), but remains readable via the publishable key through `inventory_select_available`. Restrict via a security-barrier view or availability RPC before production launch.

---

## Phase 5 — Cart, coupons and pricing

Completed and verified on 2026-12-24. The local and hosted dev databases both
have migration `20261221000001`.

- The cart uses `get_cart_summary` for prices, delivery fees and coupon results.
  A missing pricing response shows a retry action. Failed item edits reload
  the server totals. Clearing the entire cart requires confirmation.
- Rejected coupons block checkout until changed or cleared. Coupon state is
  scoped to the signed-in customer and cleared on store replacement.
- Checkout reuses the same idempotency key on an unchanged retry. The database
  rechecks prices, stock, delivery radius, address ownership and coupon rules.
  The order summary allows cancellation of pending orders.
- Verification covered 86 Flutter tests, static analysis, 158 local database
  assertions and a hosted dev test login with a read-only cart summary.
  Order creation, cancellation and reservation expiry were tested locally.
  Payment integration follows in Phase 6.
- The updated Android build restored the existing session and displayed the
  empty hosted cart. Populated checkout cases ran in widget and database tests.

## Phase 6 — Razorpay test-mode payments

Hosted dev has the payment migration, the two JWT-protected Edge Functions
and the one-minute expiry schedule. Payment attempts expire after 15 minutes.
The Flutter Orders tab restores unpaid orders. Checkout success requires
a server-verified capture and a confirmed order. The app can recover a lost
callback on retry while the order is still pending.

A capture reported after cancellation is marked `refund_pending` for manual
review. Without a webhook, a capture whose callback never arrives and which
is never retried needs manual reconciliation. No automated refund or delivery
tracking is included.

Verification passed 96 Flutter tests, 196 local database assertions and
10 isolated Edge Function tests, plus Flutter analysis and Deno checks.
Both hosted endpoints rejected unauthenticated requests. The emulator
placed a ₹639 demo order, reached the hosted function, restored the pending
order after a forced restart and retried. The server reported missing test
configuration. Explicit cancellation produced one cancellation event, zero
payments and zero remaining reservations.

After hosted test configuration, the Android emulator completed Razorpay
Checkout with a test Visa and the simulated bank success response. Order
`QC-20261225-F26518` showed **Payment confirmed** for ₹639. Hosted dev
recorded one captured INR payment for 63,900 paise, a provider payment ID
and one transition from pending to confirmed. The amount matched the order
total. No live funds moved.

## Phase 7 — Customer order tracking through gate 7.4

- My Orders reads the current buyer’s active and past orders through RLS. The
  tracking screen checks every five seconds while visible and nonterminal.
  It pauses in the background and checks immediately when the app resumes.
- The last successful timeline or list stays visible during a temporary read
  failure. Retry refreshes that view. Missing or unauthorized orders clear
  private data. An unfinished payment reopens checkout for the same order
  and requires explicit customer action.
- The emulator displayed a paid test order progressing from confirmed to
  store accepted on the next polling check. This used a single guarded
  development data update. No stock was consumed.
- The approved gate 7.1 migration locks inventory by ID before delivery or
  release. Local pgTAP checks both locks before the first write on two-SKU
  orders. Gate 7.4 is approved.
- On 25 December, the hosted dev dry run listed only migration
  `20261225000002`. After deployment, the emulator showed all five
  remaining steps through Delivered. See the [verification guide](docs/PHASE7_HOSTED_VERIFICATION.md).
- Delivery of one Desk Photo Frame reduced stock from 20 to 19 and
  reservations from 1 to 0. Replay left both unchanged, with one delivery
  event. A separate demo stock adjustment restored the unit to 20.
- On the Android emulator, the release APK showed Payment confirmed after
  a ₹439 Razorpay test checkout. Store cancellation of the Rangoli Stencil
  Kit released the reservation (1 to 0), kept stock at 15 and changed the
  payment from `captured` to `refund_pending`. Replay changed nothing.
  A physical Android phone test is still pending.

## Deferred

- Realtime Broadcast (gate 7.5) moves to the end of the demo schedule.
  Five-second polling stays in place.
- FCM push notifications, restocking on returns and automatic Razorpay refunds.
- Rate limiting for `validate_coupon` and search.
- Before launch, remove the dev seller and the test phone number and OTP
  override from Supabase Auth.

## Address and delivery follow-up

In progress. Checkout checks the default address against the specific store
fulfilling the cart using `get_serviceable_stores`. It waits for fresh coverage
after an address change, offers a retry for failed lookups, links to address
editing for missing coordinates and blocks out-of-area checkout.

Deferred work includes making default-address changes transactional and showing coverage while
choosing among saved addresses.
