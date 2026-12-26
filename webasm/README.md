# webasm -- Picat in the browser (WebAssembly)

Builds a wasm32, browser-runnable version of the Picat interpreter with
emscripten.  The design keeps this build **unmingled** with the rest of the
tree:

1. the C sources are *copied* into [build/stage/](build/stage),
2. `patches/*.patch` (lexicographic order) are applied **to that copy only**
   (`patch -p1 -d build/stage`) -- [emu/](../emu) is never modified,
3. `emcc` compiles the staged copy and links [dist/picat.js](dist/picat.js) +
   [dist/picat.wasm](dist/picat.wasm) (+ [dist/picat.data](dist/picat.data), the preloaded filesystem).

## Build and run

```sh
make            # build dist/ (first run stages + compiles ~165 files)
make serve      # serve dist/ on http://localhost:8000  -> open index.html
make clean
```

or, to build AND verify in one step (recommended before deploying):

```sh
bash tools/make_webasm.sh
# -> builds dist/, then checks: the four dist files exist, the badge id
#    and the compiled-in PICAT_BUILD_COMMIT are the current git HEAD,
#    and three example programs run headlessly under node (exit 0)
```

Prerequisites:

* an emsdk activation (`EMSDK`, default `~/emsdk`; `emcc` must be in
  `$EMSDK/upstream/emscripten/`),
* the precompiled runtime libraries in [../lib2](../lib2) (from the normal native
  build) -- they are preloaded into the wasm filesystem at `/lib2`,
* [examples/](examples) (preloaded at `/examples` -- the page's examples
  dropdown; it also carries the eight graphics examples of
  [../exs/animation](../exs/animation) under the `x-graphics-` prefix --
  copies, kept byte-identical to the sources by the page test's
  `gfxexamples` drift check).

 The page is a split editor/terminal:

* the **editor** (left) holds the source; its toolbar carries the
  **File** menu at the left edge, a **source/input** switch, an
  **arguments box** (see below) and
  **Run** (or Ctrl/Cmd-Enter) at the right corner,
* the **example** select (top right) loads a preloaded program into the
  editor (it does not run it),
* the **terminal** title bar carries, at its right edge, a small badge
  with the build stamp: the 12-char commit id the [dist/](dist) was built
  from (`+` marks a dirty tree at build time), then the base Picat
  release after a middle dot (e.g. `<sha>+ · Picat 4.0`) --
  use it to identify a deployed page against the git history and
  against the upstream base it was built from (hovering the badge
  shows both in a tooltip),
* **the edit in progress is not lost**: the page mirrors the source,
  the input file and the arguments into the browser's local storage on
  every keystroke, so a page closed and then reopened in the same
  browser brings the edit in progress back (it overrides the default
  example; a `program` share link overrides it).  The restored source
  is visible from the beginning: the syntax-highlight mirror re-renders
  during the restore, so the reopen does not show the example the boot
  loaded until a tab switch.  **File > New**
  empties the source editor, the input editor and the arguments, and
  drops the stored copies, so a reopen does not resurrect the cleared
  content.  The storage is best effort: on a `file://` page and in
  some privacy modes the browser refuses it, and the session keeps
  working without the persistence.
