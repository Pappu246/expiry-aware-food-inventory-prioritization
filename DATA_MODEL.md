# Data model — current evidence and target proposal

**Purpose:** distinguish observed client-level data contracts from the live database schema. This document does not prescribe or execute a migration. The Phase A organization/location authorization proposal is in [`supabase/ORG_ACCESS_MODEL_PROPOSAL.md`](supabase/ORG_ACCESS_MODEL_PROPOSAL.md).

## Current state evidenced in tracked source

### C11 reference model

`include/fefo/engine.h` defines `FoodBatch` with fixed-size `id` and `item`, integer `quantity`, `received_day`, `expiry_day`, and `BatchStatus` (`ACTIVE`, `EXHAUSTED`, `EXPIRED`). `Inventory` carries an array of `FoodBatch*`, hash slots, size/capacity and policy kind. `AllocationResult` reports requested/fulfilled/shortfall and per-batch allocation lines. Heap order is implemented in `src/engine.c` by expiry day, then received day, then lexicographic ID. These are prototype day integers and whole-number quantities, not a cloud schema.

### Local Node application

`website/lib/inventory.js` validates `batchCode`, `itemName`, category, unit, supplier, notes, quantity (up to 3 decimal places), received/expiry ISO dates and `costPerUnit`. It keeps batches, movements and settings in a JSON file; movement types include receipt/issue/adjust/expired operations in `website/server.js`. This store is independent from C and Supabase.

### FreshTrack browser contract

Observed from `freshtrack-app/app.js` only:

- `freshtrack_batches`: read all fields ordered by `expiry_date`, `received_date`, `batch_code`; backup client uses fields including ID, batch code, item name, category, quantity, unit, received/expiry dates, supplier, cost per unit, notes, archived, created/updated timestamps.
- `freshtrack_movements`: reads recent history and exports fields including event date/time, batch reference/code, item, unit, type, quantity, policy, reference and notes.
- `freshtrack_settings`: reads `alert_days`.
- `freshtrack_backup_snapshots`: reads the snapshot and created timestamp.
- RPC names called by client: `freshtrack_receive_batch(p_batch)`, `freshtrack_issue_stock(p_item_name,p_unit,p_quantity,p_policy,p_issue_date,p_reference,p_notes)`, `freshtrack_adjust_stock(p_batch_id,p_action,p_quantity,p_notes)`, `freshtrack_set_alert_days(p_alert_days)`, `freshtrack_archive_batch(p_batch_id)`, `freshtrack_replace_inventory(p_batches,p_movements,p_alert_days)`, `freshtrack_clear_inventory(p_confirmation)`.

### Read-only live Supabase schema evidence (18 Dec 2026)

The live catalog was queried read-only and compared to the draft replay fixture. It reports four FreshTrack tables with 34 columns; quantities and cost use `numeric(15,3)`, date fields are SQL `date`, and timestamps are `timestamp with time zone`. The tables have 27 declared primary/foreign/check constraints, 10 indexes, RLS enabled but not forced, and one authenticated owner-scoped SELECT policy per table. Authenticated has SELECT-only direct table access; writes use RPCs. There are two update-timestamp triggers and 10 FreshTrack functions; nine RPCs are SECURITY DEFINER with an empty `search_path`, while the update trigger helper is not SECURITY DEFINER. Function-source fingerprints match the fixture byte-for-byte for six functions and after whitespace/comment normalization for four, with no executable SQL difference found on review.

The observed RPC signatures are those listed above plus `freshtrack_update_batch(p_batch_id,p_batch)` and internal `freshtrack_preserve_snapshot()`. Live migration history has 12 versions, but this checkout only contains five SQL files; seven historical definitions remain absent. The current evidence supersedes the earlier note that schema queries were unavailable. These are read-only metadata/function findings, not a full schema-only export, a complete migration reconstruction, or proof of Supabase/PostgreSQL behavioral parity. The data model below remains a proposal, not adopted DDL.

