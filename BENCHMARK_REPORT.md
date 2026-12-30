# Benchmark report — preserved C11 results

**Status:** historical, synthetic C11 prototype measurements; not a production load test. Source evidence: `BENCHMARK_PROTOCOL.md`, `structure_benchmark_summary.csv`, `policy_experiment_summary.csv`, `structure_operation_counts.csv`, and `CI_VERIFICATION.md`. Local verification date: 18 December 2026.

## Current code verification

Local tests on audited source passed: engine 13/13 groups, allocation-failure 14/14, app smoke six grouped scenarios, ASan/UBSan 13/13, website 29/29, FreshTrack UI 24/24 and showcase 4/4. `make operations` ran with fixed workload settings during audit; it updated one tracked export file, which was restored immediately. No new timing benchmark was run in this audit.

## Existing structure benchmark snapshot

The repository's checked-in `structure_benchmark_summary.csv` records seven measured trials after warm-up, with 200 selection/removal operations and synthetic batches. Values below are the recorded median selection/removal times; ratio is recorded linear/heap median. They are **not** current hardware guarantees or real-world application latency.

| Batches | Heap FEFO median (ms) | Linear FEFO median (ms) | Recorded ratio |
|---:|---:|---:|---:|
| 1,000 | 0.012589 | 0.750717 | 59.63× |
| 5,000 | 0.025648 | 4.072688 | 158.79× |
| 10,000 | 0.049976 | 8.701863 | 174.12× |
| 50,000 | 0.071268 | 43.746393 | 613.83× |
| 100,000 | 0.110357 | 89.848805 | 814.16× |

Protocol says data creation and structure build are outside selection timer, one warm-up and seven measured trials, and equality checked separately. These numbers are in the repository artifacts; the audit did not rerun their timing procedure or independently validate the historical runner/hardware record. High ratios at large `n` are expected for this extraction-only workload, but operation counters and build costs matter too.

## Existing FEFO/FIFO policy experiment

`policy_experiment_summary.csv` records synthetic 35-day runs with 10 seeds at 1k/5k/10k batches and total demand/supply ratios 0.5/0.8/1.0. For instance, the 1k/0.5 scenario reports mean expired quantities 1460.6 (FEFO) and 1726.8 (FIFO) over generated traces. These are synthetic simulator outputs, not measured business waste, and they do not prove FEFO improves every situation. The file also documents cases where expired/shortfall behavior differs by workload. Do not use as savings claims.

## Limitations and missing measurements

- No real-business dataset, batch event replay, or production traffic profile.
- No p95/p99 latency, concurrent-client, DB/RPC, end-to-end user workflow, saturation, or error-rate benchmark.
- C extraction timing is microbenchmark-style and excludes persistence, UI, authentication and network/database costs.
- Existing metrics emphasize medians and synthetic sizes; production sizing and tail latency are unknown.
- No full FEFO differential against the live Supabase implementation because RPC SQL/schema is unverified.
- The CSV files are repository files and may encode a prior release/toolchain; do not infer they were produced by the current audit environment.

## Future benchmark acceptance

1. Preserve the C11 benchmark/reference.
2. Define realistic receipt/issue/correction mixtures and batch counts with a pilot operator; scrub data and label synthetic/real explicitly.
3. Compare C oracle and DB transaction behavior; test p50/p95/p99 response latency, throughput, conflict/retry and allocation invariants at stated concurrency.
4. Keep warm-up and measurement, include environment, seed, compiler/runtime, database version/config, and raw trial data.
5. Include failed trials and confidence intervals/distribution; separate application performance from policy outcomes.
6. Run load only against isolated staging/test resources with rollback and cost safeguards.