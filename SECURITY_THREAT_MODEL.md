# Security threat model — initial baseline

**Scope:** current FreshTrack static browser UI, Supabase Auth/PostgREST/RPC/database and `delete-account` Edge Function; local C/Node applications; proposed organization/location expansion. This is a source-based threat model, not a penetration test. A read-only follow-up verified selected live catalog/RLS/ACL/function metadata and source fingerprints, but there is no canonical schema-only export or proof of full behavior parity; see `CURRENT_STATE_AUDIT.md`. The new organization/location SQL remains a disposable draft, not deployed.

## Assets and trust boundaries

**Assets:** inventory/batch quantities and expiry dates; supplier/cost fields; movement and backup records; user identities/sessions; organization membership/roles (future); account deletion; service-role key; OAuth configuration; audit and pilot data.

**Actors:** anonymous internet users; authenticated ordinary account; inventory staff; managers; organization owners; malicious tenant; compromised browser/device; Supabase/Vercel operator; support/admin; external OAuth provider.

**Boundaries:** browser ↔ Supabase Auth; browser ↔ PostgREST/RPC; Supabase Edge Function ↔ Auth Admin API; Vercel static hosting; local loopback servers/files; future data pipeline and external recipients.

## Existing controls observed in source/config

- `freshtrack-app/vercel.json`: CSP, `X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`, `Permissions-Policy`; CSP connects to the configured Supabase host and does not allow arbitrary script sources.
- `freshtrack-app/app.js`: calls Supabase with publishable key and bearer session; UI has error handling, session refresh and client-side validation; database writes use named RPC calls. Session data is persisted to `localStorage` (residual risk).
- `supabase/migrations/20261207181855_least_privilege_freshtrack_data_api_grants.sql`: revokes direct write privileges from anon/authenticated for four named tables and sets default table/function/sequence privileges. `20261207182259...` revokes anon table access. Applied status today is not verified; repository migration audit is dated 8 Dec.
- `20261013083930_add_user_scoped_inventory_clear.sql`: `freshtrack_clear_inventory` checks `auth.uid()`, requires `CLEAR`, deletes only the caller's rows, revokes public/anon execute and grants authenticated execute. A later migration sets its search path empty.
- `supabase/functions/delete-account/index.ts`: source validates origin, POST method, bearer token via `auth.getUser`, recent `auth_time`, explicit `DELETE` confirmation; service key is read server-side only. Edge listing shows active function `delete-account`, verify_jwt true, version 3; exact deployed source equality is unverified.
- `website/server.js` / `website/README.md`: local app refuses non-loopback bind; write origin check, request body ceiling and serialized in-process mutation queue; no authentication, explicitly not for public exposure.
- C app and local stores: file backups and input validation; not a tenant/network boundary.

The isolated organization/location PGlite prototypes now cover tenant/location checks, owner/manager/staff access boundaries, receive/issue, FEFO safety exclusions, shortfall, actor attribution, direct-write denial, idempotency replay, manager-only adjustments/write-offs and zero-stock archive. This is not a Supabase-compatible integration run. Concurrency/oversell, write-failure rollback, complete staff read/issue matrix, grants on production roles, revocation timing, and independent security review remain open.

## Threats and tests required before production expansion

