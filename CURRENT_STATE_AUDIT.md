# Current-state repository and production audit

**Audit date:** 18 December 2026 (UTC)
**Repository:** `Pappu246/expiry-aware-food-inventory-prioritization`
**Audited branch / source head:** `arena/5383bdab-expiry-aware-food-inventory-pr`, `10f44dc0cb601898e48414eeec96316a92126423`
**Baseline:** main at `10f44dc0cb601898e48414eeec96316a92126423`
**Method:** read-only inspection of source, docs, tests, workflows and deployment metadata; local tests run in an isolated workspace. No production writes, migrations, account actions, or deployments were performed.

## Executive finding

This is a substantial academic prototype with good local FEFO correctness coverage and several separate applications, not yet a unified business inventory platform. The C11 engine and its reference implementations are intact and should remain preserved. FreshTrack Cloud has a real deployed browser UI backed by Supabase Auth/PostgREST/RPC, but its tenant boundary is an individual authenticated user rather than an organization/location model. The current migration directory is not sufficient to reconstruct the recorded cloud schema from a clean database. A read-only follow-up reported healthy Supabase services and rechecked the live public schema against the draft fixture, including all 10 function-source fingerprints; this is strong metadata/source evidence but not a CLI/pg_dump export or migration-history recovery. Vercel control-plane metadata confirms the current primary production deployment is READY at the audited commit; it does not prove interactive user flows or HTTP reachability from this audit environment.

## Repository inventory and evidence

| Area | Verified implementation / evidence | Status and limits |
|---|---|---|
| C11 FEFO engine | `src/engine.c`, `include/fefo/engine.h`: array-backed binary Min-Heap; open-addressed linear-probing ID hash; comparator order expiry, received date, batch ID; expired boundary uses `today > expiry`; partial allocations return fulfilled and shortfall. | Implemented and locally tested. No tenant, concurrency, network service, or food-safety validation. Preserve as reference. |
| Linear FEFO reference | `POLICY_LINEAR_FEFO` in `src/engine.c`; test suite exercises 12-seed randomized heap/linear differential in `tests/test_main.c`. | Useful independent correctness oracle; current CI tests choices and core edge cases, not live database parity. |
| FIFO policy baseline | `POLICY_FIFO` in `src/engine.c`; controlled policy trace logic and tests; synthetic inputs in `policy_experiment_*.csv`. | Policy comparison is synthetic and is not evidence of real-world waste reduction. |
| Offline C inventory app | `src/inventory_app.c`; local CSV inventory, backup CSV, transaction log, CSV import/export, alerts and issue flows. `tests/inventory_app_smoke.py` exercises six grouped scenarios. | Single operator/local files. Transaction append can fail after stock persistence, explicitly warning in source; no cross-process locking or server. |
| Local Node app | `website/server.js`, `website/lib/inventory.js`, `website/public/*`; JSON-file store, backup/restore, serialized in-process mutation queue, local loopback bind guard. `website/README.md` documents no auth and no public exposure. | Local/single workstation, not a production multi-tenant system. Queue does not coordinate multiple processes/hosts. |
| Static showcase | `showcase/index.html`; client-only sample records; `tests/showcase.contract.test.js`. | Teaching demo only; no persistence or accounts. |
| FreshTrack Cloud UI | `freshtrack-app/app.js`, `index.html`, `config.js`; browser login, Google OAuth, inventory reads, issue/receive/adjust/archive/settings/restore through PostgREST RPC, backup download. `vercel.json` headers and `build.js`. | Production browser client calls Supabase directly. UI contract tests do not prove live CRUD or transaction semantics. There is no Next.js app, API server, org/location membership or staff-role system in tracked source. |
| Supabase database | `supabase/migrations/` has five SQL files; live migration ledger has 12 versions. Read-only follow-up confirmed four FreshTrack tables, 34 columns, 27 declared constraints, 10 indexes, four owner-scoped SELECT policies, two timestamp triggers, and 10 functions; function source fingerprints match the draft fixture exactly or after formatting/comment normalization. | Supabase health and SQL metadata queries reported healthy/succeeded. Seven historical migration definitions remain absent; read-only search of all visible GitHub branches, six PRs, path history, submission ZIP, forks, and releases found no source for them (only duplicate timestamp copies of two tracked migrations). The repo fixture + tracked migrations replay in PGlite, but the tracked migration chain alone fails at the missing timestamp helper. This is not a complete CLI/pg_dump export or clean migration-only install. No production reset or write was attempted. |
| CI / build | `.github/workflows/ci.yml` (Repository CI) runs Ubuntu/GCC C11 tests, sanitizers, Node tests, FreshTrack contract tests/build, Supabase PGlite replay/access prototypes and Vercel header assertions. | Latest remote run `47893096424` predates these Supabase test steps (passed at `091fd91187e31332ad49dcf526f446fb4041dbd3`); no GitHub run has exercised the new step on this branch yet. Local full suite below passed. |
| Deployment | Vercel project `expiry-aware-food-inventory-prioritization`, root `freshtrack-app`, build `npm run build`, output `public`; deployment `dpl_36jpJdAyMe9TnhitdZn7sQAqKKXX`, READY/promoted, Git source main SHA `10f44...`; primary alias `expiry-aware-food-inventory-priorit.vercel.app`. | Vercel metadata only; no HTTP/browser smoke run performed from this restricted audit. Preview deployments are disabled on the project, so preview verification is unavailable until deliberately changed. |
| Alternate production alias | `freshtrack-inventory.vercel.app` is listed under separate Vercel project `freshtrack-inventory-legacy`, production deployment `dpl_DE1dAMa9wheLFTsbGgZ3ryTVGAA3`, READY in metadata; this alias is not listed on the current primary project. | Earlier README/START_HERE copy said both resolve to one deployment; this audit updates the root docs to describe the separate assignment. Do not remove the legacy project/domain without an approved alias migration and smoke test. |
| Forecasting / pilot | Search and inventory show no forecasting model, sales history pipeline, experiment report, or pilot dataset/consent record. | Not implemented; no model quality or causal impact claim is supported. |