* **tab completion, the shell way**: **Tab** completes the word under
  the caret; pressing **Tab** again cycles to the next candidate and
  **Shift-Tab** to the previous one, exactly like a command line.
  **Ctrl-Space** (Cmd-Space on a Mac) is a completion key too, and
  unlike Tab it also works with nothing under the caret (the whole
  pool), and never inserts four spaces.  The candidates depend on
  what the caret is completing:
  - a **plain word**: the identifiers already in the buffer, names
    that are in scope **without an import** — the Picat docs say the
    modules `basic`, `math`, `io` and `sys` are imported by default,
    so the pool holds the names defined in those modules (verified
    against their lib sources) plus the language keywords (the
    `WORD_POOL` list in the page) — and the exports of the modules
    the buffer imports explicitly **and that are actually
    importable here** (`import cp.` brings cp's predicates into the
    pool).  A library that is neither default-imported nor
    explicitly imported does not pollute the completion, and an
    import whose module does not exist on this host contributes
    nothing;
  - `import ` + a prefix: the **importable modules** only — the
    compiled-in libs (`cp`, `sat`, `util`, `io`), the modules the
    editor declares, and the `.pi` files preloaded at the wasm FS
    root (the wasm loader finds module sources in the CWD, not in
    `/lib2`; that is why the graphics backend -- `lib2/gfx_web.pi`,
    the webasm implementation of the Picat graphics API -- is
    preloaded at the root under both `/gfx_web.pi` and
    `/graphics.pi`, so a user program's `import graphics.` works
    unchanged here exactly as it does natively); `aspic_runtime` is
    offered instead of its stage-1 template `aspic_runtime_template`
    (the two-phase ASP execution generates `/aspic_runtime.pi` from
    the template at run time);
  - a **module-qualified word** (`cp.s` + Tab, or Tab right after a
    dot): the exports of that module only — the curated map for the
    standard compiled-in libs (`cp`, `sat`, `util`, `io`), else the
    heads scanned from the module's own `.pi` source in the FS;
  - an **object's dot-call** (`"abc".le` + Tab, `A.ma` + Tab): the
    dot in Picat is the functional call, so a dot whose left side is
    not an imported module is an object, not a module — the
    completion offers the dot-callable predicates and functions (the
    `METHOD_POOL` list in the page, grounded in the
    basic/util/io/fp head lists); a chain
    (`"abc".split(",").le`) completes its last segment the same way;
  - the **input file view**: the buffer words only.
  With no candidate, Tab keeps inserting four spaces (ctrl-space
  does nothing instead).  Any typing,
  caret move or blur drops the completion session; Escape clears it.
