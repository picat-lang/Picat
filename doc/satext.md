# External SAT solvers and the racing portfolio (`satext`)

`main` serves `solve`/`solve_all` with the built-in kissat solver,
compiled into the binary. The `experimental` branch adds a **satext
layer** (<a href="../emu/satext.c" target="_blank" rel="noopener noreferrer">emu/satext.c</a>) that can hand the same CNF to an *external*
SAT solver — kissat, CaDiCaL, CryptoMiniSat, MiniSat, or any DIMACS or
IPASIR solver — and, more generally, to a *portfolio* of solvers that
are **raced** on the same formula, with the first decisive answer
winning.

This guide defines the terms, shows how to select solvers, lists every
control, and states the guarantees and the caveats.

## Definitions

- **CNF** — the conjunctive normal form the `sat` module compiles a
  Picat model into; a list of clauses of signed variable numbers, as
  produced by `import sat` and consumed by `solve/1,2`.
- **DIMACS** — the standard text format for CNF (`p cnf <vars>
  <clauses>` header, one clause per line, 0-terminated).
- **IPASIR** — the incremental solver C interface (re-entrant
  `add`/`solve`/`val` calls); solvers that export it can be linked or
  driven through it instead of a DIMACS file.
- **Portfolio** — several solver commands started at once on the same
  CNF; the **first decisive answer** (SAT with a model, or UNSAT) ends
  the solve and the other processes are killed. The portfolio is
  capped at **8** racers per solve.
- **`builtin`** — the reserved racer name for the built-in kissat,
  running in-process (no fork/exec).
- **decisive** — a solver exit that yields a verdict: a model for SAT,
  or a proof/exit status for UNSAT. A crash, a timeout or an unknown
  exit is *not* decisive.

What you get: models come back exactly as with the built-in solver, so
`solve_all`, `findall` and the blocking of enumerated solutions work
unchanged.

## Selecting a solver

Three live surfaces select the solver for the standard `import sat`
flow. (The `$solver(Spec)` option of `solve(Options, Vars)` is
documented in <a href="../lib/sat.pi" target="_blank" rel="noopener noreferrer">lib/sat.pi</a> but **inert in the current
build**: `import sat` loads the embedded copy of the standard library
(<a href="../emu/picat_bc.h" target="_blank" rel="noopener noreferrer">emu/picat_bc.h</a>), which predates the option, and a module named
`sat` on `PICATPATH` cannot override an embedded one. The two surfaces
below reach the same C state without going through `sat.pi`, so they
work today.)

1. **From code** — `bp.c_satext_set_solver(Spec)`, typically at the top
   of `main`, before posting constraints:

   ```picat
   main =>
       bp.c_satext_set_solver(kissat),      % a bare atom
       ...
   ```

   `Spec` is one of:
   - an **atom or path** naming the solver (`kissat`,
     `/usr/bin/cadical`); a bare name is resolved on `PATH`;
   - an **argv list** — a list of atoms/strings forming the solver's
     command line, where a `@file` token is replaced by the generated
     CNF file (for solvers that take the input file as an argument,
     e.g. `["cryptominisat", "@file"]`);
   - a **list of argv lists** — a portfolio; the entries are raced;
   - `nil` or `false` — restore the built-in solver.

   Note on Picat strings: strings are lists of characters, so a
   top-level string `"kissat"` would be parsed as a six-element argv
   (`"k"`, `"i"`, ...) — use a bare atom `kissat` in code.

2. **Environment** — `SATEXT_SOLVER` (below).