| Threat | Scenario | Required prevention / evidence |
|---|---|---|
| Cross-tenant IDOR | User changes an ID, organization ID or RPC args to read/update another customer's rows | Derive actor from JWT; RLS for every tenant table; no user-supplied ownership trust; two-user integration tests for SELECT/INSERT/UPDATE/DELETE and RPC. |
| Privilege escalation | Staff call admin, restore, clear, archive or owner RPC directly | Role checks in DB; deny by default; grant only required RPCs; test all roles and direct REST paths. |
| Oversell / TOCTOU | Two devices issue the same available batch concurrently | One transaction with deterministic row locking, quantity checks and invariant tests under load. |
| Replay / duplicate receipt | Client retry after timeout sends same issue/receive twice | Unique idempotency key scoped to tenant/operation plus request hash; return original result; test dropped-response replay. |
| SQL/RPC injection or unsafe SECURITY DEFINER | Dynamic SQL, unsafe search path or broad definer grants | Review every function body, fixed/empty search_path, schema-qualified references, minimal EXECUTE, parameterized SQL; static/DB tests. |
| Stored/reflected XSS | Imported CSV/notes render attacker HTML, steal localStorage token | Escape untrusted strings in DOM; no unsafe script sources; test malicious strings in all fields/CSV/backup; consider HttpOnly session storage. |
| CSRF / confused deputy | Cross-site requests use ambient session or permissive origin | Current bearer header reduces ambient-cookie CSRF, but verify all endpoints, CORS, OAuth callback and Edge Function origin behavior; never treat CORS as authorization. |
| Credential leakage | Publish service role/DB/OAuth secret into `config.js`, logs or repository | Browser only publishable key; secret scanning; no values in docs/logs; provider secrets scoped to server; rotation plan. |
| Account deletion abuse | Stolen session permanently deletes account | JWT validation, fresh auth, explicit confirmation, rate limits/monitoring, clear user warning and tested idempotent result. |
| Resource exhaustion | Large REST page/import/restore or abusive login consumes DB/function resources | Hard input size/count limits on server, pagination caps, auth rate controls, request timeouts, monitoring. |
| Unsafe stock recommendation | Expired/held/recalled batch appears in consume/donation list | DB eligibility predicate is authoritative; hard-block status independent of model/UI; adversarial test at every RPC path. |
| Log/data exfiltration | Cost/stock data appears in CI output or diagnostics | Redact, least-privilege support, retention and export policy, no production inventory fixtures in test logs. |
| Backup corruption/restore | Malicious or stale backup overwrites tenant inventory/history | Parse and validate server-side, tenant scoping, transaction, pre-restore snapshot, approval, integrity check and recovery rehearsal. |
| Offline synchronization conflict | Stale mobile client overwrites newer count | Version/ETag or event-based operations; conflict queue and human resolution; no blind last-write-wins. |
| Local workstation exposure | Anyone with machine access reads JSON/CSV inventory; same-origin writes | Document workstation/file permissions; local-only server; filesystem encryption/backup policy; do not expose to LAN/public. |

## Security test plan

1. Build disposable Supabase/Postgres environment from reviewed migrations; inspect actual grants, RLS, function owner/security mode/search path and triggers.
2. Create two tenants/two users with owner/manager/staff roles; run positive/negative table and RPC tests including guessed identifiers and caller-supplied user IDs.
3. Test concurrent double-issue, duplicate idempotency key, stale version, expired date boundary, quarantined/recall state and rollback on movement insert failure.
4. Fuzz/validate JSON, CSV, date, decimal/unit, large body, invalid enums and malformed backup inputs.
5. Check CORS and OAuth redirect allowlists; verify Edge Function deployed hash against reviewed source without exposing secret material.
6. Run dependency scan, secret scan, accessibility/XSS/browser tests and rate/load testing; validate account deletion and retention with dedicated disposable accounts only.
7. Rehearse point-in-time or documented backup restore in isolated environment and record RPO/RTO achieved.

## Residual / open items

- No formal STRIDE review sign-off, current live RLS inspection, penetration test, external dependency scan, WAF/rate limit verification, backup restore evidence, incident plan, retention schedule or cross-tenant test exists in the current CI.
- A later read-only Supabase health/catalog check succeeded, superseding earlier generic health-probe failures; this is point-in-time evidence only, not an availability commitment or proof that all workflows are healthy.
- Supabase auth settings returned a sensitive provider-config object during inspection; no secret value was copied into repository files or this report. Treat auth configuration responses as confidential and restrict future output to allowlisted non-secret fields.