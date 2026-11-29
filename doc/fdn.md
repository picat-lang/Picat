# The transparent native multicore FD solver — the `fdn` engine

The `experimental` branch compiles a **native C++ search engine for CP
models** (<a href="../emu/fdn.c" target="_blank" rel="noopener noreferrer">emu/fdn.c</a>, <a href="../emu/fdn.h" target="_blank" rel="noopener noreferrer">emu/fdn.h</a>, <a href="../emu/fdn_solver.cpp" target="_blank" rel="noopener noreferrer">emu/fdn_solver.cpp</a>) into the
binary. Every cp `solve/1,2` checks the constraint network that is live
at that moment: if it is fully supported, the whole search runs
natively on all cores and the solutions come back in exactly the base
interpreter's own order (including the exact `backtracks` count);
anything else falls back to Picat's own labeling, unchanged. Programs
run unchanged — this is a *transparent* engine.

**The detailed guide is the example-folder README:**
<a href="../exs/fd_native_mt/README.md" target="_blank" rel="noopener noreferrer">exs/fd_native_mt/README.md</a> — the
supported propagators table, the labeling heuristics, branch and
bound, limits and known differences, the benchmark suite and the
reference numbers. This page is the summary.

## Summary

- <a href="../emu/fdn_hook.pi" target="_blank" rel="noopener noreferrer">emu/fdn_hook.pi</a> ships next to the executable and is loaded at
  start-up; a bare cp `solve` inside `count_all` is counted natively,
  in parallel, without handing solutions to Picat (only the number
  goes back).
- Supported propagators include the linear sums (`#=`, `#>=`, `#=<`,
  `sum`) with Picat's own propagation pass, `all_different`/
  `all_distinct` (forward checking + Hall check + channelling on
  permutations), `element`, reification (`B <=> X=c`, ...),
  entailment, `global_cardinality` (via the gcc decomposition), lex
  chains, fixed-divisor `div`/`mod`, and more (the full table in the
  README above).
- Labeling: heuristics `leftmost`, `ff`, `min`, `max`, `ff_min`,
  `ff_max`, `ffd`, `degree`, `constr`, `ffc`, `rand_var`; value
  strategies `up`, `down`, `updown`, `split`, `reverse_split`,
  `rand_val`; reorderings `backward`, `inout`, `forward`. Branch and
  bound: `$min(O)`, `$max(O)`, `$minimize(O)`, `$maximize(O)`.
- Anything unsupported (e.g. a multiply constraint `X*Y #= Z` in some
  positions, or `#\/` over non-reified operands) falls back to
  Picat's labeling — the results are identical, only slower.

## Build, run, test

```sh
cd emu && make -f Makefile.linux64 -j8 picat FDN_ARCH=-mpopcnt
cd .. && emu/picat exs/cp/queens.pi        # any cp program (hook off - the default)
FDN=1 emu/picat exs/cp/queens.pi           # opt in to the native fd solver
sh exs/fd_native_mt/run_bench.sh           # the benchmark suite
```

`FDN_ARCH=-mpopcnt` is for x86_64; omit it on other platforms.

## Environment variables

| variable | effect |
|---|---|
| `FDN` unset or `0` | hook off — exactly the base interpreter (the default) |
| `FDN=1` | opt in to the native fd solver |
| `FDN_MAXVAR=n` | cap on the network's variables and frames above which the native path is refused and Picat's own labeling runs (default 200000; `0` = no cap) |
| `FDN_COUNT=0` | no native `count_all` (solutions through Picat again) |
| `FDN_THREADS=n` | threads per search (default `min(cores, 64)`) |
| `FDN_VERBOSE=1` | per-solve report on stderr: native search (size) or the fallback reason |
| `FDN_SPAWN=n` | start the thread pool after n nodes (default 20000) |
| `FDN_HOOK=path` | override the location of `fdn_hook.pi` |

## Reference speedups

Measured against the stock Picat 3.9#12 binary (re-verify against the
current stock 4.0 for up-to-date figures): queens-15 with `count_all`
**71x**, kakuro solved 1000 times **33x** (single-threaded — posting
cost), pigeon 13/12 **>28x** (the stock binary does not finish in
300 s), weighted 14-queens branch and bound **9.5x** (native B&B; the
option lists `$min(O)`, `updown`, `split`, `ffc` all went native).

## Test

<a href="../test/fdn_speedup.sh" target="_blank" rel="noopener noreferrer">test/fdn_speedup.sh</a> benchmarks FDN=1 vs FDN=0 over every example
that imports cp/cp2; <a href="../test/fdn_sweep.sh" target="_blank" rel="noopener noreferrer">test/fdn_sweep.sh</a> and <a href="../test/fdn_exs.sh" target="_blank" rel="noopener noreferrer">test/fdn_exs.sh</a> sweep
the example sets for transparency (identical solutions and counts with
the hook on and off).
