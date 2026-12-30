# Pilot validation report — no pilot performed

**Status as of 18 December 2026:** no authorized pilot business, real operational data, baseline measurement or evaluation period is evidenced in this repository. No food-waste, cost savings, stockout, adoption or causal-impact result is claimed.

## Evidence reviewed

`PROJECT_SPEC.md` and `README.md` explicitly limit claims to controlled synthetic simulation and state that the prototype does not prove real-world waste reduction. No pilot consent/data-use agreement, raw sales/stock data, customer deployment runbook or outcome report was found.

## Readiness decision

**Not ready to claim or evaluate operational impact.** First resolve schema reproducibility/security and establish one reliable transaction ledger. A real business must explicitly consent to data use and workflow observation before inventory data is collected or used.

## Proposed pre-pilot protocol

- Identify a restaurant, hostel mess, grocery or other operation and obtain written permission from an authorized owner; separately approve data use and staff feedback collection.
- Select a location/product scope and define event semantics, units, date/time zone, stockout, waste, expired stock and purchase quantity before measurement.
- Baseline for a predeclared period that covers representative weekdays/seasonality (duration to be agreed with operator; no arbitrary success claim). Record existing stock reconciliation, waste quantity/reason/value, stockouts/unfilled demand, purchase quantities, data-entry time/error rate and labor/workflow.
- Define evaluation period and success criteria before deployment. Prefer a comparison location/product group or staggered rollout if feasible; document confounders, changes in staffing, menu, promotions, seasonality, supplier disruptions and policy.
- Train operators, run a limited shadow period, verify opening balance and compare stock records to physical counts. Establish stop conditions and manual fallback.
- Protect data: minimum necessary fields, pseudonymous organization identifiers, access controls, retention/deletion date, secure export, no public logs or Git commits.

## During pilot: required events

Record each receipt, issue, count correction, damage, expiry write-off, donation/sale/handover and relevant stockout; actor/time/location; quantity/unit; batch/expiry; system recommendation and explanation; accepted/rejected/overridden state and reason; data-entry correction/missingness; incidents; support tickets and staff feedback. Recommendations must remain advisory and food-safety checks authoritative.

## Outcome analysis

Report raw counts, denominators, missingness, data-entry error rates, user acceptance/rejection, changes in waste and stockouts, purchases and reconciliation accuracy by comparable product/time windows. Include uncertainty, operational context, non-adherence and adverse outcomes. A before/after difference alone does not establish causality. State whether evidence is observational or has a defensible comparator. Do not convert synthetic quantities or estimates into monetary savings.

## Pilot closeout and rollback

Export the authorized audit/stock data, reconcile against physical counts and the prior process, obtain operator sign-off, securely remove data at the agreed date, and document unresolved incidents. Roll back UI/service feature flags and preserve the business's prior workflow if safety, data integrity, access control, or staff burden fails predeclared stop criteria. No production database reset or restore is a pilot rollback mechanism.