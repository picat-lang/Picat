The `lib2` directory holds the Picat runtime library modules that the
interpreter loads through `PICATPATH`, plus the modules this project
adds on top of them.

The added modules fall into two groups.

The first group is low-level building blocks backed by the C
primitives of <a href="../emu/generic.c" target="_blank" rel="noopener noreferrer">emu/generic.c</a>.  They are compiled into the standard
`picat` binary.  The webassembly build under <a href="../webasm" target="_blank" rel="noopener noreferrer">webasm/</a> does not
compile that file, so these modules are native-only: do not import
them from code that runs there.

- <a href="so.pi" target="_blank" rel="noopener noreferrer">so.pi</a> -- the dynamic-library interface: `so_open(Path, Handle)`
  loads a shared library, `so_sym(Handle, Name, Ptr)` looks up a
  symbol, `so_call(Ret, Ptr, Args, Res)` calls it with a small
  marshalling type language for `Args`/`Ret` (the module header
  documents the type codes), and `so_close(Handle)` unloads it.
  Byte buffers for pointer arguments: `buf_alloc(N, Ptr)`,
  `buf_poke(Ptr, Bytes)`, `buf_peek(Ptr, Len, Bytes)`,
  `buf_free(Ptr)`.
- <a href="sock.pi" target="_blank" rel="noopener noreferrer">sock.pi</a> -- sockets as integer file descriptors, the same form the
  operating system uses, so a subprocess pipe or a TUN device fd is
  interchangeable with a socket.  Create with `sock_socket(Domain,
  Type, Fd)`; wire up with `sock_connect`, `sock_bind`, `sock_listen`,
  `sock_accept`; move bytes with `sock_send`, `sock_recv`,
  `sock_sendto`, `sock_recvfrom`; tune with `sock_setopt_int`,
  `sock_nonblock`; wait for readability with a timeout via
  `sock_select(ReadFds, TimeoutMs, Ready)`.  `ipv4(Str) = Addr`
  converts a dotted-quad string.  The `sock_` prefix avoids the
  built-in `select/3` that Picat 4.0 ships.
- <a href="proc.pi" target="_blank" rel="noopener noreferrer">proc.pi</a> -- child processes: `proc_spawn(Cmd, Argv, Pid, InFd,
  OutFd)` starts a program and gives the parent the ends of its
  stdin/stdout as fds, `proc_wait(Pid, Rc)` waits and returns the
  exit code, `proc_kill(Pid, Sig)` signals it.
- <a href="timex.pi" target="_blank" rel="noopener noreferrer">timex.pi</a> -- clocks: `now_ms(Ms)` (wall clock, milliseconds since
  the epoch), `mono_ms(Ms)` (a monotonic clock for timeouts),
  `sleep_ms(Ms)` and `usleep(Us)` (wall-clock sleeps; the easy
  sleep).

The second group is plain Picat with no C dependency; it also runs in
the webassembly build:

- <a href="bits.pi" target="_blank" rel="noopener noreferrer">bits.pi</a> -- bit-level reads and writes over byte arrays:
  `bits_new(N) = Buf`, `put_bits(Buf, Pos, V, NBits, Pos1)`,
  `get_bits(Buf, Pos, NBits, V, Pos1)`, `align_pos(Pos, Align, Pos1)`,
  `bits_len(Buf) = NBits`, plus the byte helpers `put_byte`/`get_byte`.
  Bit indices start at 0, MSB-first within each byte; the caller owns
  the position.
- <a href="jsonx.pi" target="_blank" rel="noopener noreferrer">jsonx.pi</a> -- JSON parsing and emission: `json_parse(Text) = Value`
  (objects to maps, arrays to lists, strings/numbers/booleans/null to
  their natural forms) and `json_emit(Value) = Text` (the inverse).
  Malformed input throws `json_parse_error(...)`.
- <a href="csvx.pi" target="_blank" rel="noopener noreferrer">csvx.pi</a> -- CSV parsing and emission: `csv_parse(Text) = Rows`
  (a whole file as a list of rows, each row a list of field strings),
  `csv_parse_row(Text) = Fields` (one row), and the inverses
  `csv_emit(Rows) = Text`, `csv_emit_row(Fields) = Text`.  Quoted
  fields with embedded commas, quotes and newlines follow RFC 4180.
- <a href="testx.pi" target="_blank" rel="noopener noreferrer">testx.pi</a> -- a minimal assert-based test convention:
  `test_start(Name)`, `test_ok(Cond, Label)`, `test_eq(Got, Want,
  Label)` tally pass/fail in a global map, and `test_summary` prints
  the tally and halts with status 1 on any failure.
- <a href="logx.pi" target="_blank" rel="noopener noreferrer">logx.pi</a> -- timestamped logging: `log_info(Msg)`, `log_warn(Msg)`,
  `log_error(Msg)` each print one `level time message` line to
  standard output.  It builds on <a href="timex.pi" target="_blank" rel="noopener noreferrer">timex.pi</a>, so it is native-only in
  practice despite being pure Picat itself.