## Current verification performed locally

Commands run on the audited working tree:

- `make all test test-allocation-failure app-smoke test-sanitize operations`: passed; 13/13 engine groups, 14/14 allocation-failure groups, six grouped app smoke scenarios, 13/13 ASan/UBSan groups. `make operations` generated a tracked CSV in the repository's spreadsheet-export format; it was immediately restored to its original committed state, so no benchmark artifact is changed by this audit.
- `cd website && node --test tests/*.test.js`: 29/29 passed.
- `cd freshtrack-app && node --check app.js && node --check build.js && npm test && npm run build && node --check public/app.js`: 24/24 contract tests passed and static build completed (6 assets copied).
- `node --test tests/showcase.contract.test.js`: 4/4 passed.
- `cd supabase && npm ci && npm test`: current 19/19 disposable PGlite replay/prototype contract tests passed; `npm audit --audit-level=moderate` found 0 vulnerabilities.
- Read-only Supabase catalog cross-check completed for tables, columns/types/defaults, constraints, indexes, policies, triggers, function security metadata, ACLs and `prosrc` fingerprints; no row data was queried.
- Initial and final `git status` were clean before audit documents were added.

These are local source tests; they do not validate production credentials, RLS behavior, database RPC internals, Google consent/callback, multi-user operation, or restore against real data.

## What was inspected

`README.md`, `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `DEMO_GUIDE.md`, `BENCHMARK_PROTOCOL.md`, `APPLICATION_TESTING.md`, `CI_VERIFICATION.md`, `FRESHTRACK_RELEASE_CHECKLIST.md`, `START_HERE.md`, `PACKAGE_README.md`, `PRACTICAL_APP_GUIDE.md`, `docs/*`, C engine/header/tests/app flow, website model/server/tests, FreshTrack UI/build/config/contracts, all tracked migrations and migration audit, Supabase delete-account function, Vercel configuration, both GitHub workflows, benchmark and policy CSVs, and deployment/auth metadata.

## Verified claims versus assumptions

- **Verified from current local source/tests:** C engine mechanics and test outcomes listed above; web UI call shapes and static config; local JSON app loopback guard; migration files present; workflow commands; Vercel project/deployment metadata.
- **Verified read-only during follow-up:** live Supabase service health, public FreshTrack table/column/constraint/index/policy/trigger/function metadata, the 12-version migration ledger, and all 10 function source fingerprints against the draft fixture. PGlite selected-RPC contracts also pass.
- **Not established:** a canonical schema-only dump, the seven missing migration source files, migration-only clean install, complete Google sign-in, production signed-in CRUD/restore workflows, tenant isolation across real accounts, public URL response, deployment content fetched over HTTP, data retention/backup recovery, live user numbers, forecast quality, pilot outcome, or real food waste reduction.

## Highest-priority implementation task

**Close the remaining schema-reproducibility gap before changing product tables or adding organization/location scope.** A draft public-schema fixture, PGlite replay test, selected RPC/RLS contracts and a read-only live metadata/function-source cross-check now exist (`supabase/SCHEMA_BASELINE_TESTS.md`). However, the fixture is not a canonical schema-only dump, and the five checked-in migrations cannot independently rebuild the schema because seven historical SQL files are absent (`supabase/MIGRATION_HISTORY_AUDIT.md`). Do not invent those migrations or modify production history.

- **Why:** inventory mutations and tenant boundaries depend on exact, transactionally safe database functions and RLS policies; changing or extending an unknown schema risks cross-account exposure, lost audit history, and broken production operations.
- **Affected files/systems:** `supabase/migrations/*`, `supabase/MIGRATION_HISTORY_AUDIT.md`, FreshTrack `app.js` RPC names, Supabase project `lnpkoldlxcjypfgnqzix`, and CI migration tests. No C engine changes are needed.
- **Possible breakage:** guessed baseline SQL can drift from production; changing function signatures/grants can break receive/issue/restore/auth; migration-history repair can misrepresent applied SQL. The current connector also did not provide a fresh schema export.
- **Test plan:** obtain a canonical read-only schema-only export through an approved trusted path; keep it secret/data-free; compare it with the current fixture and reviewed live catalog findings; replay against disposable Supabase-compatible PostgreSQL; confirm all seven migration sources or define a reviewed baseline strategy without changing production history; add deeper RPC/concurrency/cross-user contracts. Existing PGlite tests verify the current snapshot + five tracked migrations, selected FEFO/restore behavior, RLS/direct-write contracts, and separate non-production org/location access plus scoped receive/issue prototypes. Do not run a reset on the linked production project.
- **Rollback:** this first task is artifact/test-only. Keep production schema and migration ledger unchanged; retain export privately outside Git until reviewed; if a later additive migration is approved, snapshot first, deploy in a separate reviewed change, verify, and rollback with a forward corrective migration rather than resetting production.

**Approval gate:** no production schema changes, alias reassignment, account deletion, or destructive restore is part of this audit. Obtain explicit approval before any production-affecting action.

See [feature gap](FEATURE_GAP_ANALYSIS.md), [target architecture](TARGET_ARCHITECTURE.md), [roadmap](IMPLEMENTATION_ROADMAP.md), and [risk register](RISK_REGISTER.md).
