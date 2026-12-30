# Feature gap analysis

**As of:** 18 December 2026. Evidence references are repository paths or current verification recorded in `CURRENT_STATE_AUDIT.md`. Status: **Present** means code exists; **Partial** means some workflow exists but not the business guarantee; **Absent** means no evidence of implementation; **Unverified** means current production evidence could not be obtained.

| Requirement | Current evidence | Gap / next acceptance condition | Status |
|---|---|---|---|
| C11 correctness reference | `src/engine.c`, `include/fefo/engine.h`, `tests/test_main.c`; heap/linear differential and expiry boundary | Preserve unchanged as golden reference; add differential cases when production model evolves | Present |
| Existing single-user batch CRUD | `src/inventory_app.c`, `website/`, `freshtrack-app/app.js` | Implement one durable, authoritative cloud ledger; current apps have independent stores and different rules/units | Partial |
| Organizations and locations | Current cloud RPC/UI is user-scoped; `supabase/migrations/20261013083930_add_user_scoped_inventory_clear.sql` references `auth.uid()` | Add organization, location, membership and scoped roles without conflating users with tenants | Absent |
| Roles (owner/manager/staff) | No membership/role implementation in tracked UI/schema migrations | Enforce authorization server-side and in RLS/RPC; matrix tests required | Absent |
| Product catalogue and units | Local website item/category/unit fields; FreshTrack batch item/unit fields | Canonical product table, conversion rules and dimensional validation; prevent unsafe cross-unit allocation | Partial |
| Batch and expiry records | Present in local apps and cloud UI; C model in `FoodBatch` | Production-level constraints, timezone policy, traceability and source reconciliation | Partial |
| Suppliers and purchase orders | Supplier text field only in local apps; no order workflow | Supplier entities, lead time, minimum order quantities and inbound receipt records | Absent |
| Stock movements/audit | Local append log; cloud UI displays movements and uses RPCs | Verify DB transaction/immutability, actor, before/after quantities, idempotency, corrections, retention and tenant scoping | Partial / unverified |
| Transactional stock mutations | Cloud RPC calls shown in `freshtrack-app/app.js`; SQL bodies not checked in source; direct DB read timed out | Review SQL locking/isolation/constraints and test concurrent issue/receipt; exactly-once idempotency keys | Unverified |
| Correct deterministic FEFO | C comparator and local website comparator order by expiry then received then ID; tests exist | Align production SQL tie-break and expiry eligibility to same contract; test differential against C | Present locally; cloud unverified |
| Partial allocation and shortfall | C result and local website allocation model; UI calls `freshtrack_issue_stock` | Validate under transaction and races; persist demand/shortfall events, not only client result | Partial |
| Expiry / low-stock alerts | Threshold and dashboard in current apps | Per location/product rules, alert delivery schedule/acknowledgement/escalation and measurable alert delivery | Partial |
| Recall/quarantine | No implementation in reviewed model/UI | Quarantine blocks issue/recommendation, tracks reason/authority/hold and release audit | Absent |
| Barcode/QR | No scanner integration; not in `freshtrack-app` tracked assets | Add keyboard-wedge/manual fallback, permissions, duplicate check and offline-safe workflow | Absent |
| CSV import/export | Local apps and cloud export/backup workflows | Per-row validation summary, atomic import, mapping preview, idempotent replay and tenant guard | Partial |
| Backup/restore | Local app snapshots; cloud JSON backup/restore UI with server RPC | Verify DB snapshots/PITR, restore rehearsal and row/audit integrity; current cloud RPC not proven | Partial / unverified |
| Database migration reproducibility | `supabase/migrations/` has 5 files; prior audit reports 12 applied and 7 missing | Establish reviewed schema baseline; clean replay and schema parity CI | High-priority gap |
| RLS/tenant isolation | Migration files revoke table writes to API roles; prior audit reported user-scoped SELECT policies | Current policies unavailable due Supabase query timeout; no cross-user integration test | Unverified / critical |
| Rate limits / abuse controls | Supabase auth has provider-level configured limits; no app/API rate limiter in source | Validate operational limits and add endpoint-level abuse control if direct RPC exposure warrants it | Partial |
| Offline / sync conflict handling | Local-only apps; cloud app requires network and shows network errors | Queue versioned writes, explicit conflict UX, no silent replay; or explicitly declare online-only MVP | Absent |
| Demand sales history | No sales ingestion or demand data pipeline in repository | Obtain consented pilot export, data quality contracts and source-of-truth mapping | Absent |
| Forecasting / replenishment | No model, training, rolling backtest or ML report | Baselines first, time-based validation and leakage controls; ML only after data sufficiency | Absent |
| Surplus/donation workflow | No recipient/eligibility/hand-over flow | Safety eligibility, expiry/quarantine hard blocks, approval and signed handover evidence | Absent |
| Waste and cost outcomes | Synthetic FEFO/FIFO simulation only | Capture reason/quantity/value in operational movements; pilot baseline/comparison before claims | Absent for real operations |
| Multi-language/mobile UX | FreshTrack has Hindi/English, responsive CSS and Easy Mode contracts | Validate on real low-end devices/networks with staff; translations remain current | Partial |
| CI security / integration | `.github/workflows/ci.yml` has C/JS tests and static header checks | Add disposable DB migration/RLS/RPC/concurrency tests, dependency scanning, e2e and preview verification | Partial |
| Deployment verification | Vercel metadata indicates primary READY; alternate alias separate legacy project; no current HTTP smoke | Correct docs and safe alias plan; verify both URLs after approved release | Partial |
| Pilot / measured impact | No consented pilot data or report | Explicit permission, baseline, evaluation, acceptance/rejection reasons, analysis and caveats | Absent |

## Prioritization

1. **Schema/migration recovery and read-only production verification** (critical prerequisite; see audit). Do not alter production in this step.
2. **Cloud security and transaction contract tests** after schema is known: two-user isolation, RPC authorization, concurrency, duplicate/retry behavior, and expired/quarantined hard blocks.
3. **Foundation model design**: organization/location/membership plus products/batches/immutable movements, additive migrations and compatibility plan. Not before current schema parity.
4. **Operational UX improvements** (import, receiving, count adjustments, alerts, barcode, offline strategy) against validated data contract.
5. **Data capture, forecasting, surplus/waste and pilot**, only when real authorized data and workflow owners exist.

The smallest first implementation should be a schema/replay test package with evidence, not a rewrite or a production migration.