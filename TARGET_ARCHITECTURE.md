# Target architecture and technology decision

**Decision status:** proposed architecture for phased review; no production system changes authorized by this document. Current evidence is summarized in `CURRENT_STATE_AUDIT.md`.

## Principles

1. Preserve `src/engine.c` and its C11 tests as a reference oracle. Do not replace it with a new implementation.
2. Make the database transaction the authority for on-hand stock, allocation, and movement events. A browser-calculated allocation is advisory only.
3. Keep expiry eligibility deterministic and rules-based. `expired`, `quarantined`, recalled, or otherwise blocked stock can never pass to consumption/surplus/donation recommendations.
4. Start with one authoritative data service. Do not keep three independent inventory stores that appear synchronized.
5. Ship additive, replayable migrations with RLS and transaction tests before enabling multi-organization data.
6. Forecasts are inputs to procurement decisions, never permission to consume unsafe stock.

## Proposed logical components

```text
Responsive FreshTrack web client
  ├─ Supabase Auth (JWT; current user identity)
  ├─ PostgREST read API under RLS
  └─ versioned stock RPCs (transactional writes; lock and validate in DB)
          │
          v
Supabase Postgres
  organizations ─ memberships/roles ─ locations
  products ─ units ─ suppliers ─ purchase orders
  batches ─ immutable inventory movements ─ audit events
  constraints, indexes, RLS, reviewed RPCs, idempotency keys
          │
          ├─ outbox / scheduled jobs (only after volume/need is measured)
          └─ sanitized event exports → Python data/forecast jobs
                                      └─ recommendation records + model/version evidence

C11 FEFO engine remains an independent correctness/performance reference.
```

For critical issue/receive/adjust, a stored procedure/RPC should validate the authenticated principal and organization membership, acquire locks (e.g. row locks on eligible batch records in deterministic order), calculate allocation and insert movement rows in the same transaction. The API must return the committed allocation, remaining quantity and shortfall, never trust a client-provided organization/user ID. Idempotency key uniqueness and request hash prevent duplicate submissions after network retries. Implement/choose exact isolation/locking only after inspecting existing SQL.

## Technology evaluation

Qualitative score rationale, not benchmark results. “Now” means sensible first choice; later adoption requires measured need.

| Candidate | Fit and trade-off | Decision |
|---|---|---|
| **C11 existing engine** | Already implemented, dependency-free, tested and provides the required DSA reference. Not suitable as a network/concurrent multi-tenant business service. | Keep and protect as a reference; no rewrite. |
| **PostgreSQL + Supabase Auth/RLS/RPC** | Matches current deployed data/auth platform; relational constraints, transactions, row locking, RLS and SQL auditability suit inventory invariants. Requires careful migration recovery and policy testing; provider-specific PostgREST/RPC creates some coupling. | Continue, after migration baseline/reproducibility is addressed. |
| **Current vanilla TypeScript/JavaScript static UI** | Already deployable at Vercel and lightweight, no framework runtime or dependency tree. Less structure for a larger team; auth/session and accessibility are hand-maintained. | Keep for first foundation increments; refactor into typed modules only as needed. |
| **Next.js + TypeScript** | Strong routing, SSR, ecosystem and hiring pool; adds framework/build/deployment complexity and does not itself solve transaction or RLS correctness. Static inventory workflows do not currently justify migration. | Reconsider after product workflows exceed current static client, not a first-phase rewrite. |
| **FastAPI + Python** | Good validation/schema ergonomics and widely available Python ecosystem; useful for batch ETL, forecasting, partner APIs and longer-running business services. Adds service deployment, JWT trust boundary, ops/cost and another network hop if used for simple stock writes. | Preferred for later data/forecast service; do not insert it between UI and DB until a concrete API need exists. Keep atomic stock writes in DB RPC. |
| **Node.js/TypeScript API** | Reuses web ecosystem and deploy platform, but adds server endpoint surface; can be a better fit if most business rules are TypeScript and deployment is already managed. | Viable alternative; evaluate against actual service requirements. |
| **Pandas vs Polars** | Pandas has broad ecosystem and team familiarity; Polars may be faster/more memory-efficient for large columnar data. No current volume evidence. | Start Pandas for small offline evaluation; benchmark before selecting Polars. |
| **LightGBM / XGBoost** | Candidate tabular forecasters; add dependency/model governance and need time-indexed data. Neither can compensate for missing or biased demand history. | Evaluate only after baseline pipeline exists; no model selected yet. |
| **Redis / queues** | Helpful for durable delayed jobs, high throughput and coordination; adds operations, cost, recovery/replay complexity. No current asynchronous workload demonstrated. | Defer; start with Postgres scheduled tasks/outbox only if required. |
| **Rust / Go / Java service** | Can provide strong throughput or type/runtime properties, but no measured bottleneck or team need justifies a second rewrite/language today. | Not selected absent evidence. |
| **Docker** | Reproducible local Postgres/app/CI environments, valuable for schema and migration tests. | Add for test/development reproducibility when establishing the migration baseline. |

**Performance, maintainability, hiring, deploy complexity and cost conclusion:** first minimize moving parts and reuse the deployed Supabase/Vercel path. An API layer is not inherently more secure than RLS/RPC and must not become a bypass. Python is a pragmatic later data/forecast choice, not justification to replace the production UI or C engine. Avoid Redis until queue/load measurements show a need. No operating-cost estimate is claimed; obtain platform usage and pilot workload before a cost model.

## Domain model direction (not a migration script)

- `organization`: customer/business; multiple `locations`.
- `membership`: user, organization, assigned role and optional location scope.
- `product`: SKU/GTIN, display name, category, canonical base unit, conversion policy, allergen/handling metadata as appropriate.
- `batch`: product/location, unique lot or internal batch code, received/expiry dates, current quantity projection, supplier/receipt, safety status (active/quarantined/recalled/expired/exhausted), row version.
- `inventory_movement`: append-only event with actor, location, batch, unit quantity delta, event type, source/reference, server timestamp, idempotency key and reason. Corrections are reversing entries, not silent edits.
- `supplier`, `purchase_order`, `purchase_order_line`, `receipt` and `incoming_quantity`: distinguish ordered from on-hand stock.
- `recommendation`: calculated FEFO/alert/replenishment/surplus proposal with rule/model version, inputs snapshot, reasons, confidence, expiry/safety gate outcome and user decision.
- `waste_event` / `handover`: quantity, valuation basis, reason, approver, recipient verification and timestamps; never allow unsafe inventory to be donated.

Quantities use exact decimal/numeric representation at a defined precision; do not add unlike units. Use UTC for server event timestamps and explicit business timezone for date-only expiry semantics. Exact schema and conversion rules need product/food-safety owner review.

## Rollout boundaries

- First use read-only production introspection and isolated test DB; no migration on linked production.
- Add a schema parity gate and database contract tests before the first product migration.
- Keep existing UI calling existing RPCs until a compatibility layer is verified. Do not drop/rename live functions.
- Stage multi-tenant model as additive tables/nullable foreign keys and backfill only with reviewed mapping and dry run; establish rollback and dual-read/compatibility strategy.
- Keep recommendation and forecast outputs advisory and explainable; rules enforce safe stock eligibility at every write boundary.