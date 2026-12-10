# exs/animation — live animation examples (GLX natively, canvas/WebGL in the browser)

Eight examples, all built on the unified lib2
[`graphics.pi`](../../lib2/graphics.pi) library — no C code of their
own. Natively they need an X display: either a real one (`DISPLAY` set)
or a virtual server via `xvfb-run`.  In the browser the same files run
unchanged: the webasm build swaps the desktop-GL backend for a
pure-Picat canvas/WebGL backend ([`gfx_web.pi`](../../lib2/gfx_web.pi))
preloaded under the name `graphics`, and the page's example dropdown
ships them.  Every frame loop is the EXPLICIT-WINDOW form: the
window returned by `window(W, H)` is passed to every command, so the
`put/3` mutations on the item maps and the events stay on that object
(the global-map registered copy is a deep copy — a mutation between
commands would never reach it; see the graphics library section below).

* **[`balls.pi`](balls.pi)** — **N bouncing balls** in a desktop OpenGL window,
  animated at ~60 fps (2D, the top view's y-up window pixels; the
  scene, the physics and the click handling stay in the example).
* **[`cubeballs.pi`](cubeballs.pi)** — balls bouncing **inside a 3D cube**: perspective
  projection, fixed-function lit shaded spheres, depth-tested
  occlusion, and a dim wireframe cube outline (3D; the orbit camera
  turns with a mouse drag, a click kicks ball 0).
* **[`watch.pi`](watch.pi)** — an **analog watch** that starts at the current
  wall-clock time and runs **10x faster**: a face disc, 12 hour marks
  and three hands sweeping continuously (the second hand a turn per
  accelerated minute, the minute hand per accelerated hour, the hour
  hand per accelerated 12 hours; the hands are convex unit-space
  polygon meshes rotated per instance by their mutable `a` field).
* **[`chirp.pi`](chirp.pi)** — a **dynamic strip chart** of a noisy repeating
  radar chirp advancing 120 values/s (a sine whose frequency sweeps
  1 → 20 Hz over a 2 s period, repeating forever, with noise; two
  display modes: the last N samples or the whole history since start,
  the samples pushed O(1) per frame with progressive decimation).
* **[`plot3d_demo.pi`](plot3d_demo.pi)** — the **one-call 3D point plot**: the Lorenz attractor twice, each call OVERWRITING the same persistent window and entering the interactive examination (the default z-height ramp, then an explicit per-point color so the folding order shows; drag orbits, the wheel zooms, esc/q ends).
* **[`matshow_demo.pi`](matshow_demo.pi)** — the **one-call matrix shower**: four
  `matrix(M)` shows, each OVERWRITING the same persistent window while
  the program proceeds between them (a symbol matrix, a numeric
  array-of-arrays, the same symbols again in a new pattern — the
  palette is cached across calls — and an event-serviced `wait(1500)`
  that keeps the window up and redraws it live on a resize).  Try
  resizing the window while it runs: the content rescales.
