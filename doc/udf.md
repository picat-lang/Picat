# User-defined functions in constraints — the `udf` module

The built-in solvers (`cp`, `sat`, `mip`, `smt`) do not support calling
*your own* functions inside constraint expressions. The `experimental`
branch adds the `udf` module (<a href="../lib2/udf.pi" target="_blank" rel="noopener noreferrer">lib2/udf.pi</a>) that makes
this possible, plus one small *operator file* per solver so you can use
normal constraint notation, and lambda-valued function bodies.

**This feature is very experimental and the syntax is not yet ideal** —
see the caveats. The formal documentation also lives in
<a href="udf.tex" target="_blank" rel="noopener noreferrer">doc/udf.tex</a>.

## Definitions

- **user-defined function (udf)** — a Picat function you register with
  `udf.define` so it can appear *inside* a constraint expression;
  solvers expand it before compiling the constraint.
- **operator file** — a small file that redefines the constraint
  operators (`#=`, `#!=`, ...) to first expand user functions and then
  delegate back to the solver. One per solver, shipped in the example
  folders; you `include` it in *your own* module.
- **`$`-quoting** — the Picat `$` keeps a term unevaluated. A udf
  *registration* and every *use* are `$`-quoted terms (a plain `f(X)`
  in a non-constraint expression would be an ordinary function call).
- **solver twin** — a `lib2` module (`cp2`, `sat2`) that re-exports a
  solver's whole surface plus one counting helper (below).

## How to use it

Because the solvers' own `#=`, `#>=`, ... treat expressions as terms,
they cannot expand a user function. The feature therefore ships one
operator file per solver —
<a href="../exs/cp/udf_ops.pi" target="_blank" rel="noopener noreferrer">exs/cp/udf_ops.pi</a> (`cp`; also in
<a href="../lib2/udf_ops.pi" target="_blank" rel="noopener noreferrer">lib2/udf_ops.pi</a>),
<a href="../exs/sat/udf_ops_sat.pi" target="_blank" rel="noopener noreferrer">exs/sat/udf_ops_sat.pi</a>,
<a href="../exs/mip/udf_ops_mip.pi" target="_blank" rel="noopener noreferrer">exs/mip/udf_ops_mip.pi</a>,
<a href="../exs/smt/udf_ops_smt.pi" target="_blank" rel="noopener noreferrer">exs/smt/udf_ops_smt.pi</a> —
that you `include` in your own module: it redefines `#=`, `#!=`, `#<`,
`#=<`, `#<=`, `#>`, `#>=` (and the Boolean `#~ #/\ #^ #\/ #=> #<=>`)
to first expand the user functions and then delegate back to the
solver.

Tiny example (`cp`; this is <a href="../exs/cp/udf_test.pi" target="_blank" rel="noopener noreferrer">exs/cp/udf_test.pi</a>,
verified: prints `5` then `6`):

```picat
import cp.
import udf.
include "udf_ops.pi".        % defines the operator shims

main =>
    % register the user function used in constraints:
    udf.define($inc(N), $(N+1)),
    X :: 0..10,
    $inc(X) #= 6,            % inc(X) = X+1 = 6  ->  X = 5
    solve([X]),
    println(X),               % 5
    println(udf.evaluate($inc(X))).   % 6
```

