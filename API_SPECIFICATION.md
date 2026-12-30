# API specification — observed contract and proposed boundary

**Status:** current section is derived from `freshtrack-app/app.js` call sites; server-side SQL behavior and live schema are not verified. Proposed paths are design notes, not endpoints currently implemented.

## Current FreshTrack browser-to-Supabase calls

The browser reads `window.FRESHTRACK_CONFIG` and sends `apikey` (publishable key) and `Authorization: Bearer <user session>` to Supabase Auth/PostgREST. No service-role key belongs in the browser.

### Reads observed

| Resource | Request observed | Notes |
|---|---|---|
| Batches | `GET /rest/v1/freshtrack_batches?select=*&order=expiry_date.asc,received_date.asc,batch_code.asc`, paginated with Range, page size 500 and client cap 250,000 | UI request contract only; server grants/RLS not freshly tested. |
| Movements | `GET /rest/v1/freshtrack_movements?select=*&order=created_at.desc&limit=80`; export uses paginated read | UI shows recent 80 and backup/export all records. |
| Settings | `GET /rest/v1/freshtrack_settings?select=alert_days&limit=1` | Tenant/account scoping must be enforced server-side. |
| Previous snapshot | `GET /rest/v1/freshtrack_backup_snapshots?select=snapshot,created_at&limit=1` | Returned snapshot should be owner-scoped; not live-tested. |

### Mutations observed

| RPC | Client request body keys | Intended result |
|---|---|---|
| `freshtrack_receive_batch` | `p_batch` | Receive a batch and corresponding movement. |
| `freshtrack_issue_stock` | `p_item_name`, `p_unit`, `p_quantity`, `p_policy`, `p_issue_date`, `p_reference`, `p_notes` | Allocate eligible batches by FEFO/FIFO, record allocation, fulfilled and shortfall. |
| `freshtrack_adjust_stock` | `p_batch_id`, `p_action`, `p_quantity`, `p_notes` | Adjust or write off selected batch. |
| `freshtrack_set_alert_days` | `p_alert_days` | Save alert window. |
| `freshtrack_archive_batch` | `p_batch_id` | Archive zero-quantity batch. |
| `freshtrack_replace_inventory` | `p_batches`, `p_movements`, `p_alert_days` | Validate, snapshot and replace current user's backup data. Client imposes file size 10 MiB, <=50,000 batches and <=250,000 movements; server must repeat validation. |
| `freshtrack_clear_inventory` | `p_confirmation: "CLEAR"` | Migration source explicitly scopes deletion to `auth.uid()` and requires exact confirmation; current applied state not confirmed. |

Client calls through `rpc()` POST and expects a non-2xx body with `message`/`details` for errors. The source shows UI validation and friendly error mapping but does not establish authoritative database checks. Do not call these production operations during tests without a dedicated approved test account/project.

## Proposed stable contract for next-generation APIs

Use a versioned route only if an API service is justified; otherwise equivalent versioned DB RPC contracts can be retained. Every mutation must operate atomically in Postgres and validate membership/role within transaction.

| Proposed endpoint | Purpose | Role / idempotency |
|---|---|---|
| `GET /v1/organizations/{orgId}/locations/{locationId}/inventory` | Paginated batches and projected balances | Authenticated member; org/location derived and checked server-side. |
| `POST /v1/organizations/{orgId}/locations/{locationId}/receipts` | Receive one or more batches against supplier/PO | Manager/staff as policy allows; required `Idempotency-Key`; atomic. |
| `POST /v1/organizations/{orgId}/locations/{locationId}/issues` | FEFO issue request | Authorized operator; server returns committed allocation lines and shortfall; no expired/held stock. |
| `POST /v1/organizations/{orgId}/locations/{locationId}/adjustments` | Count correction, damage, expiry or disposal | Reason required; manager approval for configured sensitive types; append-only event. |
| `GET /v1/.../actions?date=YYYY-MM-DD` | Explainable expiry/low-stock action list | Reads only; generated from deterministic safe rules. |
| `POST /v1/.../imports` / `GET /v1/imports/{jobId}` | Async/large CSV import if volume justifies it | Role protected, idempotent source fingerprint, row-level validation. |
| `GET /v1/.../movements` | Audit history with cursor pagination | Tenant-scoped; immutable events; no client-supplied owner filter trust. |
| `POST /v1/.../recommendations/{id}/decision` | Accept/reject and reason | Audited operator decision; does not silently change stock. |

## Contract requirements

- Auth: verify JWT issuer/audience/signature; never accept client `user_id`/tenant authority. Role/membership check on every route/RPC and in RLS.
- Validation: strict ISO date, positive exact decimal, known unit, enum allowlist, bounded strings/arrays/body size; server repeats all UI checks.
- Concurrency: transactional stock update with explicit locking and constraints; expose version/conflict details; safe retry via idempotency key.
- Errors: stable JSON `{code, message, requestId, details?}` with no SQL, token, secret or tenant data leakage. Use 400 invalid, 401 unauthenticated, 403 unauthorized, 404 not visible/not found, 409 conflict/duplicate/insufficient stock if business policy, 422 rule violation, 429 rate limit, 5xx retry only where documented.
- Pagination: cursor/keyset, maximum page size, deterministic ordering. Avoid unbounded `select=*` and unbounded full-account reads in normal UI.
- Audit: actor, organization/location, request ID and business reason recorded in same transaction as stock mutation.
- Safety: expired/quarantined/recalled statuses enforced at the database transaction layer. UI recommendation filters are not a control.
- Observability: redact PII and credentials; record latency/errors and idempotent replay without logging request bodies containing sensitive data.

## Verification needed

Fetch/review actual database function definitions, grants and RLS after Supabase access is working. Add OpenAPI/DB contract tests and two-tenant isolation tests. Existing UI regex/contract tests cannot establish live API behavior.