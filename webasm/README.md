# webasm -- Picat in the browser (WebAssembly)

Builds a wasm32, browser-runnable version of the Picat interpreter with
emscripten.  The design keeps this build **unmingled** with the rest of the
tree:

1. the C sources are *copied* into <a href="build/stage" target="_blank" rel="noopener noreferrer">build/stage/</a>,
2. `patches/*.patch` (lexicographic order) are applied **to that copy only**
   (`patch -p1 -d build/stage`) -- <a href="../emu" target="_blank" rel="noopener noreferrer">emu/</a> is never modified,
3. `emcc` compiles the staged copy and links <a href="dist/picat.js" target="_blank" rel="noopener noreferrer">dist/picat.js</a> +
   <a href="dist/picat.wasm" target="_blank" rel="noopener noreferrer">dist/picat.wasm</a> (+ <a href="dist/picat.data" target="_blank" rel="noopener noreferrer">dist/picat.data</a>, the preloaded filesystem).

## Build and run

```sh
make            # build dist/ (first run stages + compiles ~165 files)
make serve      # serve dist/ on http://localhost:8000  -> open index.html
make clean
```

Prerequisites:

* an emsdk activation (`EMSDK`, default `~/emsdk`; `emcc` must be in
  `$EMSDK/upstream/emscripten/`),
* the precompiled runtime libraries in <a href="../lib2" target="_blank" rel="noopener noreferrer">../lib2</a> (from the normal native
  build) -- they are preloaded into the wasm filesystem at `/lib2`,
* <a href="examples" target="_blank" rel="noopener noreferrer">examples/</a> (preloaded at `/examples`).

 The page is a split editor/terminal:

* the **editor** (left) holds the source; its toolbar carries the
  **File** menu at the left edge, an **arguments box** (see below) and
  **Run** (or Ctrl/Cmd-Enter) at the right corner,
* the **example** select (top right) loads a preloaded program into the
  editor (it does not run it),
* the **terminal** title bar carries, at its right edge, a small badge
  with the build stamp: the 12-char commit id the <a href="dist" target="_blank" rel="noopener noreferrer">dist/</a> was built
  from (`+` marks a dirty tree at build time), then the base Picat
  release after a middle dot (e.g. `<sha>+ · Picat 4.0`) --
  use it to identify a deployed page against the git history and
  against the upstream base it was built from (hovering the badge
  shows both in a tooltip),
