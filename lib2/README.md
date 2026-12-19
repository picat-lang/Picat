The `lib2` directory holds the Picat runtime library modules that the
interpreter loads through `PICATPATH`, plus the modules this project
adds on top of them.

The added modules fall into two groups.

The first group is low-level building blocks backed by the C
primitives of [emu/generic.c](../emu/generic.c).  They are compiled into the standard
`picat` binary.  The webassembly build under [webasm/](../webasm) does not
compile that file, so these modules are native-only: do not import
them from code that runs there.

- [so.pi](so.pi) -- the dynamic-library interface: `so_open(Path, Handle)`
  loads a shared library, `so_sym(Handle, Name, Ptr)` looks up a
  symbol, `so_call(Ret, Ptr, Args, Res)` calls it with a small
  marshalling type language for `Args`/`Ret` (the module header
  documents the type codes), and `so_close(Handle)` unloads it.
  Byte buffers for pointer arguments: `buf_alloc(N, Ptr)`,
  `buf_poke(Ptr, Bytes)`, `buf_peek(Ptr, Len, Bytes)`,
  `buf_free(Ptr)`.
- [sock.pi](sock.pi) -- sockets as integer file descriptors, the same form the
  operating system uses, so a subprocess pipe or a TUN device fd is
  interchangeable with a socket.  Create with `sock_socket(Domain,
  Type, Fd)`; wire up with `sock_connect`, `sock_bind`, `sock_listen`,
  `sock_accept`; move bytes with `sock_send`, `sock_recv`,
  `sock_sendto`, `sock_recvfrom`; tune with `sock_setopt_int`,
  `sock_nonblock`; wait for readability with a timeout via
  `sock_select(ReadFds, TimeoutMs, Ready)`.  `ipv4(Str) = Addr`
  converts a dotted-quad string.  The `sock_` prefix avoids the
  built-in `select/3` that Picat 4.0 ships.
- [proc.pi](proc.pi) -- child processes: `proc_spawn(Cmd, Argv, Pid, InFd,
  OutFd)` starts a program and gives the parent the ends of its
  stdin/stdout as fds, `proc_wait(Pid, Rc)` waits and returns the
  exit code, `proc_kill(Pid, Sig)` signals it.
- [timex.pi](timex.pi) -- clocks: `now_ms(Ms)` (wall clock, milliseconds since
  the epoch), `mono_ms(Ms)` (a monotonic clock for timeouts),
  `sleep_ms(Ms)` and `usleep(Us)` (wall-clock sleeps; the easy
  sleep).

The second group is plain Picat with no C dependency; it also runs in
the webassembly build:

- [bits.pi](bits.pi) -- bit-level reads and writes over byte arrays:
  `bits_new(N) = Buf`, `put_bits(Buf, Pos, V, NBits, Pos1)`,
  `get_bits(Buf, Pos, NBits, V, Pos1)`, `align_pos(Pos, Align, Pos1)`,
  `bits_len(Buf) = NBits`, plus the byte helpers `put_byte`/`get_byte`.
  Bit indices start at 0, MSB-first within each byte; the caller owns
  the position.
- [jsonx.pi](jsonx.pi) -- JSON parsing and emission: `json_parse(Text) = Value`
  (objects to maps, arrays to lists, strings/numbers/booleans/null to
  their natural forms) and `json_emit(Value) = Text` (the inverse).
  Malformed input throws `json_parse_error(...)`.
- [csvx.pi](csvx.pi) -- CSV parsing and emission: `csv_parse(Text) = Rows`
  (a whole file as a list of rows, each row a list of field strings),
  `csv_parse_row(Text) = Fields` (one row), and the inverses
  `csv_emit(Rows) = Text`, `csv_emit_row(Fields) = Text`.  Quoted
  fields with embedded commas, quotes and newlines follow RFC 4180.
- [testx.pi](testx.pi) -- a minimal assert-based test convention:
  `test_start(Name)`, `test_ok(Cond, Label)`, `test_eq(Got, Want,
  Label)` tally pass/fail in a global map, and `test_summary` prints
  the tally and halts with status 1 on any failure.
- [logx.pi](logx.pi) -- timestamped logging: `log_info(Msg)`, `log_warn(Msg)`,
  `log_error(Msg)` each print one `level time message` line to
  standard output.  It builds on [timex.pi](timex.pi), so it is native-only in
  practice despite being pure Picat itself.
- [key.pi](key.pi) -- terminal key input: `key_raw(1)` switches stdin to
  cbreak mode (no line buffering, no echo, enter delivers 13; FAILS
  on a non-tty stdin), `key_raw(0)` restores; `key_wait(Key)` blocks
  until one key is readable, Key = the key code (13 = enter, 27 =
  esc, letters = their ASCII codes; escape sequences are several
  bytes, drain with a loop); `key_ready(TimeoutMs, Key, Ready)` waits
  up to a timeout.  The easy "wait until enter/esc is pressed"
  pattern is in the module header.  Native only (no tty in wasm).
