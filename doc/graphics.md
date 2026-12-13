# The unified graphics library — the `graphics` module

`import graphics.` gives ONE graphics window for everything: 2D
shapes, strip charts, matrix grids and 3D meshes are all primitives in
the same retained scene, drawn through the same camera. 2D IS 3D seen
from above: the default camera is an orthographic top view that maps
the window pixels directly, so a program that only places 2D shapes
never thinks about matrices, and a program that wants 3D switches the
camera — same library, same window, same calls. The library builds on
[gl3d](gl3d.md) (the same GLX window, event and FFI layer) and owns
all the OpenGL/GLX/FFI work.

The design replaces the per-library window bookkeeping of
[plot2d](plot2d.md), [anim2d](anim2d.md) and
[matshow](matshow.md) with one concept:

- **ONE window** — every command reuses the active window and only
  opens one (1024x640, title "picat graphics") when none is open. A second
  `open` closes the first (one GLX context per process).
- **ONE camera** — the ortho top view by default; `camera`
  switches to a perspective orbit. Dragging orbits in the perspective
  mode, the same grab-the-front-face direction as [gl3d](gl3d.md).
- **ONE layering key** — every primitive carries a z. In the top view
  the depth test is off and the scene is painted in z order (painter's
  algorithm): a HIGHER z paints ON TOP. `setz(Z)` sets the z of
  every subsequent primitive, which makes layered plots trivial: plot
  a vector at z=0, call `z(1)`, plot another — both visible, the
  second on top.
- **ONE scene** — the primitives are RETAINED (kept on the window, not
  one-shot). A window resize re-renders the same scene with the new
  geometry: the ortho box is rebuilt from the current size, the plot
  re-strips per pixel column, the matrix re-grids. The redraw fires
  inside `wait`/`wait_key`/`wait_click`, so a resize is followed live.
- **ONE wait-for-key** — `wait_key`, not one per library.
- **ONE wait-for-click** — `wait_click`, not one per library.

**Definitions**

- **primitive** — one retained scene item: a `disc`, a `rect`, a
  `line`, a `text`, a `plot` (a strip chart), a `matrix` (a colored
  grid) or an `item` (one instance of a 3D mesh). Each carries its z,
  its insertion order and its color.
- **z** — the layer of a primitive. In the top view, painting is in z
  order (ties keep the insertion order), so a higher z paints over a
  lower one. In the perspective camera, z is the real third
  coordinate. `z` clamps into [-9, 9] (the ortho box is
  [-10, 10]).
- **window pixels** — the top view's coordinate system: x right,
  **y UP**, the origin at the bottom-left corner, one unit per pixel.
  The 2D shapes, the text and the plot draw in these coordinates.
- **retained scene** — the primitives stay on the window until
  `clear` or a replacement; `show` renders the whole scene
  every frame. The plot and matrix primitives store DATA (buffers),
  not pixels, which is what makes the resize re-render work.

## The calls

**Window (every command reuses the active window, or opens one):**

- `window(W, H) = Win` / `window(W, H, Title) = Win` — the GLX
  window; the unit disc and square sprites compiled, the top-view
  camera. A second open closes the first.
- `window() = Win` / `window(Title) = Win` — reuse the
  active window or open the default 1024x640 one.
- `winexists() = Win` — the active window, 0 if none.
- `winclose()` — destroy the active window (no-op if none).
- `winsize() = [W, H]` — the current pixel size (follows a resize).

**Defaults (they affect every subsequent primitive):**

- `setz(Z)` — the layer for the subsequent draws, clamped to
  [-9, 9]; default 0.0. HIGHER z PAINTS ON TOP in the top view.
- `color(Spec)` — the color, where `Spec` is a 3-element LIST
  `[R,G,B]`, a 3-element TUPLE `{R,G,B}`, or a named kind: 'red'
  'green' 'blue' 'yellow' 'cyan' 'magenta' 'white' 'black' 'gray'
  'lgray' 'dgray' 'steel' 'orange' 'purple' 'teal' 'brown'. Default
  (0,170,70). The list is the form the palettes and the ramp helpers
  already produce, so a color can be passed straight through
  (`color(Win, Pal[C + 1])`). `color(R, G, B)` (three ints) also works.
- `width(Px)` — the line width for lines and plots (default 1;
  > 1 draws a quad ribbon, because `glLineWidth` takes a GLfloat the
  FFI cannot marshal).

