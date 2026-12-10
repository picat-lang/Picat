# Experimental branch — what is new versus `main`

This branch (`experimental`) adds features on top of `main` (currently
4.0). Each area
has its own README where noted.

<a href="https://raw.githubusercontent.com/picat-lang/Picat/refs/heads/experimental/releases/picat-experimental-linux64-8266471.tgz" target="_blank" rel="noopener noreferrer">Download the Picat experimental version for Linux</a>
(a self-contained, dynamically linked tgz, glibc >= 2.38 + libstdc++
needed; see below for what it adds.
The [releases/](releases) directory keeps exactly ONE package, always cut from
the current state of the branch by [tools/make_release_tgz.sh](tools/make_release_tgz.sh) —
re-cut it after every change to the binary so the download is never
obsolete).

## 1. External SAT solvers and the SAT solver portfolio (satext)

`solve`/`solve_all` can now be served by an external SAT solver
(kissat, CaDiCaL, MiniSat, CryptoMiniSat, or any DIMACS/IPASIR solver —
the input protocol is picked from the solver name, probed once and
cached for unknown names). Models come back exactly as with the
built-in solver, so `solve_all`, `findall` and blocking of enumerated
solutions work unchanged. Several solvers may be named at once: they
are **raced** on the same CNF and the first decisive answer wins (the
rest are killed) — the portfolio is capped at 8 solvers per solve. The
built-in solver can itself be one of the racers (the reserved name
`builtin`), running in-process; when an external selection is active
the built-in is **never re-run as a fallback** — a failed or `unknown`
external run fails the solve with `St=0` (`c_satext_last_status`).

How to select a solver (live surfaces; the `$solver` option is
documented but inert in the current build — see below):

- from code: `bp.c_satext_set_solver(Spec)` (e.g. in `main`, before
  the constraints/solve; `Spec` = an atom/path, an argv list such as
  `["cryptominisat", "@file"]`, or a list of argv lists for a
  portfolio; `nil`/`false` restores the built-in)
- environment: `SATEXT_SOLVER=...` (below)
- low level: `import satext.` (needs `PICATPATH=<picat>/lib2`) —
  `satext.solve(Spec, Clauses, Status, Model)`, `satext.cnf_info`,
  `satext.write_dimacs`; and `bp.c_satext_last_status(St)` reports how
  the last `solve` resolved (1 SAT / 2 UNSAT / 0 unknown-or-abandoned).

`Spec` is a bare atom (`kissat`, a path, ...; PATH-resolved
when it has no `/`), a list of atoms/strings forming the solver's argv
(a `@file` token is replaced by a generated CNF file, for solvers that
read the input file as an argument), or a **list of such argv lists**
to race them as a first-wins portfolio. `nil`/`false` selects the
built-in solver again.

Note: the `Spec` grammar distinguishes strings from argv lists, so an
in-program selection is a bare atom (`kissat`) or a list of atoms/
strings — a top-level Picat string such as `"kissat"` is a list of
characters and would be parsed as a six-element argv (`"k"`, `"i"`,
...), which protocol detection rejects with a warning.

The `$solver(Spec)` option of `solve(Options,Vars)` is documented in
[lib/sat.pi](lib/sat.pi), but it is **inert in the current build**: `import sat`
loads the embedded copy of the standard library ([emu/picat_bc.h](emu/picat_bc.h)),
which predates the option, and a module named `sat` on `PICATPATH`
cannot override an embedded one. No generator for [emu/picat_bc.h](emu/picat_bc.h)
exists in the repository, so the option stays inert until the standard
library is re-embedded. The environment
variable and `bp.c_satext_set_solver/1` above reach the same C state
without going through [sat.pi](lib/sat.pi), so they work today.

Environment variables (all read by the satext layer):

- `SATEXT_SOLVER` — solver selection for the standard `import sat`
  flow. One solver: whitespace-separated argv — first token =
  executable (name or path), the rest = extra arguments, e.g.
  `SATEXT_SOLVER="kissat -t 4"`. A portfolio: `|` separates several
  such argv strings, e.g. `SATEXT_SOLVER="kissat|cryptominisat"`; the
  solvers are raced and the first decisive answer wins (up to 8). A
  part may be the reserved name `builtin`, which races the built-in
  kissat solver in-process (e.g. `SATEXT_SOLVER="kissat|builtin"`);
  `builtin` alone is just the default built-in engine. `nil`/`false`
  selects the built-in solver.
- `SATEXT_PRT_MIN` — estimated CNF size in bytes below which a
  portfolio collapses to its first solver (default 64 KiB).
