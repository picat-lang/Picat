# Structured concurrency for Picat — `parblock` and the PVM substrate

The `experimental` branch adds a structured-concurrency construct
family for Picat: **`parblock`** (the sequential semantics), **`parblock_pvm`**
(the fork()-ed workers backend) and **`parblock_pvm_dyn`** (the dynamic
work-sharing backend), built on a parallel virtual machine — the
**PVM** — implemented in <a href="../emu/par.c" target="_blank" rel="noopener noreferrer">emu/par.c</a> and <a href="../emu/parvm.c" target="_blank" rel="noopener noreferrer">emu/parvm.c</a>.

This guide gives the API and the contracts. The complete example sets
and the measured acceleration matrix are in
<a href="../exs/parallel/README.md" target="_blank" rel="noopener noreferrer">exs/parallel/README.md</a>,
<a href="../exs/parallel/parblock/README.md" target="_blank" rel="noopener noreferrer">exs/parallel/parblock/README.md</a> and
<a href="../exs/parallel/pvm/README.md" target="_blank" rel="noopener noreferrer">exs/parallel/pvm/README.md</a>.

## Definitions

- **Structured concurrency** — parallel work whose lifetime is bounded
  by an enclosing construct: every combinator takes a list of tasks,
  runs them, and returns when all (or the winner) are done; results
  have a defined order.
- **Task** — a function reference written `{F}` or `{F, A}` (an
  unqualified name visible in the calling program, optionally with a
  pre-applied argument).
- **PVM** — the parallel virtual machine: `fork()`-ed copy-on-write
  worker processes whose only inter-process state is one POSIX
  shared-memory block; up to **4096** workers per session. Terms cross
  the process boundary as flat, address-free word buffers (the codec
  in <a href="../emu/parvm.c" target="_blank" rel="noopener noreferrer">emu/parvm.c</a>).
- **Contract** — the behavior the asynchronous backends must honour
  for each combinator (result order, exception propagation,
  at-most-once effects). Every contract is validated by two-way test
  batteries, not by wall-clock outcomes.

The modules live in `lib2/` — run with
`PICATPATH=<picat>/lib2 picat yourfile.pi`.

## The sequential core (`import parblock.`)

Everything runs in written order; the contracts:

| call | semantics |
|---|---|
| `par_run(Tasks) = Rs` | all tasks run, results in task order; a task exception aborts the whole par |
| `map_par(F, Xs) = Ys` | ordered parallel map (== `map` today) |
| `race(F, Xs) = (W, Y)` | the first `X` in written order whose `F(X)` terminates with a value wins; a throwing candidate drops out; all-but-none throwing throws `$parblock_race_empty(Xs)` |
| `map_race(Fs, Xs) = Ys` | per element `X`, the first `F` in `Fs` (written order) to terminate with `F(X)` wins |
| `par_any(P, Xs) = [sat, X] \| none` | first `X` with `P(X)` |
| `par_all(P, Xs) = ok \| [fail, X]` | fail-fast predicate check |
| `effect0(F)` / `effect1(F, A)` | runs AT MOST ONCE per key for the life of the program, even when the surrounding search backtracks and re-executes the call |
| `detach0(F) = H` / `detach1(F, A) = H` / `collect(H) = V` | the task's value, or the rethrown exception, exactly once |

## The PVM backends (`import parblock_pvm.`)

The same contracts over up to 4096 fork()-ed workers (`NT = 0` falls
back to the serial core):

- `par_run(NT, Tasks) = Rs` — the fixed-chunk split; results in task
  order regardless of which worker ran what.
- `race(NT, F, Xs)`, `race_res(NT, F, Xs)`, `par_any(NT, P, Xs)`,
  `par_all(NT, P, Xs)`, `map_par(NT, F, Xs)`, `map_race(NT, Fs, Xs)` —
  the **mode-1 portfolio**: candidates are forked at choice points
  under the pool size `NT`; the first to COMPLETE wins, the rest are
  killed.
- the **block forms** — statement-level versions:
  `race_begin(NT)`, then a plain disjunction of `race_cl(I, F)`
  clauses with a trailing `true` (the exhaustion/found landing), then
  `race_end(R)` with `R = [won, I, V]` (every clause dropped after the
  collect throws `$parblock_raceb_empty`); `par_begin(NT)` /
  `par_cl(I, F)` / `par_end(Rs)` is the statement-level `par_run`.

```picat
% the smallest perfect number > 496: race_res, the mode-1 portfolio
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
% the same race as a block form
main =>
    race_begin(4),
    ( race_cl(1, sol_mersenne)     % candidates are clauses, tried in
    ; race_cl(2, sol_sigma)        % parallel; the first to COMPLETE
    ; race_cl(3, sol_sequence)     % wins
    ; true ),
    race_end(R),
    R = [won, I, V],
    println(V).
```

## Dynamic work sharing (`import parblock_pvm_dyn.`)

- `par_run_dyn(NT, Tasks) = Rs` — the dynamic shared-cursor backend.
  Every worker claims its NEXT free task index from a session-wide
  cursor (`bp.pvm_claim`) instead of receiving a fixed chunk, so
  uneven task costs do not strand a whole chunk's fast siblings behind
  one slow task.

## Minimal `par_run` example

```picat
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

**Caveat:** task names in `{F}` / `{F, A}` must be UNQUALIFIED
references visible in the calling program — a module-qualified dynamic
dispatch of a function hangs (engine bug).

## The PVM builtins underneath (`bp.*`)

The combinator family sits on PVM entry points callable directly
(`bp.pvm_fork(NT, Mode, C)`, `bp.pvm_fork_rw(NT, M)` for first-wins
races, `bp.pvm_delegate(On)`, `bp.pvm_worker_id(I)`,
`bp.pvm_chunk(Lo, Hi)`, `bp.pvm_claim(Max, V)`, `bp.pvm_report(T)`,
`bp.pvm_collect(R)`, `bp.pvm_solution(S)`). The complete builtin
reference table — session arming, modes 1/2/3, report-by-value
semantics, the completion-marker protocol — is in
<a href="../exs/parallel/README.md" target="_blank" rel="noopener noreferrer">exs/parallel/README.md</a> ("Builtin
reference"). On single-engine targets (`PAR_THREADS = 0`, e.g. the
webasm build) the same names run a serial fallback.

## Data-parallel thread layer (`pp`)

The related module <a href="../lib2/pp.pi" target="_blank" rel="noopener noreferrer">lib2/pp.pi</a> gives a functional front
end (`psum`, `pprod`, `pmin`, `pmax`, `pscan`, `pscale`, `pfib`) over
the C data-parallel engine (<a href="../lib2/par.pi" target="_blank" rel="noopener noreferrer">lib2/par</a>) and real-OS threads
(<a href="../lib2/thread.pi" target="_blank" rel="noopener noreferrer">lib2/thread</a>), with sequential Picat reference implementations for
baseline timing. All reduce/scan arithmetic is 64-bit two's-complement
mod 2^64; large results are returned as exact bigints. Examples:
<a href="../exs/parallel/par_reduce.pi" target="_blank" rel="noopener noreferrer">exs/parallel/par_reduce.pi</a>, <a href="../exs/parallel/par_scan_fib.pi" target="_blank" rel="noopener noreferrer">exs/parallel/par_scan_fib.pi</a>,
<a href="../exs/parallel/threads_fork_join.pi" target="_blank" rel="noopener noreferrer">exs/parallel/threads_fork_join.pi</a>, <a href="../exs/parallel/threads_mutex_race.pi" target="_blank" rel="noopener noreferrer">exs/parallel/threads_mutex_race.pi</a>.
