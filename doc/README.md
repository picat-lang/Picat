# The `experimental` branch — guides to what is new

This folder documents, one detailed guide per area, every feature the
`experimental` branch adds on top of `main` (currently 4.0). Each guide
is self-contained: terms are defined before use, every example is
verified against the current build, and deeper material (example
folders, benchmarks, per-module API references) is linked.

[Index of new calls](api_index.md) — one alphabetical index
of every call the branch adds (predicates, functions, the `bp.*`
builtins), with module, one-line meaning, and links to the guide and
the source. Start there when you know the call but not the module.

The upstream Picat User Guide lives at
<a href="https://picat-lang.org/picat-html/picat_guide.html" target="_blank" rel="noopener noreferrer">picat-lang.org/picat-html/picat_guide.html</a>
([doc/picat_guide.pdf](picat_guide.pdf) in this tree). These guides cover only the
*additions*; they assume you know Picat.

## The guides

| guide | feature |
|---|---|
| [api_index.md](api_index.md) | the alphabetical index of every new call (start here to look one up) |
| [gog.md](gog.md) | Charts: the renderer-agnostic `surface` contract and the `gog` mini grammar of graphics with the CP-solved axis label layout |
| [satext.md](satext.md) | External SAT solvers and the first-wins racing portfolio (`solve` served by kissat, CaDiCaL, CryptoMiniSat, ...; solvers raced on one CNF) |
| [webasm.md](webasm.md) | Picat in a browser — the wasm32/emscripten build and the editor/terminal web page |
| [parblock.md](parblock.md) | Structured concurrency: `parblock`/`parblock_pvm`/`parblock_pvm_dyn` over the fork()-based PVM substrate |
| [syntax_checker.md](syntax_checker.md) | The `lsp/` line-accurate Picat syntax checker |
| [udf.md](udf.md) | User-defined functions (and lambdas) inside constraints, with the per-solver operator files and the `cp2`/`sat2` solver twins |
| [fp.md](fp.md) | Function values, lambdas with closures/recursion, composition and pipelines (`fp`) |
| [fdn.md](fdn.md) | The transparent native multicore FD solver (`fdn`) |
| [scripts.md](scripts.md) | Executable Picat scripts on Linux ([tools/picat-run](../tools/picat-run)) |
| [pb.md](pb.md) | Pseudo-Boolean constraints in their native OPB form (`pb`) |
| [check_mode.md](check_mode.md) | The compile-and-lint check mode `picat -c` |
| [generic.md](generic.md) | The generic building blocks: the shared-library FFI (`so`), integer-fd sockets (`sock`), child processes (`proc`), clocks (`timex`), and the pure-Picat `bits`/`jsonx`/`csvx`/`logx`/`testx` |
| [webserver.md](webserver.md) | A very simple web framework (`webserver` + `mustache`): routing by path terms and route facts, pure handlers, response terms, the three markup ways (functions / Mustache / DCG), the app scope, and the P1 sessions/hooks plan |
| [gl3d.md](gl3d.md) | Live GLX animation: the fixed-function 3D window (`gl3d`) — meshes, instances, the orbit camera, the events, the titles |
| [anim2d.md](anim2d.md) | The trivially-easy 2D animation window (`anim2d`): sprites (discs, squares, convex polygons), instances with rotation, the fps facility, the window registration |
| [plot2d.md](plot2d.md) | The dynamic strip chart (`plot2d`): very fast advancing time series, two display modes, progressive decimation, the pinned/auto y scale |
| [matshow.md](matshow.md) | The one-call matrix shower (`matshow`): any matrix as colored cells, non-blocking with overwrite, the proportional numeric ramp, the symbol palette kept across calls, key waits |
| [graphics.md](graphics.md) | The unified graphics library (`graphics`): one window, one retained scene, 2D shapes/strip charts/matrix grids/3D meshes as primitives, the top-view and orbit cameras, the z layering |
| [aspic.md](aspic.md) | ASP-to-Picat transpilation and Picat programs with embedded ASP blocks (`aspic/`, PICASP) |
| [reified_globals.md](reified_globals.md) | Reified versions of the global constraints (`global_reif`, `global_reif_graph`) |

## Other additions (briefly)

- **Parallel substrate** — [emu/par.c](../emu/par.c), [emu/parvm.c](../emu/parvm.c), [emu/thread.c](../emu/thread.c)
  and the `par`/`thread`/`pp` modules: fork()-based OR-parallel search
  with value reporting across processes (`bp.pvm_fork/report/collect/...`),
  real-OS-thread reductions and scans (`pp`: `psum`, `pscan`, `pfib`).
  Documented with the acceleration matrix in
  [exs/parallel/README.md](../exs/parallel/README.md) and
  [exs/parallel/pvm/README.md](../exs/parallel/pvm/README.md).
- **Release tooling** — [tools/make_release_tgz.sh](../tools/make_release_tgz.sh) cuts the
  self-contained, dynamically linked linux64 package (glibc >= 2.38 +
  libstdc++) in `releases/`
  (one package, always current) and verifies it; [tools/picat-run](../tools/picat-run) is
  the executable-script wrapper ([scripts.md](scripts.md)).
- **`lib_by_llm/`** — small LLM-generated graph predicates (`mst`,
  `is_acyclic`, `is_scc`, with nondet variants).
- **[exs/debug/](../exs/debug/)** — "Picagramer", a diagram library (`pg_geom`,
  `pg_shape`, `pg_svg`, ...) that lays out and renders SVG figures;
  [exs/deviation_check.sh](../exs/deviation_check.sh) re-runs example sets to detect output
  deviations between builds.
- **Test scripts** — `test/` carries a runnable check per area
  (`generic_check.sh`, `udf_check.sh`, `fp_check.sh`,
  `reif_globals_check.sh`, `satext_speedup.sh`, `fdn_speedup.sh`,
  `miniweb_check.sh`, `opengl_check.sh`, ...), plus the wasm
  comparison harness under [webasm/headless/](../webasm/headless/).

## Version

The branch carries the upstream 4.0 standard library and C sources
(merged from `main`); the interpreter banner reports the build commit
and the base version. Everything in the guides above is *not* in
`main`.