## Target relational concepts (proposal only)

| Entity | Key attributes / invariants |
|---|---|
| `organizations` | Stable tenant/customer; active status, timezone, created/updated metadata. |
| `locations` | Belongs to organization; business address/timezone as needed; no cross-organization foreign keys. |
| `organization_memberships` | `user_id`, `organization_id`, role owner/manager/staff, status, optional scoped location grants; unique active membership rules. |
| `products` | Organization/catalog scope, stable internal ID, optional SKU/GTIN, name/category, base unit and explicit conversion policy. Avoid silently equating strings or incompatible units. |
| `suppliers` | Organization, contact data, status and external identifier; access and retention restricted. |
| `purchase_orders` / lines | Supplier/location, status and lead time; ordered quantities separate from stock on hand; minimum order quantities and delivery dates. |
| `inventory_batches` | Organization/location/product, lot/batch code, received and expiry dates, remaining/projected quantity, source receipt, safety status and optimistic version. Unique keys scoped by organization/product/lot according to operator policy. |
| `inventory_movements` | Append-only event: tenant/location/batch, type, exact unit delta, actor, server timestamp, business event date, reason/reference, idempotency key, source. Corrections are compensating events, not edits. |
| `inventory_projection` | Optional derived balance/cache; must reconcile to sum of movements and never be the only audit record. |
| `recommendations` | Type, item/location, candidate batch IDs, eligible quantity, rules/model version, generation time, input snapshot/assumptions, explanation, expiry/hold gates, user accepted/rejected and reason. |
| `waste_events` | Batch, quantity, unit, cost basis, classification, cause, actor/approver, timestamp; backed by movement. |
| `surplus_handover` | Eligible stock, recipient verification, approval, quantity, temperature/handling checks if mandated, pickup and receipt confirmation. No unsafe stock. |
| `import_jobs` | Tenant, source fingerprint, schema version, status, row-level results, operator and idempotency; prevent repeated file uploads from duplicating stock. |

## Invariants to encode in database transactions

1. `quantity_delta` uses exact numeric precision and must map to a product's canonical unit. Do not use floating-point arithmetic for stock balances.
2. Every stock mutation belongs to one organization and location, and authorization is checked against the authenticated user's membership inside the transaction.
3. Active issue quantity cannot make a batch negative; eligible batches require received date <= business issue date <= expiry date and an allowed safety status.
4. FEFO deterministic order is `(expiry_date, received_date, batch_id)`; batch eligibility is a separate hard predicate, never an ML score.
5. Issue result (lines, fulfilled, shortfall) and all movement rows commit atomically with the balance/projection.
6. Request retry with same idempotency key/request hash returns original committed result; same key with changed payload is rejected.
7. Stock in, issue, adjustment, waste, quarantine, recall, expiry write-off, and restoration are distinguishable, attributable, and auditable.
8. Expired/quarantined/recalled inventory cannot be allocated, recommended for use, sale, or donation.
9. Only one compatible unit is allocated; conversions are explicit, reviewed and deterministic.
10. Tenant foreign keys and row-level policies prevent accidental cross-tenant joins/updates, including through RPC and restore.

## Time and amount semantics

Expiry is a local business **date**, not an instant. Store the business location timezone and evaluate date boundaries consistently; document `expiry_date` meaning from the operator's packaging rules. Store server audit timestamps in UTC. Keep received date distinct from database creation time. Use numeric `quantity` with configured scale and a unit; define rounding per unit, reject values that round to zero, and report requested, allocated and shortfall with the same precision.

## Migration and reconciliation requirements

Before adopting this model: obtain a private schema-only export, compare it with existing remote state and the five tracked migrations; resolve the seven missing migration source versions described in the existing audit; replay on a disposable database; preserve existing RPC signatures through compatibility wrappers where needed. Do not put production data or secrets in Git. Never reset linked production to discover schema.