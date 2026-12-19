# Index of new calls

One alphabetical index of every call the `experimental` branch adds on
top of `main` — the lookup the guides above do not give. Each entry:
the call, its module, a one-line meaning, and where it is documented
(all links open in a new window): the **guide** (a page in this folder
or an example-folder README) and the **source** (the `.pi` file, whose
header comment shows the calling conventions).

Modules and their sources: `parblock`, `parblock_pvm`,
`parblock_pvm_dyn`, `par`, `thread`, `pp`, `pb`, `satext`, `udf`,
`fp`, `so`, `sock`, `proc`, `timex`, `key`, `bits`, `jsonx`, `csvx`,
`logx`, `testx`, `surface`, `surface_gl`, `gog`, `gl3d`, `anim2d`,
`plot2d`, `matshow`, `graphics`, `mustache`, `webserver` in
[lib2/](../lib2/); `global_reif`, `global_reif_graph` in `lib2/` and `lib/`;
the `bp.*` entries are C-level builtins of the interpreter (no source
module — documented in the guides and the example-folder READMEs).

| call | module | meaning | documented in |
|---|---|---|---|
| `html(B)` / `text(B)` / `json(V)` / `redirect(U)` / `status(Code, T)` | webserver | response CONSTRUCTOR FUNCTIONS a handler returns (`html(B) = $html(B)` etc.): 200 html / text / JSON via jsonx / 302+Location / explicit status; a function call evaluates its arguments, so `html(el(...))` needs no bind-first dance; the `$`-forms store their arguments unevaluated; `html`/`text` accept a string, `raw(...)` markup, or LIST/ARRAY pieces; errors are `throw($http_error(Code, Msg))` | [guide](webserver.md#responses-and-errors) · [source](../lib2/webserver.pi) |
| `acquire_mutex(M)` | thread | lock a mutex | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/thread.pi#L39) |
| `af_inet()` / `af_inet6()` | sock | the 0-arity address-domain constants (2 / 10) | [guide](generic.md#networking-sockpi) · [source](../lib2/sock.pi#L32) |
| `align_pos(Pos, Align, Pos1)` | bits | the pure-arithmetic alignment helper | [guide](generic.md#the-pure-picat-modules) · [source](../lib2/bits.pi#L31) |
| `anim_add_sprite(Win, Cr, Cg, Cb, Kind) = Id` | anim2d | compile a unit display list (Kind = `disc` or `square`, the color baked in) | [guide](anim2d.md) · [source](../lib2/anim2d.pi) |
| `anim_add_sprite(Win, Cr, Cg, Cb, 'poly', Verts) = Id` | anim2d | compile an arbitrary CONVEX unit-space polygon (a list of `[X, Y]` pairs, GL_POLYGON — the watch hands) | [guide](anim2d.md) · [source](../lib2/anim2d.pi) |
| `anim_add_item(Win, Id, X, Y, S) = It` | anim2d | place one instance: a mutable map `id/x/y/s/a` in plain pixel coordinates (s = the radius in px, a = the rotation in degrees) | [guide](anim2d.md) · [source](../lib2/anim2d.pi) |
| `anim_close(Win)` / `anim_open(W, H) = Win` | anim2d | the 2D animation window (depth test and lighting off, the matrices pinned to the identity; the title defaults to `picat animation`) / teardown | [guide](anim2d.md) · [source](../lib2/anim2d.pi) |
| `anim_open(W, H, Title) = Win` | anim2d | the same with an explicit window-manager title (`WM_NAME` via XStoreName — without a title a window manager shows "unnamed window") | [guide](anim2d.md) · [source](../lib2/anim2d.pi) |
| `anim_draw(Win)` / `anim_show(Win)` | anim2d | clear + draw every instance in ADD order (the NDC conversion and the per-instance rotate matrix in the library) / swap + pace ~60 fps (counts the frame) | [guide](anim2d.md) · [source](../lib2/anim2d.pi) |
| `anim_dump(Win, File)` / `anim_size(Win) = [W, H]` | anim2d | the frame as a P6 PPM (for tests) / the current pixel size (follows a resize) | [guide](anim2d.md) · [source](../lib2/anim2d.pi) |
| `anim_fps(Win) = Fps` / `anim_fps_report(Win[, Name])` | anim2d | a live reading of the CURRENT fps (the rate since the last call) / the exit report, one line: `"Name: N frames in X s (Y fps)"` | [guide](anim2d.md) · [source](../lib2/anim2d.pi) |
| `anim_poll(Win)` / `anim_quit(Win)` / `anim_take_events(Win) = Es` | anim2d | drain the X events (esc/q/close set the quit flag, clicks become events, a resize updates the size; every key press is recorded under `last_key`) / the quit flag / the clicks since the last call | [guide](anim2d.md) · [source](../lib2/anim2d.pi) |
| `anim_seed()` | anim2d | seed the RNG from the wall clock so every launch starts a different scene | [guide](anim2d.md) · [source](../lib2/anim2d.pi) |
| `attrs(Pairs) = S` | webserver | a list of `Key=Value` pairs as ` k="v"` (keys as-is, values HTML-escaped) | [guide](webserver.md) · [source](../lib2/webserver.pi) |
| `bp.c_satext_last_status(St)` | builtin | how the last `solve` resolved: 1 SAT / 2 UNSAT / 0 unknown-or-abandoned | [guide](satext.md#selecting-a-solver) · [examples](../exs/satext/) |
| `bp.c_satext_set_solver(Spec)` | builtin | select the external SAT solver / portfolio from code | [guide](satext.md#selecting-a-solver) · [examples](../exs/satext/) |
| `bp.pvm_claim(Max, V)` | builtin | atomically claim the next value of a session's `1..Max` work set | [builtin reference](../exs/parallel/README.md) |
| `bp.pvm_chunk(Lo, Hi)` | builtin | bind the caller's statically assigned value range | [builtin reference](../exs/parallel/README.md) |
| `bp.pvm_collect(R)` | builtin | end the session: kill sweep, reaps, copy-out; R = 1 or the list of all reported terms | [builtin reference](../exs/parallel/README.md) |
| `bp.pvm_delegate(On)` | builtin | open/close the delegation window for nested solves | [builtin reference](../exs/parallel/README.md) |
| `bp.pvm_fork(NT, Mode, C)` | builtin | arm a PVM session (modes 1/2/3) | [builtin reference](../exs/parallel/README.md) |
| `bp.pvm_fork_lb(NT, ...)` | builtin | the band-lifting mode-2 fork (backpack B&B) | [builtin reference](../exs/parallel/README.md) |
| `bp.pvm_fork_rw(NT, M)` | builtin | first-wins mode 2 (race M candidates up front) | [builtin reference](../exs/parallel/README.md) |
| `bp.pvm_report(T)` | builtin | report a solution (any ground term) by value / append a result | [builtin reference](../exs/parallel/README.md) |
| `bp.pvm_solution(S)` | builtin | root side: bind S to the reported solution term | [builtin reference](../exs/parallel/README.md) |
| `bp.pvm_wait_marker` | builtin | wait for a solution's completion marker before the kill sweep | [builtin reference](../exs/parallel/README.md) |
| `bp.pvm_worker_id(I)` | builtin | bind the caller's worker id (0 in the root) | [builtin reference](../exs/parallel/README.md) |
| `buf_alloc(N, Ptr)` | so | allocate a zeroed byte buffer | [guide](generic.md#the-ffi-sopi) · [source](../lib2/so.pi#L45) |
| `buf_free(Ptr)` | so | free a byte buffer | [guide](generic.md#the-ffi-sopi) · [source](../lib2/so.pi#L46) |
| `buf_poke(Ptr, Bytes)` | so | write bytes into a buffer | [guide](generic.md#the-ffi-sopi) · [source](../lib2/so.pi#L48) |
| `buf_peek(Ptr, Len, Bytes)` | so | read bytes out of a buffer | [guide](generic.md#the-ffi-sopi) · [source](../lib2/so.pi#L47) |
| `callv(F, X) = Y` | fp | apply a function value (the apply bridge) | [guide](fp.md#summary) · [source](../lib2/fp.pi#L95) |
| `collect(H) = V` | parblock | the detached task's value, or the rethrown exception, exactly once | [guide](parblock.md#the-sequential-core-import-parblock) · [source](../lib2/parblock.pi#L179) |
| `collect(F, From, To, P) = L` | fp | comprehension replacement in a lambda body | [guide](fp.md#summary) · [fp README](../exs/fp/README.md) · [source](../lib2/fp.pi#L86) |
| `comp(F, G, X) = F(G(X))` | fp | compose two function-terms | [guide](fp.md#summary) · [source](../lib2/fp.pi#L63) |
| `compose(Fs, X) = Y` | fp | n-ary composition, right-to-left | [guide](fp.md#summary) · [source](../lib2/fp.pi#L71) |
| `counter_get(C) = V` | thread | read a shared counter | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/thread.pi#L47) |
| `csv_emit(Rows) = Text` | csvx | emit a whole CSV file | [guide](generic.md#the-pure-picat-modules) · [source](../lib2/csvx.pi#L30) |
| `csv_emit_row(Fields) = Text` | csvx | emit one CSV row | [guide](generic.md#the-pure-picat-modules) · [source](../lib2/csvx.pi#L27) |
| `csv_parse(Text) = Rows` | csvx | parse a whole CSV file (RFC 4180 quoting) | [guide](generic.md#the-pure-picat-modules) · [source](../lib2/csvx.pi#L23) |
| `csv_parse_row(Text) = Fields` | csvx | parse one CSV row | [guide](generic.md#the-pure-picat-modules) · [source](../lib2/csvx.pi#L19) |
| `circuit_reif(Args, B)` / `circuit_test(Args, B)` | global_reif_graph | reified `circuit` | [guide](reified_globals.md#what-is-provided) · [source](../lib2/global_reif_graph.pi#L257) |
| `count_all_solve(Opts, Vars) = C` | `cp2` / `sat2` | `count_all(solve(Opts, Vars))` with the zero-slice trap handled in one place | [guide](udf.md) · [source](../lib2/cp2.pi) |
| `detach0(F) = H` / `detach1(F, A) = H` | parblock | run a task detached; the handle collects its value once | [guide](parblock.md#the-sequential-core-import-parblock) · [source](../lib2/parblock.pi#L169) |
| `effect0(F)` / `effect1(F, A)` | parblock | run AT MOST ONCE per key, even across backtracking | [guide](parblock.md#the-sequential-core-import-parblock) · [source](../lib2/parblock.pi#L153) |
| `el(Name, Kids)` / `el(Name, Attrs, Kids)` | webserver | an HTML element `<Name attrs>Kids</Name>`; `Attrs` is a list of `Key=Value` pairs (values escaped); `Kids` is a string (AUTO-ESCAPED), `raw(S)` markup, or a list of those; returns `raw(...)` so components nest |
| `el(Name, Kids[, Attrs])` + element helpers | webserver | build markup: `<Name attrs>Kids</Name>` (`Attrs` = `Key=Value` pairs, values escaped; `Kids` = pieces: strings AUTO-ESCAPED, numbers/atoms converted at the leaf, `raw(S)` verbatim, LIST/ARRAYs joined) returning `raw(...)` so components nest; helpers `title body nav span h1 h2 h3 p em strong pre code ul ol li tr td th form label button` each as `name(Kids)` / `name(Attrs, Kids)`, plus `a(Href, Kids)`; no helpers for `head`/`div`/`table` (a builtin, the infix operator, and a reserved word claim them) | [guide](webserver.md#markup--three-ways-strings-as-the-currency) · [source](../lib2/webserver.pi) |
| `raw(S)` | webserver | mark prebuilt HTML: `el/3`, the element helpers, and `$html` insert it verbatim (no auto-escape) | [guide](webserver.md) · [source](../lib2/webserver.pi) |
| `esc(S) = Safe` | webserver | HTML-escape `& < > " '` to entities (for hand-built raw markup; el/attrs escape automatically) | [guide](webserver.md) · [source](../lib2/webserver.pi) |
| `filterf(P, L) = L2` | fp | filter for function values (P is applied as an expression) | [guide](fp.md#summary) · [source](../lib2/fp.pi#L118) |
| `get_bits(Buf, Pos, NBits, V, Pos1)` | bits | read NBits at Pos (MSB-first, index from 0) | [guide](generic.md#the-pure-picat-modules) · [source](../lib2/bits.pi#L46) |
| `get_byte(Buf, Pos, V)` | bits | read one byte | [guide](generic.md#the-pure-picat-modules) · [source](../lib2/bits.pi#L58) |
| `gl3d_add_mesh(Win, Cr, Cg, Cb, Kind, Size) = Id` | gl3d | compile a display list (Kind = `sphere` or `wire_cube` at half size Size) | [guide](gl3d.md) · [source](../lib2/gl3d.pi) |
| `gl3d_add_item(Win, Id, X, Y, Z) = It` | gl3d | place one instance: a mutable map `id/x/y/z/s` the application keeps and mutates | [guide](gl3d.md) · [source](../lib2/gl3d.pi) |
| `gl3d_close(Win)` / `gl3d_open(W, H) = Win` | gl3d | the 3D window (depth-tested, one directional light from the camera, smooth shading, GL_COLOR_MATERIAL; the title defaults to `picat 3D`) / teardown | [guide](gl3d.md) · [source](../lib2/gl3d.pi) |
| `gl3d_open(W, H, Title) = Win` | gl3d | the same with an explicit window-manager title (`WM_NAME` via XStoreName) | [guide](gl3d.md) · [source](../lib2/gl3d.pi) |
| `gl3d_draw(Win)` / `gl3d_show(Win)` | gl3d | build the frustum + camera matrices in Picat (Picat-built, loaded with one glLoadMatrixd) and draw every instance / swap + pace ~60 fps (counts the frame) | [guide](gl3d.md) · [source](../lib2/gl3d.pi) |
| `gl3d_dump(Win, File)` | gl3d | the frame as a P6 PPM (call between draw and show) | [guide](gl3d.md) · [source](../lib2/gl3d.pi) |
| `gl3d_fps(Win) = Fps` / `gl3d_fps_report(Win[, Name])` | gl3d | a live reading of the CURRENT fps / the exit report, one line — the BASE of the fps facility, re-exported by anim2d and plot2d | [guide](gl3d.md) · [source](../lib2/gl3d.pi) |
| `gl3d_poll(Win)` / `gl3d_quit(Win)` / `gl3d_take_events(Win) = Es` | gl3d | drain the X events (quit keys, mouse-drag camera orbit 0.5 deg/px, resize updates viewport + aspect, clicks; every key press is recorded under `last_key`) / the quit flag / the clicks | [guide](gl3d.md) · [source](../lib2/gl3d.pi) |
| `gl3d_set_camera(Win, Yaw, Pitch, Dist)` | gl3d | orbit the camera (the Picat-built T·RotX·RotY matrix) | [guide](gl3d.md) · [source](../lib2/gl3d.pi) |
| `gog_render(Spec, File)` / `gog_show(Spec[, Ms])` | gog | the chart entry points: a PPM file / a GLX window from a spec map | [guide](gog.md) · [source](../lib2/gog.pi#L58) |
| `ipv4(Str) = Addr` | sock | dotted-quad string to a binary address | [guide](generic.md#networking-sockpi) · [source](../lib2/sock.pi#L60) |
| `join(T)` | thread | wait for a thread | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/thread.pi#L34) |
| `json_emit(Value) = Text` | jsonx | emit JSON | [guide](generic.md#the-pure-picat-modules) · [source](../lib2/jsonx.pi#L30) |
| `json_parse(Text) = Value` | jsonx | parse JSON (objects to maps, arrays to lists) | [guide](generic.md#the-pure-picat-modules) · [source](../lib2/jsonx.pi#L26) |
| `key_raw(On)` / `key_wait(Key)` / `key_ready(TimeoutMs, Key, Ready)` | key | terminal key input: cbreak mode (enter = 13, esc = 27), a blocking one-key wait, a wait with a timeout | [guide](generic.md#terminal-key-input-keypi) · [source](../lib2/key.pi#L38) |
| `window(W, H[, Title]) = Win` / `window([Title]) = Win` / `winclose()` / `winexists() = Win` / `winsize() = [W, H]` | graphics | the unified window: window/0-1 reuse the active window (or open 1024x640 on demand), window/2-3 always open a fresh one (closing the previous); every other call uses it | [guide](graphics.md) · [source](../lib2/graphics.pi#L1) |
| `setz(Z)` / `color(Spec)` / `width(Px)` | graphics | the defaults for every subsequent primitive: the layer (clamped to [-9,9], higher paints ON TOP in the top view), the color (`Spec`: a 3-element list `[R,G,B]`, a 3-element tuple `{R,G,B}` or a named kind; three ints `color(R, G, B)` also works), the line width | [guide](graphics.md) · [source](../lib2/graphics.pi#L1) |
| `disc(X, Y, R)` / `rect(X, Y, W, H)` / `line(X1, Y1, X2, Y2)` / `text(X, Y, Str[, Scale])` / `clear()` | graphics | the 2D shapes in window pixels (x right, y UP, the origin bottom-left), accumulating until clear | [guide](graphics.md) · [source](../lib2/graphics.pi#L1) |
| `plot(V[, Opts])` / `plot_push(V)` / `plot_update()` | graphics | the one-call strip chart (non-blocking; replaces the plot at the current z — a new z adds a layer); Opts: title, wait, mode, samples, ymin/ymax, smooth; the push machinery as plot2d | [guide](graphics.md) · [source](../lib2/graphics.pi#L1) |
| `matrix(M[, Opts])` | graphics | any matrix as a centered grid of colored cells, non-blocking with overwrite at the current z; the numeric ramp and the stable symbol palette as matshow | [guide](graphics.md) · [source](../lib2/graphics.pi#L1) |
| `camera_top()` / `camera(Yaw, Pitch, Dist)` / `examination()` / `plot3d(X, Y, Z[, C[, Opts]])` / `mesh(Kind, Size) = Id` / `item(Id, X, Y, Z[, S]) = It` | graphics | the cameras (the ortho top view is the default; the perspective orbit has the depth test and lighting on and turns with the mouse drag), examination() (the blocking look-at-the-scene loop: the drag rotates, esc/q ends it), plot3d (THE one-call 3D point plot: the points as z-ramp-colored spheres, one frame then the interactive drag-rotation loop, esc/q ends it; with `C` the per-point colors — numbers take the ramp scale, RGB specs pass through, other terms are categories; `interactive = 0` returns without the loop) and the 3D meshes/instances | [guide](graphics.md) · [source](../lib2/graphics.pi#L1) |
| `show()` / `draw()` / `poll()` / `wait(Ms)` / `wait_key([Ms])` / `wait_click()` / `wait_click(X, Y)` / `wait_click(Ms, X, Y)` / `dump(File)` / `fps() = Fps` / `fps_report([Name])` / `quit()` | graphics | the frame loop: render + swap paced ~60 fps / back buffer only / drain the events / sleep with events serviced (a resize re-renders the retained scene live) / THE one wait-for-key / THE one wait-for-click (or touch; the /2,3 forms bind the position in y-up window pixels, esc/q -> -1, a timeout -> -2) / the PPM / the fps facility / the quit flag | [guide](graphics.md) · [source](../lib2/graphics.pi#L1) |
| `setz(Win, Z)` / `color(Win, ...)` / `width(Win, Px)` / `clear(Win)` / `mesh(Win, Kind, Size) = Id` / `item(Win, Id, X, Y, Z[, S[, A]]) = It` / `camera(Win, ...)` / `poll(Win)` / `quit(Win)` / `take_events(Win)` / `winsize(Win) = [W, H]` / `show(Win)` / `draw(Win)` / `dump(Win, File)` / `fps_report(Win, Name)` / `plot(Win, V, Opts)` / `plot_push(V, Win)` / `plot_update(Win)` / `winclose(Win)` | graphics | the EXPLICIT-WINDOW forms for the frame loop: the window returned by window/2-3 is passed as the FIRST argument and the mutations (put/3 on the item maps) and events stay on that object — the no-arg forms render the global-map registered DEEP COPY, which never sees a mutation made between commands | [guide](graphics.md#the-explicit-window-forms-the-frame-loop) · [source](../lib2/graphics.pi#L1) |
| `log_error(Msg)` / `log_info(Msg)` / `log_warn(Msg)` | logx | one `level time message` line each | [guide](generic.md#the-pure-picat-modules) · [source](../lib2/logx.pi#L19) |
| `map_par(F, Xs) = Ys` | parblock | ordered parallel map | [guide](parblock.md#the-sequential-core-import-parblock) · [source](../lib2/parblock.pi#L94) |
| `map_par(NT, F, Xs) = Ys` | parblock_pvm | the same over fork()-ed workers | [guide](parblock.md#the-pvm-backends-import-parblock_pvm) · [source](../lib2/parblock_pvm.pi#L250) |
| `mat_close` / `mat_win() = Win` | matshow | destroy the matrix-shower window (a no-op if none) / the active window, or 0 (for tests and `anim_dump`) | [guide](matshow.md) · [source](../lib2/matshow.pi) |
| `map_race(Fs, Xs) = Ys` | parblock | per element, the first F in Fs to terminate with a value wins | [guide](parblock.md#the-sequential-core-import-parblock) · [source](../lib2/parblock.pi#L99) |
| `map_race(NT, Fs, Xs) = Ys` | parblock_pvm | the same over fork()-ed workers | [guide](parblock.md#the-pvm-backends-import-parblock_pvm) · [source](../lib2/parblock_pvm.pi#L337) |
| `mono_ms(Ms)` | timex | the monotonic clock (never goes back) | [guide](generic.md#child-processes-procpi-clocks-timexpi) · [source](../lib2/timex.pi#L18) |
| `new_counter() = C` | thread | a shared counter | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/thread.pi#L46) |
| `new_mutex() = M` | thread | a mutex | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/thread.pi#L38) |
| `new_sem(N) = S` | thread | a counting semaphore | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/thread.pi#L42) |
| `new_thread(Task, Args) = T` | thread | start a real-OS thread | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/thread.pi#L32) |
| `now_ms(Ms)` | timex | the wall clock, ms since the epoch | [guide](generic.md#child-processes-procpi-clocks-timexpi) · [source](../lib2/timex.pi#L17) |
| `par_all(P, Xs)` | parblock | fail-fast predicate check over all elements | [guide](parblock.md#the-sequential-core-import-parblock) · [source](../lib2/parblock.pi#L137) |
| `par_all(NT, P, Xs)` | parblock_pvm | the same over fork()-ed workers | [guide](parblock.md#the-pvm-backends-import-parblock_pvm) · [source](../lib2/parblock_pvm.pi#L268) |
| `par_any(P, Xs)` | parblock | first X with P(X) | [guide](parblock.md#the-sequential-core-import-parblock) · [source](../lib2/parblock.pi#L123) |
| `par_any(NT, P, Xs)` | parblock_pvm | the same over fork()-ed workers | [guide](parblock.md#the-pvm-backends-import-parblock_pvm) · [source](../lib2/parblock_pvm.pi#L210) |
| `par_begin(NT)` | parblock_pvm | open a task-parallel block session | [guide](parblock.md#the-block-forms-race_beginrace_clrace_end-par_beginpar_clpar_end) · [source](../lib2/parblock_pvm.pi#L592) |
| `par_cl(I, F)` / `par_cl(I, F, A)` | parblock_pvm | register the task `F()` / `F(A)` under the written index `I` (the block form of `par_run`) | [guide](parblock.md#the-block-forms-race_beginrace_clrace_end-par_beginpar_clpar_end) · [parblock README](../exs/parallel/parblock/README.md) · [source](../lib2/parblock_pvm.pi#L595) |
| `par_end(Rs)` | parblock_pvm | end the block: serial registration walk, then the mode-2 split; results in task order | [guide](parblock.md#the-block-forms-race_beginrace_clrace_end-par_beginpar_clpar_end) · [source](../lib2/parblock_pvm.pi#L603) |
| `par_fib_fast(N) = R` | par | the parallel fast-doubling fib array | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/par.pi#L18) |
| `par_max(X) = M` / `par_min(X) = M` | par | parallel reductions | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/par.pi#L15) |
| `par_prod(X) = P` | par | parallel product | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/par.pi#L13) |
| `par_run(Tasks) = Rs` | parblock | all tasks run, results in task order; a task exception aborts the whole par | [guide](parblock.md#the-sequential-core-import-parblock) · [source](../lib2/parblock.pi#L65) |
| `par_run(NT, Tasks) = Rs` | parblock_pvm | the fixed-chunk split over fork()-ed workers | [guide](parblock.md#the-pvm-backends-import-parblock_pvm) · [source](../lib2/parblock_pvm.pi#L91) |
| `par_run_dyn(NT, Tasks) = Rs` | parblock_pvm_dyn | the dynamic shared-cursor backend (uneven task costs) | [guide](parblock.md#dynamic-work-sharing-import-parblock_pvm_dyn) · [source](../lib2/parblock_pvm_dyn.pi#L80) |
| `par_scale(X, S) = R` | par | elementwise map | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/par.pi#L17) |
| `par_scan(X) = R` | par | parallel prefix scan | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/par.pi#L16) |
| `par_sum(X) = S` | par | parallel sum | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/par.pi#L12) |
| `p_sem(S)` / `v_sem(S)` | thread | semaphore P/V | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/thread.pi#L43) |
| `pfib(N) = R` / `pfib_at(N) = F` | pp | the functional front end over `par` | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/pp.pi#L31) |
| `pipe(Fs, X) = Y` | fp | n-ary pipeline, left-to-right | [guide](fp.md#summary) · [source](../lib2/fp.pi#L72) |
| `plot_close(P)` / `plot_open(W, H[, Title]) = P` | plot2d | a dynamic strip chart for very fast advancing time series / teardown | [guide](plot2d.md) · [source](../lib2/plot2d.pi) |
| `plot(V[, Opts])` / `plot_wait_key[, Ms]` / `plot_win() = P` | plot2d | the one-call vector shower: render a vector of numbers as a strip chart and return immediately (Opts: title, wait); plot_wait_key blocks until a key and redraws on resize (the way to keep the window up); plot_win is the active window (tests/dumps) | [guide](plot2d.md) · [source](../lib2/plot2d.pi) |
| `plot_draw(P)` / `plot_show(P)` | plot2d | min/max-decimate the drawn window to at most two vertices per pixel column and draw (a GL line strip at width 1, a quad ribbon above) / swap + pace ~60 fps (counts the frame) | [guide](plot2d.md) · [source](../lib2/plot2d.pi) |
| `plot_dump(P, File)` / `plot_push(P, V)` / `plot_size(P) = [W, H]` | plot2d | the frame as a PPM / add one sample (O(1), newest first; the buffer is decimated progressively so 'all' runs forever) / the pixel size | [guide](plot2d.md) · [source](../lib2/plot2d.pi) |
| `plot_fps(P) = Fps` / `plot_fps_report(P[, Name])` | plot2d | a live fps reading / the exit report, one line | [guide](plot2d.md) · [source](../lib2/plot2d.pi) |
| `plot_poll(P)` / `plot_quit(P)` | plot2d | drain the X events (esc/q/close set the quit flag) / the quit flag | [guide](plot2d.md) · [source](../lib2/plot2d.pi) |
| `plot_set_color(P, Cr, Cg, Cb)` / `plot_set_last(P, N)` / `plot_set_mode(P, Mode)` / `plot_set_smooth(P, On)` / `plot_set_width(P, Px)` / `plot_set_ylim(P, Lo, Hi)` / `plot_set_yauto(P)` | plot2d | the customizations: the line color, the last-N window (default 1200), the display mode (`last` or `all`), GL_LINE_SMOOTH antialiasing, the line thickness (&gt; 1 = a Picat-built quad ribbon, glLineWidth is unusable), the pinned y range, back to auto y | [guide](plot2d.md) · [source](../lib2/plot2d.pi) |
| `proc_kill(Pid, Sig)` | proc | signal a child | [guide](generic.md#child-processes-procpi-clocks-timexpi) · [source](../lib2/proc.pi#L25) |
| `proc_spawn(Cmd, Argv, Pid, InFd, OutFd)` | proc | start a child; the parent gets its stdin/stdout fds | [guide](generic.md#child-processes-procpi-clocks-timexpi) · [source](../lib2/proc.pi#L22) |
| `proc_wait(Pid, Rc)` | proc | wait for a child, return the exit code | [guide](generic.md#child-processes-procpi-clocks-timexpi) · [source](../lib2/proc.pi#L24) |
| `psum(X) = S` / `pprod(X) = P` / `pmin(X) = M` / `pmax(X) = M` / `pscan(X) = R` / `pscale(X, S) = R` | pp | the functional data-parallel front end | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/pp.pi#L23) |
| `peek_cstr(Ptr) = Str` | demo helper | read a NUL-terminated C string out of a byte buffer (defined by the OpenGL demo, not part of `so`) | [source](../exs/opengl/gltri.pi#L166) |
| `peek_le(Ptr, N) = V` | demo helper | read an N-byte little-endian word out of a byte buffer (defined by the OpenGL demo, not part of `so`) | [source](../exs/opengl/gltri.pi#L158) |
| `put_bits(Buf, Pos, V, NBits, Pos1)` | bits | write NBits at Pos (MSB-first, index from 0) | [guide](generic.md#the-pure-picat-modules) · [source](../lib2/bits.pi#L35) |
| `put_byte(Buf, Pos, V)` | bits | write one byte | [guide](generic.md#the-pure-picat-modules) · [source](../lib2/bits.pi#L57) |
| `race(F, Xs) = (W, Y)` | parblock | the first X in written order whose F(X) terminates with a value wins | [guide](parblock.md#the-sequential-core-import-parblock) · [source](../lib2/parblock.pi#L76) |
| `race(NT, F, Xs)` | parblock_pvm | the portfolio over fork()-ed workers | [guide](parblock.md#the-pvm-backends-import-parblock_pvm) · [source](../lib2/parblock_pvm.pi#L164) |
| `race_begin(NT)` | parblock_pvm | open a portfolio-race block session (NT = 0: pool-1, the serial written-order contract) | [guide](parblock.md#the-block-forms-race_beginrace_clrace_end-par_beginpar_clpar_end) · [parblock README](../exs/parallel/parblock/README.md) · [source](../lib2/parblock_pvm.pi#L454) |
| `race_cl(I, F)` / `race_cl(I, F, A)` | parblock_pvm | one clause of the block body; F() / F(A) must complete with a GROUND value; a candidate that throws or fails drops out | [guide](parblock.md#the-block-forms-race_beginrace_clrace_end-par_beginpar_clpar_end) · [parblock README](../exs/parallel/parblock/README.md) · [source](../lib2/parblock_pvm.pi#L457) |
| `race_end(R)` | parblock_pvm | R = [won, I, V]: the winning clause and its by-value value; all dropped out → `$parblock_raceb_empty` | [guide](parblock.md#the-block-forms-race_beginrace_clrace_end-par_beginpar_clpar_end) · [source](../lib2/parblock_pvm.pi#L465) |
| `race_res(NT, F, Xs) = S` | parblock_pvm | the first-wins portfolio; S = [won, W, Y] | [guide](parblock.md#the-pvm-backends-import-parblock_pvm) · [source](../lib2/parblock_pvm.pi#L169) |
| `release_mutex(M)` | thread | unlock a mutex | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/thread.pi#L40) |
| `result(T) = R` | thread | read a thread's result after join | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/thread.pi#L36) |
| `route(Method, Pattern, Handler)` | webserver | a routing-table FACT the user declares (`Method` atom; `Pattern` = `home` or a segment list with variable wildcards, or `_` the CATCHALL matching any path -- declared last it catches unknown paths AND requests whose handler failed; `Handler` names a FUNCTION `Handler(Req, Path) = Term` or a predicate `Handler(Req, Path, Resp)` (both work: predicate tried first), or is a `[Req, Path] -> Term` lambda); the library reads them with `call(route, M, P, H)` | [guide](webserver.md#routing) · [source](../lib2/webserver.pi) |
| `selfapply(F, X[,Y[,Z]]) = ...` | fp | anonymous recursion: the lambda takes itself as its first parameter | [guide](fp.md#summary) · [fp README](../exs/fp/README.md) · [source](../lib2/fp.pi#L102) |
| `show_matrix(M[, Opts])` | matshow | the one-call matrix shower: render any matrix (lists/arrays in any mix) as colored cells and return immediately; the next call overwrites; numeric cells on a proportional blue-white-red ramp, symbol cells on a palette cached across calls; the active anim window reused, else a 1024x1024 one | [guide](matshow.md) · [source](../lib2/matshow.pi) |
| `sleep_ms(Ms)` / `usleep(Us)` | timex | the easy sleep (wall clock, ms / us) | [guide](generic.md#child-processes-procpi-clocks-timexpi) · [source](../lib2/timex.pi#L28) |
| `so_call(Ret, Ptr, Args, R)` | so | call a C function through the marshalling type language | [guide](generic.md#the-ffi-sopi) · [source](../lib2/so.pi#L42) |
| `so_close(H)` | so | unload a shared library | [guide](generic.md#the-ffi-sopi) · [source](../lib2/so.pi#L43) |
| `so_open(Soname, H)` | so | load a shared library (dlopen) | [guide](generic.md#the-ffi-sopi) · [source](../lib2/so.pi#L40) |
| `so_sym(H, Name, Ptr)` | so | look up a symbol (dlsym) | [guide](generic.md#the-ffi-sopi) · [source](../lib2/so.pi#L41) |
| `sock_accept(Fd, ClientFd)` | sock | accept a TCP connection | [guide](generic.md#networking-sockpi) · [source](../lib2/sock.pi#L44) |
| `sock_bind(Fd, Addr, Port)` | sock | bind to an address/port | [guide](generic.md#networking-sockpi) · [source](../lib2/sock.pi#L42) |
| `sock_close(Fd)` | sock | close a socket | [guide](generic.md#networking-sockpi) · [source](../lib2/sock.pi#L55) |
| `sock_connect(Fd, Addr, Port)` | sock | connect an outgoing stream | [guide](generic.md#networking-sockpi) · [source](../lib2/sock.pi#L45) |
| `sock_listen(Fd, Backlog)` | sock | listen for TCP connections | [guide](generic.md#networking-sockpi) · [source](../lib2/sock.pi#L43) |
| `sock_nonblock(Fd)` | sock | set non-blocking mode | [guide](generic.md#networking-sockpi) · [source](../lib2/sock.pi#L54) |
| `sock_recv(Fd, Max, Bytes, Recvd)` / `sock_send(Fd, Bytes, Sent)` | sock | move bytes on a connected stream | [guide](generic.md#networking-sockpi) · [source](../lib2/sock.pi#L47) |
| `sock_recvfrom(Fd, Max, Data, Addr, Port, N)` / `sock_sendto(Fd, Bytes, Addr, Port, N)` | sock | UDP datagrams | [guide](generic.md#networking-sockpi) · [source](../lib2/sock.pi#L50) |
| `sock_select(ReadFds, TimeoutMs, Ready)` | sock | wait for readability with a timeout (the event-loop primitive) | [guide](generic.md#networking-sockpi) · [source](../lib2/sock.pi#L57) |
| `sock_setopt_int(Fd, Level, Opt, Val)` | sock | set a socket option | [guide](generic.md#networking-sockpi) · [source](../lib2/sock.pi#L52) |
| `sock_socket(Domain, Type, Fd)` | sock | create a socket (integer fd) | [guide](generic.md#networking-sockpi) · [source](../lib2/sock.pi#L41) |
| `surface_new(W, H[, Bg]) = S` / `surface_sub(S, X, Y, W, H) = S2` | surface | a drawing surface / a clipped sub-view that shares the pixels (facets) | [guide](gog.md) · [source](../lib2/surface.pi#L69) |
| `surface_line(...)` / `surface_rect` / `surface_fill_rect` / `surface_hline` / `surface_vline` / `surface_circle` / `surface_fill_circle` / `surface_polygon` / `surface_fill_poly` | surface | the drawing primitives (clipped, integer coordinates) | [guide](gog.md) · [source](../lib2/surface.pi#L99) |
| `surface_text(S, X, Y, Str, C[, Scale, Anchor])` / `surface_text_rot90` / `surface_text_width` | surface | the 5x7 bitmap font (9 anchors, integer scale, rot90) | [guide](gog.md) · [source](../lib2/surface.pi#L187) |
| `surface_px(S, X, Y, C)` / `surface_px_get(S, X, Y) = C` | surface | set/read one pixel | [guide](gog.md) · [source](../lib2/surface.pi#L86) |
| `surface_bytes(S) = Bytes` / `surface_write_ppm(S, File)` | surface | the PPM render (pure Picat, canvas-compatible) | [guide](gog.md) · [source](../lib2/surface.pi#L278) |
| `surface_show(S[, Ms])` | surface_gl | the GLX render: the same matrix into an X window via glDrawPixels | [guide](gog.md) · [source](../lib2/surface_gl.pi#L30) |
| `rgb(R, G, B) = C` / `r_of/g_of/b_of(C) = Ch` / `col_*()` / `ramp2/ramp3` / `palette(N)` | surface | the packed colors and ramps | [guide](gog.md) · [source](../lib2/surface.pi#L224) |
| `start(T)` | thread | run a thread | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/thread.pi#L33) |
| `template(Path, Data) = Html` / `template_str(Tpl, Data) = Html` | mustache | render a template FILE / STRING against a data map (the standard Mustache subset; `{{v}}` autoescaped, `{{{v}}}` raw) | [guide](webserver.md#mustache-subset-reference) · [source](../lib2/mustache.pi) |
| `test_eq(Got, Want, Label)` | testx | assert equality, tally pass/fail | [guide](generic.md#the-pure-picat-modules) · [source](../lib2/testx.pi#L37) |
| `test_ok(Cond, Label)` | testx | assert a condition, tally pass/fail | [guide](generic.md#the-pure-picat-modules) · [source](../lib2/testx.pi#L24) |
| `test_start(Name)` | testx | start a test case | [guide](generic.md#the-pure-picat-modules) · [source](../lib2/testx.pi#L17) |
| `test_summary` | testx | print the tally; halt 1 on any failure | [guide](generic.md#the-pure-picat-modules) · [source](../lib2/testx.pi#L43) |
| `this_thread() = T` | thread | the caller's thread id | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/thread.pi#L35) |
| `truth(Goal) = B` | fp | the expression-to-goal bridge (any goal as a true/false expression) | [guide](fp.md#summary) · [source](../lib2/fp.pi#L112) |
| `udf.define(Head, Body)` | udf | register a user function for use inside constraints | [guide](udf.md#the-api) |
| `udf.evaluate(Term)` | udf | evaluate a `$`-quoted udf call outside a constraint | [guide](udf.md#the-api) |
| `wait_key[, Ms]` | matshow | block until any key is pressed (esc/q also close-flag the window; the key is consumed); the 1-arg form gives up after Ms ms (Ms < 0 = forever) | [guide](matshow.md) · [source](../lib2/matshow.pi) |
| `mat_sleep(Ms)` | matshow | sleep up to Ms ms (Ms < 0 = until esc/q) WHILE servicing the window's event loop, so a resize is redrawn live; the way to keep the window up (a plain sleep_ms services no events) | [guide](matshow.md) · [source](../lib2/matshow.pi) |
| `wall_ms() = T` | par | the wall clock (ms) | [guide](parblock.md#data-parallel-thread-layer-pp) · [source](../lib2/par.pi#L19) |
| `web_serve(Port)` / `web_serve(Port, Opts)` | webserver | bind 127.0.0.1 and serve until killed; Opts: host(H), templates(Dir), session_cookie(Name), log(true/false) | [guide](webserver.md#quick-start) · [source](../lib2/webserver.pi) |
| `write_dimacs(File, Clauses)` | satext | write a DIMACS CNF file | [guide](satext.md#selecting-a-solver) · [source](../lib2/satext.pi#L39) |

## The solver-facing modules (constraint stores, not call tables)

- **`pb`** — the pseudo-Boolean store: `pb.new(NVars)`, `pb.card(B, Rel, K, Idx)`, `pb.lin(B, Rel, K, Terms)`, `pb.solve_store(B)`, `pb.solve_res(B)`, `pb.to_opb()`, and the `#`-syntax flow (`X :: 0..1` declarations, `pb.reset()`, `pb.add_vars(K)`, `pb.declare(V, Domain)`, `pb.declare_bool(V)`) — [guide](pb.md) · [pb README](../exs/pb/README.md) · [source](../lib2/pb.pi)
- **`satext`** — `satext.solve(Spec, Clauses, Status, Model)` (Spec is an argv list; Status is the atom `sat`/`unsat`/`unknown`), `satext.cnf_info(Clauses, NVars, NClauses, NLits)` — [guide](satext.md)
- **`fp`** — the lambda value `$lambda([X1,...,Xk], Body)` and its body language — [guide](fp.md) · [fp README](../exs/fp/README.md)
- **`udf`** — the constraint operators (`#=`, `#>=`, ... redefined by the per-solver operator files) and `$apply`/`$call` inside constraints — [guide](udf.md)
- **`global_reif` / `global_reif_graph`** — the reified global constraints: for each constraint `g` the pair `g_reif(Args, B)` / `g_test(Args, B)` (`all_different`, `all_distinct`, `all_different_except_0`, `increasing(_strict)`, `decreasing(_strict)`, `lex_le`, `lex_lt`, `scalar_product`, `element`, `element0`, `table_in`, `table_notin`, `count`, `global_cardinality`, `assignment`, `neqs`, `notin`, `matrix_element`, `regular`, and `circuit`/`subcircuit` in `global_reif_graph`) — [guide](reified_globals.md)

## Notes

- The `parblock` block forms (`race_begin`/`race_cl`/`race_end`,
  `par_begin`/`par_cl`/`par_end`) have their own section in
  [parblock.md](parblock.md).
- The `bp.pvm_*` builtin reference table (session arming, modes,
  report-by-value semantics, the completion-marker protocol) is in
  [exs/parallel/README.md](../exs/parallel/README.md).
- The `lib2` module headers show each module's calls and a worked
  example (`head -20 FILE` shows the calling conventions).
