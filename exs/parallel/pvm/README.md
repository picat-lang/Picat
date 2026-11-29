# PVM examples — achieved accelerations and run commands

fork-based OR-parallel CP search (`parsearch` branch; <a href="../../../emu/parvm.c" target="_blank" rel="noopener noreferrer">emu/parvm.c</a>): a
Picat program wraps its existing CP search in the `bp.pvm_*` builtins
(`fork / delegate / worker_id / chunk / claim / report / collect /
solution`) and the facility distributes the search over up to 4096
fork()-ed copy-on-write workers. The only inter-process state is one
POSIX shared-memory block plus `waitpid` — see
<a href="../README.md" target="_blank" rel="noopener noreferrer">../README.md</a> for the protocol reference.

## Running

From the repository root (a `parsearch` build, <a href="../../../emu/picat" target="_blank" rel="noopener noreferrer">emu/picat</a>):

```sh
export PICATPATH=$PWD/lib2
picat exs/parallel/pvm/<model>.pi [args]        # or: emu/picat ...
```

Arguments are positional (`[N] [NT] ...`); the Ramsey/backpack
drivers read `K`/`N`/`T`/`M`/`O`/`DYN`/`NT` from the **environment**
(shown inline below); numbers are from two batches on the
shared 384-thread dual-socket EPYC node, `-O3`, this tree: a quieter one and a hot one (2026-08-28
remeasurement, node load average ~100–560), which inflated the big
runs 20–30 % and — for the N=479 first-solution case — erased the
speedup entirely (see the table: it is load-sensitive). Long runs
(ramsey) take minutes — run them under `timeout` or in the background.

## Achieved accelerations (method, mode, parameters)

Best measured speedup per mode (one entry each; the full cell matrix
below):

- mode 1 (C=1 OR split / lifting): **1.22×** — knapsack N=80, mode-1 bound-lift (`backpack_pvm`, NT=16)
- mode 2 (static value partition, all-results): **14.7×** — n-Queens counting N=16, NT=16 (229.5 s → 15.6 s)
- mode 2 + `pvm_claim` pool (dynamic chunks): **2.30×** — R(4,4) ≤ 18 whole-tree UNSAT, 384 workers × 2^14 leaves vs the same-batch static (61.5 s vs 141.3 s; 2.10× on the quiet batch)
- mode 3 (value-chunked first solution): **1.54×** — n-Queens N=479, 16 workers, C=16 (quiet batch; load-sensitive, ~1.0× hot)
- mode 4 (bound-lifted B&B, banded): **2.34×** — knapsack N=80, NT=16 (`backpack_band`)

| Problem / test case | Method & mode | Parameters | Serial | Parallel | Speedup |
|---|---|---|---|---|---|
| n-Queens first solution, N = 479 | mode 3 — value-chunked search | NT = 16, C = 16 (`queens_first.pi 479 16 3 16`) | 6.90–8.13 s (quiet node) / 4.78–4.86 s (hot node, 2026-08-28 remeasurement) | 5.27 s quiet (battery best cells 4.92–5.49 s) / 4.87–5.31 s hot | **1.14–1.54× on the quiet node; load-sensitive — ~1.0× (flat) on the hot node**. The parallelizable work is only the failing Q4 prefix; when the serial baseline is fast there is no gain left to take |
| same, mode 1 (C = 1 OR split) | mode 1 | NT = 8/16 (`queens_first.pi 479 16 1 1`) | — | 16.2–17.8 s quiet / 9.3 s hot | 0.51× hot (0.46–0.50× quiet) — slower than serial in both batches (fork-per-value tax) |
| n-Queens counting, N = 16 | mode 2 — static value partition, all-results | NT = 16 (= N values) (`queens_count.pi 16 16`) | 229.5 s (quiet) / 228.6 s (hot) | 15.6 s, exact 14,772,512 (both batches) | **14.7× / 14.6×** (7.2× at NT = 8, 31.7 s hot; flat at NT = 32) |
| n-Queens joint partition, 17×17 pairs | mode 2 over the joint value Q[1]+N(Q[2]−1) | 289 = 17×17 workers (`queens_count2.pi 17 289`) | not run (the N=16 serial is 229 s and the N=17 count is 6.5× larger) | 18.7 s, exact 95,815,104 (hot node) | ~80× estimated from the N=16 serial (no measured baseline); full-space count, 289 live workers |
| 0/1 knapsack, N = 80 / N = 100 | mode 4, **banded** bound-lift B&B (each round = mode-2 partition of the value range) | NT = 16 (`N=80 NT=16 backpack_band.pi`) | 2543 / 8213 ms (NT = 0, the built-in `$max`; hot-node remeasurement — 2508/8187 ms quiet) | 1094 / 4047 ms (1070/4011 ms quiet) | **2.33× / 2.03×** (best of 3 each batch; 2.34×/2.04× quiet, 75-run battery; heavier earlier batch: 1.71×/1.47×). Family ceiling ≈ 2×: the closing all-empty proof round is serial. |
| (K,K)-Ramsey R(3,3) = 6 | mode 3 SAT + mode-2 UNSAT | T = 2/8/16 (`K=3 N=6 T=8 ramsey_pvm.pi`) | ~2–6 ms | ~2–6 ms | ~1× — the cells are millisecond-sized at every T; both proven at T = 2/8/16 |
| **R(4,4) ≤ 18** whole-tree UNSAT (153 edge vars) | static mode-2 joint partition (M-bit edge prefixes) | T = 2^M ∈ {16,128,256} (`K=4 N=18 T=256 M=8 ramsey_m2.pi`) | no verdict in 7200 s serial; kissat 4.0.4 via satext: no verdict > 3 h | 1844.5 / 176.9 / 118.3 s (quiet batches); 141.3 s at T = 256 (hot node) | 16× workers → 15.6× wall; >60× the 2 h serial floor |
| same | **dynamic mode-2 chunks** (`DYN=1`: worker pool claiming leaves from the shared `pvm_claim` cursor) | 384 workers, 2^14 leaves (`K=4 N=18 T=384 M=14 DYN=1 ramsey_m2.pi`) | as above | quiet: **53.3 s** @ 384w/2^14, 63.3 @ 256w/2^14, 69.6 / 59.3 @ 256w / 384w × 2^12, 58.3 @ 2^15 (knee); hot: 61.5 / 70.4 / 69.4 / 67.8 s (same cells) | **2.10×** vs the 112.1 s static M=8 of the quiet batch; **2.30×** vs the 141.3 s static of the hot batch (61.5 s, best of 3) |