- `SATEXT_PRT_BUDGET_MS` — portfolio wall budget in ms per solve
  (default 60000; `0` = no budget). On expiry the race (including any
  `builtin` racer) is killed and the solve **fails with `St=0`** — the
  built-in is never re-run as a fallback. **Danger:** a failure here
  is *indistinguishable from an UNSAT at the Picat level* — both
  simply fail the `solve` goal — so a caller that treats a failed
  solve as "no solution" silently concludes a false infeasibility
  (e.g. a B&B loop reads it as "bound proven optimal"). Check
  `c_satext_last_status(St)` after a failed solve (2 = UNSAT, 0 = no
  verdict), or set `0` for no budget. The engine prints an explicit
  `satext: WARNING:` line to stderr whenever this happens.
- `SATEXT_PRT_STATS` — non-empty: print a per-solve line to stderr
  with each racer's wall time and the winner.
- `SATEXT_PRT_GRACE_MS` — head start, in ms, given to a `builtin`
  racer before any external racer is forked (default 100; `0` = post
  all racers immediately). With the built-in racing in parallel the
  portfolio need never be slower than the plain built-in flow: a
  decisive built-in answer within the window ends the solve with no
  external forked at all (no fork/exec, no reap — measured: a
  618-solve loop goes from 71x to 6.7x slower, and the geomean over
  [test/satext_speedup.sh](test/satext_speedup.sh) from 1.30 to 0.88), while hard problems
  (each solve longer than the window) still get the full portfolio.
- `SATEXT_SHIM` — path of the `satshim` helper, used to hand a large
  formula to a solver via a file descriptor; default: next to the
  `picat` binary.
- `SATEXT_SHIM_MIN` — estimated CNF size in bytes above which the shim
  path is used instead of a pipe (default 4 MiB).
- `SATEXT_TMPDIR` — directory for generated CNF files (default:
  `/dev/shm`, else `/tmp`).

Usage notes: the comments of [lib/sat.pi](lib/sat.pi) /
[lib2/satext.pi](lib2/satext.pi) and
[exs/satext/bench_satext.sh](exs/satext/bench_satext.sh); examples:
[exs/satext/](exs/satext/).

## 2. Picat in a browser — new folder [webasm/](webasm)

A wasm32 (emscripten) build of the interpreter plus an
editor-and-terminal web page: any Picat program runs in a browser tab,
repeatedly, in one runtime. `import cp.` (CLP/FD) and `import sat.`
(with the built-in kissat solver) work; what does not: external SAT
solvers (fork/exec), `mip`/`smt` (external binaries), `thread`
(pthreads). 100 example programs (packed from [exs/](exs)) are preloaded.

```sh
cd webasm && make && make serve   # needs emsdk + a native build (lib2)
# -> http://localhost:8000 : editor left, terminal right, example select
```

Performance versus the native build (median of 3 runs, 384-core
x86_64, 32-way parallel measurements; the full 100-example table,
methodology and runnable harness are in
[webasm/headless/README.md](webasm/headless/README.md)):

- overall, the geomean of (wasm run time)/(native wall time) is
  **1.06x** (median 1.19x) — small programs are at parity, because
  the native number includes ~25–30 ms of process startup while the
  wasm side pays only a one-time ~60 ms instantiate + ~35 ms boot
  per session;
- genuinely compute-heavy programs (search, SAT, FANN) run
  **~2–4x slower** on wasm — the honest figure for interpreter
  overhead (e.g. `sat_queens` 2.2x, `planner_klotski` 2.3x; worst
  verified: `cp_pigeon_hole` 4.5x);
- a few heavy programs are actually **faster on wasm**:
  `sat_vmtl` 7.0 s → 2.3 s (0.31x), `euler_p48` 1.8 s → 0.8 s
  (0.44x), `sat_magic_square` 2.8 s → 2.4 s (0.84x).

Details (build, run loop, exclusions, example set, headless runs):
[webasm/README.md](webasm/README.md)

## 3. Structured concurrency for Picat — `parblock` (new modules `parblock`, `parblock_pvm`, `parblock_pvm_dyn`)

A structured-concurrency construct family: every combinator has one
sequential semantics core and one or two PVM backends that fork()-ed
copy-on-write workers must honour (validated by two-way batteries,
not by wall-clock outcomes). The modules live in [lib2/](lib2), so run with
`PICATPATH=<picat>/lib2 picat yourfile.pi`.

List of calls (sequential core, `import parblock.` — everything runs
in written order; the contracts the async backends must honour):

- `par_run(Tasks) = Rs` — all tasks run, results in task order; a task
  exception aborts the whole par
- `map_par(F, Xs) = Ys` — ordered parallel map (== `map` today)
- `race(F, Xs) = (W, Y)` — the first `X` in written order whose
  `F(X)` terminates with a value wins; a throwing candidate drops
  out; all-but-none throwing throws `$parblock_race_empty(Xs)`
- `map_race(Fs, Xs) = Ys` — per element `X`, the first `F` in `Fs`
  (written order) to terminate with `F(X)` wins
- `par_any(P, Xs) = [sat, X] | none` — first `X` with `P(X)`
- `par_all(P, Xs) = ok | [fail, X]` — fail-fast predicate check
- `effect0(F)` / `effect1(F, A)` — runs AT MOST ONCE per key for the
  life of the program, even when the surrounding search backtracks
  and re-executes the call
