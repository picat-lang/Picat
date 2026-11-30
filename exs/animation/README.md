# exs/animation — live GLX animation examples

Two examples, both built on the lib2 libraries — no C code of their
own. They need an X display: either a real one (`DISPLAY` set) or a
virtual server via `xvfb-run` (the desktop-GL path does not work in
the webasm build).

* **`balls.pi`** — **N bouncing balls** in a desktop OpenGL window,
  animated at ~60 fps (2D, orthographic pixels; built on the lib2 FFI
  `so.pi` directly).
* **`cubeballs.pi`** — balls bouncing **inside a 3D cube**: perspective
  projection, fixed-function lit shaded spheres, depth-tested
  occlusion, and a dim wireframe cube outline (3D; built on the lib2
  `gl3d.pi` library, which owns all the OpenGL/GLX/FFI work — the
  physics and the scene stay in the example).

## Run

From the repo root (`PICATPATH` must include `lib2`):

```sh
PICATPATH=lib2 emu/picat exs/animation/balls.pi          # 12 balls, 640x480
PICATPATH=lib2 emu/picat exs/animation/balls.pi 20       # 20 balls
PICATPATH=lib2 emu/picat exs/animation/balls.pi 20 800 600

PICATPATH=lib2 emu/picat exs/animation/cubeballs.pi      # 30 balls, 640x480
PICATPATH=lib2 emu/picat exs/animation/cubeballs.pi 10   # 10 balls
PICATPATH=lib2 emu/picat exs/animation/cubeballs.pi 10 800 600
```

With no X server, use a virtual one (the same environment
`test/animation_check.sh` / `test/animation_cube_check.sh` use):

```sh
PICATPATH=lib2 xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    emu/picat exs/animation/balls.pi

PICATPATH=lib2 xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    emu/picat exs/animation/cubeballs.pi
```

On exit the process prints the frame count and the fps.

## Interaction

| input                      | effect                                |
|----------------------------|---------------------------------------|
| `esc` or `q` in the window | quit (keysyms 65307 / 113) — measured 59.8 fps at 5000 balls on hardware |
| the window's close button  | quit (`WM_DELETE_WINDOW`)             |
| a mouse drag               | `cubeballs.pi`: orbit the cube (yaw/pitch from the drag deltas, 0.5 deg/px, pitch clamped to ±89) |
| a mouse click (no drag)    | `balls.pi`: move ball 0 to the click point; `cubeballs.pi`: kick ball 0 in a random direction |
| resizing the window        | the GL viewport follows (ConfigureNotify); `cubeballs.pi` also rebuilds the frustum from the new aspect |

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
* **`if Cond then ... end` FAILS when `Cond` is false**: every
  conditional in the loop is either `if-then-elseif-...-else true end`
  or an `(Cond -> Then ; true)` if-then-else.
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

All of these now live inside <a href="../../lib2/gl3d.pi">lib2/gl3d.pi</a>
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

## The test harness

`test/animation_check.sh` (with `test/animation_ballsdump.pi`, the
non-interactive dump variant) runs the animation under Xvfb, stops it
after 40 frames, reads the last frame's framebuffer with
`glReadPixels` and writes `scratch/animation_dump.ppm`; the check then
validates the pixels (the six ball-palette colors, each at least a
thousand pixels, on a mostly black background):

```sh
./test/animation_check.sh
# PASS: animation demo (640x480 PPM, six discs, GL via GLX, 40 frames)
```

The dump variant is also runnable by hand:

```sh
PICATPATH=lib2 emu/picat test/animation_ballsdump.pi [OUT.ppm]
```

The 3D demo has the same pair: `test/animation_cube_check.sh` (with
`test/animation_cubeballsdump.pi`) runs 120 frames, reads the last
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

## The gl3d library (cubeballs.pi)

Since the 3D example was first written, its OpenGL/GLX/FFI scaffolding
was abstracted into <a href="../../lib2/gl3d.pi">lib2/gl3d.pi</a> so
other examples and users can do 3D graphics without touching the FFI:
`gl3d_open(W, H) = Win` (the GLX window with the fixed-function
lighting state), `gl3d_add_mesh(Win, Cr, Cg, Cb, 'sphere'|'wire_cube',
Size) = Id` (display lists), `gl3d_add_item(Win, Id, X, Y, Z) = It`
(mutable instance maps), `gl3d_set_camera(Win, Yaw, Pitch, Dist)`,
`gl3d_poll(Win)` + `gl3d_quit(Win)` + `gl3d_take_events(Win)` (events:
quit keys, mouse-drag orbit, resize, clicks), `gl3d_draw(Win)` /
`gl3d_dump(Win, File)` / `gl3d_show(Win)` (frame render, PPM dump,
buffer swap), and `gl3d_close(Win)`.  cubeballs.pi keeps only the
scene, the physics (bounce off the cube walls, the kick on click) and
the RNG seeding; the frame loop calls the library's poll/draw/show.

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
