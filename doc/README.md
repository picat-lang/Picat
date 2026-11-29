# The `experimental` branch — guides to what is new

This folder documents, one detailed guide per area, every feature the
`experimental` branch adds on top of `main` (currently 4.0). Each guide
is self-contained: terms are defined before use, every example is
verified against the current build, and deeper material (example
folders, benchmarks, per-module API references) is linked.

The upstream Picat User Guide lives at
<https://picat-lang.org/picat-html/picat_guide.html>
(`doc/picat_guide.pdf` in this tree). These guides cover only the
*additions*; they assume you know Picat.

## The guides

| guide | feature |
|---|---|
| [satext.md](satext.md) | External SAT solvers and the first-wins racing portfolio (`solve` served by kissat, CaDiCaL, CryptoMiniSat, ...; solvers raced on one CNF) |
| [webasm.md](webasm.md) | Picat in a browser — the wasm32/emscripten build and the editor/terminal web page |
| [parblock.md](parblock.md) | Structured concurrency: `parblock`/`parblock_pvm`/`parblock_pvm_dyn` over the fork()-based PVM substrate |
| [syntax_checker.md](syntax_checker.md) | The `lsp/` line-accurate Picat syntax checker |
| [udf.md](udf.md) | User-defined functions (and lambdas) inside constraints, with the per-solver operator files and the `cp2`/`sat2` solver twins |
| [fp.md](fp.md) | Function values, lambdas with closures/recursion, composition and pipelines (`fp`) |
| [fdn.md](fdn.md) | The transparent native multicore FD solver (`fdn`) |
| [scripts.md](scripts.md) | Executable Picat scripts on Linux (`tools/picat-run`) |
| [pb.md](pb.md) | Pseudo-Boolean constraints in their native OPB form (`pb`) |
| [check_mode.md](check_mode.md) | The compile-and-lint check mode `picat -c` |
| [generic.md](generic.md) | The generic building blocks: the shared-library FFI (`so`), integer-fd sockets (`sock`), child processes (`proc`), clocks (`timex`), and the pure-Picat `bits`/`jsonx`/`csvx`/`logx`/`testx` |
| [aspic.md](aspic.md) | ASP-to-Picat transpilation and Picat programs with embedded ASP blocks (`aspic/`, PICASP) |
| [reified_globals.md](reified_globals.md) | Reified versions of the global constraints (`global_reif`, `global_reif_graph`) |

## Other additions (briefly)

- **Parallel substrate** — `emu/par.c`, `emu/parvm.c`, `emu/thread.c`
  and the `par`/`thread`/`pp` modules: fork()-based OR-parallel search
  with value reporting across processes (`bp.pvm_fork/report/collect/...`),
  real-OS-thread reductions and scans (`pp`: `psum`, `pscan`, `pfib`).
  Documented with the acceleration matrix in
  [exs/parallel/README.md](../exs/parallel/README.md) and
  [exs/parallel/pvm/README.md](../exs/parallel/pvm/README.md).
- **Release tooling** — `tools/make_release_tgz.sh` cuts the
  self-contained, statically linked linux64 package in `releases/`
  (one package, always current) and verifies it; `tools/picat-run` is
  the executable-script wrapper ([scripts.md](scripts.md)).
- **`lib_by_llm/`** — small LLM-generated graph predicates (`mst`,
  `is_acyclic`, `is_scc`, with nondet variants).
- **`exs/debug/`** — "Picagramer", a diagram library (`pg_geom`,
  `pg_shape`, `pg_svg`, ...) that lays out and renders SVG figures;
  `exs/deviation_check.sh` re-runs example sets to detect output
  deviations between builds.
- **Test scripts** — `test/` carries a runnable check per area
  (`generic_check.sh`, `udf_check.sh`, `fp_check.sh`,
  `reif_globals_check.sh`, `satext_speedup.sh`, `fdn_speedup.sh`,
  `miniweb_check.sh`, `opengl_check.sh`, ...), plus the wasm
  comparison harness under `webasm/headless/`.

## Version

The branch carries the upstream 4.0 standard library and C sources
(merged from `main`); the interpreter banner reports the build commit
and the base version. Everything in the guides above is *not* in
`main`.