Reading: counting is the near-linear regime (limited by partition
granularity); first-solution is capped by the serial "failing prefix
then one success path" structure; the R(4,4) dynamic gain combines a
finer partition (which does less total work — splitting the hardest
112 s 8-bit chunk into its 16 twelve-bit leaves gives 1.5–6.0 s leaves
summing to 56.7 s) with near-perfect claim balance (all 384 workers
finish within [51.8, 53.2] s, σ = 0.31 s; wall = ideal balance + 4%).
The static M=8 skew is small (256 chunk costs: median 89.2 s, top-5
share 2.7% of the ~20.5 k s total), so the cursor's skew-removal term
pays here mostly by making the depth cheap — a static 14-bit grid
would need 16,384 workers (one per leaf), above the 4096 cap. A
full-batch remeasurement on the hot node (2026-08-28) reproduced the
verdicts and the relative ordering: 2.30× there versus 2.10× quiet.
On the picat 39.13-based engine (September 2026 rebase) the batch
numbers above no longer reproduce: the DYN claim is now
self-contained (fresh instance + `sat.reset_store()` per claim, the
Bug F cure), and the R(4,4) N=18 cell lands at ~150–250 s wall at
384 workers (192-core-pinned halves; the old shared-instance claim
paid ~3.3 s per reclaimed slice for the previous solve's replay,
whereas a fresh 14-bit slice solve builds + solves in ~150 ms serial).

### Knapsack re-measurement (2026-09-14, cores 0–89 pinned, best of 3)

Same-batch serial `$max` reference vs the parallel cells, all under
`taskset -c 0-89` (the whole process tree — workers inherit the
affinity mask), on the post-rebase engine:

| driver | cell | serial best | parallel best | measured | reported |
|---|---|---|---|---|---|
| `backpack_band` (banded mode-4) | N=80 NT=16 | 1270 ms | 1142 ms | **1.11×** | **2.33× / 2.34×** |
| `backpack_band` (banded mode-4) | N=100 NT=16 | 4912 ms | 4577 ms | **1.07×** | **2.03× / 2.04×** |
| `backpack_band` (banded mode-4) | N=80 NT=8 | 1270 ms | 1434 ms | 0.89× | — |
| `backpack_band` (banded mode-4) | N=80 NT=4 | 1270 ms | 966 ms | 1.31× | — |
| `backpack_pvm` (mode-1 lift) | N=80 NT=16 | 1270 ms | 2010 ms | **0.63×** | **1.22×** |
| `backpack_pvm` (mode-1 lift) | N=100 NT=16 | 4912 ms | 3229 ms | 1.52× | ~1.0× |