- `detach0(F) = H` / `detach1(F, A) = H` / `collect(H) = V` — the
  task's value, or the rethrown exception, exactly once

PVM backends (`import parblock_pvm.` — the same contracts, over up to
4096 fork()-ed workers whose only inter-process state is one POSIX
shared-memory block; `NT = 0` falls back to the serial core):

- `par_run(NT, Tasks) = Rs` — the fixed-chunk split; results in task
  order regardless of which worker ran what
- `race(NT, F, Xs)`, `race_res(NT, F, Xs)`, `par_any(NT, P, Xs)`,
  `par_all(NT, P, Xs)`, `map_par(NT, F, Xs)`, `map_race(NT, Fs, Xs)` —
  the mode-1 portfolio: candidates are forked at choice points under
  the pool size `NT`; the first to COMPLETE wins, the rest are killed
- the block forms — the statement-level versions of the above:
  `race_begin(NT)`, followed by a plain disjunction of
  `race_cl(I, F)` clauses with a trailing `true` (the
  exhaustion/found landing), then `race_end(R)` with
  `R = [won, I, V]` (every clause dropped after the collect throws
  `$parblock_raceb_empty`); `par_begin(NT)` / `par_cl(I, F)` /
  `par_end(Rs)` is the statement-level `par_run` (a serial
  registration walk, then the mode-2 split)
- `import parblock_pvm_dyn.` — `par_run_dyn(NT, Tasks) = Rs`: the
  dynamic shared-cursor backend. Every worker claims its NEXT free
  task index from a session-wide cursor (`bp.pvm_claim`) instead of
  receiving a fixed chunk, so uneven task costs don't strand a whole
  chunk's fast siblings behind one slow task

Minimal examples (from [exs/parallel/parblock/](exs/parallel/parblock)):

```picat
% the smallest perfect number > 496:  race_res, the mode-1 portfolio
module race_perfect.
import parblock_pvm.

cand(X) = Y =>                     % total-or-throw: the race discipline
    ( isperfect(X), X > 496, Y = X
    ; throw($parbat_notperf(X)) ).

main =>
    S = race_res(4, cand, [6, 28, 496, 8128]),
    S = [won, W, Y],               % W = 8128 (the winning candidate), Y = 8128
    println(Y).
```

```picat
% the same race as a block form:  race_begin / race_cl / race_end
main =>
    race_begin(4),
    ( race_cl(1, sol_mersenne)     % candidates are clauses, tried in
    ; race_cl(2, sol_sigma)        % parallel; the first to COMPLETE
    ; race_cl(3, sol_sequence)     % wins
    ; true ),
    race_end(R),
    R = [won, I, V],               % I = the winning clause index
    println(V).                    % 8128
```

```picat
% par_run over fork()-ed workers:  results in task order, a throwing
% task aborts the whole par with the serial exception term
module demo_run.
import parblock_pvm.

sq(X) = X * X.
boom(A) = Y => throw($demo_boom(A)).

main =>
    Rs = par_run(4, [{sq, 1}, {sq, 2}, {sq, 3}]),
    Rs = [1, 4, 9],                % in task order, whatever ran where
    println(Rs),
    catch((Rs2 = par_run(4, [{sq, 4}, {boom, 7}]), println(Rs2)),
          E, println(E)),          % $demo_boom(7)
    true.
```

Notes: task names in `{F}` / `{F, A}` must be UNQUALIFIED references
visible in the calling program — a module-qualified dynamic dispatch
of a function hangs (engine bug). The PVM
acceleration matrix for the underlying `pvm` substrate and the full
example set:
[exs/parallel/README.md](exs/parallel/README.md),
[exs/parallel/pvm/README.md](exs/parallel/pvm/README.md).

## 4. Picat syntax checker — new folder [lsp/](lsp)

[lsp/picat_syntax_check.py](lsp/picat_syntax_check.py) `FILE.pi
[MORE ...]` reports
line/column-accurate syntax diagnostics (unbalanced delimiters,
unterminated strings/quoted atoms/comments, line-spanning string
literals, ...) where the Picat parser would only say `error` — useful
for editor/LSP integration. Self-test: python3
[lsp/run_mutation_tests.py](lsp/run_mutation_tests.py).

## 5. User-defined functions in constraints — very experimental (`udf`)

The `udf` module ([lib2/udf.pi](lib2/udf.pi)) lets you use *your own* functions inside
constraint expressions, which the built-in solvers do not support.
**This is very experimental and the syntax is not yet ideal.** In
particular, `f(X)` in a normal (non-constraint) expression is an
ordinary function call, so `udf.define($f(X), ...)` registers the
function as a *term* and every use must be written `$f(X)`.

