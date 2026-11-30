# test/ — regression sweeps for the experimental build

Scripts that test this build for regressions after changes. There are
three groups: the `exs` samples (in <a href="../exs" target="_blank" rel="noopener noreferrer">exs/</a> and <a href="../exs/fd_native_mt" target="_blank" rel="noopener noreferrer">exs/fd_native_mt/</a>), the
Hakan Kjellerstrand example tree (<a href="." target="_blank" rel="noopener noreferrer">test/</a>, this folder), and the webasm
build headless (<a href="../webasm/headless" target="_blank" rel="noopener noreferrer">webasm/headless/</a>).

Throughout: *this build* is the experimental picat (<a href="../emu/picat" target="_blank" rel="noopener noreferrer">emu/picat</a> after
`cd emu && make -f Makefile.linux64`); *the stock binary* is a release
picat binary (Picat 3.9#12), e.g. `STOCK_PICAT=/path/to/picat`; the *Hakan
tree* is a directory of `.pi` example programs, expected layout:
`*.pi` files at the root plus `ppl/` and `nn_hakank/` subdirectories
(2579 programs in the reference tree).

## 1. The exs sample suites (repo)

- `exs/deviation_check.sh [family ...]` — every `exs` sample (families
  default: cp sat mip smt planner euler debug) on this build and on the
  stock binary; reports `DIVERGES (exp fails)` — the regression class —
  plus stock-fails and output-differs cases. Library modules (no main)
  are skipped. Env: `STOCK_PICAT`, `SATEXT_COMPARE=1` (compare with the
  external-solver portfolio active on this build only).
- `exs/fd_native_mt/dev_check_312.sh [family ...]` — the fdn variant:
  every sample of the chosen families (default: cp debug euler
  fd_native_mt) on this build and on the stock binary, each side pinned
  to a dedicated group of free physical cores of one NUMA node; compares
  the normalized outputs, expects both sides to run and return 0, and
  reports the acceleration. Env: `STOCK_PICAT`, `GROUP` (cores per side,
  default 16), `TIMEOUT` (default 300 s).
- <a href="../exs/fd_native_mt/ext_check.sh" target="_blank" rel="noopener noreferrer">exs/fd_native_mt/ext_check.sh</a> — the external CP-SAT check
  (`FDN_EXTSOLVER=cp-sat`): every program of that folder must print the
  same output with and without the external server; the comparison is
  semantic (lines sorted, times and backtracks masked). Repo-only, no
  Hakan tree needed.
- <a href="pb_families_bench.sh" target="_blank" rel="noopener noreferrer">pb_families_bench.sh</a> — the five pb-advantage families
  (`exs/pb/php_card`, `pmodd`, `mchess`, `evencol`, `subsetcard`),
  each under all three solvers (import pb / cp / sat, swapped into
  temp copies): expects UNSAT everywhere, reports the wall time per
  run. Env: `PBSOL` (the roundingsat binary), `BOOST_LIB` (its boost
  runtime dir, exported as `LD_LIBRARY_PATH`), `FDN`, `TIMEOUT`
  (default 60 s), `PICAT`, `WORK` (the scratch dir for the swapped
  copies, default <a href="../scratch/pbfam" target="_blank" rel="noopener noreferrer">scratch/pbfam</a>). See <a href="../exs/pb/README.md" target="_blank" rel="noopener noreferrer">exs/pb/README.md</a> for the
  finding.

## 2. The Hakan tree sweeps (this folder)

All four sweep every `.pi` of the Hakan tree (root, `ppl/`,
`nn_hakank/`) and never touch the original tree: each side works on a
fresh writable copy with any `.qi` bytecode deleted first, so no build
ever shares compiled bytecode. The `pb` examples (<a href="../exs/pb" target="_blank" rel="noopener noreferrer">exs/pb</a>, which need
the `pb` module and an external PB solver) are swept too, single-sided
where the stock binary has no `pb`. Each script takes its trees and
binaries from environment variables with defaults for the reference
workspace; override `HAKAN`/`TARGET` (the Hakan tree), `STOCK_PICAT`,
`PBSOL` (the PB solver binary), `PICAT`/`BIN` (this build), `TIMEOUT`,
`TIMEOUT_PB`.

- `divergence_check.sh [light|detailed]` — sequential sweep, this build
  vs the stock binary, Hakan tree only. `light` (default) compares
  return codes; `detailed` also compares the outputs with
  timing/solver noise stripped. Verdicts: `DIVERGES (exp rc=N, stock
  rc=0)` is the regression class; `same (both timeout)` means raise
  `TIMEOUT` and re-run.
- `divergence_reverify.sh TIMEOUT <example.pi> ...` — re-verify the
  flaky candidates of a parallel sweep sequentially with a longer
  timeout (120 s) and an output comparison: the documented follow-up
  for timeout-based `DIVERGES` verdicts. Takes the example paths as
  printed by the sweep (`root/x.pi` = the tree root, `ppl/x.pi` = a
  subdirectory). Each side works on a fresh writable copy with `.qi`
  deleted (a unique per-invocation workdir under the scratch area, so
  no run shares bytecode and NFS stale-file locks cannot build up).
  Verdicts: `same`, `exp-slower` (the stock finished, this build timed
  out), `exp-fails`, `stock-fails`, `stock-timeout`, `both-fail`. Env:
  `EXP`, `STOCK_PICAT`, `HAKAN`, `WORK`.
- `divergence_parallel.sh [light|detailed] [JOBS]` — the same sweep
  through GNU parallel (`JOBS` in flight, default 32), plus the `pb`
  examples single-sided on this build. Needs GNU parallel and ≥90
  physical cores for the core pinning.
- `compile_check.sh [JOBS] [--bin PATH]` — compile+lint (`picat -c`)
  every `exs` example at high parallelism (default `JOBS=128`),
  verifying that the compiler/check mode still accepts all of them,
  including the native lambda syntax (`$lambda(...)`). The check mode
  compiles and lints without running and writes nothing, so the sweep
  is read-only and needs no private copies. Environments mirror
  <a href="fdn_exs.sh" target="_blank" rel="noopener noreferrer">fdn_exs.sh</a> (the `pb`/`satext` dirs get their `PICATPATH`/`PBSOL`;
  examples whose header documents `PICATPATH` compile from the repo
  root with `PICATPATH=lib2`; the rest use the preloaded lib). Known
  failures (reported as `KNOWN-FAIL`, not failing the exit code): the
  `udf_ops` family — a pre-existing lint false positive (the lint
  cannot resolve `udf.flatten` through the file's own redefined
  constraint-operator shims; the examples run fine). Env: `BIN`,
  `PBSOL`. Logs: <a href="../scratch/compile_check" target="_blank" rel="noopener noreferrer">scratch/compile_check/</a>.
- `integration_check.sh [JOBS] [flags]` — the full fdn-integration
  verification in one command, at high parallelism (default `JOBS=128`):
  rebuilds the fdn binary (fails on any warning or error from our
  files; the vendored kis_/espresso/fann sources are exempt), runs the
  quick checks in parallel (<a href="fp_check.sh" target="_blank" rel="noopener noreferrer">fp_check.sh</a>, <a href="udf_check.sh" target="_blank" rel="noopener noreferrer">udf_check.sh</a>,
  <a href="reif_globals_check.sh" target="_blank" rel="noopener noreferrer">reif_globals_check.sh</a>), the inline checks in parallel (the smoke
  test, the float formatting, the bv objective via
  <a href="integration/coins_grid_bv.pi" target="_blank" rel="noopener noreferrer">test/integration/coins_grid_bv.pi</a>, the planner family via
  <a href="../webasm/examples/planner_ricochet.pi" target="_blank" rel="noopener noreferrer">webasm/examples/planner_ricochet.pi</a>), then delegates to
  `fdn_exs.sh JOBS` and `divergence_parallel.sh light JOBS`. Flags:
  `--no-build`, `--skip-hakan`, `--skip-exs`, `--wasm` (also rebuilds
  the wasm and runs the headless compare), `--outdir=DIR` (default
  <a href="../scratch/integration" target="_blank" rel="noopener noreferrer">scratch/integration</a>). The sweep sweeps run at the 30 s/side
  timeout, so slow examples produce timeout candidates under load —
  the script reports them and points at <a href="divergence_reverify.sh" target="_blank" rel="noopener noreferrer">divergence_reverify.sh</a>;
  only the real-regression direction (this build errors while stock
  succeeds, outside the timeouts) fails the check. Env: `PICAT` (the
  build under test), `STOCK_PICAT`, `TARGET`, `TIMEOUT`.
- `fdn_sweep.sh [JOBS]` — the fdn transparency sweep: every Hakan
  example (plus `pb`) runs twice on the SAME binary, with the fdn hook
  (default) and with `FDN=0` (exactly the stock behavior); compares
  return codes and normalized outputs. Needs GNU parallel.
- `fdn_exs.sh [JOBS]` — the same fdn transparency sweep over all `exs`
  examples instead of the Hakan tree (the `pb` and `satext` examples run
  with their environments). Needs GNU parallel.
- `fdn_speedup.sh [JOBS]` — the FDN=1 vs FDN=0 wall-time benchmark over
  every example that imports cp or cp2 (exs/ root+cp+cp2 and the Hakan
  tree root+ppl+nn_hakank). Each side runs twice, the minimum kept (the
  first run's one-time .qi compile does not pollute the timing). Reports
  per-example times, the speedup (t_FDN0/t_FDN1) and flags every example
  where FDN=1 is slower. `FDN_THREADS=N` (in the environment) bounds the
  fdn's worker pool per process for batch runs; `TIMEOUT=N` (default 60)
  bounds one run. Needs GNU parallel.

Every script exits 0 only when there is no divergence (for the
transparency sweeps: no `RC-DIFFERS` and no `OUTPUT-DIFFERS`).

### Last verified results (reference workspace)

- Hakan tree, divergence sweep (detailed): no `DIVERGES`, the flaky
  candidates were re-verified sequentially with a 120 s timeout.
- Hakan tree, fdn transparency sweep: 3132/3132 identical
  (fdn-on vs `FDN=0`).
- exs, fdn transparency sweep: all families identical.

## 3. The webasm build headless (repo)

- `webasm/headless/run_pi.js <example.pi>` — one-shot runner: boots a
  fresh interpreter module (like a page load) and runs one `.pi` file
  under node, with timing.
- <a href="../webasm/headless/compare.py" target="_blank" rel="noopener noreferrer">webasm/headless/compare.py</a> — drives all 100 packed examples on both
  the native build (<a href="../emu/picat" target="_blank" rel="noopener noreferrer">emu/picat</a>) and the wasm build, prints the
  comparison and dumps a CSV (<a href="../webasm/headless/results.csv" target="_blank" rel="noopener noreferrer">webasm/headless/results.csv</a>).

Prerequisites: `cd webasm && make` (→ `dist/`: picat.js, picat.wasm,
picat.data) and `cd emu && make -f Makefile.linux64`; node and python3
(stdlib only) on `PATH`. The wasm build must be rebuilt after C changes
or the comparison tests a stale `dist/`.

## 4. Which suite to run after what

| change | suites to run |
|---|---|
| fdn C code (<a href="../emu/fdn.c" target="_blank" rel="noopener noreferrer">emu/fdn.c</a>, `fdn.h`) | <a href="../exs/fd_native_mt/dev_check_312.sh" target="_blank" rel="noopener noreferrer">exs/fd_native_mt/dev_check_312.sh</a>, <a href="fdn_sweep.sh" target="_blank" rel="noopener noreferrer">test/fdn_sweep.sh</a>, <a href="fdn_exs.sh" target="_blank" rel="noopener noreferrer">test/fdn_exs.sh</a>, <a href="../exs/fd_native_mt/ext_check.sh" target="_blank" rel="noopener noreferrer">exs/fd_native_mt/ext_check.sh</a> |
| external-solver code (`fdn_solver.cpp`, `fdn_cpsat.py`, `fdn_hook.pi`) | <a href="../exs/fd_native_mt/ext_check.sh" target="_blank" rel="noopener noreferrer">exs/fd_native_mt/ext_check.sh</a>, <a href="fdn_exs.sh" target="_blank" rel="noopener noreferrer">test/fdn_exs.sh</a> |
| the reified library (<a href="../lib/global_reif.pi" target="_blank" rel="noopener noreferrer">lib/global_reif.pi</a>) | <a href="reif_globals_check.sh" target="_blank" rel="noopener noreferrer">test/reif_globals_check.sh</a> (the truth-value equivalence + faithfulness of the reified globals), the 4 `exs/*/reif_*` examples; the wasm preload needs a relink (<a href="../webasm/dist" target="_blank" rel="noopener noreferrer">webasm/dist</a> carries a copy) |
| the pb library (<a href="../lib2/pb.pi" target="_blank" rel="noopener noreferrer">lib2/pb.pi</a>, <a href="../emu/satext.c" target="_blank" rel="noopener noreferrer">emu/satext.c</a>) | <a href="pb_families_bench.sh" target="_blank" rel="noopener noreferrer">test/pb_families_bench.sh</a> (the five families under pb/cp/sat), <a href="../exs/pb/pb_test.pi" target="_blank" rel="noopener noreferrer">exs/pb/pb_test.pi</a> (the battery), <a href="../exs/pb/php_bench.pi" target="_blank" rel="noopener noreferrer">exs/pb/php_bench.pi</a> + <a href="../exs/pb/parity.pi" target="_blank" rel="noopener noreferrer">exs/pb/parity.pi</a> (the head-to-heads) |
| the fp library (<a href="../lib2/fp.pi" target="_blank" rel="noopener noreferrer">lib2/fp.pi</a>) | <a href="fp_check.sh" target="_blank" rel="noopener noreferrer">test/fp_check.sh</a> (composition over function-terms, mapped in one pass), <a href="../exs/fp/elegant.pi" target="_blank" rel="noopener noreferrer">exs/fp/elegant.pi</a> (the worked example: Newton's method, a derivative operator, an integral, a pipeline) |
| any other C change (`emu/*.c`) | <a href="../exs/deviation_check.sh" target="_blank" rel="noopener noreferrer">exs/deviation_check.sh</a>, <a href="../webasm/headless/compare.py" target="_blank" rel="noopener noreferrer">webasm/headless/compare.py</a> (after rebuilding `dist/`) |
| shell tools (<a href="../tools" target="_blank" rel="noopener noreferrer">tools/</a>) | <a href="../tools/test_picat_run.sh" target="_blank" rel="noopener noreferrer">tools/test_picat_run.sh</a> |

## 5. Verification probes in this folder

- <a href="udfexp" target="_blank" rel="noopener noreferrer">udfexp/</a> — 26 `.pi` experiments (exp1-17, plus probes) that pin down
  the udf `$`-term semantics of <a href="../lib2/udf.pi" target="_blank" rel="noopener noreferrer">lib2/udf.pi</a>: one `$` per expression
  suffices (an unmarked nested call inside a `$`-term behaves exactly
  like the marked form), a `$`-term cannot follow an operator (exp13),
  the multi-call form is one `$`-term `$(f+g)`, 0-arity functions are
  impossible, and the interaction of `$when`/`$nwhen` with `#=`. Each
  file is standalone: run with `PICATPATH=.:./lib2 emu/picat
  test/udfexp/expN.pi` and check the printed claim. `exp14`/`exp15`
  back up the udf doc corrections.
- <a href="wasmshow/show.js" target="_blank" rel="noopener noreferrer">wasmshow/show.js</a> — a stdout-passing variant of
  <a href="../webasm/headless/run_asp_pi.js" target="_blank" rel="noopener noreferrer">webasm/headless/run_asp_pi.js</a> for the aspic (embedded `asp...end`)
  two-shot flow on the webasm runtime under node; that variant runs the
  generated program with its stdout swallowed, this one shows the
  solution line. Usage: `node test/wasmshow/show.js <file.pi>`.
- <a href="lint_location_cases" target="_blank" rel="noopener noreferrer">lint_location_cases/</a> — five standalone `.pi` cases where this
  Picat reports errors at an IMPRECISE location (kept as fixtures for a
  future lint improvement; each file's header says what is reported,
  what a better lint would say, and how to reproduce it):
  <a href="lint_location_cases/case_1e_minus9_float.pi" target="_blank" rel="noopener noreferrer">case_1e_minus9_float.pi</a> (a `1e-9` float literal does not
  tokenize — write `1.0e-9` — and the syntax error names the WHOLE
  clause, not the line),
  <a href="lint_location_cases/case_overflow_float.pi" target="_blank" rel="noopener noreferrer">case_overflow_float.pi</a> (an overflowing `1e999` literal, same
  clause-range imprecision),
  <a href="lint_location_cases/case_bare_var_tail.pi" target="_blank" rel="noopener noreferrer">case_bare_var_tail.pi</a> (a function clause ending in a bare
  variable compiles to `call(Var)` and dies at runtime with NO source
  location — the compile step is silent),
  <a href="lint_location_cases/case_a_semi_b_arrow.pi" target="_blank" rel="noopener noreferrer">case_a_semi_b_arrow.pi</a> (`A ; B -> C` parses as `A ; (B -> C)`
  — no error, silently different branching),
  <a href="lint_location_cases/case_typed_arg_expression.pi" target="_blank" rel="noopener noreferrer">case_typed_arg_expression.pi</a> (a `$`-typed FFI argument
  written as `$d(X - 0.5)` marshals the raw term, the so bridge
  returns BP_FALSE and the failure surfaces as `error(failed,main)`
  with no line; bind the expression to a variable first). Check each
  with `PICATPATH=lib2 emu/picat -c test/lint_location_cases/<file>.pi`
  (compile cases) or `PICATPATH=lib2 emu/picat
  test/lint_location_cases/<file>.pi` (run cases).
