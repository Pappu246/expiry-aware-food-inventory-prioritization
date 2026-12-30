# Phased implementation roadmap

This roadmap distinguishes existing functionality from future acceptance. Timelines are intentionally not estimated until a pilot operator, data access and schema baseline are confirmed. The first deliverable is a repository/production audit; no destructive or production-affecting work is approved here.

## Phase 0 — Recover facts and migration reproducibility (now)

**Objective:** establish a verified source of truth for production schema, migrations, deployment aliases and existing RPC behavior.

**Smallest task:** secure a read-only schema-only export and replay it on disposable Postgres/Supabase; reconcile the seven missing historical migration files described in `supabase/MIGRATION_HISTORY_AUDIT.md` without inventing SQL or editing the remote ledger.

**Acceptance:** exact inventory of live tables, constraints, indexes, functions, grants, RLS policies and triggers; secret/data-free reviewed baseline; clean replay; parity assertions; documented rollback and no production DDL/DML; health discrepancy resolved or explicitly escalated. Do not reset linked production.

**Current status (18 Dec 2026):** a read-only Supabase health/catalog review completed; the project and database were reported healthy. The live catalog inventory was rechecked against the draft snapshot: four tables, 34 columns, 27 declared constraints, 10 indexes, four owner-scoped SELECT policies, two timestamp triggers and 10 FreshTrack functions. All ten live function sources were fingerprint-compared to the fixture; six matched byte-for-byte and the other four matched after whitespace/comment normalization, with no executable SQL difference found on review. A PGlite snapshot-plus-five-tracked-migration replay and eight current-schema contracts pass; eleven additional isolated tests pass for the draft organization/location and scoped inventory-workflow prototypes. The snapshot is still reconstructed from catalog metadata rather than produced by a schema-only dump. Seven historical SQL files remain missing, so migration-only clean install is still blocked. No production DDL/DML was run.

## Phase A — Reliable inventory foundation

**Objective:** move from a personal account inventory to organization/location-safe ledger operations.

**Acceptance criteria:**
- Organization, location, membership and owner/manager/staff authorization matrix is enforced in SQL/RPC and API, not just UI.
- Prototype default is exact item/unit match with no unit conversions; canonical product catalogs and any future conversion rules remain open.
- Batches retain product, location, supplier/receipt, received/expiry dates and quantity with database constraints.
- Every receive/issue/adjust/damage/expire/quarantine/restore is a transactionally committed, append-only movement with actor, reason, timestamp and idempotency key.
- Duplicate prevention, transaction rollback, concurrency and retry tests pass against a disposable DB; invariant is that projected stock equals ledger stock.
- CSV import/export validated and atomic; barcode input has manual fallback; backups are restored in rehearsal.

**Small first change after Phase 0:** contract tests and reviewed, additive schema design. The owner/manager/staff location-scope defaults and disposable SQL prototypes for organization access and inventory operations are documented in `supabase/ORG_ACCESS_MODEL_PROPOSAL.md` and `supabase/proposals/`. Eleven prototype contracts pass alongside eight current-schema contracts. Approved defaults permit continued isolated implementation only; no production migration or deployment is authorized. Catalog management, invitations, concurrency rehearsal and browser integration remain out of scope. Before production work, complete schema parity, unresolved product decisions, a tested rollback plan and obtain separate explicit authorization.

## Phase B — FEFO intelligence and safety boundaries

**Objective:** deterministic eligible stock selection for real multi-batch inventory.

**Acceptance criteria:** exact expiry eligibility rules approved by operator; stable order expiry/received/batch ID; partial allocation and honest shortfall; locking prevents oversell; idempotent retry; quarantine/recall/expired stock hard-blocked at DB and in UI; alerts configurable by organization/location/product; explainable recommendations; differential integration test against preserved C reference.

## Phase C — Demand forecasting and procurement

**Objective:** evaluate forecasts using consented historical demand and stock movements; do not ship ML without evidence.

**Acceptance criteria:** documented ingestion and data-quality checks; synthetic fixtures separated from real data; rolling-origin/time-based validation with leakage review; seasonal-naïve, moving average and exponential-smoothing baselines reported alongside any candidate LightGBM/XGBoost; MAE/RMSE/WAPE and zero/intermittent-demand handling; confidence/assumptions and model version visible; forecast horizons validated (7/14/30 only if useful); purchasing recommendations account for usable stock, expiry, incoming POs, lead time, safety stock and MOQ; model must outperform baseline on holdout periods and remain advisory.

## Phase D — Surplus and waste reduction

**Objective:** track actual waste and action outcomes while preserving food-safety constraints.

**Prototype progress:** the local-only website now groups on-hand, unexpired batches inside the alert window into a sorted “Use first” queue and can prefill (but never auto-submit) a FEFO issue. This prioritizes timely stock rotation; it does not prove that food was used or waste was prevented. The prompt is not a food-safety certification and does not authorize donation.

**Acceptance criteria:** reason-coded quantity/cost write-off; expiring-soon action list; sell/use-first recommendations use current eligible stock only; donation eligibility rules signed off by qualified operator; expired/quarantined/recall-held stock blocked by DB; manager approval where sensitive; verified handover record (recipient, quantity, timestamp, authorization); reconciliation tests ensure no double-counting.

## Phase E — Production UX

**Objective:** make daily inventory operations fast, accessible, robust and auditable.

**Acceptance criteria:** responsive workflows on real mobile devices; receive/count/issue paths measured with staff; clear loading/empty/error/success and retry semantics; accessible keyboard/screen-reader and contrast checks; Hindi/English localization tested; barcode permission fallback; low-bandwidth behavior; offline mode only with explicit conflict/versioning model; role-specific views; operational usability metrics, not decorative chart count.

## Phase F — Real-world validation

**Objective:** run an explicitly permitted pilot and make only defensible impact claims.

**Before pilot:** signed data-use permission, privacy/data minimization, baseline period, stock/waste/stockout definitions, comparison design, success thresholds, staff training and rollback plan.

**During pilot:** record actual stock events, omissions/errors, accepted/rejected recommendations and reason, waste/stockout/purchase changes, incidents and feedback. Define stop conditions for safety, data loss or operational disruption.

**After pilot:** compare with the predeclared baseline/comparison, report uncertainty and confounders, distinguish observed association from causal effect, publish no extrapolated savings without defensible evidence. If no real dataset exists, label tests and results synthetic.

## Cross-phase release gates

1. Scope and objective written before code.
2. Small change on current feature branch; never rewrite C11 engine or production schema wholesale.
3. Unit/integration/security/contract tests appropriate to the change; full current CI.
4. Threat and regression review; rollback procedure.
5. PR and reviewed preview; note that current Vercel project metadata says preview deployments are disabled, so enable only with approved settings or use a safe alternative.
6. Production change only after explicit approval; verify exact deployment/database version afterwards.
7. Update audit, data/API docs, limitations and release evidence.

## Gate 0 outstanding evidence

**Resolved for the read-only audit:** the Supabase project health check and database/catalog queries completed and reported healthy services; the live public FreshTrack inventory metadata was reviewed. **Still open:** obtain a reviewed schema-only dump or otherwise verify full function-body parity against a disposable Supabase-compatible PostgreSQL database, and reconcile the seven missing historical migrations without inventing SQL or editing the production ledger.