**2D shapes (window pixels, at the current z and color; they
ACCUMULATE until `clear`):**

- `disc(X, Y, R)` — a filled disc of radius R centered at (X, Y).
- `rect(X, Y, W, H)` — a filled rectangle centered at (X, Y).
- `line(X1, Y1, X2, Y2)` — a straight line of the current width.
- `text(X, Y, Str)` / `text(X, Y, Str, Scale)` — a 5x7
  bitmap font text, the left baseline at (X, Y), the glyph scale 2 by
  default (10x14 pixels per glyph).
- `clear()` — remove every primitive.

**Plots (the strip chart):**

- `plot(V)` / `plot(V, Opts)` — render the vector V as a
  strip chart and RETURN IMMEDIATELY (non-blocking, like
  [matshow](matshow.md)'s show). The plot primitive replaces the plot
  at the CURRENT z: a re-plot at the same z overwrites it, a new z
  adds a layer. Opts (a map, every key optional): `title` (only when a
  window is opened by this call), `wait` (Ms to keep the window up
  with the event loop serviced; < 0 until a key; default 0 = return at
  once), `mode` ('all' the whole vector, or 'last'), `samples` (the
  newest-N window for mode 'last', default 1200), `ymin`/`ymax` (a
  pinned y range; default auto min/max with a 5% pad), `smooth` (1 =
  antialiased lines).
- `plot_push(V)` — append V to the most recent plot's buffer
  (O(1), progressive decimation beyond 9000 samples);
  `show` re-renders. Same advancing-decimation machinery as
  [plot2d](plot2d.md), ported.
- `plot_update()` — re-render the scene (after pushes).

**Matrices:**

- `matrix(M)` / `matrix(M, Opts)` — render any matrix (a
  list/array of lists/arrays, any mix) as a centered grid of colored
  cells and return immediately. The matrix primitive replaces the one
  at the current z. Numeric cells take the three-stop ramp blue ->
  near-white -> red over the matrix's [min, max] (proportional, like
  [matshow](matshow.md)); other terms take stable palette colors (the
  same term always keeps its color, cached on the window). The first
  matrix row is the TOP row. Opts: `title`, `wait`.

**3D:**

- `camera_top()` — the ortho top view (the DEFAULT after open).
- `camera(Yaw, Pitch, Dist)` — the perspective orbit camera in
  degrees: the depth test on, the items lit. The mouse drag rotates
  this camera (0.5 deg per drag pixel, the pitch clamped to ±89).
- `examination()` — the scene examination mode: switches to the orbit
  camera (from the top view it starts at a pleasant angle, 30/20
  degrees, at the current distance), then blocks in a loop of poll /
  render / show until esc/q or the WM close ends it. The mouse drag
  ROTATES the scene, the mouse wheel ZOOMS (button 4 in, button 5
  out; each notch multiplies the distance by 0.9, clamped to the
  range 1..200); a resize re-renders live. The way
  to LOOK at a scene interactively.
- `plot3d(X, Y, Z)` / `plot3d(X, Y, Z, Opts)` — THE one-call 3D
  point plot: renders the points `(X[I], Y[I], Z[I])` as spheres
  colored by a z-height ramp (a 4-stop jet-like scale, blue→cyan→
  green→yellow→red, deliberately NO white middle — a mid-range point
  must not read as "no color" on the dark cloud; the data is centered
  per axis and scaled uniformly, so
  the cloud keeps its shape and the largest extent fills the world
  box), shows one frame and enters the interactive examination — the
  mouse drag rotates the orbit camera, the mouse wheel zooms in and
  out (the same notch step and clamps as `examination()`), esc/q or
  the WM close ends it
  and the call returns. Opts: `title` (the window title),
  `size` (the sphere half-size; the default shrinks with the point
  count: >50 → 0.3, >200 → 0.2, >1000 → 0.12, else 0.45),
  `interactive = 0` (show the frame and RETURN without the loop, for
  composing items before calling `examination()`).
- `plot3d(X, Y, Z, C)` / `plot3d(X, Y, Z, C, Opts)` — the same with
  explicit colors: `C` is a list/array of the same length as X, Y and
  Z, and each entry colors its point — a NUMBER takes the ramp scale
  over its own range (the point-cloud ramp: blue at the low end,
  cyan, green, yellow, red at the high end), an RGB spec (a
  3-element list `[R,G,B]` or tuple `{R,G,B}`) passes straight
  through, and any other term is a category that takes a stable
  palette color (the same term always keeps its color — the matrix
  symbol palette, 12 hues darkened once used up).