* **comment/uncomment**: **Ctrl-/** (Cmd-/ on a Mac) toggles `%` line
  comments on the selected lines (the current line with no
  selection), the VS Code way: uncomment when every non-empty selected
  line is already commented, comment otherwise; blank lines are left
  alone and the marker goes at the first non-blank position followed
  by one space (`% code`).
* **kill and yank, the emacs way**: **Ctrl-K** (Cmd-K on a Mac) kills
  from the caret to the end of the line; at the end of a line it kills
  the newline instead, so a second **Ctrl-K** joins the lines (the
  classic emacs `kill-line`), and a selection is the kill.  Consecutive
  kills append to one ring entry, exactly like emacs' kill ring grows;
  any other command — typing, a caret move, Tab, a comment toggle —
  ends the run.  **Ctrl-Y** (Cmd-Y) yanks the most recent kill at the
  caret, the yanked text selected.
* **save**: **Ctrl-S** (Cmd-S on a Mac) saves what is showing — the
  program source or the input file — as a download, the same as the
  Save button (the name is the module's `.pi` name or the input
  file's name; the browser's own Save dialog does not fire).
* **the source/input switch.** The same textarea edits either the
  program source or the input file: click **input** and the pane label
  names the input file the arguments name (e.g. `input.txt`, from an
  argument `input.txt`; the default name is `input.txt` when no
  argument names a file).  The input file is arbitrary text — no Picat
  coloring, no lint marks (the lint line numbers refer to the source).
  **File > Open file…** replaces the editor that is showing: the
  source when the source is up, the input file when it is.  **Save as
  file…** saves what is showing.  **Share as link…** always carries
  the source.  When a Run starts, the input editor's content is
  written into the virtual file system under the argument-named path
  (e.g. `input.txt`), so the program reads it with the regular Picat
  file predicates — `read_file_lines(File)`, `file_terms(File)`,
  `open(File, Mode)` — and a terminal stamp
  `[input file /input.txt written (N bytes)]` confirms it.  An empty
  input editor writes nothing (the file does not exist for the run).
* the **File** menu empties the editors (**New**), opens a local file
  into the editor that is showing, saves
  the editor contents as a download, or deals in share links:
  **Share as link…** base64url-encodes (utf-8) the editor text into
  the URL's `program` parameter, targeting the page's own origin and
  path, wherever this build is served; visiting such a link restores
  the program into the editor.  **Load from link…** does the reverse
  in a small dialog: paste the full link (or the bare encoded text)
  and it is decoded locally — useful when a link is too long for the
  server to accept as a request.
  * the **terminal** (right) shows the program's stdout/stderr.
  * the **graphics pane** — the canvas the Picat graphics library's
    webasm backend draws to.  A running graphics program RAISES it on
    its first drawn frame, the way the native library opens the window
    on the first `show`; the `gfx` button in the editor toolbar shows
    or hides it by hand.  The ⛶ button on the pane's own head makes it
    full-screen -- the canvas over the whole window, footer included --
    with the source/input/output/gfx tab strip in its head to switch
    back.  In the split view it docks UNDER the terminal: the right
    column splits in two (terminal above, graphics below) while the
    editor keeps the full height.  In the single-pane modes (the maximized editor or
    terminal) it is an overlay instead -- but not one covering the
    whole window: the page measures the toolbars and the footer and
    places the pane between them, so the Run/Stop buttons and the mode
    controls stay visible and clickable while the pane is up (and in
    very short windows, where a docked third row would fall below the
    fold, the same offset overlay replaces the dock).  Its ✕ button or
    **Esc** closes it; the canvas always matches the pane's display
    size, which the page reports to the library so the drawing maps
    one-to-one.  The pane's input is captured as POINTER events, so the
    examination gestures work with mouse, touch and pen alike: drag to
    pan / orbit, wheel -- or a two-finger PINCH -- to zoom, right-click
    to re-fit, esc/q to quit; a tap is a click for `    take_events`.  When graphics are active (a program has drawn, on
    the 2D or the 3D channel) but the pane is hidden, the gfx control
    **pulses** in the accent colour —
    the same cue on the toolbar button and on both tab strips — so
    "there is something to look at" reads the same everywhere.
  * the **full-screen buttons**: the `⛶` button in the editor toolbar
    makes the editor take the whole window; the `⛶` button in the
    terminal title bar makes the terminal take the whole window.
    Clicking the active `⛶` again returns to the split.  In the
    single-pane modes the view switchers are a **tab strip** — the same
    four tabs in both panes' chrome: **source** and **input** (the
    editor's two files), **output** (the full-screen terminal) and
    **gfx** (the graphics pane, full screen); the active view is
    highlighted.  A **Run** pressed in the maximized editor switches to
    the full-screen terminal right away, so the output is visible
    without a second click.
    The lint artifacts are re-placed after every mode change (their
    rows depend on the wrap).
  * on **phones** (viewport ≤ 720px) the two panes stack vertically
    instead of sitting side by side, the toolbars wrap and the touch
    targets grow — combined with the full-screen modes the page is
    usable on a narrow screen: edit full screen, Run, Show output.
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
The run itself is a wasm call: a program that never yields to the
browser runs synchronously and blocks the main thread for its whole
duration, so the run is started on the frame after the click (with no
repaint possible in between, an immediately started run would only
show its starting state in its last instant).  A program that yields
(a frame loop or an examination, via `bp.gfx_sleep` under Asyncify)
keeps the page responsive throughout.  While a run is up the two Run
buttons ARE the stop buttons: red, reading "■ Stop" (the status bar
shows `running…`, then `stopping…` once a stop is asked for).  The
click raises a flag the wasm build reads at its two Asyncify yield
points -- the sleeps in `webasm/browser_stub.c` (`bp.gfx_sleep` and
`bp.c_sleep_us`, the only ones in the build) -- where the run is
longjmp'd out of `browser_rerun`, which returns 130 like any normal
completion; the terminal reports `[stopped after N ms]` and the status
bar `idle — stopped`.  The next Run takes a fresh interpreter as usual
(the abandoned VM is never reused).  A yielding program stops within
one sleep of the click (a frame loop: ~16 ms); a program that never
yields again -- one long synchronous computation -- cannot be
interrupted (nothing in a single-threaded wasm can be; its queued
clicks cannot even be processed until the run ends, and a timeStamp
guard in `run()` then keeps such a Stop click from restarting the
program).

### Embedded ASP (aspic) programs

Programs that mix Picat with embedded `asp ... end` blocks (the
[aspic](../aspic/) ASP language: `#const`, intensional set
aggregations, `#show`) run in the browser with zero external programs.
Detection is automatic: a Run whose editor text has a bare lowercase
`asp` as the final word of a line (the `,asp` before the newline that
introduces an embedded block) takes the two-stage path; programs that
call an `asp(...)` predicate (the PICASP library style) keep the
single stage:

1. **stage 1** — the page stages the pre-transpiler
   ([../aspic/aspic_prep.pi](../aspic/aspic_prep.pi) + [../aspic/aspic_gen.pi](../aspic/aspic_gen.pi) are preloaded at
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

`x_asp_queens.pi` in [examples/](examples) is the embedded-ASP 8-queens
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

The 106 packed examples ([examples/](examples)) came from the repository's
[exs/](../exs) collection, renamed with their folder as prefix
(`cp_kakuro.pi`, `sat_bqueens.pi`, `planner_sokoban.pi`,
`euler_p1.pi`, `nn_spam_test.pi`, ...), plus the `x_`-prefixed
experimental ones that need lib2 modules packed at the FS root
(`x_udf_test.pi`, `x_cp2_udf_native.pi`, `x_sat2_udf_native.pi`,
`x_reif_cp2_native.pi`, `x_reif_sat2_native.pi`,
`x_asp_queens.pi`, `x_functional_prog.pi` -- the fp module's lambdas:
function values, closures and composition pipelines; the file header
says it is experimental, not standard Picat, and [lib2/fp.pi](../lib2/fp.pi) is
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
[emu/generic.c](../emu/generic.c) primitives, which the wasm build does not compile, so
importing them from wasm code fails at runtime.

Verified headlessly under node (same calls the page makes): all 101
preloaded examples run to a clean end (status 1) and match the native
output; the runtime survives a program with a syntax error and keeps
running afterwards. Repeating the heavy SAT examples (e.g. running
`sat_bqueens.pi` 12 times in a row) ends all runs clean, with the
interpreter transparently restarted every three runs; small-SAT and
planner runs repeat 5-10 times in a single module without a restart.

**The page test.** [headless/test_page.py](headless/test_page.py) drives
the deployed page itself (serves [dist/](dist) over http and scripts
headless chromium with Playwright): the boot reaches `ready`, the edit
in progress survives a page close + reopen (local storage), **New**
empties the editors and drops the stored copies, the source/input
switch keeps both contents, a program reads the input editor's content
as `input.txt` with the regular Picat file predicates, and **Open
file…** replaces the editor that is showing.  Run with the prior
`make` in place:

```sh
pip install playwright && python3 webasm/headless/test_page.py
```

**The cross-browser 3D check.** [../test/gfx3d_browsers.py](../test/gfx3d_browsers.py)
runs the 3D pane in a second browser -- the regression test for the
"3D shows only black in Firefox" report (the instanced sphere draw used
`drawArraysInstanced` with the index count as the vertex count: an
out-of-range fetch that Chrome/ANGLE tolerated as garbage triangles but
Firefox rejected with `INVALID_OPERATION`, leaving the scene black; the
draw is now the indexed `drawElementsInstanced`).  Per browser it
checks a synthetic single sphere renders as its analytic disc with an
empty GL error queue, that the packed `x-graphics-cubeballs.pi` example
draws (spheres + wire lines), and that the drag orbit, the wheel zoom
and the `q` quit all respond.  Chromium runs headless anywhere;
headless Firefox has no GL driver on a plain container, so run it
headed under Xvfb with software GL:

```sh
python3 test/gfx3d_browsers.py chromium
xvfb-run -a env LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe \
    python3 test/gfx3d_browsers.py firefox
```

## The DOM as a Picat term (ui.html)

[ui.html](browser/ui.html) runs a **Picat UI program**: the page is ONE
`el`-term rendered by [lib2/dom_web.pi](../lib2/dom_web.pi), and the event
handlers are Picat functions.  A program is three functions:

```picat
init() = 0.
view(N) =                                  % the WHOLE page as one el-term
    el("div", [class = "app"], [
        el("button", [id = "plus", on = click], ["+1"]),
        el("p", [], ["count: ", N]) ]).
handle(N, Ev) = N + 1, Ev.get("id") == "plus" => true.
handle(N, _Ev) = N => true.
main => dom_run(init(), view, handle).
```

The protocol mirrors the graphics backend's `/gfx_frame` // `/gfx_events`
exchange:

* the program renders the term into `/dom_frame`; the page repaints its
  root element from the file (the input focus is restored by id across
  re-renders, the caret kept at the value's end),
* the attribute `on = click` / `on = input` marks an INTERACTIVE element
  (it renders as `data-dom-ev` + `data-dom-id`); one delegated listener
  forwards the matching clicks/inputs into `/dom_events` as one JSON line
  with a growing `n` (only the element's OWN event name dispatches: a
  click into an input-marked field is just the caret moving and writes
  nothing -- without that guard a mirroring program saw a fake input
  event with an empty value and clobbered its draft),
* the program polls `/dom_events` (a 16 ms `bp.c_sleep_us` yield between
  polls -- an Asyncify yield point, so the page stays responsive and the
  Stop button ends the run inside it) and hands the event to `handle` as
  a Picat map parsed with jsonx: `Ev.get("type")`, `.get("id")`,
  `.get("value")` (jsonx object keys are Picat STRINGS),
* events queued BEFORE the run started are baselined by an explicit
  prime (`prime_events`, the graphics backend's priming) -- a discrete
  click of this run is never swallowed.

`dom_web.pi` is preloaded at the wasm filesystem root (like the
jsonx/bits/fp files, because the wasm loader finds module sources in the
CWD) and imports jsonx and util only.  **Do not name a module predicate
`prime`**: it collides with the VM's internal prime machinery (the
loader's `bp_prime` / `next_prime`) and breaks at call time with a
nonsensical arithmetic error -- the runtime's priming predicate is
`prime_events` for that reason.

The examples dropdown holds the `x_dom_*` programs preloaded at
`/examples` (a restart runs the program the user had selected, not the
first one; a restart and the first boot both take a fresh interpreter,
and the selection survives the dropdown rebuild):

* `x_dom_counter.pi` -- a click counter: the state is a number, the
  handlers are two guarded Picat function clauses,
* `x_dom_todo.pi` -- a todo list: the state is a Picat map (items,
  draft); the input mirrors its value into the state on every input
  event, so a re-render keeps it, and Add appends.

Checks:

* `node webasm/headless/run_pi.js webasm/headless/dom_web_check.pi` --
  the renderer (el-terms, escaping, the `on=` markers, void tags), the
  `/dom_frame` round-trip and the poll logic (the priming, the new-event
  dispatch, an old `n` and an unparseable line) -- 17 checks on the wasm
  runtime (it writes `/dom_frame` and `/dom_events` at the FS root, so
  it does not run natively),
* `python3 test/dom_ui_check.py` -- drives the deployed page itself
  (headless chromium, playwright): the boot reaches a rendered counter,
  clicks drive the Picat handlers, the todo takes input + add, Stop ends
  the run at the yield point, and there are no JS errors.

## The Picat DOM library (picat-dom.js)

[lib/picat-dom.js](lib/picat-dom.js) gives an **arbitrary host page** Picat
event handlers: the page includes the library, the wasm files
(`picat.js`, `picat.wasm`, `picat.data` -- the Picat runtime modules are
preloaded inside `picat.data`) are served next to it, and the page
declares Picat programs in `<script type="text/picat">` tags.  Two wiring
shapes, which can be mixed on one page ([host.html](browser/host.html)
demos both):

* **an island** -- Picat renders and owns ONE host element's content,
  the same shape [ui.html](browser/ui.html) runs (el-terms + `dom_run`),
  but scoped to any element of any page:

  ```html
  <div id="app"></div>
  <script type="text/picat" data-mode="island" data-mount="#app">
  import dom_web.
  init() = 0.
  view(N) = el("div", [], [el("button", [id="plus", on=click], ["+1"]),
                           el("p", [], ["count: ", N])]).
  handle(N, Ev) = N + 1, Ev.get("id") == "plus" => true.
  handle(N, _Ev) = N => true.
  main => dom_run(init(), view, handle).
  </script>
  ```

* **wired** -- the page keeps its own markup; elements marked
  `data-picat-click` / `data-picat-input` / `data-picat-change` forward
  their events to Picat handlers, and the state comes back as ONE JSON
  object that updates the page's `data-picat-bind="key"` elements' text
  (`dom_wire_run`, in [lib2/dom_web.pi](../lib2/dom_web.pi)):

  ```html
  <input id="who" data-picat-input placeholder="type a name">
  <p>Hello, <b><span data-picat-bind="greeting">nobody yet</span></b></p>
  <script type="text/picat">
  import dom_web.
  init() = new_map([greeting = "nobody yet"]).
  handle(S, Ev) = New, Ev.get("type") == "input" =>
      New = cond(S.put(greeting, "Hello, " ++ Ev.get("value") ++ "!"), S, S).
      % map put/3 is a PREDICATE (it mutates the map in place), so it
      % cannot sit in an expression directly -- the computed-if idiom
      % wraps it: cond(<the put>, S, S) runs the put and returns S
  handle(S, _Ev) = S => true.
  main => dom_wire_run(init(), handle).
  </script>
  ```

The API:

* `PicatDom.mount({ program, root, wasm, onStatus, onOutput, onEvent,
  onEnded })` -- an island; `program` is a `<script type="text/picat">`
  element, a `#selector` for one, a URL ending in `.pi`, or a source
  string; `root` is the host element (or a selector); `wasm` is the
  directory holding the wasm files (default: the directory the library
  was loaded from).
* `PicatDom.wire({ program, scope, wasm, onStatus, onOutput, onEvent,
  onState, onEnded })` -- wired; `scope` is where the listeners sit
  (default `document`); `app.state` holds the last parsed state object.
* `PicatDom.auto({...})` -- mount every `<script type="text/picat">` in
  DOM order (`data-mode="island"` needs `data-mount="#selector"`,
  anything else is wired) and return the apps.
* Each app carries `stop()`, `restart()` (a fresh interpreter),
  `destroy()`, `status` and (wired) `state`.

Every mount boots its **own** wasm interpreter (each `PicatWasm()` call
is an independent instance with its own filesystem), so their
`/dom_frame`, `/dom_events` and `/dom_state` files cannot collide, and
several apps live on one page.  Stopping is per instance too: the
library writes `/picat_stop` into the one module's filesystem (the
interpreter's yield points check it -- see browser_stub.c); the
page-wide `window.__picatStop` global would stop every mount at once,
so the library never uses it.

Gotchas a program author hits:

* **map put/3 is a predicate** (it mutates the map in place): it cannot
  sit in an expression directly -- the computed-if idiom wraps it:
  `cond(<the put>, S, S)` runs the put and returns the map (the wired
  example above).  `get/2` IS a function (`S.get(key)` works anywhere).
* a declared module name is retargeted to `user_code` (the program file
  is `/user_code.pi`), the same retarget the editor page does; a program
  with no module line is left alone.
* binds are SCALARS (a string or number becomes `textContent`);
  structured markup is an island instead.
* the state must be JSON-able (maps, lists, numbers, strings, atoms,
  true/false) -- jsonx `json_emit` writes it.

Checks:

* `node webasm/headless/run_pi.js webasm/headless/dom_web_check.pi` --
  also checks the wire runtime's state emit (`/dom_state` as one JSON
  object, parsed back),
* `python3 test/picat_dom_lib_check.py` -- drives the deployed
  [host.html](browser/host.html) itself (headless chromium, playwright):
  the island mounts and renders, clicks drive its Picat handlers, the
  wired section takes input + a click through the page's own markup and
  updates the bind, stopping the island leaves the wired app running
  (per-instance isolation), and a restart takes a fresh interpreter.

## What is built and what is excluded

The source list is the native object list ([emu/common.mak](../emu/common.mak)), minus pieces
that cannot work in a browser or that are not in the standard build:

| excluded | why |
| --- | --- |
| `thread.c` | pthreads; `Cboot_thread()` is stubbed in [browser_stub.c](browser_stub.c) (thread() predicates are simply not registered) |
| `satext.c`, `satshim.c`, `sapi.c` | external-solver support (fork/exec, shared memory); the ~12 symbols `kissat_picat.c` references are stubbed in [browser_stub.c](browser_stub.c) (`satext_ext_prepare() -> 0`, so the built-in solver path is taken) |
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

[patches/](patches) currently contains:

* `0001-cpreds-time_t.patch` -- `long t` -> `time_t t` in `currentTime()`,
* `0002-file-socket-fd.patch` -- `get_socket_fd` reports "not supported".

Add a new patch with `--- emu/<file>` / `+++ emu/<file>` unified-diff
headers (the leading [emu/](../emu) component is stripped with `-p1`), then run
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
