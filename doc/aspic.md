# ASP to Picat transpilation — the `aspic/` folder

The `experimental` branch adds **aspic**: an Answer Set Programming
(ASP) to Picat transpiler (a source-to-source translator), plus PICASP
— a flow that takes Picat code containing an embedded ASP block and
converts it into Picat source that uses the constraints defined in the
ASP block in addition to the ones defined in Picat.

**The detailed guide is the folder README:**
<a href="../aspic/README.md" target="_blank" rel="noopener noreferrer">aspic/README.md</a> — the transpiler usage, the
choice between the `sat` and `cp` constraint libraries, generating all
solutions, the supported ASP subset, the embedded-ASP flow (PICASP),
and the paper (accepted at ICLP 2026). This page is the summary.

## Definitions

- **ASP (Answer Set Programming)** — declarative programming oriented
  towards difficult search problems: a program is a set of rules
  (`head :- body.`), and solutions are the *answer sets* (stable
  models) of the rules. ASP input files conventionally end in `.lp`.
- **Transpiler** — a source-to-source translator: ASP rules in, Picat
  source out.
- **PICASP** — the embedded flow: a Picat source with an `asp ... end`
  block becomes a pure-Picat program where the block's constraints are
  compiled by the same machinery and solved by `sat` (default) or
  `cp`.

## Summary

- **The transpiler (ASPIC)**: `picat -log aspic.pi FILE.lp` (or the
  alias `aspic`) transpiles `.lp` files to Picat; the generated code
  is then run by picat. Solver choice: `aspic sat FILE.lp` (default)
  or `aspic cp FILE.lp`; all solutions: `aspic all FILE.lp`.
- **The embedded flow (PICASP)**: `picat picasp.pi examples/asp_embedded_in_picat.pi`
  runs a Picat program with an embedded `asp ... end` block.
- **The pure-Picat embedded flow** (`picasp.pi` v0.2, no external
  programs): `aspic_prep.pi` with the in-process transpiler
  `aspic_gen.pi` transpiles in-process, writes `t.pi` and
  `aspic_runtime.pi` from the template, and runs `t.pi`. Blocks are
  numbered from 1: the Nth `asp ... end` block becomes a call to
  `aspic_N(ASPIC_OPT_N)` and its objective variable is that same
  `ASPIC_OPT_N`.
- **Constraint library**: `sat` by default; a `#constr cp` line
  switches to the CP solver — the 32-bit (browser/wasm32) build needs
  this for large instances, since the built-in 32-bit kissat caps its
  clause arena at 1 GB while the CP solver has no such cap.
- **Fresh runtime per run**: `aspic_gen` seeds a fresh runtime per run
  (`aspic_seed_bump()` at the head of every generated predicate), so
  re-running in one interpreter does not replay stale asserted rules.

## What ships

| file/group | role |
|---|---|
| `aspic/aspic.pi`, `aspic_transpiler.pi`, `aspic_gen.pi`, `aspic_prep.pi`, `aspic_runtime_template.pi` | the transpiler and the embedded flow |
| `aspic/picasp.pi`, `aspic/picasp_preprocessor.py` | the PICASP driver (and the older python preprocessor) |
| <a href="../aspic/examples/" target="_blank" rel="noopener noreferrer">aspic/examples/*.lp</a> | ~30 ASP examples (queens, hanoi, graph coloring, scheduling, money, ...) |
| `aspic/test/` | the syntax test battery, baseline comparisons, speed benchmarks |
| `aspic/README.md` | the detailed guide |

## Test

`aspic/test/test_aspic_syntax.sh` runs the syntax battery
(`aspic/test/cases/ok_*.lp` must transpile and solve;
`aspic/test/cases/err_*.lp` must be rejected with clear errors);
`aspic/test/compare_baseline.sh` compares against clingo's answers.
