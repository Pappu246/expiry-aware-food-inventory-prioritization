# Presentation and Viva Preparation

## Project identity

**Expiry-Aware Food Inventory Prioritization Engine Using Data Structures**

The academic core is a dependency-free C11 implementation. It contains:
- A custom binary Min-Heap for FEFO (First Expire, First Out).
- An open-addressing hash table for batch-ID lookup and duplicate-ID rejection.
- An independent linear-scan FEFO implementation for correctness and performance comparison.
- A separate FIFO baseline for stock-rotation policy experiments.

The local Node.js website and deployed FreshTrack cloud UI are separate applications and data stores. Do not claim that the cloud UI uses the C11 Min-Heap or that the apps synchronize their records.

## Suggested opening (about 60–90 seconds)

“Good morning ma’am. My project is an Expiry-Aware Food Inventory Prioritization Engine using Data Structures.

The problem is that food batches may arrive at different times and have different expiry dates. If stock is issued only by arrival order, an earlier-expiring batch can remain unused while a later-expiring batch is consumed. My project applies FEFO — First Expire, First Out — to prioritize the batch that expires first.

I implemented the core engine in C11 using a custom binary Min-Heap. I also use a hash table for batch-ID lookup and duplicate detection. To validate the heap, I compare it with an independent linear-scan implementation using the same FEFO ordering. Separately, I compare FEFO with FIFO under identical simulated arrivals and demand.

The main contribution is not a claim that a new data structure was invented. It is the implementation, correctness validation and controlled comparison of these data structures and stock-rotation policies. All benchmark and policy results are synthetic, so I do not present them as measured real-world food-waste savings.”

## Suggested demonstration sequence (3–5 minutes)

1. **Problem:** explain why arrival order and expiry order can differ.
2. **Data structure:** open `src/engine.c`; show the comparator and heap operations. The deterministic priority key is expiry day, received day, then lexicographical batch ID.
3. **Live FEFO example:** run `.\.demo.ps1 -Quick` from the repository root, or use the FEFO demo shown by the script. Explain partial allocation and shortfall.
4. **Structure experiment:** show `structure_benchmark_summary.csv`. Explain that Heap FEFO and Linear FEFO use the same priority rule; the experiment isolates selection/removal performance.
5. **Policy experiment:** show `policy_experiment_summary.csv`. Explain that FEFO and FIFO replay the same immutable arrival and demand trace.
6. **Validation:** mention tests and CI. Close with the scope boundary: synthetic workload, recorded dates only, no food-safety certification.

## Verified results to quote

### Experiment A — data-structure effect

- Batch sizes: 1,000; 5,000; 10,000; 50,000; 100,000.
- Operations per trial: 200 selection/removal operations.
- Timing: one warm-up, then seven measured trials; median reported.
- At 100,000 batches, selection/removal median:
  - Heap FEFO: **0.110357 ms**
  - Linear FEFO: **89.848805 ms**
  - Linear/Heap ratio: **814.16×** for this timed selection/removal section.

**Important qualification:** structure construction is timed separately. Do not call 814.16× an end-to-end application speedup. At 100,000 batches the heap build median is about 8.57 ms and linear-list build median about 7.38 ms. The measured advantage is in the repeated selection/removal section.

The separate operation-count run at 100,000 batches records 6,268 heap selection comparisons versus 19,979,900 linear-scan comparisons for the 200 operations. Operation counting is separate from timing so instrumentation does not contaminate wall-clock measurements.

### Experiment B — policy effect

- Batch sizes: 1,000; 5,000; 10,000.
- Ten seeds, 35-day horizon, target demand/supply ratios 0.50, 0.80 and 1.00.
- The same immutable arrival and demand trace is replayed against independent FEFO and FIFO states.
- The experiment exports 180 raw policy rows and 18 summary groups.

For 10,000 batches at the 0.80 target ratio, the ten-seed mean values are:
- Mean expired quantity: **266.8 FEFO** vs **5,821.7 FIFO**.
- Mean fulfilled quantity: **43,300.8 for both**.
- Mean shortfall: **592.9 for both**.

This is a result from the declared synthetic workload, not a guarantee that FEFO always produces less waste or a measurement from a real canteen.

## Viva questions and strong answers

### 1. What is FEFO, and how is it different from FIFO?

FEFO issues the eligible batch with the earliest expiry date. FIFO issues the oldest received batch. They can choose different batches when receipt order and expiry order do not match.

### 2. Why did you choose a Min-Heap?

The engine repeatedly needs the smallest expiry-priority key. A Min-Heap is designed to expose the minimum efficiently: peek-min is O(1), insertion is O(log n), and extract-min is O(log n). A linear scan needs O(n) comparisons to find the minimum.

### 3. What is the heap's priority order?

Expiry day ascending, then received day ascending, then batch ID lexicographically ascending. The final tie-break makes the result deterministic when dates are equal.