- [surface.pi](surface.pi) -- the renderer-agnostic drawing surface: a 2D
  matrix of packed colors with clipping.  `surface_new(W, H[, Bg]) = S`
  creates one; the primitives `surface_line`, `surface_rect`,
  `surface_fill_rect`, `surface_hline`, `surface_vline`,
  `surface_circle`, `surface_fill_circle`, `surface_polygon`,
  `surface_fill_poly` draw into it (0-based integer coordinates, y
  downward, everything clipped); `surface_px`/`surface_px_get` set
  and read one pixel; `surface_sub(S, X, Y, W, H) = S2` makes a
  clipped sub-view that shares the pixels and translates the
  coordinates (the facets mechanism).  Colors are packed integers
  `rgb(R, G, B)`, unpacked with `r_of`/`g_of`/`b_of`; 16 named colors
  (`col_steel()`, ...), the ramps `ramp2`/`ramp3` and `palette(N)` are
  predefined.  Text uses a 5x7 bitmap font: `surface_text(S, X, Y,
  Str, C[, Scale, Anchor])` (anchors `tl`..`br`), `surface_text_rot90`,
  `surface_text_width`.  The render backends: `surface_bytes(S) =
  Bytes` and `surface_write_ppm(S, File)` (a P6 PPM, pure Picat), the
  GLX window in [surface_gl.pi](surface_gl.pi), or a browser canvas.
- [surface_gl.pi](surface_gl.pi) -- the GLX show backend: `surface_show(S[,
  Ms])` draws the same surface matrix into an X window via
  glDrawPixels (an X display is needed, a real one or Xvfb, like the
  opengl demo).  It builds on [so.pi](so.pi) (dlopen of libX11/libGL/libc), so
  it is native-only despite being pure Picat itself.
- [gog.pi](gog.pi) -- the mini grammar of graphics: `gog_render(Spec,
  File)` writes a chart as a PPM, `gog_show(Spec[, Ms])` opens it in
  a GLX window.  The spec is a map (geom `bar`/`barh`/`line`/`point`/
  `area`/`tile`, the data rows, the x/y field indices, title/axis
  labels, a fill color / categorical field / `value` ramp, the image
  size, and `facet_row`/`facet_col` for small-multiples grids).
  Continuous data gets nice ticks, categorical data one slot per
  category, and the x tick labels are **laid out by the CP solver**:
  horizontal or rotated by 90 degrees per label, no overlaps,
  minimum rotation.  It builds on [surface.pi](surface.pi) and
  [surface_gl.pi](surface_gl.pi).
- [gl3d.pi](gl3d.pi) -- fixed-function 3D graphics as a self-contained
  library: an application imports `gl3d`, opens a GLX window, fills
  the scene with meshes and instances and lets the library do all the
  OpenGL/GLX/FFI work.  `gl3d_open(W, H) = Win` creates the window
  (depth-tested, one directional light from the camera, smooth
  shading, `glColor3ub` driving the material) and `gl3d_close(Win)`
  tears it down; `gl3d_add_mesh(Win, Cr, Cg, Cb, Kind, Size) = Id`
  compiles a display list (`Kind` = `sphere` or `wire_cube` at half
  size `Size`); `gl3d_add_item(Win, Id, X, Y, Z) = It` places one
  instance -- a mutable map (`id`/`x`/`y`/`z`/`s`) the application
  keeps and mutates between frames.  `gl3d_set_camera(Win, Yaw,
  Pitch, Dist)` orbits the camera; `gl3d_poll(Win)` drains the X
  events each frame (esc/q/close set the quit flag, mouse drag orbits
  the camera at 0.5 deg/px, resize updates the viewport and aspect,
  clicks become application events);   `gl3d_quit(Win)` reads the quit
  flag; `gl3d_take_events(Win) = Es` returns the clicks as
  `[kind = click, x, y]` maps.  `gl3d_draw(Win)` builds the frustum
  and camera matrices (the pull-back translation is the LEFTMOST
  matrix, applied last) and draws every instance;
  `gl3d_dump(Win, File)` writes the frame as a P6 PPM (row-flipped,
  between `gl3d_draw` and `gl3d_show`); `gl3d_show(Win)` swaps the
  buffers and paces the loop at ~60 fps (the library counts each
  frame).  The fps facility: `gl3d_fps(Win) = Fps` is a live reading
  of the current frame rate (the rate since the last call; the next
  reading starts a new window), `gl3d_fps_report(Win[, Name])` prints
  the exit report, one line: `"Name: N frames in X s (Y fps)"`.  A
  worked frame loop is in
  the module header.  It builds on [so.pi](so.pi) (dlopen of
  libX11/libGL/libc), so it is native-only.  The 3D animation demos
  reach it through the unified [graphics.pi](graphics.pi) frontend
  (e.g. [exs/animation/cubeballs.pi](../exs/animation/cubeballs.pi)),
  which the webasm build replaces with a pure-Picat backend -- so the
  demos also run in a browser tab.
