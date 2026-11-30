# Pseudo-Boolean constraints — the `pb` module

`import pb.` lets a solver see pseudo-Boolean constraints in their
**native form**: the OPB text is emitted directly from the constraint
store, so an external pseudo-Boolean solver sees the linear structure
of the program. The acceleration class is *counting arguments* — the
pigeon-hole family, where the OPB form IS the UNSAT proof and the
direct clausal encoding is exponential for CDCL solvers.

**The detailed guide is the example-folder README:**
[exs/pb/README.md](../exs/pb/README.md) — the roundingsat solver, the
requirements table per example, where pb has an advantage (and where
it loses), the five pb-advantage families, and the run commands. This
page is the summary.

## Definitions

- **pseudo-Boolean (PB) constraint** — a linear constraint over 0/1
  variables with integer weights, e.g. `3*x1 + 2*x2 - x3 >= 4`.
- **OPB format** — the standard text format for pseudo-Boolean models
  (a `* #variable= ... #constraint= ...` comment header, then one
  weighted sum per line). What the `pb` module emits.
- **roundingsat** — the external pseudo-Boolean solver the module
  talks to (env `PBSOL`); a cutting-planes solver from the MIAO
  research group (<a href="https://gitlab.com/MIAOresearch/software/roundingsat" target="_blank" rel="noopener noreferrer">gitlab.com/MIAOresearch/software/roundingsat</a>).

## Summary

- The module works with the **built-in** cp/sat paths too: the
  solver-agnostic examples run with nothing beyond Picat. The pb path
  needs `PBSOL=<path>/roundingsat PICATPATH=<picat>/lib2`.
- Measured advantage (the counting/cardinality class): PHP(10) UNSAT
  in ~17 ms on the OPB form vs ~1580 ms for kissat on the clausal
  encoding; at N=12 the CNF path takes >300 s where the OPB form
  stays ~10 ms.
- Structural advantage beyond speed: one OPB line vs 24 MB of CNF at
  k=100 for the even-colouring family (the quadratic encoding
  blow-up).
- **Caveat**: the built-in sat and cp paths do NOT use the direct
  encoding — their lowering of cardinality constraints carries the
  counting in auxiliary structure and answers in milliseconds too; the
  exponential separation shows only against *direct clausal*
  encodings. And pb LOSES on the SAT-search side for problems like
  Ramsey (K=4, N=15: pb ~1.7 s vs ~73 ms for kissat on the CNF).

## Files

| file | what it shows |
|---|---|
| [exs/pb/php_matrix.pi](../exs/pb/php_matrix.pi), [exs/pb/php_bench.pi](../exs/pb/php_bench.pi) | the pigeon-hole class, the measured pb advantage |
| [exs/pb/parity.pi](../exs/pb/parity.pi) | the encoding-compactness advantage |
| [exs/pb/ramsey.pi](../exs/pb/ramsey.pi) | the case where pb loses |
| [exs/pb/php_card.pi](../exs/pb/php_card.pi), [exs/pb/pmodd.pi](../exs/pb/pmodd.pi), [exs/pb/mchess.pi](../exs/pb/mchess.pi), [exs/pb/evencol.pi](../exs/pb/evencol.pi) | the pb-advantage families (deterministic generators, sized by the command line) |
| [exs/pb/pb_test.pi](../exs/pb/pb_test.pi) | correctness checks against roundingsat |
| [exs/pb/pigeons.pi](../exs/pb/pigeons.pi), [exs/pb/cnf.pi](../exs/pb/cnf.pi), [exs/pb/knapsack.pi](../exs/pb/knapsack.pi), [exs/pb/strict.pi](../exs/pb/strict.pi), [exs/pb/mv.pi](../exs/pb/mv.pi) | the small solver-agnostic demos |

## Test

[test/pb_families_bench.sh](../test/pb_families_bench.sh) measures the five families with `import
pb` / `import cp` / `import sat`.