- `mesh(Kind, Size) = Id` — compile a mesh display list with the
  current color baked in: Kind in {'sphere', 'wire_cube'}.
- `item(Id, X, Y, Z) = It` / `item(Id, X, Y, Z, S) = It` —
  place one instance of mesh Id with the scale S (default 1.0). `It`
  is a MUTABLE map (id/x/y/z/s): the application mutates it every
  frame and `show` sees the new values.

**Frame loop (the application owns it; the shapes accumulate, so a
loop mutates and shows):**

- `show()` — render the scene and swap the buffers, paced at
  ~60 fps (the fps facility counts it).
- `draw()` — render into the BACK buffer only (before a
  `dump`).
- `poll()` — drain the X events: esc/q and the WM close button
  set the quit flag, a drag orbits the perspective camera, a resize
  follows the viewport.
- `wait(Ms)` — sleep up to Ms ms (Ms < 0: until esc/q closes the
  window) WHILE servicing the event loop: a resize is re-rendered
  live (the scene survives). The way to keep a window up.
- `wait_key()` / `wait_key(Ms)` — block until a key is
  pressed in the window and return the keysym (esc/q -> -1, and the
  quit flag is set); the key is consumed so the next wait waits for a
  NEW key; a resize is re-rendered live during the wait. THE one
  wait-for-key predicate of the library.
- `wait_click()` / `wait_click(X, Y)` / `wait_click(Ms, X, Y)` —
  block until a click (or touch — the browser backend's pointer
  events cover touch and pen alike) arrives; the /2 and /3 forms bind
  its position in window pixels, y up (the coordinates the scene
  draws in), the /0 form discards it. The click is consumed, from
  the same stream `take_events` reads, so a click `wait_click` took
  does not also surface there. Right-click is the autofit gesture,
  not a click. esc/q/close ends the wait with X = Y = -1 (the quit
  flag is set); a bounded wait that times out binds X = Y = -2; a
  resize is re-rendered live during the wait. THE one wait-for-click
  predicate of the library.
- `dump(File)` — write the BACK buffer as a P6 PPM (call between
  `draw` and `show`; used by the pixel checks).
- `fps() = Fps` / `fps_report([Name])` — the current frame
  rate and a stderr report.
- `quit()` — true when esc/q/close was seen.

### The explicit-window forms (the frame loop)

The no-arg commands
render the global-map registered window copy, which is a DEEP COPY
re-stored at every one-call command — the global map copies values, so
a `put/3` mutation on an item map between commands never reaches it
(verified with a pixel probe), and the event flags `poll()` sets on
one copy do not survive to `quit()`'s fresh copy.  A FRAME LOOP
therefore holds the window returned by `window(W, H)` and passes it to
every command; the same names with the window as the FIRST argument
operate on that object:

- `setz(Win, Z)` / `color(Win, Spec)` / `width(Win, Px)` /
  `clear(Win)` — the defaults, on the held window; the color `Spec`
  is a list `[R,G,B]`, a tuple `{R,G,B}` or a named kind (three ints,
  `color(Win, R, G, B)`, also works).
- `mesh(Win, Kind, Size) = Id` /
  `item(Win, Id, X, Y, Z[, S[, A]]) = It` — meshes and instances added
  to the held window's scene, so `show(Win)` sees later `put/3`
  mutations.
- `camera_top(Win)` / `camera(Win, Yaw, Pitch, Dist)` — the cameras.
- `poll(Win)` / `quit(Win)` / `take_events(Win)` /
  `winsize(Win) = [W, H]` — the events and the size, on the held
  window.
- `show(Win)` / `draw(Win)` / `dump(Win, File)` /
  `fps_report(Win[, Name])` — the frame loop.
- `plot(Win, V, Opts)` / `plot_push(V, Win)` / `plot_update(Win)` —
  the strip chart on the held window.
- `winclose(Win)` — destroy the window (also drops the registration).