### 4. Why is a hash table needed as well?

The heap is for priority selection, not fast lookup by ID. The open-addressing hash table maps batch IDs to the same batch objects and helps detect duplicate IDs. Lookup is expected O(1) on average, although worst-case collisions can make it O(n).

### 5. Why compare Heap FEFO with Linear FEFO?

Both implement the same FEFO ordering. Comparing them isolates the data-structure choice rather than comparing two different stock policies. The linear-scan version also acts as an independent correctness reference for the heap's selected IDs.

### 6. Why compare FEFO with FIFO separately?

That experiment studies the effect of the stock-rotation policy, not just data-structure speed. Both strategies receive the same batches, arrivals, dates and demand events.

### 7. How do you handle equal expiry dates?

The received date is the second key. If that is also equal, batch ID is the final lexicographical tie-break. This avoids relying on heap stability.

### 8. What happens when a request is larger than one batch?

The engine takes the smaller of the batch's available quantity and the remaining request. If the batch becomes empty, it is marked exhausted and removed; allocation continues with the next eligible batch. Any remaining unmet request is returned as a shortfall.

### 9. Is a batch expired on its expiry date?

In this prototype, a batch remains eligible on its expiry date and is considered expired only when today is later than the expiry date. This is a documented simulation boundary, not a food-safety judgment.

### 10. How do you ensure the comparison is fair?

For the policy experiment, one immutable event trace is generated and replayed against separate FEFO and FIFO states. Demand is not changed based on earlier results. The day order is arrivals, expiry accounting/removal, then demand. Waste is accounted with shared logic.

### 11. Why use synthetic data?

It makes the experiment reproducible, controlled and independent of private operational records. It also means the results must not be presented as real-world measurements. A real deployment study would need actual inventory data and appropriate validation.

### 12. What does 814.16× mean?

For 100,000 synthetic batches and 200 selection/removal operations, the measured median selection/removal time of Linear FEFO was 814.16 times the Heap FEFO time. Build time is measured separately, so this is not an end-to-end speedup or a universal guarantee.

### 13. Does FEFO always reduce expired stock?

No. Its effect depends on expiry distribution, arrival order, demand and the simulation horizon. The experiment shows what happened under the documented synthetic scenarios, not a universal theorem about every inventory.

### 14. What are the limitations?

The core model uses recorded dates and quantities. It does not track temperature history, opened packaging, allergens, recalls, handling practices or legal food-safety status. It is a prioritization prototype, not a food-safety certification system.

### 15. Why did you not use Machine Learning?

The core decision is deterministic: among eligible batches, select the one with the earliest expiry. A Min-Heap directly fits that requirement. ML would be unnecessary unless the scope expanded to forecasting or uncertain demand, which this project does not claim to solve.

### 16. What is the FIFO implementation's complexity?

The FIFO policy baseline uses an arrival-ordered dynamic array. Removing from the front shifts remaining pointers, and expiry filtering scans/compacts the array, so those operations can be O(n). It is used for policy outcome comparison, not as a claim of an optimized FIFO queue.

### 17. How did you test correctness and memory handling?

The repository has engine regression tests, differential heap-vs-linear checks, edge cases, allocation-failure injection and AddressSanitizer/UndefinedBehaviorSanitizer coverage. The latest verified C11 CI run passed all workflow steps.

### 18. What would you improve next?

A next research step would be to validate with a real, privacy-safe inventory dataset and measure operational outcomes with staff. Product extensions could include barcode input or multi-item inventory, but those would require a broader data model and separate validation.

## If asked about the deployed FreshTrack UI

Use this distinction:

“The C11 engine is the core DSA implementation and the source of the heap benchmark. FreshTrack is a separate account-based UI with Supabase authentication and database-backed inventory workflows. It is an optional practical interface, not a web wrapper around the C11 Min-Heap.”

For a technical security question, state only what is verified: RLS is enabled on all four inventory tables; anonymous direct table access is revoked; authenticated clients have read access but no direct write/table-maintenance privileges; writes go through authenticated owner-scoped RPC functions. The database advisor still reports eight authenticated-callable SECURITY DEFINER RPC warnings and leaked-password protection disabled. Do not claim zero security warnings or perfect security.

A separate repository maintenance item remains: the remote database records 12 applied migration versions, while only five migration SQL files are currently tracked. This does not mean the current production app is down, but it does mean a clean database rebuild from the repository has not yet been proven. Do not claim migration replay is complete.

## What not to claim

- Do not say the Min-Heap runs the FreshTrack cloud allocator.
- Do not say the local website and C11 app share a database.
- Do not call synthetic simulation results actual food-waste savings.
- Do not say the project certifies food safety.
- Do not describe the 814.16× timed-section result as a universal or end-to-end speedup.
- Do not claim all deployment/migration risks are closed.
