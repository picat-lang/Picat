# Reified global constraints — `global_reif` and `global_reif_graph`

The `experimental` branch adds reified/test variants of the "flat"
global constraints: two new modules, `global_reif.pi` and
`global_reif_graph.pi`, shipped identically in both `lib/` and `lib2/`
(the `lib2/` copies are what the solver twins `cp2`/`sat2` include).

## Definitions

- **Reification** — turning a constraint into a Boolean: `B` is 1 iff
  the constraint holds, 0 iff it does not, for any (possibly
  non-ground) arguments.
- **`g_reif(Args, B)` / `g_test(Args, B)`** — for a global constraint
  `g(Args)`, these are *normal constraints* (the arguments need not be
  grounded) such that `B = 1` iff `g(Args)` holds. `g_test` is a
  synonym for `g_reif` (the "test" reading: `B` is 1 iff the predicate
  succeeds).
- **Flat global** — a global constraint whose semantics is a relation
  over its arguments (e.g. `all_different`), as opposed to one whose
  reification only exists at the C propagator level (e.g. `cumulative`,
  `diffn` — not provided).

The definitions are store-independent plain Picat, built from reified
`#= #!= #< #=< #>= #>` sub-constraints of dvar operands, combined with
`min` (AND) and `max` (OR) over the resulting dvars — so they work
with any store that provides the reified comparison operators.

## What is provided

`global_reif.pi`:

| predicate pair | constraint |
|---|---|
| `all_different_reif` / `all_different_test` | all pairwise different (one Boolean per unordered pair, AND-folded) |
| `all_distinct_reif` / `all_distinct_test` | same solution set as `all_different` (identical semantics) |
| `all_different_except_0_reif` / `_test` | non-zero values all different |
| `increasing_reif` / `_test`, `increasing_strict_reif` / `_test` | monotone orders (and the decreasing twins) |
| `lex_le_reif` / `_test`, `lex_lt_reif` / `_test` | lexicographic order over equal-length lists |
| `scalar_product_reif` / `_test` | a weighted sum relation |
| `element_reif` / `_test`, `element0_reif` / `_test` | `Xs[I] = V` (and the 0-indexed variant) |
| `table_in_reif` / `_test`, `table_notin_reif` / `_test` | the row table constraint (rows may be lists or tuples) |
| `count_reif` / `_test` | `count(V, FDVars, Rel, N)` — a relation between the count and N |
| `global_cardinality_reif` / `_test` | the V-N pairs form |
| `assignment_reif` / `_test` | inverse permutations |
| `neqs_reif` / `_test` | a list of `X #!= Y` |
| `notin_reif` / `_test` | variables outside a ground domain |
| `matrix_element_reif` / `_test` | `M[I,J] = MIJ` |
| `regular_reif` / `_test` | a DFA/NFA over a ground transition matrix `M[state,symbol]` (the NFA is determinized at posting time) |

`global_reif_graph.pi` adds the graph reifications: `circuit_reif` /
`circuit_test` and `subcircuit_reif` / `subcircuit_test`.

**Not provided** (they would reify only at the C propagator level):
`cumulative`, `diffn`, `serialized`, `disjunctive`.

## How to use it

The modules are **not self-contained**: their internal `::` and
`#<=>` posts need a solver's context, so a direct `import
global_reif.` fails at runtime with `Undefined procedure: :: /2`.
Two working usages:

1. **Through the solver twins** — `import cp2.` or `import sat2.`
   (<a href="../lib2/cp2.pi" target="_blank" rel="noopener noreferrer">cp2</a>/<a href="../lib2/sat2.pi" target="_blank" rel="noopener noreferrer">sat2</a> include both
   files; see <a href="udf.md" target="_blank" rel="noopener noreferrer">udf.md</a>):

   ```picat
   import cp2.
   main =>
       Xs = [1, 2],
       increasing_reif(Xs, B),
       println(B).                 % 1
   ```

2. **Include the file in your own module** that imports a solver
   (verified):

   ```picat
   import cp.
   include "global_reif.pi".

   main =>
       X :: 1..3, Y :: 1..3,
       all_different_reif([X, Y], B1),   % B1 = 1 iff X != Y
       lex_le_reif([X, Y], [1, 1], B3),  % B3 = 1 iff [X,Y] =< [1,1]
       solve([X, Y, B3]),
       println([X, Y, B3]).        % e.g. [1,1,1]
   ```

   (run with `PICATPATH` including `lib` or `lib2` so the include
   resolves).

Both readings of a reification work on non-ground arguments: with
ground arguments `B` is decided immediately; with dvar arguments and
`B` unbound, solving forces `B` to the ground truth value.

## Test

<a href="../test/reif_globals_check.sh" target="_blank" rel="noopener noreferrer">test/reif_globals_check.sh</a> verifies the reified versions of
`global_cardinality`, `assignment`, `neqs`, `notin`, `matrix_element`
and `regular` against the un-reified constraints, on the `cp2` module,
twice — with the fdn engine off and on (the reified globals build
bp-level reifications, and a transparent fdn fallback must give
identical results). Two checks per constraint:

- **truth-value equivalence**: enumerating every ground assignment,
  the reified constraint with `B = 1` accepts exactly the assignments
  the un-reified one accepts, and with `B = 0` exactly the complement;
- **faithfulness**: on a dvar model with `B` unbound (`solve_all`), `B`
  is always forced to a ground value matching the un-reified truth.
