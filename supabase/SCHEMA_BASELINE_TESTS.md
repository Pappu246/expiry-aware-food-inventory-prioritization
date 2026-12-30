# FreshTrack schema replay and access-control prototype tests

## Purpose and safety boundary

`baselines/20261218_freshtrack_public_schema.sql` is a **reviewable test fixture** reconstructed from read-only live catalog metadata and function definitions observed on 2026-12-18. It is not a production migration, a complete Supabase database dump, or an assertion that the checked-in migration history is complete. Do not apply it to the linked Supabase project or another production database.

The fixture includes the observed FreshTrack public tables, constraints, indexes, RLS policies, triggers, RPC definitions, grants, and snapshot-level default privileges. It intentionally excludes row data, Supabase-managed schemas/roles/extensions, platform configuration, and any unknown historical migration contents. The tests use PGlite in isolated in-memory databases with minimal synthetic `auth.users`, `auth.uid()`, and API roles; they do not connect to Supabase or access any persistent database.

Separately, `proposals/20261218_org_location_access.sql` and `proposals/20261218_org_inventory_workflow.sql` are **non-production prototypes**, not part of the FreshTrack baseline or migration chain. Eleven PGlite tests verify the approved-for-prototyping owner-wide versus assigned-location defaults, suspended/no-membership isolation, tenant-consistent foreign keys, denied direct writes, fixed function search paths, org/location-scoped receive and issue, FEFO/FIFO ordering, exact item/unit matching without conversion, expiry/safety-status exclusion, honest shortfall, attributable movements, idempotent retries, manager-only stock adjustments/write-offs, and zero-stock-only archive. They still do not implement product catalogs, invitations, concurrency rehearsal, or browser integration. These defaults are approved for isolated prototype work only; neither the proposal nor SQL is a production policy or deployment authorization.

The repository contains five tracked migration files, while the observed live migration ledger has additional versions whose SQL is absent from this checkout. Those missing files are not recreated here. The complete checked-in sequence cannot independently bootstrap the schema: without the snapshot, it fails when the second tracked migration references the absent `public.freshtrack_set_updated_at()` helper. The replay test therefore verifies **snapshot + tracked migrations**, not a canonical migration-only clean install. A future authoritative baseline should come from a reviewed schema dump or recovered canonical migration history.

## Run locally

Requirements: Node.js with npm. From this directory:

```sh
npm ci
npm test
```

The test runner creates separate disposable in-memory PGlite databases and closes them after each case. No external DB URL or Supabase credential is required. `node_modules/` is ignored by Git.

## Covered behavior

- The snapshot and all five checked-in SQL migrations execute in order in a new database, with expected FreshTrack object counts and RLS enabled (not forced) on the four inventory tables.
- The checked-in migrations alone still fail at the missing historical trigger helper, recording the known history gap rather than masking it.
- The database issue RPC applies FEFO, reports a shortfall, excludes expired stock, and does not consume another user's stock.
- Authenticated direct table writes are denied while owner-scoped RLS reads are isolated by user.
- SECURITY DEFINER functions keep an empty `search_path`; anonymous execution is denied, and internal snapshot/timestamp helpers are not callable by authenticated clients.
- Inventory restore accepts a valid decimal quantity, rejects malformed payloads before replacement, and rolls back destructive replacement if a later table constraint fails.
- Stock adjustments enforce expiry, quantity and owner checks; a batch can be archived only after its remaining stock reaches zero.
- Alert-day settings are user-scoped and accept only the 1–90 day database range.

These are focused regression contracts, not exhaustive function testing, a substitute for testing against the deployed Supabase/PostgreSQL version, or proof that every fixture definition exactly matches production. In particular, PGlite does not reproduce Supabase Auth, PostgREST, platform defaults, production configuration, concurrency, or the behavior of omitted historical migrations. Before treating the snapshot as authoritative, compare it with a complete, reviewed schema-only dump from the intended environment and exercise it against a disposable Supabase-compatible PostgreSQL instance.

## Read-only live catalog cross-check

On 18 December 2026, the fixture was compared again with read-only live Supabase metadata. The live result confirms four FreshTrack tables with RLS enabled and `FORCE ROW LEVEL SECURITY` disabled, 34 columns (including the `numeric(15,3)` quantity and cost fields), 27 declared non-NOT-NULL constraints, 10 indexes, four owner-filtered authenticated SELECT policies, two timestamp triggers, and 10 functions. The recorded function metadata shows nine SECURITY DEFINER RPCs with an empty search path; `freshtrack_preserve_snapshot()` is not executable by `authenticated`, and the timestamp trigger helper is not SECURITY DEFINER. No row data was queried or changed.

The ten live function bodies were also compared to the fixture using `pg_proc.prosrc` fingerprints: six matched byte-for-byte; the other four matched after whitespace normalization, with the clear-inventory body additionally differing only in source comments. The four differently formatted bodies were reviewed read-only; no executable SQL difference was found. This is a source comparison, not exhaustive behavioral validation; selected RPC behavior is covered by the disposable tests. The live catalog query does not recover missing migration files.

## Latest local result

Validated in this workspace with `@electric-sql/pglite@0.6.3`: `npm test` passed **19/19 tests** on 2026-12-18 (8 existing-schema replay/contracts + 11 draft organization/location inventory prototype contracts). The initial test run exposed that PGlite's `pg_constraint` catalog also represents NOT NULL attributes as entries; the catalog assertion was corrected to count declared CHECK, foreign-key, primary-key, and unique constraints only. This is a test-harness compatibility adjustment, not a production schema change.