**Why an operator file is needed.** A solver's own `#=`, `#>=`, … treat
expressions as terms, so they cannot expand a user function. The feature
therefore ships one small *operator file* per solver —
[exs/cp/udf_ops.pi](exs/cp/udf_ops.pi) (`cp`),
[exs/sat/udf_ops_sat.pi](exs/sat/udf_ops_sat.pi),
[exs/mip/udf_ops_mip.pi](exs/mip/udf_ops_mip.pi),
[exs/smt/udf_ops_smt.pi](exs/smt/udf_ops_smt.pi) —
that you `include` in *your own* module: it redefines `#=`, `#!=`,
`#<`, `#=<`, `#<=`, `#>`, `#>=` (and the Boolean `#~ #/\ #^ #\/ #=> #<=>`)
to first expand the user functions and then delegate back to the solver.

Tiny example (`cp`), using normal constraint notation (this is
[exs/cp/udf_test.pi](exs/cp/udf_test.pi)):

```picat
import cp.
import udf.
include "udf_ops.pi".        % defines the operator shims (see above)

main =>
    % register the user function used in constraints:
    udf.define($inc(N), $(N+1)),
    X :: 0..10,
    $inc(X) #= 6,            % inc(X) = X+1 = 6  ->  X = 5
    solve([X]),
    println(X),               % 5
    println(udf.evaluate($inc(X))).   % 6
```

The `udf` documentation lives in [doc/udf.tex](doc/udf.tex).
The `udf` examples are:
[exs/cp/udf_functions.pi](exs/cp/udf_functions.pi),
[exs/cp/udf_ops_schedule.pi](exs/cp/udf_ops_schedule.pi),
[exs/sat/udf_functions.pi](exs/sat/udf_functions.pi),
[exs/mip/udf_functions.pi](exs/mip/udf_functions.pi),
[exs/smt/udf_functions.pi](exs/smt/udf_functions.pi).

**Lambdas inside constraints.** A `define` body may also be a LAMBDA
VALUE, and an anonymous lambda can be applied *inside* a constraint
expression or inside a `define` body (`$apply`/`$call`; `call/...` is a
synonym of `apply/...`):

```picat
import cp.
import udf.
include "udf_ops.pi".

main =>
    % Route A: the lambda IS the function.  The head's pattern variables
    % are bound to the call's arguments inside the closure, so addk(5)
    % evaluates to 5+5 = 10:
    udf.define($addk(N), $lambda([Y], Y + N)),
    % a closure over a SOLVER variable stays shared - it becomes part of
    % the constraint (X = Z + K, K a domain variable):
    K :: 1..10,
    udf.define($gsum(_), $lambda([Y], Y + K)),
    % Route B: an anonymous lambda applied inside a constraint ...
    M :: 1..20, Z :: 1..4,
    M #= $apply($lambda([Y], Y*Y), Z) + 1,     % M = Z*Z + 1
    % ... and a HIGHER-ORDER apply: a udf function whose body is a lambda
    % returns the closure, with the call's arguments bound into it:
    udf.define($add(N), $lambda([Y], Y + N)),
    P :: 1..20, W :: 1..10,
    P #= $apply($add(5), W),                    % P = W + 5
    Q :: 1..20,
    Q #= $apply($add(Z), W),                    % Q = W + Z  (Z shared)
    solve([M, Z, P, W, Q]).
```

The lambda's parameters must be variables and their number must equal
the head's arity — this is validated when `define` runs
(`udf_lambda_bad_parameter` / `udf_lambda_arity_mismatch`).  Free
variables of the lambda body are captured: ground values are copied,
and solver variables stay SHARED (a closure over a domain variable).
The first argument of `$apply` must be a literal `$lambda(...)` or a
call to a udf function whose body is a lambda — otherwise
`udf_lambda_bad_function_value` is thrown; applying more arguments than
parameters throws `udf_lambda_arity_mismatch`.  Do not name a udf
function `apply` or `call`.  The test is
[test/udf_check.sh](test/udf_check.sh) — 23 `cp` checks plus generated
`sat`/`mip`/`smt` variants of the constraint checks, so the machinery is
verified against all four solvers.

Solver twins: `import cp2.` / `import sat2.` (in [lib2/](lib2), not
preloaded — run with `PICATPATH` including `lib2`) re-export the whole
`cp`/`sat` surface plus
`count_all_solve(Opts, Vars) = C` — `count_all(solve(Opts, Vars))`
with the zero-slice trap handled in one place (a failed or thrown
count is the count 0; everything else is the exact count), which is
the library-level replacement for the per-callsite `; C = 0`
fallbacks in counting and branch-and-bound loops that also post
`udf` constraints.

Function composition: `import fp.` ([lib2/fp.pi](lib2/fp.pi)) gives
`comp(F, G, X) = F(G(X))` over Picat function-terms (an atom naming a
function, or a term with pre-applied arguments). Used as a value,
`$comp(F, G)` *is* the composite function —
`map($comp($succ, $sq), L)` maps the composition over `L` in one
pass, with no intermediate list, and built-ins compose too
(`$comp($'*'(2), $sq)`). Also `compose(Fs, X)` (n-ary, right-to-left,
`compose([], X) = X`) and `pipe(Fs, X)` (left-to-right).