* **[`graphics_tour.pi`](graphics_tour.pi)** — a **guided tour of every graphics
  feature**: one window, ten chapters — the window lifecycle, the pen
  (color in all four forms / z / width), the 2D shapes (disc, rect,
  line, text), the z-layering (the painter's algorithm), the plot
  (plot / plot_push / plot_update), the matrix, the camera (camera_top
  / camera / autofit), the 3D (mesh / item / plot3d in both its forms),
  the frame loop (poll / quit / take_events / show / wait / fps /
  fps_report), the interactive examination (examination / examine2d) —
  each chapter with a narrative header and a reusable pattern.  The
  helpers at the top (`banner` / `hold` / `pen` / `sine_wave` /
  `demo_points`) are the patterns to copy into your own programs.
  Advance with any key; esc/q ends the tour.  A file argument draws the
  2D chapters into one frame and writes a PPM — the headless, testable
  path.
* **[`knight_tour.pi`](knight_tour.pi)** — the **knight's tour solved with CP and
  animated WHILE THE SOLVE RUNS**: the solver is a copy of
  [`exs/cp/knightTour.pi`](../cp/knightTour.pi) (Vars[I] = the square the knight moves to
  from square I, `circuit/1` a Hamiltonian cycle), and a MANUAL
  LABELING LOOP drives the CP engine one decision at a time — each
  decision lights up the destination square (green) and jumps the
  knight there, paced over Pace frames, so you watch the tour being
  wired up including the backtracking; before each decision the
  freedom landscape is refreshed (every still-undecided cell shows,
  live, how many options its successor variable still has, `fd_size`).
  After the solve the found tour is animated continuously until esc/q.
  The example is deliberately a SCRIPT (no module line): such hooks
  resolve ONLY in the top-level module (see the trap in
  [`test/lint_location_cases/case_metacall_hook_unresolved.pi`](../../test/lint_location_cases/case_metacall_hook_unresolved.pi)).

## Run

From the repo root (`PICATPATH` must include `lib2`):

```sh
PICATPATH=lib2 emu/picat exs/animation/balls.pi          # 12 balls, 640x480
PICATPATH=lib2 emu/picat exs/animation/balls.pi 20       # 20 balls
PICATPATH=lib2 emu/picat exs/animation/balls.pi 20 800 600

PICATPATH=lib2 emu/picat exs/animation/cubeballs.pi      # 30 balls, 640x480
PICATPATH=lib2 emu/picat exs/animation/cubeballs.pi 10   # 10 balls
PICATPATH=lib2 emu/picat exs/animation/cubeballs.pi 10 800 600

PICATPATH=lib2 emu/picat exs/animation/watch.pi          # 600x600, 10x time
PICATPATH=lib2 emu/picat exs/animation/watch.pi 700 500

PICATPATH=lib2 emu/picat exs/animation/chirp.pi last     # the last 120 samples (1 s, the standard length)
PICATPATH=lib2 emu/picat exs/animation/chirp.pi last 2400
PICATPATH=lib2 emu/picat exs/animation/chirp.pi all      # the whole history

PICATPATH=lib2 emu/picat exs/animation/matshow_demo.pi   # four overwrites + a timed wait

PICATPATH=lib2 emu/picat exs/animation/graphics_tour.pi       # the ten-chapter tour
PICATPATH=lib2 emu/picat exs/animation/graphics_tour.pi out.ppm  # the headless 2D dump

PICATPATH=lib2 emu/picat exs/animation/knight_tour.pi    # 8x8, ~100 ms per assignment
PICATPATH=lib2 emu/picat exs/animation/knight_tour.pi 8 12   # 8x8, ~200 ms per assignment
```

With no X server, use a virtual one (the same environment
[`test/animation_check.sh`](../../test/animation_check.sh) /
[`test/animation_cube_check.sh`](../../test/animation_cube_check.sh) /
[`test/watch_check.sh`](../../test/watch_check.sh) /
[`test/plot2d_check.sh`](../../test/plot2d_check.sh) use):

```sh
PICATPATH=lib2 xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    emu/picat exs/animation/balls.pi

PICATPATH=lib2 xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    emu/picat exs/animation/cubeballs.pi

PICATPATH=lib2 xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    emu/picat exs/animation/watch.pi

PICATPATH=lib2 xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    emu/picat exs/animation/chirp.pi all
```

On exit the process prints the frame count and the fps (the watch
also prints it; the chirp just runs until quit).

## The fps facility

The live animations print an exit report — one line, e.g.
`balls: 300 frames in 5.0 s (60.0 fps)` — from ONE library call, and
the same call gives a LIVE reading of the current fps anywhere in the
frame loop.  The library counts each frame in its show function, so a
user adds both with one call each and no counting of their own:

```picat
% the exit report, before winclose:
fps_report(Win, "balls")

% a live reading, anywhere in the frame loop:
Fps = fps(Win)                    % the rate since the last call;
                                  % the next reading starts a new window
```

The facility lives in gl3d (the base window layer that
[`graphics.pi`](../../lib2/graphics.pi) builds on); `fps(Win)` /
`fps_report(Win[, Name])` are the graphics forms, and the legacy
libraries re-export theirs (`anim_fps`/`anim_fps_report`,
`plot_fps`/`plot_fps_report`).  Measured under Xvfb+llvmpipe: 62.2 fps
at 180 frames (the ~60 fps pacing).

## Interaction

| input                      | effect                                |
|----------------------------|---------------------------------------|
| `esc` or `q` in the window | quit (keysyms 65307 / 113) — measured 59.8 fps at 5000 balls on hardware |
| the window's close button  | quit (`WM_DELETE_WINDOW`)             |
| a mouse drag               | [`cubeballs.pi`](cubeballs.pi): orbit the cube (yaw/pitch from the drag deltas, 0.5 deg/px, pitch clamped to ±89) |
| a mouse-wheel notch        | every examination window ( [`plot3d_demo.pi`](plot3d_demo.pi), [`cubeballs.pi`](cubeballs.pi)): zoom (button 4 in, button 5 out; the distance × 0.9 per notch, clamped 1..200) |
| a mouse click (no drag)    | [`balls.pi`](balls.pi): move ball 0 to the click point; [`cubeballs.pi`](cubeballs.pi): kick ball 0 in a random direction |
| resizing the window        | the GL viewport follows (ConfigureNotify); [`cubeballs.pi`](cubeballs.pi) also rebuilds the frustum from the new aspect |

## The watch (watch.pi)

[`watch.pi`](watch.pi) keeps only the scene and the clock math (~110 lines): the
face is a disc mesh, the 12 marks are square meshes at computed
positions, and the three hands are convex unit-space polygons (a
`'poly'` mesh: `mesh(Win, 'poly', Verts) = Id` with the vertices
pointing right from the origin, e.g. the second hand
`[[-0.18,-0.012],[1.0,0.0],[1.0,0.012],[-0.18,0.012]]`; the color is
the current `color(Win, [R, G, B])` when the mesh is compiled).  The
hand item maps are mutated per frame:

* the item map has an `a` field = the rotation in degrees (0 =
  unrotated; positive = counterclockwise on screen in the top view's
  y-up pixels; the draw applies a Picat-built translate·rotate·scale
  matrix, since `glRotated` takes 4 doubles, past the FFI cap);
* a hand at fraction f of its circle from 12 o'clock gets
  **a = 90 − 360·f** degrees (12 o'clock = up on screen, the sweep
  clockwise);
* the accelerated time is `Ws = T0 + round((T − T0)·10)` (T0 = the
  wall-clock milliseconds at start, T = the monotonic clock), with
  the hand fractions from `Ws mod 60000 / 60000` (seconds),
  `mod 3600000 / 3600000` (minutes) and `mod 43200000 / 43200000`
  (12-hour dial).

The 4-argument form runs one frame with a FIXED start time and dumps
a PPM (the test harness; 36722000 ms = 10:12:02, the classic pose):

```sh
PICATPATH=lib2 emu/picat exs/animation/watch.pi 36722000 600 600 out.ppm
```

## The chirp (chirp.pi)

[`chirp.pi`](chirp.pi) keeps only the signal and the mode choice (~80 lines): the
phase is the integral of the swept frequency,
`sin(2π·(T + 4.75·T²))` over a 240-sample sweep period (the
instantaneous frequency 1 → 20 Hz at 120 samples/s), repeating
forever, with `frand(-0.15, 0.15)` noise.  The mode is a command-line
argument: `last` (the default, the most recent N samples — the
standard length is 120 = 1 s when no other is specified) or `all`
(the whole history since start, bounded by the library's progressive
decimation).  The live loop pushes two samples per frame O(1)
(`plot_push(W, V)`) and re-renders (`plot_update(Win)`); the
5-argument form pushes a fixed history and dumps a PPM (the test
harness):

```sh
PICATPATH=lib2 emu/picat exs/animation/chirp.pi last 1200 900 400 out.ppm
```

On exit the process prints the frame count and an fps estimation
(the same exit report as balls.pi; measured 62.2 fps at 180 frames
under Xvfb+llvmpipe).

## The knight's tour (knight_tour.pi)

[`knight_tour.pi`](knight_tour.pi) solves the knight's tour with CP and animates the
search AS IT RUNS: the solver is a copy of
[`exs/cp/knightTour.pi`](../cp/knightTour.pi) (Vars[I] = the square the knight moves
to from square I, `circuit/1` a Hamiltonian cycle, `solve/2` from
lib/cp.pi), and the animation hook is a custom labeling predicate
passed as `solve([$label(lb)], Vars)`: cp.pi's search calls `lb(V)`
for EVERY variable assignment (in square order, re-called with the
next value on backtracking), and each call marks the destination
square green and jumps the knight there, paced over Pace frames —
you watch the tour being wired up, including the backtracking.  After
the solve the FOUND TOUR is animated CONTINUOUSLY until esc/q: the
completed board is shown for a few hops, then the knight walks the
tour lap after lap — the board resets to the checkerboard each lap,
each square lights up green as the knight arrives, and each traversed
move is drawn as a golden LINE between the cells (one thin rotated
rectangle per edge; all knight moves have the same length
`sqrt(5)*S`, so one 'poly' sprite serves every edge, rotated per
instance by the library's matrix path and shown by scaling it back
up from its hidden setup size) — and on esc/q the exit report
(frames + fps) is printed and the process exits.

THE EDGE LINES ARE DRAWN DURING THE SOLVE TOO: the M hidden line
items are created before the solve (added before the knight, so the
knight draws on top of them for free — no items-list reorder), and
each binding records its (guessed decided square, bound destination)
pair in an `edges` list in the global map and re-applies ALL tried
edges' lines from it (the fresh window copies would otherwise lose
the previous bindings' lines; the list is newest-first, so the newest
binding is applied last and a retried edge overwrites its old line).
The GUESSED source is the hook's call index, which diverges from the
true variable index whenever the propagation has determined variables
without a choice (the engine skips bound variables when labeling —
probed: 18 of 37 bindings had a non-jump source), so a line is only
drawn when the pair is a GENUINE knight move (dx*dy = 2): the checked
lines are always real jumps, the rest get no line.  The walk
re-applies the departed squares' edges from the found tour (the
`apply_lines_from_tour` helper reads GM.get(tour), only called when
the shown list is non-empty — during the solve it is empty).  The freedom landscape is LIVE: before each
decision every still-undecided cell is re-shaded by the remaining
option count (fd_size) of its successor variable, probed in the
manual labeling loop that replaced the $label hook (the hook only
ever received the one variable being labeled; fd variables cannot
cross the global map, so the Vars list must be in the
display-updating scope).  Probe-verified: the bucket counts at K=12
(~8 dom8 / 14 dom6 / 23 dom4 / 7 dom2 cells) differ from the initial
paint (16/16/28/4) and prune further by K=30 (~5/8/15/6); with the
exact loop index all 30 edges at K=30 are genuine knight jumps (9407
gold px, vs ~17 lines with the diverging hook call index).  After
EVERY full redraw of the found solution (each complete lap) the
finished tour stays on screen for 3 seconds (~180 frames at 60 fps;
measured: the lap end at 8.43 s, the pause end at 11.35 s, with the
complete tour — 64 lines and all 64 squares green — on screen during
the pause) before the board resets and the next lap begins.  The
walk is the animation of the solution found: the knight follows the
tour's successor function lap after lap.  A bug fixed here: the lap
end restarted the walk with `walk_tour(Tour[1], [])`, so the first
hop after the pause jumped from the parked square 1 directly to
`Tour[Tour[1]]`, SKIPPING square `Tour[1]` (=11) -- every lap after
the first visited only 63 squares, so the path shown before the 3s
pause was not even a tour.  The restart is now `walk_tour(1, [])`:
every lap visits all N*N squares (probe-verified over 8 laps: 64
visited, 64 shown, no square skipped).