- [anim2d.pi](anim2d.pi) -- the trivially-easy 2D animation library: an
  application imports `anim2d`, opens a window, fills the scene with
  unit sprites and mutable instance maps and runs a while loop of
  poll/draw/show -- the library owns all the OpenGL/GLX/FFI work.
  `anim_open(W, H) = Win` (the 2D window: depth test and lighting
  off, the matrices pinned to the identity) and `anim_close(Win)`;
  `anim_add_sprite(Win, Cr, Cg, Cb, Kind) = Id` compiles a unit
  display list (`Kind` = `disc` or `square`, the color baked in);
  `anim_add_sprite(Win, Cr, Cg, Cb, 'poly', Verts) = Id` compiles an
  arbitrary CONVEX unit-space polygon (a list of `[X, Y]` vertex
  pairs, drawn as `GL_POLYGON`, e.g. a watch hand pointing right from
  the origin: `[[0.0,-0.04],[0.9,-0.03],[0.9,0.03],[0.0,0.04]]`);
  `anim_add_item(Win, Id, X, Y, S) = It` places one instance -- a
  mutable map (`id`/`x`/`y`/`s`/`a`) in plain PIXEL coordinates (x
  right, y down, `s` = the radius in px, `a` = the rotation in
  degrees, 0 = unrotated; positive = counterclockwise on screen) the
  application keeps and mutates between frames.  `anim_size(Win) =
  [W, H]` follows a window resize; `anim_poll(Win)` drains the X
  events (esc/q/close set the quit flag, clicks become application
  events, a resize updates the size); `anim_quit(Win)`/
  `anim_take_events(Win) = Es` read the flag and the clicks;
  `anim_draw(Win)` clears and draws every instance in ADD order (the
  first-added sprite is the background; the NDC conversion happens in
  the library, and an instance with a non-zero `a` gets a
  Picat-built translate-rotate-scale matrix -- `glRotated` takes 4
  doubles, past the FFI cap); `anim_show(Win)` swaps and paces ~60
  fps; `anim_dump(Win, File)` writes the frame as a P6
  PPM; `anim_seed()` seeds the RNG from the wall clock.  The fps
  facility: `anim_fps(Win) = Fps` is a live reading of the current
  frame rate (the rate since the last call; the next reading starts a
  new window), `anim_fps_report(Win[, Name])` prints the exit report,
  one line: `"Name: N frames in X s (Y fps)"` — the library counts
  each frame in anim_show, so a user adds both with one call each.  A
  worked frame
  loop is in the module header.  It builds on
  [gl3d.pi](gl3d.pi), so it is native-only.  The 2D animation demos
  [exs/animation/balls.pi](../exs/animation/balls.pi) (bouncing balls) and
  [exs/animation/watch.pi](../exs/animation/watch.pi) (an analog watch, three rotated
  polygon hands) reach it through the unified
  [graphics.pi](graphics.pi) frontend -- which the webasm build
  replaces with a pure-Picat backend, so the demos also run in a
  browser tab -- and the dynamic strip chart
  [plot2d.pi](plot2d.pi) below builds on its window layer.
- [plot2d.pi](plot2d.pi) -- a dynamic strip chart for very fast advancing
  time series: an application imports `plot2d`, opens a plot, pushes
  samples (hundreds per second) and runs a while loop of poll/draw/
  show; the library owns all the OpenGL/GLX/FFI work (it builds on
  the [anim2d.pi](anim2d.pi) window layer) and the buffer management.
  `plot_open(W, H) = P` creates the plot and `plot_close(P)` tears it
  down; `plot_push(P, V)` adds one sample (O(1)); `plot_draw(P)`
  decimates the drawn window to at most two vertices (min/max) per
  pixel column and draws it as a GL line strip, left = oldest, right
  = newest; `plot_show(P)` swaps and paces ~60 fps; `plot_poll(P)`/
  `plot_quit(P)`/`plot_size(P)`/`plot_dump(P, File)` mirror the
  anim2d window layer.  Two display modes: `plot_set_mode(P, 'last')`
  shows the most recent `plot_set_last(P, N)` samples (default 1200),
  `plot_set_mode(P, 'all')` shows the whole history since start --
  the buffer is bounded by progressive decimation (when it exceeds
  ~9000 stored samples, every second one is dropped and the step
  doubles), so 'all' runs forever.  Customization: `plot_set_color(P,
  Cr, Cg, Cb)` the line color; `plot_set_width(P, Px)` the thickness
  (1 = the crisp aliased strip, &gt; 1 = a quad ribbon --
  `glLineWidth` is unusable, a `GLfloat` parameter cannot be
  marshalled, the FFI speaks C doubles only); `plot_set_smooth(P,
  0|1)` antialiasing; `plot_set_ylim(P, Lo, Hi)` pins the y range
  (the default is auto: the min/max of the drawn window, 5% padding;
  `plot_set_yauto(P)` returns to auto).  The fps facility:
  `plot_fps(P) = Fps` is a live reading of the current frame rate,
  `plot_fps_report(P[, Name])` prints the exit report, one line.  A
  worked frame loop is in
  the module header.  Native-only (it builds on anim2d/gl3d).  The
  demo [exs/animation/chirp.pi](../exs/animation/chirp.pi) reaches it
  through the unified [graphics.pi](graphics.pi) frontend (which the
  webasm build replaces with a pure-Picat backend, so the demo also
  runs in a browser tab).