Do not mix the two styles on one window: the no-arg commands after an
explicit-frame-loop setup render the stale registration (an empty
scene).  The worked examples in [exs/animation/](../exs/animation)
(`balls.pi`, `cubeballs.pi`, `watch.pi`, `chirp.pi`,
`knight_tour.pi`) are all explicit-window frame loops.

## Examples

The layered-plot idea, the whole point of the z key:

```picat
plot(V1),                      % z 0.0: the green layer
z(1), color('orange'),
plot(V2),                      % z 1: on top, both visible
wait_key().
```

3D is the same library:

```picat
Id = mesh('sphere', 2.0),
It = item(Id, 0.0, 0.0, 0.0),
camera(30, 20, 10),
while (not quit())
    poll(),
    put(It, x, It.get(x) + 0.05),
    show()
end,
close().
```

One window for everything, opened on demand:

```picat
disc(500, 300, 40),            % opens 1024x640 "picat graphics"
matrix(M),
plot(V),
wait_key().                    % all three drawn in the window
```

The one-call 3D point plot (the Lorenz attractor, the worked example
is [exs/animation/plot3d_demo.pi](../exs/animation/plot3d_demo.pi)):

```picat
lorenz(X, Y, Z),               % the integrated system, three vectors
plot3d(X, Y, Z),               % the z-height ramp, then drag to orbit,
                               % esc ends the call
T = new_array(X.length),       % the step index as the color scale
plot3d(X, Y, Z, T).            % the trajectory evolves blue -> red
```

## Implementation notes

- Pure Picat over the [gl3d](gl3d.md) window: the ortho top view is a
  column-major matrix built in Picat (`ortho_bytes`) because `glOrtho`
  takes six doubles, past the FFI's all-double cap; the lines, rects,
  discs and glyphs are unit sprites and quad ribbons because
  `glLineWidth` takes a GLfloat the FFI cannot marshal.
- The top view switches the depth test and the lighting off (the
  shapes' colors are their own); the perspective camera switches both
  on.
- Native only — the .so FFI is not in the webasm build.
- The window state lives on the gl3d window map (scene/zcur/colr/
  colg/colb/lw/cam/pal), the active handle in the global map.  The
  global map DEEP-COPIES its values, which is why the frame loop uses
  the explicit-window forms (above).
- Clauses of the same name and arity must be contiguous: the
  window-first `item` forms carry no guard and follow the id-first
  ones, which are guarded with `integer(Id)`, all six arities
  adjacent.

## Tests and validation

- [test/graphics_dump.pi](../test/graphics_dump.pi) — the deterministic dump
  fixture (the scenarios shapes/z/plots/mat/poly/color/p3d/p3dc/p3dn/3d).
- [test/graphics_oncall.pi](../test/graphics_oncall.pi) — the one-call shower
  + the X-FFI resize, the retained-scene redraw inside
  `wait_key`.
- [test/graphics_check.sh](../test/graphics_check.sh) — runs the fixtures under
  xvfb-run (llvmpipe) and validates the rendered pixels: the top-view
  shape positions, the z layering (the disc over the rect), both plot
  layers, the matrix grid and its stable symbol colors, the rotated
  polygons, the four color spec forms, the plot3d ramp-colored helix,
  the plot3d category colors and the plot3d number scale, the orbit
  sphere, and both frames of the resize redraw.
- [test/graphics_examination.pi](../test/graphics_examination.pi) —
  the examination mode: a fake mouse drag (the XTest extension)
  rotates the orbit camera and a fake esc ends the loop; self-asserts
  the camera angle followed the drag pixels.
- [test/graphics_plot3d.pi](../test/graphics_plot3d.pi) — the plot3d
  interactive mode: a fake mouse drag rotates the orbit camera, fake
  mouse-wheel notches zoom (3 up → the distance 22→16.04, 2 down →
  22→27.16, 30 each way → the clamps at 200 and 1) and a fake esc
  ends plot3d's loop; self-asserts the camera angle followed
  the drag pixels, the zoom steps and clamps, and that the call
  returned.
- [test/graphics_smoke.pi](../test/graphics_smoke.pi) — the smoke: every
  command of the library in one run.

## Relation to the older libraries

`graphics` unifies [plot2d](plot2d.md) (the strip chart machinery),
[anim2d](anim2d.md) (the sprites and the frame loop) and
[matshow](matshow.md) (the non-blocking shower and the grids) into one
module with one window lifecycle. Those modules still exist and pass
their checks; new programs should use `graphics`..