Run from the repo root: `PICATPATH=lib2 emu/picat exs/cp/udf_test.pi`
(`udf` lives in `lib2/`; the `include` resolves relative to the
program's directory).

## The API

| call | meaning |
|---|---|
| `udf.define(Head, Body)` | register the function: `Head` is the `$`-quoted pattern (`$inc(N)`), `Body` the `$`-quoted expression (`$(N+1)`) or a lambda value (below) |
| `udf.evaluate(Term)` | evaluate a `$`-quoted udf call *outside* a constraint (ground arguments) |
| the redefined operators | inside constraints, expand the registered functions and delegate to the solver |

## Lambdas inside constraints

A `define` body may also be a LAMBDA VALUE, and an anonymous lambda
can be applied *inside* a constraint expression or inside a `define`
body (`$apply`/`$call`; `call/...` is a synonym of `apply/...`):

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

Rules and errors:

- the lambda's parameters must be variables and their number must
  equal the head's arity — validated when `define` runs
  (`udf_lambda_bad_parameter` / `udf_lambda_arity_mismatch`);
- free variables of the lambda body are captured: ground values are
  copied, and **solver variables stay SHARED** (a closure over a
  domain variable becomes part of the constraint);
- the first argument of `$apply` must be a literal `$lambda(...)` or a
  call to a udf function whose body is a lambda — otherwise
  `udf_lambda_bad_function_value` is thrown;
- applying more arguments than parameters throws
  `udf_lambda_arity_mismatch`;
- do not name a udf function `apply` or `call`.

## Solver twins: `cp2` / `sat2` and `count_all_solve`

`import cp2.` / `import sat2.` (in `lib2/`, not preloaded — run with
`PICATPATH` including `lib2`) re-export the whole `cp`/`sat` surface
plus:

- `count_all_solve(Opts, Vars) = C` — `count_all(solve(Opts, Vars))`
  with the zero-slice trap handled in one place: a failed or thrown
  count is the count **0**; everything else is the exact count. This
  is the library-level replacement for the per-callsite `; C = 0`
  fallbacks in counting and branch-and-bound loops that also post
  `udf` constraints.

`cp2` and `sat2` also **include** the reified-globals modules — see
<a href="reified_globals.md" target="_blank" rel="noopener noreferrer">reified_globals.md</a> — so importing them gives the
reified global constraints too.

## Function composition (`fp`)

Related, in the same area: `import fp.` (<a href="../lib2/fp.pi" target="_blank" rel="noopener noreferrer">lib2/fp.pi</a>)
gives `comp(F, G, X) = F(G(X))` over Picat function-terms; used as a
value, `$comp(F, G)` *is* the composite function — see
<a href="fp.md" target="_blank" rel="noopener noreferrer">fp.md</a>.

## Examples

| file | what it shows |
|---|---|
| <a href="../exs/cp/udf_test.pi" target="_blank" rel="noopener noreferrer">exs/cp/udf_test.pi</a> | the minimal `cp` example (above) |
| <a href="../exs/cp/udf_functions.pi" target="_blank" rel="noopener noreferrer">exs/cp/udf_functions.pi</a> | several user functions in `cp` constraints |
| <a href="../exs/cp/udf_ops_schedule.pi" target="_blank" rel="noopener noreferrer">exs/cp/udf_ops_schedule.pi</a> | a scheduling model with udf constraints |
| <a href="../exs/sat/udf_functions.pi" target="_blank" rel="noopener noreferrer">exs/sat/udf_functions.pi</a>, <a href="../exs/mip/udf_functions.pi" target="_blank" rel="noopener noreferrer">exs/mip/udf_functions.pi</a>, <a href="../exs/smt/udf_functions.pi" target="_blank" rel="noopener noreferrer">exs/smt/udf_functions.pi</a> | the same machinery against the other solvers (each with its own operator file in the same folder) |
| <a href="../exs/fp/udf_lambda.pi" target="_blank" rel="noopener noreferrer">exs/fp/udf_lambda.pi</a> | the lambda extension as a constraint body |

## Test

<a href="../test/udf_check.sh" target="_blank" rel="noopener noreferrer">test/udf_check.sh</a> — 23 `cp` checks plus generated `sat`/`mip`/`smt`
variants of the constraint checks, so the machinery is verified against
all four solvers.

## Caveats

- every udf *use* must be written `$f(X)` (a `$`-quoted term); a plain
  `f(X)` is an ordinary function call;
- the operator files *redefine* the constraint operators in YOUR
  module — including one changes the constraint syntax of that module
  only;
- the solvers see the EXPANDED constraint (the user function is inlined
  before solving), so no propagation happens through the function
  itself — the expansion is the semantics.