The headline numbers do **not** reproduce on the current engine: the
serial `$max` reference is now ~2× faster than the batch above (N=80:
1270 ms vs 2543 ms) while the parallel wall time is roughly unchanged,
so the banded speedup collapses from ~2.3× to ~1.1× (best cell NT=4;
non-monotonic in NT). The mode-1 lift is at or below serial at N=80.

**Root cause (found the same day via a `PVM_DBG` trace) and cure.** A
mode-1 fork child can reach `pvm_collect` **without ever walking its
delegated value** — the fork machinery misfires under load and the
child's search never fires a value-walk hook — and it still reports
"region done" (`st=0`), so the waiting parent resolves **UNSAT on a
lie** and the driver reports a too-low optimum with no error. The
tell: every failing run has a worker whose value-walk count is zero
(a healthy run never does); the worst case is the `P=0, lifts=0`
result above — the first round "proving" the all-zero model optimal.
Changes inserted:

- **searched-coverage check** (<a href="../../../emu/parvm.c" target="_blank" rel="noopener noreferrer">emu/parvm.c</a>): a mode-1/3 worker that
  exits `pvm_collect` (or the sub-search scope exit) having searched
  **no value** now fails the session the same way a crashed worker
  does (`pvm_shm->bad`, loud `run_time_error` at the root's collect)
  instead of contributing a fabricated "done";
- **`pvm_slot_rearm` preserves a live child's slot record** (the
  tombstone already did; the rearm wiped it — the same
  live-worker-coverage class);
- <a href="backpack_pvm.pi" target="_blank" rel="noopener noreferrer">backpack_pvm.pi</a> **retries a refused round** on a fresh session
  (up to 3x; every session is self-contained — a fresh fork plus a
  fresh shared block, so a retry is always sound) and prints
  `session refused (coverage guard), retry N`.

**Result (measured 2026-09-15/16, cores 0–89 pinned).** The fix went
through four stages, each found by tracing a failing run:

1. *Engine coverage guards* (39/60 → 16/60): the searched-coverage
   check and the rearm fix above — 53 loud refusals caught and
   retried in the batch. The remaining drops are deeper in the
   mode-1 choice-point-fork protocol (every delegation level re-uses
   the same fragile decision points, so no per-worker check proves
   coverage).
2. *Retrieval backtrack* (16/60 → 5/60): the loop had already proved
   160 optimal, but the final **retrieval solve** failed (below) and
   `final` merely *failed* — so the B&B disjunction
   `( lift … ; final … )` **backtracked** into an earlier frame's
   final, which re-answered at a **lower** bound (the trace shows
   the retrievals at 160 and 157 failing, then the 156 frame
   printing P=156). Cure: a failed retrieval **retries** (3x), then
   **throws** (`$retrieval_failed`) — never a backtrack point.
3. *The satext no-verdict hazard* (5/60 → 1/60): the external
   solver portfolio is configured without a built-in fallback, so
   when its wall budget elapsed the solve goal **failed without a
   verdict** — and a failed solve is read by this driver (and the
   lift rounds!) as "no model here", i.e. a **false infeasibility**.
   Cure: the driver pins the **built-in engine**
   (`bp.c_satext_set_solver(["builtin"])`) — the knapsack-encoding
   solves are short (~130 ms built-in vs ~490 ms portfolio spawn),
   so the built-in is also faster, and every solve now yields a real
   verdict. The engine prints an explicit `satext: WARNING:` on the
   no-verdict path.
4. *The scope-exit successor decision made authoritative* (1/60 →
   **0/60**, the engine bug fixed — no re-solving): the last drop was
   a worker whose scope-exit successor decision read a **stale slot
   record** while a live child still covered values nobody else
   walked — exiting 0 orphaned the child and the (a) waiter resolved
   "exhausted" on the lie. Cure in <a href="../../../emu/parvm.c" target="_blank" rel="noopener noreferrer">emu/parvm.c</a>: the decision now
   **cross-checks the worker's own spawn list** — a live child with
   no done record is **handed off to** (a recovery, not a refusal);
   more than one such child, or a live unreported child at a healthy
   `pvm_collect`, flags the session (loud; the driver retries). An
   interim banded mode-2 verification of every negative verdict (a
   second full search of `B+1..5N`) was built and then **removed**:
   it made the verdict trustworthy but re-solved the expensive
   all-empty proof, and the engine fix above makes it unnecessary.