PRUNING IS MADE VISIBLE by the domain sizes: before each decision the
hook probes the remaining option count (`fd_size/1`) of the variable
being labeled — the propagation has already pruned it — and (a) the
knight's disc is scaled by it (the knight shrinks as the choices are
pruned away, grows again on backtrack; radius = freedom × S/16), and
(b) the decided square carries a four-bucket blue heat map shade of
it (the lighter the blue, the more options the square still had when
decided; the initial shading uses each square's knight-feasible
position count, so the board starts as the freedom landscape: 2 at a
corner, 4 at an edge, 8 in the middle).  The shade is recorded at
DECISION time in call order — exact on the first descent, approximate
when backtracking re-decides squares.  FD variables do NOT survive
the global map's deep copy (`fd_size` on a copied var dies with
`dvar_expected`), so only the hook's live variable can be probed:
the other squares' live domains are unreachable.

The window never exceeds the screen: the square size is clamped to
`S = min(80, 768 // N)` px, so the board fits a 1024x768 display for
any N (8x8 stays 640x640; 20x20 shrinks to 760x760; measured).

The example is deliberately a SCRIPT (no module line): a `$label`/`$report`
hook passed to solve/2 is resolved ONLY in the top-level module — a
module defining the hook fails at runtime with an imprecise
`Undefined procedure` (collected as
[`test/lint_location_cases/case_metacall_hook_unresolved.pi`](../../test/lint_location_cases/case_metacall_hook_unresolved.pi)).

Two more global-map findings from the lines bring-up: the window must
be RE-STORED after the line items are added (`put(GM, win, Win)` a
second time — the stored copy was made before them), and the board
items' index in the newest-first scene list shifts by M once the M
line items are added (the example keeps a `cellbase` in the global
map: M+2 during the solve, 2M+2 during the walk; getting this wrong
marks the LINE items' ids instead of the cells, which silently turns
the lines into green squares).

