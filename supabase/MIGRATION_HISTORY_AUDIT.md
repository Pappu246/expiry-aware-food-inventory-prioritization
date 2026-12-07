# FreshTrack migration-history audit

Audit date: 8 December 2026  
Project: `freshtrack-inventory` (`lnpkoldlxcjypfgnqzix`)

## Verified state

- Supabase project status: `ACTIVE_HEALTHY`.
- The remote `supabase_migrations.schema_migrations` table records **12 applied versions**.
- The repository's `supabase/migrations/` directory currently tracks **5 SQL files**.
- The following seven recorded migration versions do not have matching SQL files in the current repository:
  - `20261010193638_initial_freshtrack_inventory_rls`
  - `20261010193752_secure_freshtrack_rpc_and_backup`
  - `20261010193815_tighten_function_privileges_and_indexes`
  - `20261010194216_fix_receipt_movement_event_date`
  - `20261010194608_harden_stock_rpcs_and_restore_validation`
  - `20261010195812_reject_expired_batch_receipts`
  - `20261011054828_fix_snapshot_created_at_batch_alias`
- A GitHub commit-history lookup for each missing path returned no commits. Their original SQL cannot be recovered from the current repository history by filename.
- The current database schema was inspected: four FreshTrack tables exist, RLS is enabled on all four, their owner-scoped SELECT policies exist, two timestamp triggers exist, and the required RPC functions are present.
- The three newer hardening migrations are tracked in GitHub and match the remote migration versions:
  - `20261207181855_least_privilege_freshtrack_data_api_grants`
  - `20261207182052_revoke_public_sequence_default_grants`
  - `20261207182259_revoke_anonymous_freshtrack_table_access`

## Impact

The live production project is healthy and the current application is deployed. This is a **migration reproducibility/source-control gap**, not evidence of a current production outage.

A clean Supabase database replay from only the currently tracked migration directory has **not** been verified. The existing migration history and schema should not be “fixed” by inventing seven SQL files from their names or by blindly editing the remote migration ledger.

## Safe recovery approach

1. Preserve a schema-only baseline from the existing remote database using the Supabase CLI in a trusted local environment. Do not include production user data, OAuth secrets, API keys or service-role credentials in Git.
2. Review the generated SQL manually, especially Supabase-managed schemas, extension statements, grants, RLS policies, SECURITY DEFINER functions and triggers.
3. Reconcile the historical migration files and remote migration ledger in a disposable local/test database first. Verify a clean reset/replay and compare the resulting schema, functions, policies, triggers and indexes with the production schema.
4. Only after that comparison passes, settle the canonical baseline and migration ledger. Supabase's `migration repair` command changes migration history records only; it does not run or undo SQL.
5. Never use `supabase db reset --linked` against FreshTrack production. It is destructive.

Official guidance: https://supabase.com/docs/guides/deployment/database-migrations

## Actions deliberately not taken

- No production schema reset.
- No remote migration-ledger rows manually inserted or deleted.
- No guessed replacement SQL for the seven missing historical migrations.
- No destructive inventory restore or data rewrite.

This is intentionally left as an explicitly documented recovery task until a clean baseline can be generated and replayed safely.
