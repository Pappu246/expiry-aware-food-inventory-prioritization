# Live Demonstration Guide (Windows + VS Code)

Project: **Expiry-Aware Food Inventory Prioritization Engine Using Data Structures**

## What the academic project is

The main academic contribution is the dependency-free C11 research engine:

- Custom array-backed binary Min-Heap for FEFO selection.
- Open-addressing hash table for batch-ID lookup and duplicate-ID rejection.
- Independent unsorted linear-scan FEFO baseline for differential correctness and performance comparison.
- Separate FIFO policy baseline for controlled stock-rotation experiments.

The repository also contains two separate user-interface projects: a local-first Node.js inventory website and the account-based FreshTrack cloud UI. These are separate implementations and data stores; neither uses the C11 engine's Min-Heap benchmark as its allocator, and their records do not automatically synchronize with the C11 app. Present the C11 engine first for a Data Structures and Algorithms evaluation. Show a UI only as an optional practical extension.

## Before the presentation

1. Open the repository folder `expiry-aware-food-inventory-prioritization` in VS Code.
2. Open Terminal → New Terminal and confirm the prompt is at the repository root.
3. Make sure GCC (or Clang) is installed and available on PATH.
4. Run the complete short demonstration once before class:

```powershell
.\\demo.ps1 -Quick
```

The quick run compiles the app, runs the normal tests and separate allocation-failure tests, shows the FEFO demonstration, and replays a 100-batch synthetic scenario. The C11 demonstration does not need an API key or a network connection.

For full evidence generation (the policy matrix and five-size benchmark), run:

```powershell
.\\demo.ps1
```

Run the full evidence generation before class, not for the first time in front of the faculty.

## Suggested 3–5 minute demonstration

1. **Problem:** batches can arrive in one order and expire in another. FIFO and FEFO can therefore choose different stock.
2. **Data structures:** open `src/engine.c` and `include/fefo/engine.h`. Show the heap comparator and explain the deterministic order: expiry day, received day, then batch ID. Briefly show the hash table used for batch-ID lookup.
3. **Live selection:** run the FEFO demo. Point out that the earliest-expiring eligible batch is selected, partial allocations are supported, and any shortfall is reported rather than hidden.
4. **Experiment A — data structure:** compare Heap FEFO with Linear FEFO. Both apply the same priority rule; only the structure changes. Show the selection/removal median and speedup table.
5. **Experiment B — policy:** compare FEFO with FIFO using the same immutable arrival and demand trace. Show expired quantity, fulfilled demand and shortfall.
6. **Correctness and limits:** mention the passing test/CI evidence, then state that the experiments use synthetic data and do not certify food safety or prove real-world food-waste savings.

## Results to quote accurately

- **Structure benchmark:** five sizes from 1,000 to 100,000 batches; 200 selection/removal operations per trial; one warm-up followed by seven measured trials; median times are reported.
- At **100,000 batches**, the measured selection/removal median was about **0.110 ms for Heap FEFO** and **89.849 ms for Linear FEFO**, a **814.16×** ratio for that timed section and workload.
- The build phase is measured separately. Do not describe 814.16× as an end-to-end application speedup.
- **Policy experiment:** 1,000, 5,000 and 10,000 batches; 10 seeds; 35-day horizon; target demand/supply ratios 0.50, 0.80 and 1.00; 180 raw policy rows and 18 summary groups.
- In the 10,000-batch, 0.80-ratio scenario, mean expired quantity was **266.8 under FEFO** and **5,821.7 under FIFO**. Mean fulfilled quantity and shortfall were the same in that scenario (**43,300.8 fulfilled; 592.9 shortfall**). This is a synthetic 10-seed result, not a measured real-canteen saving.

Use the CSVs in the repository as the source of truth:
- `structure_benchmark_summary.csv`
- `structure_operation_counts.csv`
- `policy_experiment_summary.csv`

## If the teacher asks about the UI

A precise answer is:

“The C11 engine is the core DSA and research implementation. The repository also has a separate local-first website and a deployed account-based FreshTrack cloud UI. They demonstrate practical workflows, but they are separate implementations; I do not claim that the cloud UI is running this C11 Min-Heap or that their inventories synchronize.”

The current production FreshTrack UI is available at:
- Primary: https://expiry-aware-food-inventory-priorit.vercel.app/
- Alternate: https://freshtrack-inventory.vercel.app/

Treat the cloud UI as an optional closing demonstration. Sign in before class and keep the C11 demonstration ready as the primary offline fallback. Do not make the whole presentation depend on a fresh OAuth login or network access.

## If a command fails

- **GCC/Clang not found:** install a C11 compiler and restart VS Code so its PATH is refreshed.
- **PowerShell blocks scripts:** use an approved terminal/policy for this local project. Do not weaken machine-wide execution policy just for the demo.
- **No internet in class:** run ` .\\demo.ps1 -Quick` before class and use the C11 demo. Its core build/tests do not need a network service.
- **Cloud UI login/network issue:** skip the optional cloud segment; continue with the C11 engine, test evidence and CSV results.

## Expected generated files

- `results/generated/policy_simulation.csv` — fixed-seed synthetic policy smoke scenario.
- `results/generated/policy_experiment_raw.csv` and `policy_experiment_summary.csv` — policy experiment data and summaries.
- `results/generated/structure_benchmark.csv` and `structure_benchmark_summary.csv` — five-size timing trials and summary.
- `results/generated/structure_operation_counts.csv` — instrumented operation counts collected separately from timing.

All simulation and benchmark results are synthetic. Do not claim that this prototype certifies food safety, tracks storage temperature, or demonstrates measured real-world food-waste reduction.
