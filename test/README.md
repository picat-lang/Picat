# test/ — regression sweeps for the experimental build

Scripts that test this build for regressions after changes. There are
three groups: the `exs` samples (in [exs/](../exs) and [exs/fd_native_mt/](../exs/fd_native_mt)), the
Hakan Kjellerstrand example tree ([test/](.), this folder), and the webasm
build headless ([webasm/headless/](../webasm/headless)).

Throughout: *this build* is the experimental picat ([emu/picat](../emu/picat) after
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
- [exs/fd_native_mt/ext_check.sh](../exs/fd_native_mt/ext_check.sh) — the external CP-SAT check
  (`FDN_EXTSOLVER=cp-sat`): every program of that folder must print the
  same output with and without the external server; the comparison is
  semantic (lines sorted, times and backtracks masked). Repo-only, no
  Hakan tree needed.
- [pb_families_bench.sh](pb_families_bench.sh) — the five pb-advantage families
  (`exs/pb/php_card`, `pmodd`, `mchess`, `evencol`, `subsetcard`),
  each under all three solvers (import pb / cp / sat, swapped into
  temp copies): expects UNSAT everywhere, reports the wall time per
  run. Env: `PBSOL` (the roundingsat binary), `BOOST_LIB` (its boost
  runtime dir, exported as `LD_LIBRARY_PATH`), `FDN`, `TIMEOUT`
  (default 60 s), `PICAT`, `WORK` (the scratch dir for the swapped
  copies, default [scratch/pbfam](../scratch/pbfam)). See [exs/pb/README.md](../exs/pb/README.md) for the
  finding.

## 2. The Hakan tree sweeps (this folder)

All four sweep every `.pi` of the Hakan tree (root, `ppl/`,
`nn_hakank/`) and never touch the original tree: each side works on a
fresh writable copy with any `.qi` bytecode deleted first, so no build
ever shares compiled bytecode. The `pb` examples ([exs/pb](../exs/pb), which need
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
  [fdn_exs.sh](fdn_exs.sh) (the `pb`/`satext` dirs get their `PICATPATH`/`PBSOL`;
  examples whose header documents `PICATPATH` compile from the repo
  root with `PICATPATH=lib2`; the rest use the preloaded lib). Known
  failures (reported as `KNOWN-FAIL`, not failing the exit code): the
  `udf_ops` family — a pre-existing lint false positive (the lint
  cannot resolve `udf.flatten` through the file's own redefined
  constraint-operator shims; the examples run fine). Env: `BIN`,
  `PBSOL`. Logs: [scratch/compile_check/](../scratch/compile_check).
- `integration_check.sh [JOBS] [flags]` — the full fdn-integration
  verification in one command, at high parallelism (default `JOBS=128`):
  rebuilds the fdn binary (fails on any warning or error from our
  files; the vendored kis_/espresso/fann sources are exempt), runs the
  quick checks in parallel ([fp_check.sh](fp_check.sh), [udf_check.sh](udf_check.sh),
  [reif_globals_check.sh](reif_globals_check.sh)), the inline checks in parallel (the smoke
  test, the float formatting, the bv objective via
  [test/integration/coins_grid_bv.pi](integration/coins_grid_bv.pi), the planner family via
  [webasm/examples/planner_ricochet.pi](../webasm/examples/planner_ricochet.pi)), then delegates to
  `fdn_exs.sh JOBS` and `divergence_parallel.sh light JOBS`. Flags:
  `--no-build`, `--skip-hakan`, `--skip-exs`, `--wasm` (also rebuilds
  the wasm and runs the headless compare), `--outdir=DIR` (default
  [scratch/integration](../scratch/integration)). The sweep sweeps run at the 30 s/side
  timeout, so slow examples produce timeout candidates under load —
  the script reports them and points at [divergence_reverify.sh](divergence_reverify.sh);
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
- [wasm_yield_check.sh](wasm_yield_check.sh) — the node wasm runners
  (`vscode-picat/src/runner-wasm.js`, the extension's wasm runtime,
  and `run_pi.js`) drive Asyncify yields: a program that waits
  (`wait`/`wait_key`/`wait_click`, frame loops — anything calling
  `bp.gfx_sleep`) makes the `browser_rerun` ccall return a Promise,
  which the runners await (the page's `doRun` does the same); node's
  event loop pumps the `setTimeout`-backed resume.  The check runs
  four bounded yielding programs through BOTH runners and asserts the
  run completed and the elapsed time covers the sleeps (before the
  await the runners died with `ERR_INVALID_ARG_TYPE` /
  `rc=[object Promise]`, so no waiting program could run headless).
- [webasm/headless/compare.py](../webasm/headless/compare.py) — drives all 100 packed examples on both
  the native build ([emu/picat](../emu/picat)) and the wasm build, prints the
  comparison and dumps a CSV ([webasm/headless/results.csv](../webasm/headless/results.csv)).

Prerequisites: `cd webasm && make` (→ `dist/`: picat.js, picat.wasm,
picat.data) and `cd emu && make -f Makefile.linux64`; node and python3
(stdlib only) on `PATH`. The wasm build must be rebuilt after C changes
or the comparison tests a stale `dist/`.

## 4. Which suite to run after what

| change | suites to run |
|---|---|
| fdn C code ([emu/fdn.c](../emu/fdn.c), `fdn.h`) | [exs/fd_native_mt/dev_check_312.sh](../exs/fd_native_mt/dev_check_312.sh), [test/fdn_sweep.sh](fdn_sweep.sh), [test/fdn_exs.sh](fdn_exs.sh), [exs/fd_native_mt/ext_check.sh](../exs/fd_native_mt/ext_check.sh) |
| external-solver code (`fdn_solver.cpp`, `fdn_cpsat.py`, `fdn_hook.pi`) | [exs/fd_native_mt/ext_check.sh](../exs/fd_native_mt/ext_check.sh), [test/fdn_exs.sh](fdn_exs.sh) |
| the reified library ([lib/global_reif.pi](../lib/global_reif.pi)) | [test/reif_globals_check.sh](reif_globals_check.sh) (the truth-value equivalence + faithfulness of the reified globals), the 4 `exs/*/reif_*` examples; the wasm preload needs a relink ([webasm/dist](../webasm/dist) carries a copy) |
| the pb library ([lib2/pb.pi](../lib2/pb.pi), [emu/satext.c](../emu/satext.c)) | [test/pb_families_bench.sh](pb_families_bench.sh) (the five families under pb/cp/sat), [exs/pb/pb_test.pi](../exs/pb/pb_test.pi) (the battery), [exs/pb/php_bench.pi](../exs/pb/php_bench.pi) + [exs/pb/parity.pi](../exs/pb/parity.pi) (the head-to-heads) |
| the fp library ([lib2/fp.pi](../lib2/fp.pi)) | [test/fp_check.sh](fp_check.sh) (composition over function-terms, mapped in one pass), [exs/fp/elegant.pi](../exs/fp/elegant.pi) (the worked example: Newton's method, a derivative operator, an integral, a pipeline) |
| the animation libraries ([lib2/anim2d.pi](../lib2/anim2d.pi), [lib2/gl3d.pi](../lib2/gl3d.pi), [lib2/plot2d.pi](../lib2/plot2d.pi)) or their examples | [test/animation_check.sh](animation_check.sh), [test/animation_cube_check.sh](animation_cube_check.sh), [test/watch_check.sh](watch_check.sh), [test/plot2d_check.sh](plot2d_check.sh), [test/knight_tour_check.sh](knight_tour_check.sh) |
| any other C change (`emu/*.c`) | [exs/deviation_check.sh](../exs/deviation_check.sh), [webasm/headless/compare.py](../webasm/headless/compare.py) (after rebuilding `dist/`) |
| shell tools ([tools/](../tools)) | [tools/test_picat_run.sh](../tools/test_picat_run.sh) |
| the node wasm runners ([vscode-picat/src/runner-wasm.js](../vscode-picat/src/runner-wasm.js), [webasm/headless/run_pi.js](../webasm/headless/run_pi.js)) | [test/wasm_yield_check.sh](wasm_yield_check.sh) (the Asyncify yield pump through both runners) |

## 5. Verification probes in this folder

- [udfexp/](udfexp) — 26 `.pi` experiments (exp1-17, plus probes) that pin down
  the udf `$`-term semantics of [lib2/udf.pi](../lib2/udf.pi): one `$` per expression
  suffices (an unmarked nested call inside a `$`-term behaves exactly
  like the marked form), a `$`-term cannot follow an operator (exp13),
  the multi-call form is one `$`-term `$(f+g)`, 0-arity functions are
  impossible, and the interaction of `$when`/`$nwhen` with `#=`. Each
  file is standalone: run with `PICATPATH=.:./lib2 emu/picat
  test/udfexp/expN.pi` and check the printed claim. `exp14`/`exp15`
  back up the udf doc corrections.
- [wasmshow/show.js](wasmshow/show.js) — a stdout-passing variant of
  [webasm/headless/run_asp_pi.js](../webasm/headless/run_asp_pi.js) for the aspic (embedded `asp...end`)
  two-shot flow on the webasm runtime under node; that variant runs the
  generated program with its stdout swallowed, this one shows the
  solution line. Usage: `node test/wasmshow/show.js <file.pi>`.
- [lint_location_cases/](lint_location_cases) — six standalone `.pi` cases where this
  Picat reports errors at an IMPRECISE location (kept as fixtures for a
  future lint improvement; each file's header says what is reported,
  what a better lint would say, and how to reproduce it):
  [case_1e_minus9_float.pi](lint_location_cases/case_1e_minus9_float.pi) (a `1e-9` float literal does not
  tokenize — write `1.0e-9` — and the syntax error names the WHOLE
  clause, not the line),
  [case_overflow_float.pi](lint_location_cases/case_overflow_float.pi) (an overflowing `1e999` literal, same
  clause-range imprecision),
  [case_bare_var_tail.pi](lint_location_cases/case_bare_var_tail.pi) (a function clause ending in a bare
  variable compiles to `call(Var)` and dies at runtime with NO source
  location — the compile step is silent),
  [case_a_semi_b_arrow.pi](lint_location_cases/case_a_semi_b_arrow.pi) (`A ; B -> C` parses as `A ; (B -> C)`
  — no error, silently different branching),
  [case_typed_arg_expression.pi](lint_location_cases/case_typed_arg_expression.pi) (a `$`-typed FFI argument
  written as `$d(X - 0.5)` marshals the raw term, the so bridge
  returns BP_FALSE and the failure surfaces as `error(failed,main)`
  with no line; bind the expression to a variable first),
  [case_metacall_hook_unresolved.pi](lint_location_cases/case_metacall_hook_unresolved.pi) (a `$label`/`$report`
  hook passed to solve/2 resolves ONLY in the top-level module — a
  module defining the hook fails at runtime with
  `Undefined procedure: lb/1` and no source line, the compile step is
  silent, and the exit lint's line reference points past the
  definition; programs using such hooks must be scripts — see
  [exs/animation/knight_tour.pi](../exs/animation/knight_tour.pi)).
  Check each with `PICATPATH=lib2 emu/picat -c test/lint_location_cases/<file>.pi`
  (compile cases) or `PICATPATH=lib2 emu/picat
  test/lint_location_cases/<file>.pi` (run cases).
- [completion_audit.js](completion_audit.js) — the tab-completion audit over
  every example.  For every word-like token (letters, dots and numbers,
  starting with a letter) in every `.pi` file under [exs/](../exs)
  (recursively) and for every prefix of it with length >= 1 it takes the
  WHOLE file, truncates only this token to the prefix, puts the caret right
  after it and asks the completion engine what it offers: the token's
  segment from the prefix up to the next dot (or the end of the word) must
  be among the candidates.  Every prefix where that fails is a deviation;
  all of them are collected into `scratch/completion-audit/<engine>.deviations.txt`
  (+ a summary and a per-engine comparison).  One forked node process PER
  FILE (`--jobs` caps the fleet, hard ceilings: 64 processes and a 300 GB
  RAM budget at 256 MB per worker — the worker branch ends the module, a
  worker never reaches `main()`; a missing guard once forked 6700+ node
  orphans, ~320 GB RSS).  Both editor engines are audited, each on its own:
  the webasm page engine
  [webasm/browser/completion.js](../webasm/browser/completion.js) and the
  extension's vendored copy
  [vscode-picat/vendor/completion.js](../vscode-picat/vendor/completion.js)
  (when the vendor copy is missing the webasm one is audited instead, with
  a warning in the report).  A deviation is triaged by where the token sits
  (code / comment / string): words in comments and strings were never
  going to be in the completion pool, code words are the interesting kind
  — today the pool is buffer words + the builtin pools + the exports of
  the imported modules, so a word whose ONLY occurrence is the truncated
  one (a local variable, a fresh atom) cannot be completed; that is the
  bulk of the code deviations.  Usage: `node test/completion_audit.js
  [--engine webasm|vscode|both] [--jobs N] [--only REGEX] [--max-lines N]
  [--sample N]`.  Last verified (2026-12-12, after the scanner fix and
  the engine fixes): 265 files, 103229 tokens, 319338 prefixes checked
  (2234 vacuous — prefixes that already complete the current dot-segment),
  76053 deviations on EACH engine (code 17946, comment 53965, string 4142
  — the engines agree exactly), 0 module read errors, ~14 s per engine at
  64 jobs; one file skipped by the 10000-line cap:
  `exs/sat/marriage_roman_sat.pi`.  The first run's 106414 fell by 30361
  (28.5%): (a) the audit's scanner split tokens at underscores — the
  fragment truncations (the pg of pg_svg -> p_svg) made ~27k expectations
  unsatisfiable while the engine correctly completed the chimera to the
  real word — fixed by making the token a Picat identifier
  ([A-Za-z_][A-Za-z0-9_.]*, letter-initial only) and by counting
  j == k prefixes vacuous; (b) the audit's module list had lib2/lib only,
  so workspace-module imports (import pvm., import pg_ascii.) could never
  complete — fixed by mirroring the extension's refreshPiFiles (the
  workspace .pi files at any depth + the standard-library dirs); (c) the
  engines gained MODULE_EXPORTS.bp (the FFI bridge's cpreds — c_wall_ms,
  the pvm_*/pi_fann_*/c_satext_* families — they have no .pi source, so a
  source scan can never find them; the method context now carries the
  left atom and merges its curated exports), MODULE_EXPORTS.sat gained
  reset_store (the C-level store reset, like cp's), and METHOD_POOL gained
  the io output verbs (printf/println/writeln/write/writef/print/flush/nl/
  readln) plus read_line, to_binary_string, elements,
  array_matrix_to_list_matrix, find_first_of, second_of_pair,
  is_palindromic, factorial and the post_event* builtins.  The remaining
  deviations are inherent: first-occurrence words (the plain pool is
  buffer words + the builtin pools + the imported exports — nothing to
  complete from), map/record fields (data, not symbols) and prose (URLs,
  filenames, emails in comments and strings).
