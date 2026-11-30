# Function values, lambdas, composition — the `fp` module

The `fp` module ([lib2/fp.pi](../lib2/fp.pi)) brings functional
programming constructs to Picat with **no compiler changes**: first-class
function values, anonymous functions (lambdas) with closures and
recursion, function composition and pipelines — built entirely on
Picat's own function-terms.

**The detailed guide is the example-folder README:**
[exs/fp/README.md](../exs/fp/README.md) — it explains function-terms,
how to build a lambda, the body language, every helper (`collect`,
`cond`, `truth`, `filterf`, `selfapply`), closures, recursion, error
terms, and compares the same program in Picat 4.0's native
anonymous-function syntax. This page is the summary and the index.

## Summary

- **Lambda**: `$lambda([X1,...,Xk], Body)` (always `$`-quoted) is an
  anonymous function value (this file is `fp_demo.pi`; run it with
  `PICATPATH=lib2:lib emu/picat fp_demo.pi` — verified: `5`, then
  `[1,4,9]`):

  ```picat
  module fp_demo.
  import fp.
  main =>
      F = $lambda([X], X + 1),
      println(F(4)),                        % 5
      map($lambda([X], X * X), [1,2,3]).    % [1,4,9]
  ```

  Note: binding a lambda and calling it (`F(4)`) works in any program;
  passing a lambda value INTO a higher-order built-in like `map`
  requires the program to be a module (declare `module <name>.` at the
  top) — a module-less program fails with `Undefined procedure:
  map/2` (verified on this build).

- **Body language**: variables, numbers, atoms, strings, lists;
  arithmetic `+ - * / // div mod rem **`; the comparisons
  `> < >= =< == !=` (returning `true`/`false` — in Picat itself
  comparisons are goals, not expressions); the short-circuiting
  `cond(Boolean, TrueExp, FalseExp)` at any nesting depth; calls of
  named functions (built-ins included) and of other lambda values.
- **Closures and capture**: a lambda returned from a lambda binds the
  outer parameter values; free variables of the body are captured.
- **Recursion**: `selfapply(F, X[,Y[,Z]]) = F(F, ...)` — the lambda
  takes itself as its first parameter (never self-reference through
  the variable the lambda is bound to — that makes the term circular).
- **Composition**: `comp(F, G, X) = F(G(X))` over function-terms; as a
  value, `$comp(F, G)` *is* the composite — `map($comp($succ, $sq), L)`
  in one pass, no intermediate list; built-ins compose too
  (`$comp($'*'(2), $sq)`). Also `compose(Fs, X)` (n-ary,
  right-to-left, `compose([], X) = X`) and `pipe(Fs, X)`
  (left-to-right).
- **Helpers**: `collect(F, From, To, P)` replaces comprehension syntax
  in a body (`sum(collect($sq, 1, X, $lambda([I], I*I < X)))`);
  `truth(Goal) = cond(Goal, true, false)` is the expression-to-goal
  bridge; `filterf(P, L)` is filter for function values.
- **Errors**: applying a lambda of K parameters to N arguments throws
  `$lambda_arity_mismatch(K, N)`; a body needing a variable that is
  neither a parameter nor captured throws `$lambda_free_variable(V)`.

## Run

The module is not preloaded — run with `PICATPATH` including `lib2`:

```sh
PICATPATH=.:./lib2 emu/picat exs/fp/elegant.pi
```

## Files

| file | what it shows |
|---|---|
| [exs/fp/elegant.pi](../exs/fp/elegant.pi) | Newton's method, a derivative operator, an integral, and a pipeline — all as anonymous functions |
| [exs/fp/elegant_native.pi](../exs/fp/elegant_native.pi) | the same program in Picat 4.0's NATIVE anonymous-function syntax (no `fp` import; notes on the closures-cannot-be-self-applied limit) |
| [exs/fp/udf_lambda.pi](../exs/fp/udf_lambda.pi) | the same lambda construct as the body of a user-defined function in constraints ([udf.md](udf.md)) |

## Test

[test/fp_check.sh](../test/fp_check.sh) validates the module.