Lambdas: the same module also implements the (doc-only, unimplemented
in the compiler) `lambda(VList, Exp)` form, udf-style — the function
as a term, evaluated at runtime. Written `$lambda([X], Body)` (always
`$`-quoted) it *is* an anonymous function value:

    import fp.
    F = $lambda([X], X + 1),
    println(F(4)),                        % 5
    map($lambda([X], X * X), [1,2,3])     % [1,4,9]
The body is an expression over the parameters: variables, numbers,
lists, `+ - * / // div mod rem **` (and unary `-`), the comparisons
`> < >= =< == !=` (returning true/false), the built-in
`cond(Boolean, TrueExp, FalseExp)` (short-circuiting — only the chosen
branch is evaluated, so `cond(X == 0, 0, 100 / X)` is safe at `X = 0`;
it works at any nesting depth — inside branches, arithmetic, lists,
call arguments, and comparisons),
and calls of named functions (built-ins included) and of other lambda
values. Comprehension syntax cannot appear in a body (it is syntax,
not a term) — the `collect(F, From, To, P)` helper replaces it: the
example `[I*I : I in 1..X, I*I < X].sum` is written
`sum(collect($sq, 1, X, $lambda([I], I*I < X)))`, with the condition
as a capturing lambda. A worked example with a README explaining how
to build lambdas and every helper — Newton's method, a derivative
operator, an integral, and a pipeline, all as anonymous functions —
is [exs/fp/elegant.pi](exs/fp/elegant.pi) with
[exs/fp/README.md](exs/fp/README.md). Lambdas can also RECURSIVE through
`selfapply(F, X[,Y[,Z]]) = F(F, ...)` — the lambda takes itself as its
first parameter and `selfapply` passes it back:

    FAC = $lambda([Me, N], cond(N =< 1, 1, N * selfapply(Me, N - 1))),
    FAC(FAC, 5)                            % 120

(never self-reference through the variable the lambda is bound to —
that makes the term circular and crashes the interpreter). The module
also gives `truth(Goal) = cond(Goal, true, false)` — the
expression-to-goal bridge, turning any goal into a true/false
expression — and `filterf(P, L)` — filter for function values, since
the built-ins that take a predicate call it as a goal. Lambdas
compose with `comp`/`compose`/`pipe` and capture: a lambda returned
from a lambda binds the outer parameter values, so

    L = $lambda([X], lambda([Y], Y + X)),
    F = L(3),
    F(4)                                  % 7

is a working closure. Errors: applying a lambda of K parameters to N
arguments throws `$lambda_arity_mismatch(K, N)`; a body needing a
variable that is neither a parameter nor captured throws
`$lambda_free_variable(V)`. Goals and comparisons are not part of the
body language. The test is [test/fp_check.sh](test/fp_check.sh).

## 6. Transparent native multicore FD solver — the `fdn` engine

Compiled into the binary automatically; [fdn_hook.pi](emu/fdn_hook.pi)
ships next to the executable and is loaded at start-up.

Every cp `solve/1,2` checks the live constraint network: if it is fully
supported, the whole search runs natively on all cores and the solutions
come back in exactly the base interpreter's own order (including the exact
`backtracks` count); anything else falls back to Picat's own labeling,
unchanged.  A bare cp `solve` inside `count_all` is counted natively, in
parallel.  Programs run unchanged.

Environment variables: `FDN` unset or `0` hook off (exactly the base
interpreter, the default), `FDN=1` opt in to the native fd solver,
`FDN_MAXVAR=n` cap on the network's variables and frames above which
the native path is refused and Picat's own labeling runs (default
200000; `0` = no cap), `FDN_COUNT=0` no native `count_all`,
`FDN_THREADS=n` threads per search, `FDN_VERBOSE=1` per-solve report
on stderr, `FDN_SPAWN=n` pool after n nodes.

Top speedups (measured against the stock Picat 3.9#12 binary when the
base was 3.9#13; re-verify against the stock 4.0 binary for current
figures): queens-15 with `count_all` **71x**,
kakuro solved 1000 times **33x** (single-threaded — posting cost),
pigeon 13/12 **>28x** (the stock binary does not finish in 300 s),
weighted 14-queens branch and bound **9.5x** (native B&B; the option lists
`$min(O)`, `updown`, `split`, `ffc` all went native).

Details, supported propagators, benchmark suite and reference numbers:
[exs/fd_native_mt/README.md](exs/fd_native_mt/README.md).

## 7. Executable Picat scripts in Linux