- <a href="key.pi" target="_blank" rel="noopener noreferrer">key.pi</a> -- terminal key input: `key_raw(1)` switches stdin to
  cbreak mode (no line buffering, no echo, enter delivers 13; FAILS
  on a non-tty stdin), `key_raw(0)` restores; `key_wait(Key)` blocks
  until one key is readable, Key = the key code (13 = enter, 27 =
  esc, letters = their ASCII codes; escape sequences are several
  bytes, drain with a loop); `key_ready(TimeoutMs, Key, Ready)` waits
  up to a timeout.  The easy "wait until enter/esc is pressed"
  pattern is in the module header.  Native only (no tty in wasm).
- <a href="surface.pi" target="_blank" rel="noopener noreferrer">surface.pi</a> -- the renderer-agnostic drawing surface: a 2D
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
  GLX window in <a href="surface_gl.pi" target="_blank" rel="noopener noreferrer">surface_gl.pi</a>, or a browser canvas.
- <a href="surface_gl.pi" target="_blank" rel="noopener noreferrer">surface_gl.pi</a> -- the GLX show backend: `surface_show(S[,
  Ms])` draws the same surface matrix into an X window via
  glDrawPixels (an X display is needed, a real one or Xvfb, like the
  opengl demo).  It builds on <a href="so.pi" target="_blank" rel="noopener noreferrer">so.pi</a> (dlopen of libX11/libGL/libc), so
  it is native-only despite being pure Picat itself.
- <a href="gog.pi" target="_blank" rel="noopener noreferrer">gog.pi</a> -- the mini grammar of graphics: `gog_render(Spec,
  File)` writes a chart as a PPM, `gog_show(Spec[, Ms])` opens it in
  a GLX window.  The spec is a map (geom `bar`/`barh`/`line`/`point`/
  `area`/`tile`, the data rows, the x/y field indices, title/axis
  labels, a fill color / categorical field / `value` ramp, the image
  size, and `facet_row`/`facet_col` for small-multiples grids).
  Continuous data gets nice ticks, categorical data one slot per
  category, and the x tick labels are **laid out by the CP solver**:
  horizontal or rotated by 90 degrees per label, no overlaps,
  minimum rotation.  It builds on <a href="surface.pi" target="_blank" rel="noopener noreferrer">surface.pi</a> and
  <a href="surface_gl.pi" target="_blank" rel="noopener noreferrer">surface_gl.pi</a>.
- <a href="gl3d.pi" target="_blank" rel="noopener noreferrer">gl3d.pi</a> -- fixed-function 3D graphics as a self-contained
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
  the module header.  It builds on <a href="so.pi" target="_blank" rel="noopener noreferrer">so.pi</a> (dlopen of
  libX11/libGL/libc), so it is native-only.  The 3D animation demo
  <a href="../exs/animation/cubeballs.pi" target="_blank" rel="noopener noreferrer">exs/animation/cubeballs.pi</a> is built on it.
- <a href="anim2d.pi" target="_blank" rel="noopener noreferrer">anim2d.pi</a> -- the trivially-easy 2D animation library: an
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
  <a href="gl3d.pi" target="_blank" rel="noopener noreferrer">gl3d.pi</a>, so it is native-only.  The 2D animation demos
  <a href="../exs/animation/balls.pi" target="_blank" rel="noopener noreferrer">exs/animation/balls.pi</a> (bouncing balls) and
  <a href="../exs/animation/watch.pi" target="_blank" rel="noopener noreferrer">exs/animation/watch.pi</a> (an analog watch, three rotated
  polygon hands) are built on it, and the dynamic strip chart
  <a href="plot2d.pi" target="_blank" rel="noopener noreferrer">plot2d.pi</a> below builds on its window layer.
- <a href="plot2d.pi" target="_blank" rel="noopener noreferrer">plot2d.pi</a> -- a dynamic strip chart for very fast advancing
  time series: an application imports `plot2d`, opens a plot, pushes
  samples (hundreds per second) and runs a while loop of poll/draw/
  show; the library owns all the OpenGL/GLX/FFI work (it builds on
  the <a href="anim2d.pi" target="_blank" rel="noopener noreferrer">anim2d.pi</a> window layer) and the buffer management.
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
  demo <a href="../exs/animation/chirp.pi" target="_blank" rel="noopener noreferrer">exs/animation/chirp.pi</a> is built on it.

Each module starts with a header comment that shows its calls and a
worked example, so `head -20 FILE` shows the calling conventions
without reading the implementation.  They are ordinary `.pi`
sources found through `PICATPATH`, compiled on demand by the loader
like the modules that came with the distribution.

<a href="../test/generic_check.sh" target="_blank" rel="noopener noreferrer">test/generic_check.sh</a> compiles all of them and runs functional
cases over the FFI, clocks, bit buffers, JSON, CSV, UDP+select and
subprocess spawning.  See the repository root <a href="README.md" target="_blank" rel="noopener noreferrer">README.md</a> for how to
build the interpreter with these modules.
