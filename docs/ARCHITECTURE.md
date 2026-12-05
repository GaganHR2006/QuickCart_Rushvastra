# QuickCart (Project RushVastra) — Architecture & Technical Plan

## 1. System Overview

QuickCart is a backend-first, API-driven quick-commerce customer application built with **Flutter** (Android + iOS) on **Supabase** (PostgreSQL + `pgvector`, Auth, Storage, Realtime, Edge Functions), designed to share a single backend and database with a future Seller/Admin application.

```
┌──────────────────────────────┐        ┌──────────────────────────────────┐
│  QuickCart Customer App      │        │  Future Seller / Admin App       │
│  Flutter (Android + iOS)     │        │  (Connects to same Supabase DB)  │
└──────────────┬───────────────┘        └────────────────┬─────────────────┘
               │ Anon/Publishable Key + User JWT          │ Seller/Admin JWT
               ▼                                         ▼
┌──────────────────────────────────────────────────────────────────────────┐
│                         Supabase Backend                                 │
│  Auth (Phone OTP + Google) · PostgREST · Storage · Realtime · Edge Fns   │
└──────────────┬──────────────────────────────────┬────────────────────────┘
               │                                  │
               ▼                                  ▼
┌──────────────────────────────┐        ┌──────────────────────────────────┐
│  PostgreSQL + pgvector       │        │  AI Visual Search Service        │
│  19 core entities + RLS      │        │  (FastAPI / Hosted Vision Model) │
│  INR prices in integer paise │        │  Image embeddings + similarity   │
└──────────────────────────────┘        └──────────────────────────────────┘
```

## 2. Key Architectural Decisions

- **State Management (Flutter):** **Riverpod** (`flutter_riverpod` / `riverpod_annotation`) — compile-time safe, testable without `BuildContext`, clean separation of async providers (`AsyncValue` for loading/empty/error/data), and seamless integration with Supabase streams and repositories.
- **Navigation:** `go_router` with auth-state redirect guards.
- **Monetary Representation:** Integer `paise` (INR, `BIGINT` / `INTEGER` with `CHECK >= 0`) across all tables and order-item price snapshots.
- **Multi-Store & Future Seller Support:** Store- and variant-level `inventory`, `stores` ownership/membership table or role scoping via RLS + server-side checks (never trusting client metadata).
- **AI Visual Search:** Decoupled inference service (Python FastAPI or hosted vision embedding API) producing normalized vectors stored in `image_embeddings` (`pgvector`) with model/version metadata; Edge Function or backend orchestrates upload validation, embedding generation, and filtered `pgvector` nearest-neighbor search.
- **Payments:** Razorpay order creation, signature verification, and webhook handling strictly on trusted backend (Edge Functions), never trusting client-side success callbacks alone.

## 3. Proposed Repository Structure

```
QuickCart/
├── .env.example
├── .gitignore
├── DEVELOPMENT_PROGRESS.md
├── README.md
├── pubspec.yaml
├── docs/
│   └── ARCHITECTURE.md
├── supabase/
│   ├── config.toml
│   ├── migrations/              # Ordered SQL migrations (schema, indexes, RLS, functions)
│   ├── seed.sql                 # Development/test seed data
│   └── functions/               # Supabase Edge Functions (visual-search, payments, etc.)
├── services/
│   └── visual_search/           # Python FastAPI vision embedding service (Phase 4)
├── lib/
│   ├── main.dart
│   ├── app.dart
│   ├── core/
│   │   ├── config/              # Env config (dart-define / dotenv)
│   │   ├── constants/
│   │   ├── errors/              # Typed failures & exception mapping
│   │   ├── network/             # Supabase client provider
│   │   ├── routing/             # go_router setup & guards
│   │   ├── theme/               # Placeholder neutral theme until UI phase
│   │   └── utils/               # Currency (paise -> INR), validators
│   ├── features/
│   │   ├── authentication/
│   │   ├── onboarding/
│   │   ├── profile/
│   │   ├── addresses/
│   │   ├── home/
│   │   ├── categories/
│   │   ├── products/
│   │   ├── visual_search/
│   │   ├── cart/
│   │   ├── coupons/
│   │   ├── checkout/
│   │   ├── payments/
│   │   ├── orders/
│   │   ├── tracking/
│   │   └── notifications/
│   └── shared/
│       ├── models/
│       ├── widgets/
│       └── services/
└── test/
    ├── unit/
    ├── widget/
    └── integration/
```

Each feature folder follows a clean layered layout:
`data/` (datasources, DTOs, repository impl) · `domain/` (entities, repository interfaces) · `presentation/` (providers/controllers, screens, widgets).

## 4. Phased Roadmap

| Phase | Scope | Status |
| --- | --- | --- |
| 0 | Project setup, environment verification, architecture | In Progress (Inspection & Docs) |
| 1 | Supabase PostgreSQL schema (19 tables), `pgvector`, RLS, functions | Pending |
| 2 | Authentication (Phone OTP + Google) & customer profiles | Pending |
| 3 | Product catalogue, categories, variants & store inventory | Pending |
| 4 | AI-powered visual search (Storage + embedding service + `pgvector`) | Pending |
| 5 | Cart, coupons & server-validated pricing | Pending |
| 6 | Addresses & delivery serviceability | Pending |
| 7 | Orders & Razorpay payment integration | Pending |
| 8 | Order tracking (Realtime) & FCM notifications | Pending |
| 9 | Flutter UI & Stitch MCP design integration | Pending |
| 10 | Integration testing & release preparation | Pending |
