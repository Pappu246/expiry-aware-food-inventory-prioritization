# Deployment and recovery runbook — initial verified state

**Date:** 18 December 2026. This is a source/metadata-based runbook, not an authorization to modify production. Never include credentials, service keys or production data in this file.

## Verified deployment metadata

- Vercel project: `expiry-aware-food-inventory-prioritization` (`prj_Qr98mnSzEn6YWWLwpAMLMS5jPsrg`), connected to this GitHub repository, production branch `main`.
- Root directory: `freshtrack-app`; build command `npm run build`; output directory `public`; Node version setting currently reports 24.x.
- Production deployment: `dpl_36jpJdAyMe9TnhitdZn7sQAqKKXX`, READY/promoted, Git source commit `10f44dc0cb601898e48414eeec96316a92126423`; primary alias `https://expiry-aware-food-inventory-priorit.vercel.app/`.
- Preview deployments are disabled in project settings. Do not assume an Arena PR preview can be used.
- `freshtrack-inventory.vercel.app` is separately listed under Vercel project `freshtrack-inventory-legacy`, deployment `dpl_DE1dAMa9wheLFTsbGgZ3ryTVGAA3` READY in metadata. It is not currently listed as an alias of the primary project. README and `START_HERE.md` say both aliases share one deployment; Vercel metadata contradicts that. Keep the legacy project intact until the alias arrangement is reviewed.
- Supabase project identifier used by FreshTrack: `lnpkoldlxcjypfgnqzix`. Control-plane status `ACTIVE_HEALTHY`; service health probe was generic unhealthy for auth/db/rest and schema/migration queries timed out during audit. Treat as unresolved; do not deploy DB changes based only on control-plane state.

Vercel READY is not equivalent to verified HTTP functionality, sign-in, database health or real user workflow. No HTTP check or login was performed during this audit.

## Safe pre-deploy checklist

1. Confirm exact branch/commit, PR review and CI. Current CI on preceding source `091fd...` passed; exact `10f44...` was not attached to a C11 workflow run. Local full verification is recorded in `CURRENT_STATE_AUDIT.md`.
2. For any UI change, run `cd freshtrack-app && npm test && npm run build` and inspect CSP/headers in `vercel.json`.
3. For any database change, require reviewed migration, disposable clean replay, parity checks, RLS/grant/RPC/concurrency tests, backup plan and explicit approval. Never use `supabase db reset --linked` or destructive production SQL.
4. Confirm preview mechanism. Current primary project disables previews; obtain approved test environment or preview setting before relying on visual/HTTP preview.
5. Document exact production and rollback deployment IDs before an approved release. Do not manually swap an alias before testing OAuth redirects and both hostnames.
6. Verify post-release exact SHA, Vercel READY state, primary and alternate URL response, assets/security headers, Auth login/callback, read/write/issue/restore with a dedicated test tenant, and Supabase service/data health. No customer data in smoke tests.

## Application recovery

- Current Vercel previous READY candidate from primary project is `dpl_G1tMSdybBLvamVYc4QGWLYZtnXqv` for source commit `091fd91187e31332ad49dcf526f446fb4041dbd3`. Use rollback only after confirming this candidate contains expected working UI and preserves current Supabase compatibility.
- Alternate alias legacy project currently reports `dpl_DE1dAMa9wheLFTsbGgZ3ryTVGAA3` as READY. It is not necessarily equivalent to the current primary.
- For an approved rollback: capture incident/time/commit, route only the affected alias/project using Vercel's reviewed rollback procedure, verify exact hostnames and Auth redirects, and retain the failed deployment/log evidence. Do not delete deployments or legacy project.

## Database recovery and migration safety

1. Pause the migration plan, not the production database, if schema export or service health cannot be verified.
2. Obtain a private schema-only export through an approved, read-only path; exclude production rows, secrets, role credentials and auth configuration secrets.
3. Preserve current migration ledger/schema state. Reconcile the seven historical SQL files missing from Git using reviewed export evidence, not guessed names.
4. Replay and compare on disposable local/test Postgres/Supabase; test policies, grants, functions, triggers and constraints.
5. Before any approved production migration, snapshot/backup, confirm restore path and maintenance/rollback plan, execute additive migration, verify checks and user flow, and document evidence. Rollback through a reviewed forward migration; do not reset production.
6. For data corruption, stop affected writes and preserve evidence. Reconcile from verified backups with business owner approval; restoration replaces data and is not a routine deploy action.

## Local development / CI

```sh
make all test test-allocation-failure app-smoke test-sanitize operations
(cd website && node --test tests/*.test.js)
(cd freshtrack-app && npm test && npm run build)
node --test tests/showcase.contract.test.js
```

`make operations` writes `results/generated/structure_operation_counts.csv`, a tracked artifact; review and intentionally restore/regenerate it before committing if it changes. Local Node website is loopback-only and stores inventory JSON on disk; do not expose it publicly. Static FreshTrack uses only public Supabase browser configuration; no service role key in browser build.