Picat files with a `#!` first line can be run as executable scripts
(`./prog args`) with the [tools/picat-run](tools/picat-run) wrapper: picat rejects that
line and only loads `*.pi` files, so the wrapper runs a copy with line 1
turned into a comment, the script's directory prepended to `PICATPATH`,
and `${PICAT:-picat}` as the interpreter. Design, installation and
tests: [tools/picat-run.md](tools/picat-run.md).


## 8. Tab completion in the interactive REPL

The interactive REPL (`picat` with no file argument) reads each command
line through a raw-mode line editor compiled into the VM
([emu/getline.c](emu/getline.c)).  It has history (up/down arrows), an
incremental search (ctrl-R, repeated ctrl-R/ctrl-S to cycle, enter to
accept), ctrl-A/ctrl-E/ctrl-F/ctrl-B cursor motion, esc-f/esc-b word
motion, ctrl-K/ctrl-U kills with ctrl-Y yank-back, ctrl-T transpose,
ctrl-O overwrite toggle, ctrl-L redraw, UTF-8 input and word completion
on TAB.  The full key list:

| key | action |
|---|---|
| TAB | complete the word at the cursor (see above) |
| up / down arrows (or ctrl-P / ctrl-N) | previous / next history entry (the line keeps its content at the ends instead of clearing) |
| PageUp / PageDown | 10 history entries back / forward in one go, clamped at the oldest entry / the empty line |
| ctrl-R / ctrl-S | incremental history search back / forward; repeat to cycle matches; typing extends the pattern, ctrl-H/DEL unwinds a char, esc (or ctrl-P/ctrl-N) leaves the search, enter accepts |
| left / right arrows (or ctrl-B / ctrl-F) | cursor left / right (UTF-8 aware) |
| esc-f / esc-b | cursor one word right / left |
| alt-right / alt-left (or ctrl-right / ctrl-left) | cursor one word right / left (`esc[1;3C`/`esc[1;3D`, `esc[1;5C`/`esc[1;5D`) |
| ctrl-A / ctrl-E | cursor to line start / end |
| Home / End | cursor to line start / end (also `esc[H`/`esc[F`, `esc[1~`/`esc[4~` and application-mode `escOH`/`escOF` forms) |
| Delete | delete the char at the cursor (`esc[3~`) |
| Insert | toggle insert / overwrite (`esc[2~`) |
| ctrl-W | kill the word before the cursor (yankable with ctrl-Y) |
| alt-backspace (`esc DEL` / `esc ctrl-H`) | kill back to the start of the previous word; the non-word chars between the cursor and the word are killed too, so a press always deletes something while there is text before the cursor, like in bash (yankable with ctrl-Y) |
| DEL / backspace (ctrl-H) | delete the char left of the cursor |
| ctrl-D | delete the char at the cursor; exits the REPL on an empty line |
| ctrl-K | kill (delete) from the cursor to the end of the line |
| ctrl-U | kill the whole line |
| ctrl-Y | yank (reinsert) the last killed text |
| ctrl-T | transpose the two chars before the cursor |
| ctrl-L | clear the screen and redraw the line |
| ctrl-shift-- (what `ctrl-_` sends) | undo the last edit: kills, deletes, word kills, completion inserts, pastes, transposition and history recall are all undoable; consecutive character inserts undo as one run; 32 levels |
| ctrl-C / ctrl-Z / ctrl-\\ | interrupt / suspend / quit the process (the editor cleans up the terminal, re-raises the signal and redraws afterwards) |

TAB completes the word at the cursor against the VM symbol table: all
loaded predicates and functions (builtins, imported module exports,
interpreted predicates) and the compiler keywords.  The longest common
prefix of the matches is inserted; when nothing more can be inserted and
more than one name matches, the matches are listed in columns (capped at
60).  After the keyword `import`, module names are completed from the
currently loaded modules AND from the module file names (the `.pi`/`.qi`
base names) in the current folder and in the folders of the path — the
full list is `PICATPATH_LIST` when set (the VM rewrites `PICATPATH` to
its first component at startup), else `PICATPATH`.  A word starting with an uppercase letter is a
variable and TAB behaves as tabstops there.  Script runs (`picat file.pi`)
bypass the editor entirely.  Check: [test/completion_check.sh](test/completion_check.sh)
(drives a real pty).

**Qualified names.**  A word containing a `.` or `::` (e.g. `cp.solve`,
`sat.solve`, `cp::so`) is completed from the module's OWN source only:
the part before the separator names the module, and the candidates come
from the clauses defined in `<module>.pi` (searched in the current
folder and the path folders), so `cp.so` + TAB completes to `cp.solve`
while `sat.so` + TAB completes to `sat.solve` — the module qualification
is kept in the inserted text.  A `mod.` word with an empty name lists
the module's defined names (the file's `module`/`import`/`include`/...
directive lines are not counted as definitions).  When TAB lists the
candidates, the listing is printed below the prompt line, a name that is
already fully on the line is not repeated in the listing, and qualified
candidates are shown without their module prefix (the module is already
typed on the line).  The help understands the same forms:
`cp.solve?` shows the clauses that define `solve` in `cp.pi` (with
their comment blocks), falling back to the symbol table when the module
source is not found.