3. **Low level** — `import satext.` (needs `PICATPATH` including the
   tree's `lib2/`):

   ```picat
   import satext.
   main =>
       Clauses = [[1,2],[-1,3],[-2,-3]],
       satext.solve([kissat], Clauses, Status, Model),
       println(Status),            % the atom sat / unsat / unknown
       println(Model).             % the model as a list of 0/1
   ```

   At module level `Spec` is an **argv list** (a bare atom is not
   accepted here — that form belongs to `bp.c_satext_set_solver`);
   `Status` is the atom `sat`, `unsat` or `unknown`; a flat list of
   literals with `0` clause separators is also accepted as `Clauses`.

   The module also gives `satext.cnf_info(Clauses, NVars, NClauses,
   NLits)` and `satext.write_dimacs(File, Clauses)`.

After any `solve` that used the satext layer, `bp.c_satext_last_status(St)`
reports how it resolved: **1** SAT, **2** UNSAT, **0** unknown or
abandoned (no external verdict, see the budget caveat below).

## The `Spec` grammar in one table

| form | example | meaning |
|---|---|---|
| bare atom/path | `kissat` | one solver, DIMACS on stdin assumed |
| argv list | `["cryptominisat", "@file"]` | one solver; `@file` = the generated CNF file |
| list of the above | `[["kissat"], ["cryptominisat", "@file"]]` | a racing portfolio (≤ 8) |
| the reserved name | `builtin` (inside a portfolio) | the built-in kissat, in-process |
| `nil` / `false` | — | back to the built-in solver only |

Unknown solver names are probed once (DIMACS on stdin vs IPASIR vs
`@file`) and the result is cached.

## Environment variables

All are read by the satext layer.

| variable | effect |
|---|---|
| `SATEXT_SOLVER` | solver selection for the standard `import sat` flow. One solver: whitespace-separated argv — first token the executable (name or path), the rest extra arguments, e.g. `SATEXT_SOLVER="kissat -t 4"`. A portfolio: `\|` separates several argv strings, e.g. `SATEXT_SOLVER="kissat\|cryptominisat"` — raced, first decisive answer wins (up to 8). A part may be the reserved name `builtin` (e.g. `SATEXT_SOLVER="kissat\|builtin"`); `builtin` alone is just the default built-in engine. `nil`/`false` selects the built-in. |
| `SATEXT_PRT_MIN` | estimated CNF size in bytes below which a portfolio collapses to its first solver (default 64 KiB — tiny formulas do not pay for a race). |
| `SATEXT_PRT_BUDGET_MS` | portfolio wall budget in ms per solve (default 60000; `0` = no budget). On expiry the whole race — including any `builtin` racer — is killed and the solve **fails with `St=0`**. |
| `SATEXT_PRT_STATS` | non-empty: print a per-solve line to stderr with each racer's wall time and the winner. |
| `SATEXT_PRT_GRACE_MS` | head start, in ms, given to a `builtin` racer before any external racer is forked (default 100; `0` = post all racers immediately). |
| `SATEXT_SHIM` | path of the `satshim` helper, used to hand a large formula to a solver via a file descriptor; default: next to the `picat` binary. |
| `SATEXT_SHIM_MIN` | estimated CNF size in bytes above which the shim path is used instead of a pipe (default 4 MiB). |
| `SATEXT_TMPDIR` | directory for generated CNF files (default `/dev/shm`, else `/tmp`). |

## The grace head start

With `builtin` in the portfolio, the built-in gets a head start
(`SATEXT_PRT_GRACE_MS`). A decisive built-in answer inside the window
ends the solve with **no external process forked at all** — easy
formulas pay nothing; hard formulas (each solve longer than the
window) still get the full portfolio. Measured on this branch: a
618-solve loop goes from 71x to 6.7x slower than the plain built-in
flow, and the geomean over <a href="../test/satext_speedup.sh" target="_blank" rel="noopener noreferrer">test/satext_speedup.sh</a>
from 1.30 to 0.88.

## Caveats

- **A budget expiry is a failure, not a fallback.** When the wall
  budget expires, the solve fails with `St=0` and the built-in is
  *never re-run* as a fallback. At the Picat level a failed `solve` is
  indistinguishable from UNSAT — a caller that treats a failed solve
  as "no solution" would silently conclude a false infeasibility (a
  branch-and-bound loop reads it as "bound proven optimal"). Check
  `bp.c_satext_last_status(St)` after a failed solve (`2` = UNSAT,
  `0` = no verdict), or set `SATEXT_PRT_BUDGET_MS=0` for no budget.
  The engine prints an explicit `satext: WARNING:` line to stderr
  whenever this happens.
- In-code selection uses a **bare atom**, never a top-level string
  (strings are character lists; see the grammar above).

## Worked examples

<a href="../exs/satext/" target="_blank" rel="noopener noreferrer">exs/satext/</a> holds end-to-end demos, runnable with
`PICATPATH=<picat>/lib2 picat exs/satext/<file>.pi` and at least one
external solver on `PATH`:

| file | what it shows |
|---|---|
| <a href="../exs/satext/satext_demo.pi" target="_blank" rel="noopener noreferrer">satext_demo.pi</a> | the low-level `satext.solve/4` API end-to-end: SAT, UNSAT, a portfolio over kissat and CryptoMiniSat, `cnf_info`, a pigeon-hole UNSAT |
| <a href="../exs/satext/builtin_race_demo.pi" target="_blank" rel="noopener noreferrer">builtin_race_demo.pi</a> | `builtin` inside a portfolio, with the grace head start |
| <a href="../exs/satext/builtin_nofallback_pi.pi" target="_blank" rel="noopener noreferrer">builtin_nofallback_pi.pi</a> | the no-fallback rule: an external selection that fails fails the solve |
| <a href="../exs/satext/swap_demo.pi" target="_blank" rel="noopener noreferrer">swap_demo.pi</a> | switching solvers between solves in one process |
| <a href="../exs/satext/queens_ps.pi" target="_blank" rel="noopener noreferrer">queens_ps.pi</a>, <a href="../exs/satext/ramsey_ps.pi" target="_blank" rel="noopener noreferrer">ramsey_ps.pi</a>, <a href="../exs/satext/pigeonhole_ps.pi" target="_blank" rel="noopener noreferrer">pigeonhole_ps.pi</a>, <a href="../exs/satext/backpack_ps.pi" target="_blank" rel="noopener noreferrer">backpack_ps.pi</a> | models driven through the satext layer |
| <a href="../exs/satext/optim.pi" target="_blank" rel="noopener noreferrer">optim.pi</a> | optimization on top of repeated satext solves |
| <a href="../exs/satext/bench_satext.sh" target="_blank" rel="noopener noreferrer">bench_satext.sh</a> | the benchmark/speed comparison script |

Verified on this tree: <a href="../exs/satext/satext_demo.pi" target="_blank" rel="noopener noreferrer">satext_demo.pi</a> prints `ALL SAT EXT DEMO TESTS
PASSED` with kissat and CryptoMiniSat installed.

## Internals

The layer lives in <a href="../emu/satext.c" target="_blank" rel="noopener noreferrer">emu/satext.c</a> (selection, protocol probing, the
race, the budget) and <a href="../emu/satshim.c" target="_blank" rel="noopener noreferrer">emu/satshim.c</a> (the file-descriptor handoff for
large formulas); <a href="../emu/fetch_dimacs_sol.c" target="_blank" rel="noopener noreferrer">emu/fetch_dimacs_sol.c</a> parses the model back. The
Picat-side module is <a href="../lib2/satext.pi" target="_blank" rel="noopener noreferrer">lib2/satext.pi</a>; the solver
selection comments in <a href="../lib/sat.pi" target="_blank" rel="noopener noreferrer">lib/sat.pi</a> describe the (currently
inert) `$solver` option.