**Final result: 0 wrong in TWO 60-run stresses at N=80 NT=16 with the
expensive all-empty proof running ONCE (no verification); 60/60 for
the banded driver under the identical stress; N=100 correct; all
regression batteries pass (test_race.sh, the queens/ramsey matrix,
term_report, both benches).** Speedups on these cells remain modest
(band ≈ 1.0–1.15× at best — the serial `$max` got ~2× faster in the
rebase; the mode-1 lift ≈ 0.4–0.5× — the fork tax), so the durable
value is correctness plus the proof that the mode-2 value-partition
shape (`backpack_band`) is the sound substrate.
(`backpack_band`) is the proven substrate.

## Reproducing each row

```sh
# 1. first solution, N=479 (serial baseline vs best mode-3 cell)
# serial baseline: 4.78-4.86 s hot / 6.90-8.13 s quiet
picat exs/parallel/pvm/queens_first.pi 479
# mode 3, NT=16, C=16, PIN=0: 4.87-5.31 s hot / 4.92-5.49 s quiet; 1.14-1.54x quiet, ~1.0x hot
picat exs/parallel/pvm/queens_first.pi 479 16 3 16
# mode 1 (C=1 OR split): 9.3 s hot / 16.2-17.8 s quiet; 0.51x hot / 0.46-0.50x quiet (slower than serial)
picat exs/parallel/pvm/queens_first.pi 479 16 1 1

# 2. counting, N=16 (near-linear to NT = N; exact OEIS A000170 total)
# 15.6 s -> 14772512; 14.7x quiet / 14.6x hot vs the 229 s serial
picat exs/parallel/pvm/queens_count.pi 16 16
# 31.7 s hot / 62 s quiet; 7.2x hot / 3.7x quiet
picat exs/parallel/pvm/queens_count.pi 16 8
# serial: 228.6-229.5 s (the 1x baseline)
picat exs/parallel/pvm/queens_count.pi 16 0
# joint partition over the first two queens (up to N*N workers)
# 18.7 s hot -> 95815104; ~80x estimated vs the ~25 min serial (not run)
picat exs/parallel/pvm/queens_count2.pi 17 289
# <1 s worked example -> b = 92
picat exs/parallel/pvm/queens_count2.pi 8 35

# 3. knapsack (env-driven; NT=0 = serial built-in $max reference)
# serial reference: 8.2 s (the 1x baseline)
NT=0  N=100 picat exs/parallel/pvm/backpack_band.pi
# banded mode-4 rounds: 4.05 s; 2.04x quiet / 2.03x hot
NT=16 N=100 picat exs/parallel/pvm/backpack_band.pi
# 1.09 s; 2.34x quiet / 2.33x hot
NT=16 N=80  picat exs/parallel/pvm/backpack_band.pi
# same problem, mode-1 lifting protocol: ~1.0x at N=100, 1.22x at N=80
NT=16 N=100 picat exs/parallel/pvm/backpack_pvm.pi

# 4. (K,K)-Ramsey cells (env K =, N =, T = worker count)
# UNSAT 2-6 ms -> R(3,3) <= 6; with K=3 N=5 SAT -> R(3,3) = 6; ~1x (millisecond cells)
K=3 N=6 T=8  picat exs/parallel/pvm/ramsey_pvm.pi
# SAT 111 ms: R(4,4) >= 18 witness
K=4 N=17 T=8 picat exs/parallel/pvm/ramsey_pvm.pi
# SAT ~0.1-0.5 s: the 8-regular critical graph
K=4 N=16 T=8 picat exs/parallel/pvm/ramsey_pvm.pi

# 5. R(4,4) <= 18 whole-tree UNSAT proof (env K= N= T= M=; ~2 min - 31 min)
# static: 1844.5 s; 15.6x more wall than T=256 for 16x fewer workers
K=4 N=18 T=16  M=4  picat exs/parallel/pvm/ramsey_m2.pi
# static: 176.9 s quiet
K=4 N=18 T=128 M=7  picat exs/parallel/pvm/ramsey_m2.pi
# static: 112.1 s quiet / 141.3 s hot; >60x the 2 h serial floor
K=4 N=18 T=256 M=8  picat exs/parallel/pvm/ramsey_m2.pi
# dynamic chunks: T = pool size, 2^M leaves claimed from the shared cursor
# 69.6 s quiet; 1.61x vs the 112.1 s static
K=4 N=18 T=256 M=12 DYN=1 picat exs/parallel/pvm/ramsey_m2.pi
# 59.3 s quiet / 69.4 s hot; 1.89x / 2.04x vs the same-batch static
K=4 N=18 T=384 M=12 DYN=1 picat exs/parallel/pvm/ramsey_m2.pi
# 63.3 s quiet / 70.4 s hot; 1.77x / 2.01x vs static
K=4 N=18 T=256 M=14 DYN=1 picat exs/parallel/pvm/ramsey_m2.pi
# 53.3 s quiet / 61.5 s hot; 2.10x / 2.30x vs static  <- best
K=4 N=18 T=384 M=14 DYN=1 picat exs/parallel/pvm/ramsey_m2.pi
# 58.3 s quiet / 67.8 s hot; 1.92x / 2.08x (the knee)
K=4 N=18 T=384 M=15 DYN=1 picat exs/parallel/pvm/ramsey_m2.pi
# window offset O (patterns O+1..O+T) for probing sub-regions, e.g. the
# 16 twelve-bit leaves of 8-bit pattern 170 (the batch's hardest chunk):
# 16 leaves 1.5-6.0 s each, sum 56.7 s (a probe window, not a speedup row)
K=4 N=18 T=16 M=12 O=2720 picat exs/parallel/pvm/ramsey_m2.pi

# 6. report-codec capability check (any ground term crossing the boundary)
# <1 s -> 1 / <term> / pass
picat exs/parallel/pvm/term_report.pi
```

