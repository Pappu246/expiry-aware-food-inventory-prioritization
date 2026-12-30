# Known limitations and explicit non-claims

**As of:** 18 December 2026. This list is based on source/docs and the production verification caveats in `CURRENT_STATE_AUDIT.md`.

## Product and data

- Current product began as an academic C11 DSA prototype with a deliberately frozen scope (`PROJECT_SPEC.md`). It is not yet a unified real-world inventory platform.
- C11 command-line app, local JSON website, client-only showcase and FreshTrack Cloud maintain separate data and do not synchronize.
- Cloud account scope is not equivalent to organization/location multi-tenancy. Approved owner/manager/staff defaults exist for an isolated prototype only; no production org roles or location data are enabled. Suppliers, purchase orders, barcode/QR intake, offline sync conflict workflow and tested backup restore are not established.
- Current FreshTrack UI directly calls Supabase PostgREST/RPC. A read-only follow-up verified selected live catalog metadata, RLS/ACL/function metadata and source fingerprints against a reconstructed fixture; this is not a canonical schema-only export or proof of full Supabase/PostgreSQL behavior parity.
- The tracked Supabase migration set is incomplete relative to the live migration ledger: five SQL files checked in vs 12 applied versions recorded, seven historical source files missing. The reconstructed snapshot plus five tracked migrations replays in PGlite, but a migration-only clean install does not.
- A later read-only service/catalog check reported healthy/successful results, superseding the earlier generic health-probe failures. This does not establish ongoing availability or validate production workflows.
- Current Vercel primary deployment metadata is READY at the audited source SHA, but no fresh public HTTP/login/CRUD smoke test was completed. The FreshTrack alternate alias belongs to a separate legacy Vercel project despite docs that say both URLs resolve to one deployment.
- Vercel project settings indicate preview deployments disabled; PR preview verification must not be assumed.

## Safety and operations

- The app uses recorded label/date/quantity data; it does not certify food safety, verify labels, evaluate storage/temperature history, allergens, packaging integrity, recall status, or local donation law.
- Expiry-only rules are not a substitute for human handling procedures. No use, sale or donation recommendation should be made for expired, quarantined or recalled food.
- Existing prototypes have different unit/precision behavior: C11 uses integer quantities; local Node website uses decimal quantities. Cross-app data interchange is not safe without explicit product/unit normalization.
- Local file-backed apps are single-operator tools. They have no authenticated remote access; do not expose them to a public network. Local JSON backups are not a verified managed-database backup/restore plan.
- User sessions in FreshTrack are stored in browser localStorage in current source. CSP does not remove token theft risk from a compromised same-origin client/device.
- No formal penetration test, independent security review, organization-level RLS test, concurrent stock load test, database recovery test or dependency scan is evidenced in CI.

## Evidence and claims

- Existing C11 structure benchmark and FEFO/FIFO policy experiment datasets are synthetic or historical controlled runs. They do not represent deployed product latency, operating stock or measured waste reduction.
- No sales history, forecast, model evaluation, ML accuracy metric or real-data recommendation is present.
- The local-only website now presents a review-first FEFO “Use first” queue for eligible stock, but it does not track whether a prompt was accepted, food was actually used, or waste was prevented. The queue is not integrated with FreshTrack Cloud and is not food-safety or donation advice.
- No permitted pilot, baseline measurement, comparison group, recommendation acceptance/rejection data, real food waste/stockout outcome or causal impact estimate is recorded.
- No forecast or impact claim may be made until real authorized data, defensible evaluation and documented limitations exist.

## Implementation boundaries

- Preserve `src/engine.c`, `include/fefo/engine.h`, the linear oracle, FIFO baseline, benchmark protocol and existing CI checks. No giant rewrite is justified.
- Do not modify production schema, migration history, account data, deployment aliases or secrets as a workaround for these limitations without a reviewed plan and explicit approval.
- Roadmap items describe future acceptance criteria, not features that are complete.