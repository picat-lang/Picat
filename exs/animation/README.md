# exs/animation — a live GLX animation example

`balls.pi` draws **N bouncing balls** in a desktop OpenGL window and
animates them at ~60 fps, all through the lib2 FFI (`so.pi`: `so_open`,
`so_sym`, `so_call`) — no C code of its own. It needs an X display:
either a real one (`DISPLAY` set) or a virtual server via `xvfb-run`
(the desktop-GL path does not work in the webasm build).

## Run

From the repo root (`PICATPATH` must include `lib2`):

```sh
PICATPATH=lib2 emu/picat exs/animation/balls.pi          # 12 balls, 640x480
PICATPATH=lib2 emu/picat exs/animation/balls.pi 20       # 20 balls
PICATPATH=lib2 emu/picat exs/animation/balls.pi 20 800 600
```

With no X server, use a virtual one (the same environment
`test/animation_check.sh` uses):

```sh
PICATPATH=lib2 xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    emu/picat exs/animation/balls.pi
```

On exit the process prints the frame count and the fps.

## Interaction

| input                      | effect                                |
|----------------------------|---------------------------------------|
| `esc` or `q` in the window | quit (keysyms 65307 / 113) — measured 59.8 fps at 5000 balls on hardware |
| the window's close button  | quit (`WM_DELETE_WINDOW`)             |
| a mouse click              | move ball 0 to the click point        |
| resizing the window        | the GL viewport follows (ConfigureNotify) |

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
