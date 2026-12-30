# Organization and location access model — draft proposal

**Status:** draft design; the defaults listed below were approved for isolated prototype work on 18 Dec 2026. This is not a production migration, authorization grant, deployment approval, or change to the live product. Disposable-only prototypes are at `supabase/proposals/20261218_org_location_access.sql` and `supabase/proposals/20261218_org_inventory_workflow.sql`, with isolated PGlite contracts in `supabase/tests/org-access-prototype.test.js` and `supabase/tests/org-inventory-prototype.test.js`. The inventory prototype demonstrates scoped, idempotent receive/issue, manager-only adjustments and expired write-offs, and zero-stock archive; same-key retries replay the original result, and changed-payload key reuse is rejected. Catalog management, invitations, concurrency rehearsal and browser integration remain unimplemented. The existing per-user FreshTrack schema and RPCs remain authoritative until a separate approved additive migration exists.

## Why this is the next design step

The live FreshTrack inventory is currently owned by an individual authenticated user. Supporting multiple organizations and locations requires an explicit authorization model; adding `organization_id` columns alone would not establish safe access. This proposal defines a conservative candidate matrix and the tests a future implementation must pass. It does not resolve the missing historical migration source or replace the draft schema snapshot.

## Proposed identities and scopes

- **Organization:** tenant boundary for a business or household. All shared inventory, settings, catalog and movement records belong to exactly one organization.
- **Location:** operational stock scope inside one organization. Every batch and movement has exactly one location; a location cannot be shared across organizations.
- **Membership:** relates `auth.uid()` to one organization with an active/suspended state and one organization role.
- **Location assignment:** explicit membership-to-location scope for non-owner members. Avoid interpreting a missing or NULL assignment as “all locations.”
- **Actor:** always derived from the verified JWT (`auth.uid()`), never trusted from an RPC payload.

A user may belong to multiple organizations, and the active organization is request context only; every read/write must still validate membership in SQL/RPC. Memberships and location assignments must be checked inside the same transaction as a stock mutation.

## Candidate least-privilege matrix

This is a proposed starting point, not approved business policy. “Assigned locations” means an explicit membership-location relation. Owners are organization-wide by default; a manager is limited to explicitly assigned locations unless a future policy deliberately grants organization-wide scope.

| Capability | Owner | Manager | Staff |
|---|---:|---:|---:|
| Read organization settings, products, batches and movements | All locations | Assigned locations | Assigned locations |
| Receive and issue stock through validated RPCs | Yes | Yes, assigned locations | Yes, assigned locations |
| Edit batch metadata / make positive or negative quantity adjustment | Yes | Yes, assigned locations | No by default |
| Write off expired stock / archive zero-stock batch | Yes | Yes, assigned locations | No by default |
| Manage products and location configuration | Yes | No by default | No |
| Invite, suspend or change member roles | Yes | No by default | No |
| Read or mutate another organization | Never | Never | Never |
| Direct INSERT/UPDATE/DELETE against protected inventory tables | No; use RPCs | No; use RPCs | No; use RPCs |
| Physically delete movement/audit history | No UI/API path | No | No |

**Suggested guardrails:** role changes and membership revocation are owner-only; destructive organization deletion is not exposed in normal inventory workflows; audit movements are append-only and corrections use compensating events. The last two rows are intended to remain hard constraints regardless of role.

## Authorization rules to encode

1. Resolve the caller from `auth.uid()` and reject unauthenticated calls.
2. Require an active membership for the target organization; suspended/revoked memberships fail closed.
3. For location-scoped operations, require either organization-owner authority or an explicit active assignment to that location.
4. Derive organization and user identity from the referenced rows and membership, not client-supplied `user_id` or `organization_id` values.
5. Enforce organization consistency with composite foreign keys or equivalent transactional validation (for example, a movement's batch and location must belong to the same organization).
6. Put authorization, row locking, stock calculation, movement insertion and idempotency recording in one transaction.
7. Keep RLS enabled on tenant data. Direct API roles remain read-only where needed; writes go through narrowly granted RPCs. Every `SECURITY DEFINER` routine must use an empty or otherwise fixed safe `search_path`, schema-qualify objects, and verify membership explicitly.
8. Apply expiry, quarantine and recall eligibility after tenant/location authorization and before allocation. Organization scope must never weaken food-safety predicates.
9. A backup/restore request must be authorized for exactly one organization and must not import IDs, memberships or rows belonging to another organization.
10. No policy should infer broad scope from a nullable `location_id`, missing JWT claim, client-provided role, or unvalidated “active organization” header.

## Migration compatibility plan (proposal)

- Keep the current per-user RPC signatures operational during transition; do not drop/rename them while deployed clients may call them.
- Design new organization-scoped tables/columns additively, and provide new versioned RPCs or carefully reviewed compatibility wrappers before changing clients.
- For the approved prototype, map one existing `user_id` to one personal organization; do not auto-merge accounts. A real backfill still needs a private dry-run, row/movement reconciliation, shared-account review and rollback plan before any production action.
- Before any production rollout, dry-run the mapping on a private copy, reconcile row counts and movement balances, test mixed legacy/new clients, capture a rollback plan, and obtain explicit authorization. Never rewrite migration history to make this design appear historically applied.

## Disposable-database contract status

- A user with no membership cannot read or mutate any organization.
- An active user can access only the organizations in which they are a member.
- **Covered in isolated prototype:** assigned-location receive/issue scope, manager-only adjustments/archive, staff denials for those actions, membership/location authorization, spoofed ownership denied, same-key retry replay and changed-payload rejection, plus FEFO exclusion of expired/quarantined/recalled stock.
- **Still required:** concurrent issue/oversell testing; staff read and issue access complete matrix; staff expired write-off explicit denial; role grants, location reassignment/revocation on next transaction, and transaction rollback/fault injection; full mutation-to-ledger reconciliation.
- Direct protected-table writes remain denied; RPC grants are limited to intended API roles and SECURITY DEFINER search paths stay fixed.
- Every mutation's committed quantity projection reconciles to immutable movements, including rollback on injected constraint failure.

## Approved prototype defaults and remaining product decisions

1. **Tenant** — generic organization for the prototype; household/legal-entity product semantics remain open.
2. **Access** — owners access all locations; managers manage assigned locations; staff can read/receive/issue only at assigned locations, without stock adjustment. Delegated staff assignment remains open.
3. **Legacy accounts** — keep existing data in that user's own organization; never automatically merge accounts. Shared-credential resolution and tested backfill remain open.
4. **Units** — exact item/unit matching only; no conversion. Canonicalization and precision/rounding rules remain open.
5. Catalog ownership/sharing, batch-code uniqueness, organization exports/restores, and any second-person approval requirements remain undecided.

These defaults authorize only continued isolated implementation and tests; they do not authorize production SQL or deployment. Do not represent prototype functionality as an existing production capability.