**Online help: `name?`.**  A line that ends with `?` (submitted with
enter) is intercepted inside the line editor: the help for the LAST word
of the line is printed below, and the line itself stays in the editor so
editing can proceed — exactly like the TAB completion listing.  The
query is never handed to the picat compiler and not added to the
history.  `X = plot?` looks up `plot` (the last word), a bare `?` prints
a usage hint and keeps the line.  The help comes live from the picat
path's `.pi` sources (the same list the completion walks): a file
`NAME.pi` in the current folder or a path folder contributes its leading
comment block (the module doc); otherwise the clauses that define `NAME`
in the `.pi` sources on the path are shown, each with the comment block
right above it (the clause body capped at 6 lines, up to 3 clauses);
when nothing is found, the arities the running system knows for the name
are reported from the symbol table.  Without the line editor the line is
swallowed and re-read instead.  Check: [test/completion_check.sh](test/completion_check.sh)
(run 3).


## 9. Pseudo-Boolean constraints — new module `pb` (not preloaded)

`import pb.` lets a solver see pseudo-Boolean constraints in their
native form: the OPB text is emitted directly from the store, so an
external pseudo-Boolean solver (roundingsat, env `PBSOL`) sees the
linear structure. The acceleration class is counting arguments: five
measured families — pigeon hole, perfect matching on an odd vertex
count, the mutilated chessboard, even colouring, subset cardinality —
where the OPB form IS the UNSAT proof and the direct clausal encoding
is exponential for CDCL solvers (PHP(10): ~17 ms vs ~1.6 s for kissat
on the raw clause set; at N=12 the clausal path takes >300 s where
the OPB form stays ~10 ms). Caveat: the built-in sat and cp paths do
NOT use the direct encoding — their lowering of the cardinality
constraints carries the counting in auxiliary structure, so they
answer in milliseconds too; the exponential separation shows only
against direct clausal encodings. Requirements, usage and examples:
[exs/pb/README.md](exs/pb/README.md).


## 10. Check mode: `picat -c`

The native build of this branch accepts a `-c` flag: `picat -c FILE.pi`
compiles and lints the file — reporting compiler errors as usual plus a
static lint (unbalanced brackets, keyword typos, misspelled or duplicated
clause groups, singletons, suspicious unbound variables) — without ever
running the program. The exit code is nonzero when the compile fails or
the lint finds errors, which makes the flag usable in editors, scripts
and CI as a syntax/style check.

## 11. Generic building blocks — [emu/generic.c](emu/generic.c) + the `lib2` modules

