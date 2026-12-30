# ML experiment report — readiness status

**Status as of 18 December 2026:** no forecasting model or real-data experiment is implemented or verified in this repository. This report records that absence rather than inventing a score.

## Evidence reviewed

- `PROJECT_SPEC.md` defines forecasting/ML as an explicit non-goal of the frozen academic C11 project.
- `README.md` says datasets/benchmarks are synthetic and do not establish real waste reduction.
- Current source tree contains C11 benchmark/simulation CSVs, but no sales ingestion pipeline, pandas/polars project, LightGBM/XGBoost dependency, forecast model, evaluation split or production forecast endpoint.
- No consented operational sales or stock-movement dataset/pilot record was found.

## Results

| Item | Result |
|---|---|
| Real historical demand dataset | None verified |
| Forecast horizons | Not evaluated |
| Seasonal-naive baseline | Not implemented/evaluated |
| Moving average / exponential smoothing | Not implemented/evaluated |
| LightGBM / XGBoost | Not implemented/evaluated |
| Rolling time-based validation | None |
| MAE / RMSE / WAPE / intermittent-demand metric | None |
| Data leakage assessment | Not applicable; no pipeline/model |
| Production recommendation quality | No claim supported |
| Synthetic simulation | Present for FEFO/FIFO policy and structures, not demand forecasting; do not label it model accuracy |

## Proposed experiment protocol (future, contingent on permitted data)

1. Obtain written business permission and define data minimization, retention, access, deletion and timezone/unit semantics. Do not use customer data in CI or public artifacts.
2. Assemble daily product/location demand from actual issued/sold quantities and stock movement history. Separate lost sales/stockouts from true zero demand. Record promotions, closures, holidays, lead time and missingness when reliably available.
3. Validate event ordering and data lineage, late-arriving records, stockout censoring and inventory reconciliation before modeling. Keep records chronologically ordered.
4. Establish baselines: seasonal naïve when a supported seasonal cycle exists; otherwise naïve/last-period, rolling mean and exponential smoothing. Evaluate intermittent demand separately and include zero-demand cases.
5. Use rolling-origin validation with temporal cutoffs and leakage-safe feature creation. Hold out the most recent contiguous period; tune only within earlier folds. Do not random-split time rows.
6. Compare LightGBM/XGBoost only if sample size/features and operating need justify them. Keep a model only if it beats the relevant baseline across appropriate rolling folds and products, not just one aggregate score.
7. Report MAE, RMSE and WAPE with exact aggregation and zero-denominator behavior; include per-product/segment distribution, interval coverage/calibration if uncertainty is shown, and failure cases. Do not report a single global percentage without exclusions.
8. Evaluate practical horizons (candidate 7/14/30 days) using business lead-time needs. Store model version, training data window, features, cutoff, metric definitions and predictions for audit.
9. Convert forecast into advisory replenishment quantities using usable non-expired/non-quarantined stock, incoming purchase orders, supplier lead time, safety stock and MOQ. Apply safety constraints after any model output.
10. Shadow-test first. Measure acceptance/rejection and reason; never automatically purchase or recommend unsafe stock without explicit approval.

## Experiment data governance

Use synthetic fixtures only for unit and pipeline tests, clearly named synthetic. Keep raw real data access-controlled outside Git and delete/export according to pilot terms. No synthetic benchmark or FEFO/FIFO simulation result is an ML metric or customer outcome.