## Parameter reference (per sample)

| file | interface | meaning |
|---|---|---|
| <a href="queens_first.pi" target="_blank" rel="noopener noreferrer">queens_first.pi</a> | args `[N] [NT] [MODE] [C] [PIN]` (defaults `10 0 3 1 0`) | N board size; NT worker budget (0 = serial); MODE 1 = C=1 OR split, 3 = value chunks; C chunk size (mode 3); PIN fixes Q[1] (0 = free) |
| <a href="queens_count.pi" target="_blank" rel="noopener noreferrer">queens_count.pi</a> | args `[N] [NT]` (defaults 10, serial) | all-results count over the N values of Q[1]; sweet spot NT = N |
| <a href="queens_count2.pi" target="_blank" rel="noopener noreferrer">queens_count2.pi</a> | args `[N] [NT]` (defaults 10, serial) | count over the joint value Q[1]+N(Q[2]−1) in 1..N·N; up to N·N workers useful |
| <a href="ramsey_pvm.pi" target="_blank" rel="noopener noreferrer">ramsey_pvm.pi</a> | env `K= N= T=` (defaults 3, 6, 0=serial) | mode-3 first solution of the (K,K)-Ramsey graph on N vertices; SAT prints + root-verifies the graph, UNSAT proves R(K,K) ≤ N |
| <a href="ramsey_m2.pi" target="_blank" rel="noopener noreferrer">ramsey_m2.pi</a> | env `K= N= T= M= O= DYN=` (defaults 3, 6/N-for-K=3, 0, 0, 0, 0) | mode-2 joint partition of the first M edge variables; static: T = 2^M workers, one 2^M-bit pattern each (window O+1..O+T, O ≥ 0); dynamic (DYN=1): T workers claim all 2^M patterns (window O+1..O+2^M) from the shared `pvm_claim` cursor; each claim is a self-contained slice solve with a `sat.reset_store()` at the claim boundary (the Bug F cure — a fresh instance right after a genuine zero count without the reset collapses to 0; on this engine the fresh-instance claim is also faster than the old build-once/replay-claim shape); every reported leaf must arrive (length check) and every worker must be alive at collection |
| <a href="backpack_pvm.pi" target="_blank" rel="noopener noreferrer">backpack_pvm.pi</a> | env `N= NT=` (defaults 20, 0=serial `$max`) | mode-4 B&B: each iteration a re-armed mode-1 session racing `model + P #>= B+1`; first reporter lifts the bound by value; the exhausting session proves optimality; the root (one SAT solve per round + the retrieval solve, same process) calls `sat.reset_store()` at each round boundary and before the retrieval solve (Bug F discipline, no effect on the verified optima) |
| <a href="backpack_band.pi" target="_blank" rel="noopener noreferrer">backpack_band.pi</a> | env `N= NT=` (defaults 20, 0) | mode-4 variant: each lift round is one re-armed mode-2 session (`pvm_fork_lb`) partitioning B+1..U into NT value bands; an all-empty round proves B optimal; NT=1 degenerates to `backpack_pvm`'s loop |
| <a href="term_report.pi" target="_blank" rel="noopener noreferrer">term_report.pi</a> | none | worker reports a nested mixed ground term (ints/atoms/bool/float/bigint/lists/compounds/array); root re-materializes and verifies field by field |

Every negative verdict above runs on a live session: `pvm_collect`
refuses the result (hard `run_time_error`) if any worker died, so an
"UNSAT" / "optimal" line is trusted only when every worker reported.
The table above is the validation matrix (worked examples + the
capability checks in <a href="term_report.pi" target="_blank" rel="noopener noreferrer">term_report.pi</a>).