The native binary now carries a small generic primitive layer
([emu/generic.c](emu/generic.c), compiled with `-DGENERIC`) with ten Picat modules
over it in [lib2/](lib2): the dynamic-library FFI (`so.pi`), integer-fd
sockets with a readiness wait (`sock.pi`, `sock_select`), child
processes (`proc.pi`), clocks and the easy sleep (`timex.pi`:
`sleep_ms`/`usleep`), terminal key input (`key.pi`:
`key_raw`/`key_wait`/`key_ready` — the easy "wait until enter/esc is
pressed"), and the pure-Picat modules
`bits.pi`, `jsonx.pi` (JSON parse/emit), `csvx.pi`, `logx.pi` and
`testx.pi`. The two most useful are the FFI and networking:

* **FFI (`so.pi`)** — any shared library can be loaded at runtime and
  its functions called through a small marshalling type language
  (`i/u/p/s/b/d` for long, unsigned long, pointer, char*, bytes and
  double). One real example, printing the SHA-256 of "abc" with
  libcrypto:

  ```picat
  import so.
  main =>
      so_open("libcrypto.so", H),
      so_sym(H, "SHA256", Ptr),
      buf_alloc(32, Out),
      so_call(ptr, Ptr, [$b("abc"), $i(3), $p(Out), $i(32)], _),
      buf_peek(Out, 32, Digest),
      buf_free(Out),
      so_close(H),
      foreach (B in Digest) printf("%02x", B) end, nl.
  ```

* **Networking (`sock.pi`)** — sockets as integer file descriptors
  (the same form the OS uses, so a subprocess pipe or a TUN device fd
  is interchangeable with a socket), with a readiness wait:

  ```picat
  import sock.
  main =>
      sock_socket(af_inet(), sock_dgram(), Ufd),
      sock_bind(Ufd, ipv4("0.0.0.0"), 8907),
      repeat,
          sock_recvfrom(Ufd, 4096, Data, Addr, Port, _),
          sock_sendto(Ufd, Data, Addr, Port, _),
          fail.                       % a UDP echo server
  ```

  `sock_select(ReadFds, TimeoutMs, Ready)` waits for readability with
  a timeout — the event-loop primitive for servers that own several
  fds. [exs/miniweb/](exs/miniweb) has a complete tiny HTTP server (`GET
  /queens?n=N` answers the board as HTML or the solution as JSON)
  and a UDP echo pair.

`test/generic_check.sh [--native DIR] [--wasm]` validates
the whole layer (the FFI over libcrypto, UDP echo through
`sock_select`, spawn/wait over pipes, JSON/CSV round trips, and the
pure-Picat modules under the wasm build). The module APIs, the
native-only vs pure-Picat split and the wasm caveats are in
[lib2/README.md](lib2/README.md).


## 12. Charts — the `surface` contract and the `gog` mini grammar of graphics

A renderer-agnostic drawing surface ([lib2/surface.pi](lib2/surface.pi)): a 2D
matrix of packed colors with clipping, the drawing primitives
(line/rect/circle/polygon), a 5x7 bitmap font with anchors, 16 named
colors and ramps. The SAME matrix renders to a PPM file
(`surface_write_ppm`, pure Picat — works everywhere including wasm),
to a GLX window (`surface_gl.pi`: the same matrix via glDrawPixels,
needs an X display like the opengl demo), or to a browser canvas (the
webasm build can convert it into ImageData).

On top of it, the mini grammar of graphics ([lib2/gog.pi](lib2/gog.pi)):
charts from a spec map — `bar`/`barh`/`line`/`point`/`area`/`tile`
geoms, continuous or categorical scales with nice ticks, axis titles,
categorical palettes or value ramps, and small-multiples facet grids.
The novel part: the x tick labels are **laid out by the CP solver** —
each label is horizontal or rotated by 90 degrees, no two labels
overlap, and the number of rotated labels is minimised (a real
constraint program over the image geometry, solved before any pixel
is drawn).

```picat
import gog.
main =>
    gog_render(new_map([geom = bar,
                        data = [(january, 12), (february, 19), (march, 3)],
                        title = "Monthly values",
                        xlab = "Month", ylab = "Value",
                        fill = col_steel()]),
               "bars.ppm").
```

`gog_show(Spec[, Ms])` opens the same chart in a GLX window. Four
examples with committed sample images are in [exs/gog/](exs/gog)
(bars, the CP label showcase with long names, line/point/area, a
facet sweep); the spec keys and the run commands are in
[exs/gog/README.md](exs/gog/README.md), the summary in [doc/gog.md](doc/gog.md).
`test/surface_check.sh` probes the surface primitives pixel by pixel;
`test/gog_check.sh` compiles the three modules, runs the four
examples and validates the rendered PPMs.

The live-animation examples in [exs/animation/](exs/animation) are
built on the unified graphics library
([lib2/graphics.pi](lib2/graphics.pi)), so an application fills the
scene and runs a `while` loop of poll/draw/show with no X11 calls, raw
OpenGL, NDC math or C pointers.  Natively that library draws through a
GLX/X11 backend; under webasm the build swaps it for a pure-Picat
canvas/WebGL backend ([lib2/gfx_web.pi](lib2/gfx_web.pi)), so the same
files run in a browser tab.  Below the unified library, three
self-contained animation libraries in [lib2/](lib2) own the
OpenGL/GLX/FFI work for lower-level programs:
fixed-function 3D graphics ([gl3d.pi](lib2/gl3d.pi): a GLX window with
depth-tested lit spheres, a wire-cube mesh, Picat-built frustum and
camera matrices, mouse-drag orbit), the trivially-easy 2D animation
([anim2d.pi](lib2/anim2d.pi): unit sprites — discs, squares, arbitrary convex
polygons — placed as mutable instance maps in plain pixel coordinates
with per-instance rotation), and a dynamic strip chart for very fast
time series ([plot2d.pi](lib2/plot2d.pi): min/max decimation to two vertices
per pixel column, a last-N or show-all display mode bounded by
progressive decimation, line color/thickness/antialiasing and a
pinned y range). All three share the fps facility: `Fps =
anim_fps(Win)` is a live reading of the current frame rate anywhere
in the loop, and one call prints the exit report (`"balls: 300
frames in 5.0 s (60.0 fps)"`).

Four examples: <b>balls.pi</b> draws N bouncing balls in 2D;
<b>cubeballs.pi</b> animates them inside a 3D cube; <b>watch.pi</b> is
an analog watch starting at the current wall-clock time running 10x
faster (three rotated polygon hands); <b>chirp.pi</b> is a strip chart
of a noisy repeating radar chirp advancing 120 values/s.
`test/animation_check.sh` and `test/animation_cube_check.sh` render
frames under Xvfb and validate the pixels, as do
`test/watch_check.sh` (the watch pose verified geometrically) and
`test/plot2d_check.sh` (five chart setups). The APIs and the
FFI/OpenGL lessons are in [exs/animation/README.md](exs/animation/README.md).


__Current version 4.0__ (the experimental branch carries the upstream 4.0
standard-library blob and the 4.0 C sources, merged from `main`; the interpreter
banner reports the build commit and the base version).