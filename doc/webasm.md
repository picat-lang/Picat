# Picat in a browser — the `webasm/` build

The `experimental` branch adds a **wasm32 (emscripten) build** of the
Picat interpreter plus an editor-and-terminal web page: any Picat
program runs in a browser tab, repeatedly, in one runtime. This guide
summarizes the feature; the full build/run documentation is in
[webasm/README.md](../webasm/README.md), and the performance harness in
[webasm/headless/README.md](../webasm/headless/README.md).

## What it is

- [webasm/Makefile](../webasm/Makefile) — builds `dist/picat.js` + `dist/picat.wasm` (+
  `dist/picat.data`, the preloaded filesystem) with emscripten. The C
  sources are *copied* into `build/stage/`, the patches in
  [webasm/patches/](../webasm/patches/) are applied to that copy only — `emu/` is never
  modified by the wasm build.
- [webasm/browser/index.html](../webasm/browser/index.html) — the page: a **split editor/terminal**.
  The editor (left) holds the source and an arguments box; the
  terminal (right) runs the program. The example select (top right)
  loads one of **100 preloaded programs** into the editor. The toolbar
  also supports local file open/save, share links (base64url-encoded
  program in the URL) and a build-stamp badge (the commit id the
  `dist/` was built from, plus the base Picat release). Three safety
  features:
  - **the edit in progress is not lost**: the source, the input file
    and the arguments are mirrored into the browser's local storage on
    every keystroke, so a page closed and reopened in the same browser
    brings the edit back; **File > New** empties the editors and drops
    the stored copies;
  - **the source/input switch**: the same textarea edits the source or
    the input file the arguments name (e.g. `input.txt`); the pane
    label names the resolved file;
  - **tab completion, the shell way**: Tab completes the word under
    the caret from the buffer's identifiers plus the Picat built-ins;
    Tab again cycles, Shift-Tab cycles back, with no candidate it
    keeps inserting four spaces.  The candidates depend on the
    context: a plain word draws from the buffer, the built-ins and the
    *imported* modules' exports; `import ` + a prefix completes from
    the importable modules (`aspic_runtime`, not its stage-1 template
    `aspic_runtime_template`); `cp.s` + Tab completes only from cp's
    exports; a dot whose left side is not an imported module is an
    object call (`"abc".len`, `A.map(to_int)`) and completes from the
    dot-callable pool; the input view from the buffer words only;
  - **input.txt as argument**: a Run writes the input editor's content
    into the virtual file system under the argument-named path, so the
    program reads it with the regular Picat file predicates
    (`read_file_lines(File)`, `file_terms(File)`, `open(File, Mode)`).
- [webasm/browser_stub.c](../webasm/browser_stub.c) — the small C stub the page drives (the
  REPL plumbing inside one runtime).
- [webasm/headless/](../webasm/headless/) — the same runtime under **node**: `run_pi.js`
  runs a program file headlessly, `run_asp_pi.js` runs the ASP
  embedded flow, `compare.py` and the README carry the
  wasm-vs-native performance methodology and the full 100-example
  table; `test_page.py` drives the deployed page headlessly (Playwright):
  the autosave, New, the source/input switch, input.txt as argument,
  and Open file.

## What works and what does not

| in the browser build | note |
|---|---|
| plain Picat, `import cp.` (CLP/FD) | works |
| `import sat.` with the built-in kissat solver | works |
| external SAT solvers | not (no fork/exec in the browser) |
| `mip`/`smt` | not (external binaries) |
| `thread` (pthreads) | not |

`import pb.` (pseudo-Boolean, see [pb.md](pb.md)) and the `lib2`
pure-Picat modules (`bits`, `jsonx`, `csvx`, `logx`, `testx`) work;
the native-only `lib2` modules (FFI, sockets, processes, clocks) do
not.

## Build and run

```sh
cd webasm && make && make serve
# -> http://localhost:8000 : editor left, terminal right, example select
```

Prerequisites: an emsdk activation (`EMSDK`, default `~/emsdk`) and
the precompiled runtime libraries in `../lib2` from the normal native
build (they are preloaded into the wasm filesystem at `/lib2`).
Importing a `lib2` module from wasm code: `JSONX_PRELOADS` /
`JSONX_PI_FILES` in the Makefile add modules to the preload list —
details in [webasm/README.md](../webasm/README.md).

## Performance versus native

Median of 3 runs, 384-core x86_64, 32-way parallel measurements; the
full table and methodology in
[webasm/headless/README.md](../webasm/headless/README.md):

- overall, the geomean of (wasm run time)/(native wall time) is
  **1.06x** (median 1.19x) — small programs are at parity, because the
  native number includes ~25–30 ms of process startup while the wasm
  side pays only a one-time ~60 ms instantiate + ~35 ms boot per
  session;
- compute-heavy programs (search, SAT, FANN) run **~2–4x slower** on
  wasm (e.g. `sat_queens` 2.2x, `planner_klotski` 2.3x; worst
  verified: `cp_pigeon_hole` 4.5x);
- a few heavy programs are **faster on wasm**: `sat_vmtl` 7.0 s → 2.3 s
  (0.31x), `euler_p48` 1.8 s → 0.8 s (0.44x), `sat_magic_square`
  2.8 s → 2.4 s (0.84x).

## The embedded-ASP flow in the browser

The ASP transpiler's stage 2 (the generated program) runs on any Picat
build, including the browser build, where `aspic_prep`'s `main` (fixed
web-FS paths) is what the page stages — see [aspic.md](aspic.md) and
[aspic/README.md](../aspic/README.md).