The shared state lives in the global map (`get_global_map/0`) as INT
PRIMITIVES ONLY: the global map DEEP-COPIES every value on both put
and get, so mutable maps (the window, the item maps) stored in it are
disconnected copies — mutations through `GM.get(...)` never reach the
drawn scene.  The hook therefore re-renders each frame from a FRESH
deep copy of the window (`GM.get(win)`), finding the board items in
the window's own scene list (newest first, so board item I of M sits
at index M-I+2 and the knight at 1) and re-applying the visited marks
from the list of visited squares.  The frame commands are the
EXPLICIT-WINDOW forms (`draw(Win)`/`poll(Win)`/`quit(Win)`/
`dump(Win, File)`/`winclose(Win)`), which operate on the object they
are given — here the fresh copy.  The frame count and the elapsed
time also live in the global map, and the exit report is printed
manually — the fps counter's window map would miss every solve frame
(the hook draws on fresh copies).

The mid-solve dump form (the test harness; N, the frame pace, the
assignment count, the file) animates a fixed number of assignments,
dumps the frame and stops — no continuous walk (the solve then
finishes and the report is printed):

```sh
PICATPATH=lib2 emu/picat exs/animation/knight_tour.pi 8 6 12 out.ppm
```

Measured 59.7 fps live (246 frames: 37 assignments × 6 + 24 finish)
and 71 fps under Xvfb+llvmpipe; the walk verified with a synthetic
quit probe (252 frames, rc 0, report printed) and a mid-lap dump
(17-18 golden edge lines = 5647 px along the walked path plus the
lap's green squares at frame 354), and the 20x20 clamp measured
760x760 (fits 1024x768).

## What it shows (the FFI/OpenGL lessons, all discovered on the way)

* **The frame loop is a Picat `while` loop with 1-element flag arrays.**
  A `repeat`/`fail` loop would UNDO every `:=` assignment on each
  backtrack — assignment is trailed — so the frame count, quit flag and
  ball positions would never survive a frame.
* **`M[K] := V` is not valid for maps** in this build (only for
  arrays): the balls live in a `new_array` of maps mutated with
  `put/3`.
* **The X-event drain is a tail-recursive helper, not a loop**: the FFI
  binds its result into a FRESH variable on every call, and a
  pre-bound loop variable would make the `unify` fail (`drain_more` in
  the source).
* **Rebinding uses `:=`, not `=`**: the wall bounce does `X1 := R` —
  `X1 = R` would unify an already-bound `X1` and fail the moment a
  ball reaches a wall.
* **`if Cond then ... end` SUCCEEDS vacuously when `Cond` is false**
  (verified with a probe: the condition fails, the if completes, the
  loop continues), so the loop conditionals are plain `if-then-end`
  with NO `else true` -- an empty else is useless noise.  The `->`
  arrow form is avoided altogether (`A ; B -> C` parses as
  `A ; (B -> C)`, silently different branching — see
  [`test/lint_location_cases/case_a_semi_b_arrow.pi`](../../test/lint_location_cases/case_a_semi_b_arrow.pi)).
* **With no matrix transform the vertex coordinates ARE NDC** — pixel
  coordinates are clipped away (the frame renders all black). GL y is
  bottom-up, the model's y is top-down, so the model y is flipped.
* **The draw uses display lists** (the classic GL answer to FFI
  overhead): one list per palette color — a unit-radius disc with the
  color baked in — and per ball 5 FFI calls (`glPushMatrix`,
  `glTranslated`, `glScaled`, `glCallList`, `glPopMatrix`) instead of
  the 37 direct `glBegin`/`glEnd` calls. At ~240 ns per FFI call,
  5000 x 37 measured 44 ms/frame (19 fps) while 5000 x 5 is ~7 ms —
  **5000 balls measured 59.8 fps**. The list id must be a temp: the
  `$`-quote evaluates 0-arity function calls inside a quote but NOT
  arithmetic, so `$i(FirstList + C)` would pass the unevaluated term.
* **The `$`-quote passes its argument UNEVALUATED** — the FFI rejects
  unevaluated expressions in BOTH the int and the double path — so
  every argument is computed into a temp before the call.
* **The random init seeds `math.random(Seed)` from the wall clock +
  pid** (libc `time(0)`/`getpid` through the FFI) so every launch
  starts a different scene. In this module `random(N)` SEEDS the
  generator (and returns a raw value) — the bounded draws are
  `random(Low, High)` (ints) and `frand(Low, High)` (floats, used for
  the per-ball speeds). Starting positions are radius-aware so discs
  never start clipped, directions are a random angle, and the radius
  + palette stay periodic so the pixel harness sees all six colors.
* **glClearColor cannot be used through the FFI**: it takes GLfloats,
  but `so_call`'s `d()` marshals C doubles — the callee then reads the
  low 4 bytes of each 8-byte double, so e.g. 0.5 arrives as float 0.0
  and the requested clear color silently comes out wrong (verified:
  clear-to-blue renders black). The DEFAULT clear color is black, so
  `glClear` alone gives the background. `glColor3ub` (3 ints) is the
  plain-integer color entry point.
* **The X-event mask took two fixes**: `event_mask` lives at offset
  **72** in `XSetWindowAttributes` on x86-64 (offset 80 is
  `do_not_propagate_mask`), and the `XCreateWindow` **valuemask must
  request CWEventMask (bit 11)** — a window whose valuemask omits it
  receives NO X events at all, not even MapNotify, so esc/q/click and
  resize were all dead until both were fixed. With the mask selected,
  the event struct fields are read straight out of a byte buffer
  (`peek_le`): type@0, window@32, x@64, y@68 (KeyPress),
  **width/height@56/60** (ConfigureNotify — offsets 72/76 are the
  `above` field; reading there hands `glViewport` garbage, and since a
  window manager sends ConfigureNotify right after mapping the frame
  then renders all black — Xvfb has no WM, so the bug only appears on
  a real desktop), keycode@84 (via `XLookupKeysym`). The window is
  created with the GLX-chosen visual and
  `event_mask = 0x20005` (KeyPress | ButtonPress | StructureNotify);
  `XSetWMProtocols` installs `WM_DELETE_WINDOW` so the close button
  works.

## The 3D lessons (`cubeballs.pi`, all discovered on the way)

All of these now live inside [lib2/gl3d.pi](../../lib2/gl3d.pi)
(the library took the scaffolding; the lessons are the record of how it
got there).

* **The perspective projection cannot use `glFrustum` (6 GLdoubles),
  `gluPerspective` (4) or `gluLookAt` (9)**: the FFI marshals
  all-double calls only up to 3 arguments, and mixed int/double calls
  are not supported at all (see `emu/generic.c`). The frustum matrix
  is therefore built in PICAT — column-major, each entry encoded as 8
  little-endian IEEE754 bytes (`dbl_le`: sign/exponent/mantissa from
  `floor(log2)` — 0.0 special-cased to all-zero bytes) — and loaded
  with ONE `glLoadMatrixd(ptr)` call per frame; the camera is a plain
  `glTranslated(0,0,-D)` (3 doubles, the cap).
* **The spheres cannot use `gluSphere` either** (a GLdouble radius +
  GLint slices is a mixed call): each display list contains a
  unit-radius UV sphere mesh computed in Picat (16 longitudes x 12
  latitude bands, two triangles per quad, smooth vertex normals =
  the vertex direction — a sphere centered at the origin) wrapped in
  `glBegin(GL_TRIANGLES)/glEnd`, and is scaled to the ball's radius by
  `glScaled(R,R,R)` baked inside the list. **Forgetting the
  `glBegin/glEnd` wrapper silently draws nothing** — glVertex outside
  a primitive is a GL no-op.
* **Lighting needs no float arrays**: the `GL_LIGHT0` defaults (a
  directional light from the camera direction) plus
  `GL_COLOR_MATERIAL` with `glColorMaterial(GL_FRONT_AND_BACK,
  GL_AMBIENT_AND_DIFFUSE)` let `glColor3ub` set the material, and
  `glEnable(GL_NORMALIZE)` keeps the scaled normals unit length.
* **The GLX visual must request a depth buffer** (`GLX_DEPTH_SIZE`)
  or the depth test has nothing to work with and balls do not
  occlude each other.
* **A missing handler argument compiles silently and fails at the
  first frame**: the draw helper used `glPushMatrix`/`glPopMatrix`
  without them being in its parameter list — unbound variables in the
  helper's scope, so `so_call` failed the moment the loop started.
  The lint check does not flag this (each occurs twice in the
  helper), so the harness is what catches it.
* **The cube is CENTERED at 0, so the lower walls are at -(S-R)**:
  the first bounce code mirrored the upper wall wrongly (`0.0 - R`),
  which put an invisible plane right through the middle of the cube —
  balls moving toward -x/-y/-z bounced off it instead of at the
  visible wall.  The 2D example was never affected (its walls are at
  0 and W, a top-left origin).
* The lit hues have EXACT channel signatures that survive any light
  factor (red: g=b=0; green: r=b=0; purple: r=b>g=0; teal: g=b>r=0;
  steel: b>g>r; orange: r>g>b) — brightness-threshold classification
  of lit spheres is flaky, exact signatures are not.
* **The camera orbit (mouse-drag rotation) is another Picat-built
  matrix**: `T(0,0,-D) · RotX(pitch) · RotY(yaw)`, loaded with one
  glLoadMatrixd on the model-view stack (`glRotated` takes 4 doubles,
  `gluLookAt` 9 — both past the FFI cap).  The order matters: the
  pull-back translation must be LEFTMOST (applied to the vertex last)
  or the cube swings around the camera instead of orbiting in view.
  The rotation events need `Button1MotionMask` (0x100) +
  `ButtonReleaseMask` (0x8) added to the event mask and
  `MotionNotify` (6) / `ButtonRelease` (5) drained like the other
  events; a release with no real drag was a click.
* **Picat traps hit on the way, all compile- or run-time silent**:
  a CHAINED subscript like `A[K][I]` inside a list-comprehension
  element is a syntax error ("wrong list format" — subscripts go
  through `nth()`); `nth()` in this codebase is 0-BASED
  (`nth([V|_], 0) = V`), so 1-based loop indices need `I-1`;
  `flatten()` does not flatten an array (mat_mul returns a list);
  there is no `to_fload/1` (arguments are `to_integer`).  The pixel
  harness caught the last one only because the rotated run died
  before drawing and the check compared a stale PPM.
* **The global map DEEP-COPIES every value on both put and get**
  (verified with probes in `knight_tour.pi`'s bring-up): a map stored
  with `put(GM, k, M)` is a disconnected copy — mutations through
  `GM.get(k)` never reach the original and mutations on the original
  never reach the stored copy — so mutable scene state (the window,
  the item maps) CANNOT round-trip through it; only int/atom
  primitives do.  Related trap: a nested mutable map (a map stored
  INSIDE another map) is likewise copied, so `put(Nested, k, v)` on a
  map obtained from `Outer.get(k)` silently mutates nothing you can
  read back.
* **A `/\` (or `<<`) expression as the goal right before an `if` is a
  syntax error** ("primary expression expected before if" — the
  parser cannot resume after the bitwise operator; the SAME
  expression before a `printf` parses fine, and the same `if` after a
  plain binding parses fine): bind the bitwise result to a variable
  and use a non-bitwise goal between, e.g. restructure the bit test
  into a list membership or a loop over the set.
* **A `$label`/`$report` hook passed to solve/2 resolves ONLY in the
  top-level module** — the hook is looked up via
  `bp.'$dyna_resolve_name'('$picat_top_level', LabelPred, 1, ...)`
  with a fallback to the standard-library blob, so a program that is
  a MODULE (the hook defined in it, with the right arity) fails at
  RUNTIME with `Undefined procedure: lb/1` (compile is silent, the
  exit lint's line reference points past the definition) — collected
  as
  [`test/lint_location_cases/case_metacall_hook_unresolved.pi`](../../test/lint_location_cases/case_metacall_hook_unresolved.pi).
  Programs using such hooks must be SCRIPTS (no module line).  The
  hook receives the FD VARIABLE being labeled (one call per variable
  in list order, re-called with the next value on backtracking) and
  must SUCCEED — a failing hook fails the labeling.

## The matrix shower (matshow.pi, the legacy lib2 matshow module)

`lib2/matshow.pi` is the one-call matrix shower:
`show_matrix(M)` renders any matrix — a list or array of lists or
arrays, in any mix (indexing is uniform, both answer `.length`) — as
a grid of colored cells in a persistent window and RETURNS
IMEDIATELY, so the program proceeds while the frame stays up;
calling it again OVERWRITES the window with the new matrix.  Numeric
cells are colored by a fixed blue -> near-white -> red ramp,
proportional to the value normalized over the numeric cells (the
64-bucket ramp sprites are built lazily and kept for the window's
lifetime); atom cells (a, b, c, ...) get colors from a built-in
12-hue high-contrast palette CACHED ACROSS CALLS in the global map,
so the same symbol keeps its color in the next matrix (animations
make sense).  An already-active 2d anim window is REUSED (anim_open
registers the window in the global map under `anim_last_win`), and
otherwise a 1024x1024 window is created; the cells are square (1:1),
scaled to fill, the grid centered, 2 px gaps between the cells (none
when the cells are tiny).  The other calls: `show_matrix(M, Opts)`
(Opts: `title = T` names the window when matshow opens it (the
default "picat matrix"; a reused window keeps its name), `wait = Ms`
waits up to Ms ms after showing, Ms < 0 = until a key), `wait_key[, Ms]` (block until ANY key is pressed — gl3d_poll
now records every keysym under `last_key`, consumed by wait_key; the
1-arg form gives up after Ms ms), `mat_sleep(Ms)` (sleep up to Ms ms
WHILE servicing the window's event loop, so a resize is redrawn live;
Ms < 0 = until esc/q), `mat_close` (destroy the window) and
`mat_win() = Win` (the active window or 0, for tests/dumps).
`exs/animation/matshow_demo.pi` walks four overwrites: a symbol
matrix, a numeric array-of-arrays, the same symbols again (the colors
kept) and a mat_sleep wait.

* The window can be RESIZED: a resize discards the X window's
  contents, so matshow remembers the last matrix and redraws it with
  the new geometry (the cells rescale) whenever a size change is
  detected — in wait_key's event loop, in mat_sleep's sleep, or on
  the next show_matrix call.  X11 can redraw the window ONLY from an
  event loop: a resize while the program does not poll (e.g. a plain
  `sleep_ms`) leaves the window black until the program's next
  polling call — keep the window up with `mat_sleep(Ms)` (or
  `wait_key`), not `sleep_ms`.  The live-resize check
  [`test/matshow_live_resize.sh`](../../test/matshow_live_resize.sh)
  (with [`test/matshow_live_resize.pi`](../../test/matshow_live_resize.pi))
  validates the VISIBLE pixels (xwd of the real window) after single,
  drag-flood and mat_sleep resizes on a real X display.

* The map literal `{wait = 60}` is a TUPLE in this Picat, not a map —
  options are built with `new_map([wait = 60])`; `Map.get(K)` on an
  absent key throws `existence_error`, so optional state is read with
  `get(Map, K, Default)`; maps here have no `has_key`.
* Module constants are referenced with parentheses in expressions
  (`ms_ramp_n()`, like gl3d's `dflt_dist()`); a bare name is a
  "Wrong function in expression" compile error.
* A dump must be preceded by `anim_draw` (the dump reads the CURRENT
  buffer, not the swapped front one), exactly like the knight's
  tour's dump form.

## The 3D point plot (plot3d_demo.pi)

[`plot3d_demo.pi`](plot3d_demo.pi) is the one-call 3D point plot demo: the
Lorenz attractor (~50 lines, the scene and the Euler integration only).
Two calls, each overwriting the same persistent window and each entering
the interactive examination — the mouse drag rotates the orbit camera
(0.5 deg per pixel), the mouse wheel zooms in and out, a resize
re-renders live, esc/q or the WM close
ends the call:

1. `plot3d(X, Y, Z)` with three vectors — the default z-height coloring
   (a 4-stop jet-like ramp: blue at the attractor's bottom through
   cyan, green and yellow to red at its top — deliberately no white
   middle, so a mid-range point never reads as "no color"); the data
   is centered per axis and scaled uniformly, so the butterfly keeps
   its shape;
2. `plot3d(X, Y, Z, T)` with an explicit color — `T` is the step index,
   a list of numbers of the same length as X, Y and Z, which takes the
   ramp scale over its own range, so the trajectory evolves blue
   (early) through cyan, green and yellow to red (late) and the
   folding order becomes visible.

The library conventions the demo relies on:

* the single call IS the interactive entry: `plot3d(X, Y, Z)` defaults
  to `interactive = 1` (one frame, then the drag-rotation and
  wheel-zoom loop);
* the explicit colors dispatch like the matrix cells: numbers take the
  ramp scale, RGB specs (a 3-element list/tuple) pass straight through,
  other terms are categories with stable palette colors;
* the loop-carried state of the Euler integration is a mutable array
  updated with `:=` (Picat's `foreach` does not carry bindings across
  iterations);
* the options map is built with `new_map([title = "..."])` — a bare
  list is not a map.

## The test harness

[`test/animation_check.sh`](../../test/animation_check.sh) (with
[`test/animation_ballsdump.pi`](../../test/animation_ballsdump.pi), the
non-interactive dump variant — still on the legacy
[lib2/anim2d.pi](../../lib2/anim2d.pi), which keeps it covered) runs
the animation under Xvfb, stops it after 40 frames, reads the last
frame's framebuffer with `glReadPixels` and writes
`scratch/animation_dump.ppm`; the check then validates the pixels (the
six ball-palette colors, each at least a thousand pixels, on a mostly
black background):

```sh
./test/animation_check.sh
# PASS: animation demo (640x480 PPM, six discs, GL via GLX, 40 frames)
```

The dump variant is also runnable by hand:

```sh
PICATPATH=lib2 emu/picat test/animation_ballsdump.pi [OUT.ppm]
```

The 3D demo has the same pair:
[`test/animation_cube_check.sh`](../../test/animation_cube_check.sh) (with
[`test/animation_cubeballsdump.pi`](../../test/animation_cubeballsdump.pi), on the
graphics library like its live example) runs 120 frames, reads the last
frame's framebuffer and writes `scratch/animation_cube_dump.ppm`; the
check validates the six lit sphere hues (each by its exact channel
signature; the balls are 10x smaller than the original demo, so each
renders as a 1-10 px cluster of sub-pixel mesh triangles and the check
requires each hue to be present plus the ball total in a stable band),
the dim gray wireframe cube, and a mostly black background:

```sh
./test/animation_cube_check.sh
# PASS: 3D animation demo (640x480 PPM, six lit sphere hues as small dots, wireframe cube, GL via GLX, 120 frames)
```

The 3D dump variant is also runnable by hand:

```sh
PICATPATH=lib2 emu/picat test/animation_cubeballsdump.pi [N [W H [YAW PITCH]]]
```

YAW/PITCH (degrees) preset the camera orbit; the rotation checks use
them (a rotated cube silhouette is wider than a face-on one — 296 px
vs 246 px at yaw 45, pitch 25 on the 640x480 dump, both centered).

The watch has [`test/watch_check.sh`](../../test/watch_check.sh): it runs the 10:12:02 dump mode
under Xvfb and validates the pixels — the face, the marks, both hand
colors present, a mostly black background, and the POSE: hand pixels
along the rays at 306° (hour), 72.6° (minute) and 12° (second) from
the center, with only small tail counts opposite (the hands stick out
a little behind the center, by design):

```sh
./test/watch_check.sh
# PASS: watch (600x600 PPM, face + 12 marks + 3 rotated hands at the 10:12:02 pose)
```

The strip chart has [`test/plot2d_check.sh`](../../test/plot2d_check.sh) (with
[`test/plot2d_dump.pi`](../../test/plot2d_dump.pi), a fixture that pushes a fixed chirp history
with a chosen setup — `last`/`all`/`ribbon` (width 3)/`smooth`/`fixed`
(a pinned ylim) — and dumps a PPM per setup; the RNG is seeded
deterministically so every run is the same).  The check validates the
line color and full-width coverage, the chirp shape (within the
newest sweep block the high-frequency half fills ~2.3x more pixels
per column than the low-frequency half — the min/max envelope height
is the same everywhere, the amplitude is constant, so the frequency
shows in the per-column fill density), the thicker ribbon, and the
pinned ylim leaving the line in the middle:

```sh
./test/plot2d_check.sh
# PASS: plot2d (5 dumps: last/all/ribbon/smooth/fixed, the chirp shape, thickness, ylim)
```

The knight's tour has [`test/knight_tour_check.sh`](../../test/knight_tour_check.sh): it runs the
mid-solve dump mode (8x8 board, frame pace 6, dump after 12
assignments) under Xvfb and validates the exit report line and the
pixels of the MID-SOLVE frame — exactly 11 green visited squares
visible (the 12th covered by the knight), the other 52 still the blue
checkerboard, and the orange knight disc present:

```sh
./test/knight_tour_check.sh
# PASS: knight_tour (mid-solve frame: 11 green + the knight, report line)
```

## The graphics library (all eight examples)

All eight examples build on the unified [lib2/graphics.pi](../../lib2/graphics.pi)
("2D is 3D seen from above"): ONE window, ONE retained scene, ONE
camera.  The default camera is an orthographic TOP view mapping the
window pixels directly (x right, **y UP**, the origin at the
bottom-left corner), every primitive carries a **z** (the top view
paints in z order — a HIGHER z paints ON TOP; ties keep the insertion
order), and 3D is the same library with the perspective orbit camera
(`camera(Win, Yaw, Pitch, Dist)` — the depth test and the lighting
switch on, the mouse drag turns the camera).  The primitives are
`disc`/`rect`/`line`/`text`/`plot` (a strip chart)/`matrix` (a colored
grid)/`item` (one instance of a 3D mesh); the scene is RETAINED, so a
window resize re-renders it with the new geometry (inside
`wait`/`wait_key`).  The full call list is in
[doc/graphics.md](../../doc/graphics.md) and the module header.

**The explicit-window forms (the frame loop).**  The no-arg commands
(`show()`, `poll()`, `quit()`, ...) render the global-map registered
window copy, which is a DEEP COPY re-stored at every one-call command
— the global map copies values (verified with a pixel probe: a `put/3`
mutation on an item map is INVISIBLE to the no-arg `show()`, and the
event flags `poll()` sets on one copy do not survive to `quit()`'s
fresh copy).  A FRAME LOOP therefore holds the window returned by
`window(W, H)` and passes it to every command — the same names with
the window as the FIRST argument operate on that object:

```picat
Win = window(W, H),
color(Win, [80, 160, 90]),
Id = mesh(Win, 'disc', 1.0),
It = item(Win, Id, X, Y, 0.0, R),
while (not quit(Win))
    poll(Win),
    put(It, x, It.get(x) + 0.5),
    show(Win)
end,
fps_report(Win, "demo"),
winclose(Win).
```

Do not mix the two styles on one window: the no-arg commands after an
explicit-frame-loop setup render the stale registration (an empty
scene).  The one-call flows (`plot(V, Opts)`, `matrix(M)`,
`wait(Ms)`, `wait_key()`, the no-arg forms) stay for programs that
render and wait without a frame loop (`matshow_demo.pi`).

Under the library, [lib2/gl3d.pi](../../lib2/gl3d.pi) owns the GLX
window, the compatibility context, the fixed-function state, the
X-event drain, the ~60 fps pacing and the PPM dump (the 3D lesson
records below are how it got there), and the FFI plumbing is
[lib2/so.pi](../../lib2/so.pi).

* **A function clause must NOT end with a bare variable**: this
  compiler compiles the tail `..., Win.` to `call(Win)` — for a map it
  tries to call the map's functor and dies with
  `existence_error(procedure,$hshtb/2)`, for an integer with
  `callable_expected`.  A bare variable that IS a valid goal is the
  intended case, but the easy trap is ending with a value variable —
  end with an assignment instead (`gl3d_open` ends `Win = Win.`).
* **Map keys are not namespace-safe**: a key like `near` written as
  `Win.get(near())` parses as a call to `near/0` (undefined) — write
  `Win.get(near)`.
* **A subscript on a CALL result is a syntax error**: `ball_colors()[C
  + 1]` fails with "missing ','" (the parser cannot chain a subscript
  onto a call, like the `A[K][I]` trap below) — bind the call to a
  variable first (`Pal = ball_colors(), Pal[C + 1]`).
* **Clauses of the same name and arity must be CONTIGUOUS**: the
  window-first `item(Win, Id, X, Y, Z, S)` (item/6) sits between the
  id-first item/5 and item/6 clauses, so item/5 became non-contiguous
  ("Predicate or function is not defined contiguously") — the two
  styles are kept apart by an `integer(Id)` guard on the id-first
  clauses, with all the clauses of each arity adjacent.
* **A float literal needs its decimal point**: `H > 1e-12` fails
  with "primary expression expected before if" (the tokenizer splits
  `1e-12` into `1` and the atom `e`) — write `1.0e-12`.

## The legacy libraries (the test fixtures)

The per-feature libraries this collection used before the graphics
unification still exist and pass their checks; the dump fixtures keep
them covered:

* [lib2/anim2d.pi](../../lib2/anim2d.pi) — the trivially-easy 2D
  animation window (sprites, instances, the frame loop);
  [`test/animation_ballsdump.pi`](../../test/animation_ballsdump.pi)
  (the 2D pixel fixture) still uses it.
* [lib2/plot2d.pi](../../lib2/plot2d.pi) — the dynamic strip chart
  (the push machinery graphics' `plot`/`plot_push` port);
  [`test/plot2d_check.sh`](../../test/plot2d_check.sh) covers it.* [lib2/matshow.pi](../../lib2/matshow.pi) — the one-call matrix
  shower (the ramp and the palette graphics' `matrix` port);
  [`test/matshow_check.sh`](../../test/matshow_check.sh) covers it.
* [lib2/gl3d.pi](../../lib2/gl3d.pi) — the 3D window/event layer
  graphics builds on (below, the lessons).

Traps recorded on the way, still true in this build:

* gl3d's helpers are not all visible cross-module: `nth/2` had to be
  defined in anim2d rather than imported from gl3d (and gl3d's own
  copy went away when mat_mul stopped using it — a module that uses a
  helper must import the module that DEFINES it); `timex`'s
  `now_ms(Ms)` is a predicate with an OUT argument, not a 0-arity
  function (`random(now_ms())` is a lint error).
* A function must not be called as a bare statement: Picat flags
  `function_used_as_predicate` — bind the result even to discard it
  (`_ = item(Win, ...)`).
* Picat arrays are 1-BASED: a 0-based pixel-column index needs
  `MinC[C + 1]` — indexing `MinC[0]` is a runtime
  `type_args(out_of_bound...)`, not a lint error.
* Float literals with a negative exponent need a decimal point
  before the e: `1e-9` does not TOKENIZE (the parse error names the
  whole clause, not the line) — write `1.0e-9` (see
  [`test/lint_location_cases/case_1e_minus9_float.pi`](../../test/lint_location_cases/case_1e_minus9_float.pi)).
* A `$`-typed FFI argument is never an unevaluated expression:
  `$d(Xn - Hwx)` marshals the raw term and the so bridge returns
  BP_FALSE, which surfaces as `error(failed,main)` with no location —
  bind the expression to a variable first (see
  [`test/lint_location_cases/case_typed_arg_expression.pi`](../../test/lint_location_cases/case_typed_arg_expression.pi)).
* `glLineWidth` is unusable through the FFI (a `GLfloat` parameter,
  the bridge speaks C doubles), so the thick line is a quad ribbon
  built in Picat (graphics' `width(Win, Px)` and the plot ribbon).
* A dump must be preceded by a DRAW (the dump reads the CURRENT back
  buffer, not the swapped front one) — a `show` swaps first, so the
  order is draw, then dump (chirp.pi's dump mode).
* **A stale `.qi` cache can bake a WRONG cross-module reference**: the
  `.qi` files are written by the LOADER at load time (`picat -c` only
  lints and writes nothing), and a `.qi` produced by a load that ran
  while an imported module had a syntax error bakes the unresolved
  call under the standard-library path (`e$$glb$$f$$gl3d_fps` instead
  of `e$$gl3d$$f$$gl3d_fps` — visible with `strings FILE.qi`).  While
  the stale `.qi` is NEWER than its `.pi`, every later run loads it and
  fails at runtime with `Undefined procedure` — deleting the `.qi`
  fixes it (the loader then compiles fresh against the fixed imports).
  Symptom: a direct call from a fresh probe module works while the
  same call from the cached library fails.
