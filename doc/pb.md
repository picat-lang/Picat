# Pseudo-Boolean constraints — the `pb` module

`import pb.` lets a solver see pseudo-Boolean constraints in their
**native form**: the OPB text is emitted directly from the constraint
store, so an external pseudo-Boolean solver sees the linear structure
of the program. The acceleration class is *counting arguments* — the
pigeon-hole family, where the OPB form IS the UNSAT proof and the
direct clausal encoding is exponential for CDCL solvers.

**The detailed guide is the example-folder README:**
<a href="../exs/pb/README.md" target="_blank" rel="noopener noreferrer">exs/pb/README.md</a> — the roundingsat solver, the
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
| <a href="../exs/pb/php_matrix.pi" target="_blank" rel="noopener noreferrer">exs/pb/php_matrix.pi</a>, <a href="../exs/pb/php_bench.pi" target="_blank" rel="noopener noreferrer">exs/pb/php_bench.pi</a> | the pigeon-hole class, the measured pb advantage |
| <a href="../exs/pb/parity.pi" target="_blank" rel="noopener noreferrer">exs/pb/parity.pi</a> | the encoding-compactness advantage |
| <a href="../exs/pb/ramsey.pi" target="_blank" rel="noopener noreferrer">exs/pb/ramsey.pi</a> | the case where pb loses |
| <a href="../exs/pb/php_card.pi" target="_blank" rel="noopener noreferrer">exs/pb/php_card.pi</a>, <a href="../exs/pb/pmodd.pi" target="_blank" rel="noopener noreferrer">exs/pb/pmodd.pi</a>, <a href="../exs/pb/mchess.pi" target="_blank" rel="noopener noreferrer">exs/pb/mchess.pi</a>, <a href="../exs/pb/evencol.pi" target="_blank" rel="noopener noreferrer">exs/pb/evencol.pi</a> | the pb-advantage families (deterministic generators, sized by the command line) |
| <a href="../exs/pb/pb_test.pi" target="_blank" rel="noopener noreferrer">exs/pb/pb_test.pi</a> | correctness checks against roundingsat |
| <a href="../exs/pb/pigeons.pi" target="_blank" rel="noopener noreferrer">exs/pb/pigeons.pi</a>, <a href="../exs/pb/cnf.pi" target="_blank" rel="noopener noreferrer">exs/pb/cnf.pi</a>, <a href="../exs/pb/knapsack.pi" target="_blank" rel="noopener noreferrer">exs/pb/knapsack.pi</a>, <a href="../exs/pb/strict.pi" target="_blank" rel="noopener noreferrer">exs/pb/strict.pi</a>, <a href="../exs/pb/mv.pi" target="_blank" rel="noopener noreferrer">exs/pb/mv.pi</a> | the small solver-agnostic demos |

## Test

<a href="../test/pb_families_bench.sh" target="_blank" rel="noopener noreferrer">test/pb_families_bench.sh</a> measures the five families with `import
pb` / `import cp` / `import sat`.
