# The `experimental` branch — guides to what is new

This folder documents, one detailed guide per area, every feature the
`experimental` branch adds on top of `main` (currently 4.0). Each guide
is self-contained: terms are defined before use, every example is
verified against the current build, and deeper material (example
folders, benchmarks, per-module API references) is linked.

<a href="api_index.md">Index of new calls</a> — one alphabetical index
of every call the branch adds (predicates, functions, the `bp.*`
builtins), with module, one-line meaning, and links to the guide and
the source. Start there when you know the call but not the module.

The upstream Picat User Guide lives at
<a href="https://picat-lang.org/picat-html/picat_guide.html" target="_blank" rel="noopener noreferrer">picat-lang.org/picat-html/picat_guide.html</a>
(<a href="picat_guide.pdf" target="_blank" rel="noopener noreferrer">doc/picat_guide.pdf</a> in this tree). These guides cover only the
*additions*; they assume you know Picat.

## The guides

| guide | feature |
|---|---|
| [api_index.md](api_index.md) | the alphabetical index of every new call (start here to look one up) |
| <a href="gog.md" target="_blank" rel="noopener noreferrer">gog.md</a> | Charts: the renderer-agnostic `surface` contract and the `gog` mini grammar of graphics with the CP-solved axis label layout |
| <a href="satext.md" target="_blank" rel="noopener noreferrer">satext.md</a> | External SAT solvers and the first-wins racing portfolio (`solve` served by kissat, CaDiCaL, CryptoMiniSat, ...; solvers raced on one CNF) |
| <a href="webasm.md" target="_blank" rel="noopener noreferrer">webasm.md</a> | Picat in a browser — the wasm32/emscripten build and the editor/terminal web page |
| <a href="parblock.md" target="_blank" rel="noopener noreferrer">parblock.md</a> | Structured concurrency: `parblock`/`parblock_pvm`/`parblock_pvm_dyn` over the fork()-based PVM substrate |
| <a href="syntax_checker.md" target="_blank" rel="noopener noreferrer">syntax_checker.md</a> | The `lsp/` line-accurate Picat syntax checker |
| <a href="udf.md" target="_blank" rel="noopener noreferrer">udf.md</a> | User-defined functions (and lambdas) inside constraints, with the per-solver operator files and the `cp2`/`sat2` solver twins |
| <a href="fp.md" target="_blank" rel="noopener noreferrer">fp.md</a> | Function values, lambdas with closures/recursion, composition and pipelines (`fp`) |
| <a href="fdn.md" target="_blank" rel="noopener noreferrer">fdn.md</a> | The transparent native multicore FD solver (`fdn`) |
| <a href="scripts.md" target="_blank" rel="noopener noreferrer">scripts.md</a> | Executable Picat scripts on Linux (<a href="../tools/picat-run" target="_blank" rel="noopener noreferrer">tools/picat-run</a>) |
| <a href="pb.md" target="_blank" rel="noopener noreferrer">pb.md</a> | Pseudo-Boolean constraints in their native OPB form (`pb`) |
| <a href="check_mode.md" target="_blank" rel="noopener noreferrer">check_mode.md</a> | The compile-and-lint check mode `picat -c` |
| <a href="generic.md" target="_blank" rel="noopener noreferrer">generic.md</a> | The generic building blocks: the shared-library FFI (`so`), integer-fd sockets (`sock`), child processes (`proc`), clocks (`timex`), and the pure-Picat `bits`/`jsonx`/`csvx`/`logx`/`testx` |
| <a href="aspic.md" target="_blank" rel="noopener noreferrer">aspic.md</a> | ASP-to-Picat transpilation and Picat programs with embedded ASP blocks (`aspic/`, PICASP) |
| <a href="reified_globals.md" target="_blank" rel="noopener noreferrer">reified_globals.md</a> | Reified versions of the global constraints (`global_reif`, `global_reif_graph`) |

## Other additions (briefly)

- **Parallel substrate** — <a href="../emu/par.c" target="_blank" rel="noopener noreferrer">emu/par.c</a>, <a href="../emu/parvm.c" target="_blank" rel="noopener noreferrer">emu/parvm.c</a>, <a href="../emu/thread.c" target="_blank" rel="noopener noreferrer">emu/thread.c</a>
  and the `par`/`thread`/`pp` modules: fork()-based OR-parallel search
  with value reporting across processes (`bp.pvm_fork/report/collect/...`),
  real-OS-thread reductions and scans (`pp`: `psum`, `pscan`, `pfib`).
  Documented with the acceleration matrix in
  <a href="../exs/parallel/README.md" target="_blank" rel="noopener noreferrer">exs/parallel/README.md</a> and
  <a href="../exs/parallel/pvm/README.md" target="_blank" rel="noopener noreferrer">exs/parallel/pvm/README.md</a>.
- **Release tooling** — <a href="../tools/make_release_tgz.sh" target="_blank" rel="noopener noreferrer">tools/make_release_tgz.sh</a> cuts the
  self-contained, dynamically linked linux64 package (glibc >= 2.38 +
  libstdc++) in `releases/`
  (one package, always current) and verifies it; <a href="../tools/picat-run" target="_blank" rel="noopener noreferrer">tools/picat-run</a> is
  the executable-script wrapper (<a href="scripts.md" target="_blank" rel="noopener noreferrer">scripts.md</a>).
- **`lib_by_llm/`** — small LLM-generated graph predicates (`mst`,
  `is_acyclic`, `is_scc`, with nondet variants).
- **<a href="../exs/debug/" target="_blank" rel="noopener noreferrer">exs/debug/</a>** — "Picagramer", a diagram library (`pg_geom`,
  `pg_shape`, `pg_svg`, ...) that lays out and renders SVG figures;
  <a href="../exs/deviation_check.sh" target="_blank" rel="noopener noreferrer">exs/deviation_check.sh</a> re-runs example sets to detect output
  deviations between builds.
- **Test scripts** — `test/` carries a runnable check per area
  (`generic_check.sh`, `udf_check.sh`, `fp_check.sh`,
  `reif_globals_check.sh`, `satext_speedup.sh`, `fdn_speedup.sh`,
  `miniweb_check.sh`, `opengl_check.sh`, ...), plus the wasm
  comparison harness under <a href="../webasm/headless/" target="_blank" rel="noopener noreferrer">webasm/headless/</a>.

## Version

The branch carries the upstream 4.0 standard library and C sources
(merged from `main`); the interpreter banner reports the build commit
and the base version. Everything in the guides above is *not* in
`main`.