* the **File** menu opens a local `.pi` file into the editor, saves
  the editor contents as a download, or deals in share links:
  **Share as link…** base64url-encodes (utf-8) the editor text into
  the URL's `program` parameter, targeting the page's own origin and
  path, wherever this build is served; visiting such a link restores
  the program into the editor.  **Load from link…** does the reverse
  in a small dialog: paste the full link (or the bare encoded text)
  and it is decoded locally — useful when a link is too long for the
  server to accept as a request.
 * the **terminal** (right) shows the program's stdout/stderr.
 * the **lint gutter** (a thin strip at the editor's right edge) flags
   the rows the source-level lint (emu/err_hook.c) points at: after
   every Run the page calls `browser_lint()`, which dumps the run's
   error messages and prints the `*** lint: line N: ...` diagnostics
   in the terminal, and the page draws one red dot per flagged line in
   the gutter.  A dot is scroll-synced with the editor, hovering it
   shows the message, and clicking it moves the caret to the flagged
   line; the dots clear on an edit.  The lint covers undefined
   procedures (with did-you-mean suggestions), arity mismatches,
   unbalanced brackets, non-contiguous clauses and singleton
   variables -- the same diagnostics a native `picat file` prints.
   The lint never runs when the source cannot be read (e.g. a
   `PICAT_NO_ERRHOOK=1` runtime).

**The arguments box.** A text input sits in front of the Run button
(Enter in it runs). Its content is passed to `browser_rerun(args)`,
which rebuilds the native command line exactly like the CLI
`picat [[-path Path] | [-p P] | [-s S] | [-b B] | [-g Goal] | [-c] |
[-d] | [-log] | [--help] | [--version]]* File A1 A2 ...`: the flags
and their values are positioned BEFORE the fixed main file
(`/user_code.pi`), the remaining non-flag tokens after it, so
`-g Goal` runs Goal instead of `main` (quote multi-token goals, e.g.
`-g 'goal2(2)'`), trailing tokens reach `main(A1,...,An)` via
`command_line`, `-c` skips the run (lint only), `--help`/`--version`
print and stop, and the memory-size flags `-p/-s/-b/-path` are
accepted and positioned but stay boot-time only. Tokens are
whitespace-separated with `'` and `"` grouping. For the two-stage ASP
runs the final stage gets the arguments (the stage-1 wrapper takes
none). The headless runner accepts the same string as the `PI_ARGS`
environment variable.

How a Run works: the page starts a **fresh interpreter instance**
(a new wasm module: a fresh `initialize_bprolog` and a fresh emulated
filesystem re-created from the preload image, so every example data
file is present) and runs the editor text on it: the text is written
to the virtual file system as `/user_code.pi`, booted with
`browser_boot("-p /lib2")`, and executed via `browser_rerun()`
(`$bp_first_call`), which compiles the file and calls its `main`.
Every Run is a fresh instance because a long-lived one keeps its
compiled modules, and `$bp_first_call` re-runs an existing module
`user_code` in place of a newly loaded module-less program —
running `hello` (module `hello`, retargeted) and then a module-less
program would run `hello` again.  A fresh instance per Run also
removes whole classes of cross-run state problems (heavy solves that
leave unreclaimed state, interpreter instances killed by a C-level
`exit(1)` after an uncaught error) — a Run behaves exactly like a
native `picat file` call.
Output flushing: stdout reaches the page in two buffers — the C
stdio buffer (drained by a `fflush(stdout)` inside `browser_rerun`)
and emscripten's tty buffer, which only drains on a newline or when
the process exits.  Under `-sNO_EXIT_RUNTIME=1` a page never exits,
so after each boot/run the page drains the tty buffer itself
(`flushRunOutput`, a `tty fsync` of streams 1 and 2); without it a
program whose output has no trailing newline — e.g. most
`planner_*` examples, which print `ANSWER` and then the plan on one
unterminated line — would lose its last line.
About the module line: a program may omit it
entirely; if it has one, the page retargets the name to `user_code`,
since picat requires it to match the file name. The page never
*adds* a module line: that is not merely unnecessary, for the planner
library it is harmful (`plan`/`plan_unbounded` resolve `final//action/`
in the global module, so a program with a module name breaks).
The run itself is a synchronous wasm call that blocks the main thread,
so it is started on the frame after the click: the Run button greys
out and reads "Running…" and the status bar shows `running…` for the
whole duration (with no repaint possible in between, an immediately
started run would only show its starting state in its last instant).

### Embedded ASP (aspic) programs

Programs that mix Picat with embedded `asp ... end` blocks (the
<a href="../aspic/" target="_blank" rel="noopener noreferrer">aspic</a> ASP language: `#const`, intensional set
aggregations, `#show`) run in the browser with zero external programs.
Detection is automatic: a Run whose editor text has a bare lowercase
`asp` as the final word of a line (the `,asp` before the newline that
introduces an embedded block) takes the two-stage path; programs that
call an `asp(...)` predicate (the PICASP library style) keep the
single stage:

1. **stage 1** — the page stages the pre-transpiler
   (<a href="../aspic/aspic_prep.pi" target="_blank" rel="noopener noreferrer">../aspic/aspic_prep.pi</a> + <a href="../aspic/aspic_gen.pi" target="_blank" rel="noopener noreferrer">../aspic/aspic_gen.pi</a> are preloaded at
   the FS root, where this build searches module sources) as
   `/user_code_raw.pi` + a one-line wrapper in `/user_code.pi` that
   calls `aspic_prep/5`.  The driver substitutes `#define` lines,
   extracts each block, transpiles it in-process (the same generator
   the native `picasp` flow uses, without forking picat/cpp/python/
   sed), splices the generated `aspic_N(ASPIC_OPT_N)` predicates and
   the constraint-library import after the last `import`, and writes
   `/user_code_final.pi` plus `/aspic_runtime.pi` (from the
   preloaded template).
2. **stage 2** — the generated program runs in a **fresh
   interpreter**: `$bp_first_call` in one interpreter reuses the
   already-compiled `user_code` module (the stage-1 wrapper), so the
   page starts another fresh instance for stage 2 (the same
   fresh-per-Run mechanism as for ordinary runs) and carries the
   stage-1 outputs over, since a fresh instance re-creates the FS
   from the preload image.

`x_asp_queens.pi` in <a href="examples" target="_blank" rel="noopener noreferrer">examples/</a> is the embedded-ASP 8-queens
(`#define DIM 8`), kept at the end of the list because the embedded
`asp ... end` syntax is very experimental; the file header explains
it (aspic from the `lib_ext` git repository, and the `#constr cp`
hack for large instances).  Headless proof: `node headless/
run_asp_pi.js examples/x_asp_queens.pi` (mirrors the page; prints the
two-stage timings, exit 0 on a clean end).  The native equivalent of
the whole flow, for comparison: `cd aspic && picat aspic_prep.pi pre
examples/asp_embedded_in_picat-queens.pi . out.pi
aspic_runtime_template.pi sat && picat out.pi`.

Large instances: the stage-1 driver is fixed to the `sat` backend,
but a `#constr cp` line in the source (outside the `asp` block)
switches the run to the picat CP solver.  This matters on wasm32:
the built-in kissat there caps its clause arena at 1 GB (32-bit
build), which this `sat` queens encoding exceeds at N=200 (N=150
still runs), while the CP backend has no such cap (N=200 solves in
the browser in ~1 min).

The 106 packed examples (<a href="examples" target="_blank" rel="noopener noreferrer">examples/</a>) came from the repository's
<a href="../exs" target="_blank" rel="noopener noreferrer">exs/</a> collection, renamed with their folder as prefix
(`cp_kakuro.pi`, `sat_bqueens.pi`, `planner_sokoban.pi`,
`euler_p1.pi`, `nn_spam_test.pi`, ...), plus the `x_`-prefixed
experimental ones that need lib2 modules packed at the FS root
(`x_udf_test.pi`, `x_cp2_udf_native.pi`, `x_sat2_udf_native.pi`,
`x_reif_cp2_native.pi`, `x_reif_sat2_native.pi`,
`x_asp_queens.pi`, `x_functional_prog.pi` -- the fp module's lambdas:
function values, closures and composition pipelines; the file header
says it is experimental, not standard Picat, and <a href="../lib2/fp.pi" target="_blank" rel="noopener noreferrer">lib2/fp.pi</a> is
preloaded at the root via `FP_PRELOADS` in the Makefile). Every
candidate was tested on
the wasm runtime; what did not make it: `mip/`, `smt/`, `parallel/`
and `satext/` (back-ends the browser build excludes), the interactive
and missing-data `nn` programs, `sat/numberlink_b.pi` (too slow on
wasm) and `euler/p108.pi` (times out even natively). The data files of
the file-reading examples are listed in `DATA_SRC` in the Makefile and
preloaded at the root of the virtual FS, because the programs open
them with relative names and the wasm CWD is `/`.

**Importing lib2 modules from wasm code.** The wasm loader finds
module sources in the CWD and next to the importing module, not in
the `/lib2` preload directory, so a lib2 module must be packed at the
FS root to be importable (the same pattern as `fp.pi`). The
pure-Picat modules `jsonx.pi` and `bits.pi` are preloaded at the root
via `JSONX_PRELOADS` in the Makefile and import cleanly
(`import jsonx.` / `import bits.`). The native-only modules (`so`,
`sock`, `proc`, `timex`, `logx`) are NOT packed: they call the
<a href="../emu/generic.c" target="_blank" rel="noopener noreferrer">emu/generic.c</a> primitives, which the wasm build does not compile, so
importing them from wasm code fails at runtime.

Verified headlessly under node (same calls the page makes): all 101
preloaded examples run to a clean end (status 1) and match the native
output; the runtime survives a program with a syntax error and keeps
running afterwards. Repeating the heavy SAT examples (e.g. running
`sat_bqueens.pi` 12 times in a row) ends all runs clean, with the
interpreter transparently restarted every three runs; small-SAT and
planner runs repeat 5-10 times in a single module without a restart.

## What is built and what is excluded

The source list is the native object list (<a href="../emu/common.mak" target="_blank" rel="noopener noreferrer">emu/common.mak</a>), minus pieces
that cannot work in a browser or that are not in the standard build:

| excluded | why |
| --- | --- |
| `thread.c` | pthreads; `Cboot_thread()` is stubbed in <a href="browser_stub.c" target="_blank" rel="noopener noreferrer">browser_stub.c</a> (thread() predicates are simply not registered) |
| `satext.c`, `satshim.c`, `sapi.c` | external-solver support (fork/exec, shared memory); the ~12 symbols `kissat_picat.c` references are stubbed in <a href="browser_stub.c" target="_blank" rel="noopener noreferrer">browser_stub.c</a> (`satext_ext_prepare() -> 0`, so the built-in solver path is taken) |
| `glpk_bp.c`, `scip_picat.c`, `qc.c`, `kissat24_picat.c`, `sat_bp.c`, `plc_java.c`, `maple_interface.cpp` | LP/Java back-ends, not part of the standard build at all |
| `jmp_table.c`, `assert.c`, `expand.c`, `load_inst.c`, `temp.c`, `satshim.c` | `#include`d helpers or dead sources (not separate objects natively; `jmp_table.c` is still *staged*, since `toam.c` includes it) |

Notes:

* Compiles as **wasm32** (no `-DM64BITS`), with the same defines as the
  native linux64 build otherwise (`-DGC -DGCC -DPICAT -DSAT -Dunix
  -DPOSIX -DFANN_NO_DLL -DFANN`), plus the fann sources (`emu/fann/`,
  with `fann_interface.cpp` via `em++`).
* **SAT is built in**: `-DSAT` registers the `c_sat_*` built-ins and
  links the built-in kissat solver (`kissat/src/kis_*.c`, the native
  `KISSAT_OBJ` list, `-DNEMBEDDED` so its `main()` is compiled out).
  `import sat.` therefore works; external solvers (satext) do not, and
  are silently off.  kissat's headers use `UINT_MAX`/`INT_MIN` without
  including `<stdint.h>`/`<limits.h>` (glibc drags that in implicitly),
  so the Makefile force-includes the emscripten sysroot `limits.h` by
  absolute path (a bare `-include limits.h` would resolve to kissat's
  own `limits.h` through the `-I` search path).
* Linking uses emscripten's libc++ (`-lc++ -lc++abi`).
* `get_socket_fd` is neutered (patch 0002) because emscripten's `FILE`
  does not expose glibc's `_fileno`.
* `currentTime()` uses `time_t` (patch 0001) because emscripten's `time_t`
  is 64-bit.

## Patches

<a href="patches" target="_blank" rel="noopener noreferrer">patches/</a> currently contains:

* `0001-cpreds-time_t.patch` -- `long t` -> `time_t t` in `currentTime()`,
* `0002-file-socket-fd.patch` -- `get_socket_fd` reports "not supported".

Add a new patch with `--- emu/<file>` / `+++ emu/<file>` unified-diff
headers (the leading <a href="../emu" target="_blank" rel="noopener noreferrer">emu/</a> component is stripped with `-p1`), then run
`make clean && make` (the stage is rebuilt from scratch whenever the
inputs to it change).

## Limitations

* no *external* SAT solvers (satext, fork/exec), no MIP/SMT/LP
  back-ends (they need external binaries), no concurrent predicates
  (`thread/...`), no socket file descriptors,
* memory grows on demand (`ALLOW_MEMORY_GROWTH`), initial 32 MB,
  growth capped at 4 GB (the wasm32 maximum; heavy solves like
  N=200 ASP queens peak near 1.7 GB),
* even with the 4 GB heap, the *built-in* SAT solver on wasm32 is
  capped by kissat's 32-bit clause arena (1 GB) — for such instances
  use `#constr cp` (see the ASP section above).