- [mustache.pi](mustache.pi) -- a logic-less template engine (the standard
  Mustache subset), pure Picat with no C dependency, so it also runs in the
  webassembly build: `template_str(Tpl, Data) = Html` renders a template string
  against a data map and `template(Path, Data) = Html` reads a file and renders
  it.  Tags: `{{v}}` (HTML-escaped), `{{{v}}}` / `{{&v}}` (raw), `{{#s}}..{{/s}}`
  sections (a non-empty list loops with the implicit iterator `{{.}}`; a truthy
  value renders once; false/missing/empty skips), `{{^s}}` inverted, `{{>p}}`
   partials (a template STRING held in the data, context-inheriting, depth-capped
   at 64), dotted names `{{a.b}}`, `{{!comment}}`.  A `raw(S)` value (markup
   from webserver's el/3) is unwrapped before rendering.  Data keys may be atoms or
   strings (jsonx yields strings); a missing key renders empty.  Deliberately
  omitted: standalone-line whitespace stripping, set-delimiters, lambdas,
  inheritance extensions.  It is the template layer of [webserver.pi](webserver.pi).
- [webserver.pi](webserver.pi) -- a very simple web framework: a request
  reader/parser, a route dispatcher, a response serializer, and markup helpers.
  Routes are ordinary declared FACTS `route(Method, Pattern, Handler).`
  (`Pattern` is `home` or a list of segments, an unbound variable a one-segment
  wildcard) that the library reads with `call(route, M, P, H)`; handlers are
  FUNCTIONS `Handler(Req, Path) = ResponseTerm` whose middle argument IS the
  request path (restate the route pattern in the head and the variables bind)
  and which return a response via the constructor calls `html` / `text` /
  `json` / `redirect` / `status` (or the `$`-terms underneath, or
  `throw($http_error(Code, Msg))`; the 3-argument predicate form
  `Handler(Req, Path, Resp)` also works).
  Routing is unification: the first matching route wins and a failing handler
  backtracks to the next.  Markup helpers `el(Name, Kids)` / `el(Name, Attrs,
  Kids)` (attribute PAIRS, strings AUTO-ESCAPED, kids and the `html`/`text`
  bodies accept LISTS/ARRAYS of pieces -- strings, numbers, atoms, raw(...) --
  joined by the library at render, so user code writes no `++`; returns
  `raw(...)` so components nest), the ELEMENT HELPERS (title body nav span
  h1 h2 h3 p em strong pre code ul ol li tr td th form label button, each as
  name(Kids) / name(Attrs, Kids) -- el with the tag filled in; a(Href, Kids)
  fills the href; no helpers for head/div/table -- a builtin, the infix
  operator, and a reserved word claim them), `raw/1` (prebuilt HTML,
  verbatim), `esc/1`; page layouts via [mustache.pi](mustache.pi).  `web_serve(Port[, Opts])` binds
  127.0.0.1 and serves on a TAIL-RECURSIVE accept loop, so app-scope state in
  `Req.get(app)` persists across requests (Picat trails map mutations -- a
  `repeat, ..., fail` loop would undo them).  It builds on [sock.pi](sock.pi)
  and [jsonx.pi](jsonx.pi), so it is native-only.  Guide:
  [doc/webserver.md](../doc/webserver.md); examples:
  [exs/webserver/](../exs/webserver/).

Each module starts with a header comment that shows its calls and a
worked example, so `head -20 FILE` shows the calling conventions
without reading the implementation.  They are ordinary `.pi`
sources found through `PICATPATH`, compiled on demand by the loader
like the modules that came with the distribution.

[test/generic_check.sh](../test/generic_check.sh) compiles all of them and runs functional
cases over the FFI, clocks, bit buffers, JSON, CSV, UDP+select and
subprocess spawning.  See the repository root [README.md](README.md) for how to
build the interpreter with these modules.
