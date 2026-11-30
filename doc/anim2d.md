# The trivially-easy 2D animation window — the `anim2d` module

`import anim2d.` gives a 2D animation window: an application opens it,
fills the scene with unit display lists (sprites) and mutable instance
maps, and runs a while loop of poll / draw / show. The library builds
on [gl3d](gl3d.md) (the same window and event layer, with
the depth test and the lighting switched off for 2D) and owns all the
OpenGL/GLX/FFI work. The application works in plain **pixel
coordinates** (x right, y down, 0-based; the click events use the same
coordinates) — no NDC, no aspect, no matrices. One example walks it:
[exs/animation/balls.pi](../exs/animation/balls.pi) (walkthrough:
[exs/animation/README.md](../exs/animation/README.md)).

**Definitions**

- **sprite** — a compiled OpenGL display list with the color baked in:
  a `disc` (radius 1) or a `square` (half-size 1), or an arbitrary
  CONVEX unit-space polygon given as a list of `[X, Y]` vertex pairs
  (drawn as `GL_POLYGON` — e.g. a clock hand pointing right from the
  origin: `[[0.0,-0.04],[0.9,-0.03],[0.9,0.03],[0.0,0.04]]`). One
  sprite serves any number of instances; instances are sized per use.
- **instance** — a mutable Picat map `id/x/y/s/a`: which sprite, where
  in pixels, its radius `s` in px, and the rotation `a` in degrees
  (0 = unrotated; positive = counterclockwise on screen, so a clock
  hand at fraction `f` of the circle from 12 uses `a = 90 - 360*f`).
  The application keeps and mutates it with `put(It, x, ...)` between
  frames.

## The calls

| call | meaning |
|---|---|
| `anim_open(W, H) = Win` | open the 2D window (depth test and lighting off, the projection and model-view matrices pinned to the identity); the window title defaults to `picat animation` |
| `anim_open(W, H, Title) = Win` | the same with an explicit window-manager title (`WM_NAME`, set with `XStoreName` — without a title a window manager shows "unnamed window") |
| `anim_add_sprite(Win, Cr, Cg, Cb, Kind) = Id` | compile one unit sprite (`Kind` = `disc` or `square`) |
| `anim_add_sprite(Win, Cr, Cg, Cb, 'poly', Verts) = Id` | compile one convex unit-space polygon |
| `anim_add_item(Win, Id, X, Y, S) = It` | place one instance (pixel coordinates, `S` = the radius in px) |
| `anim_size(Win) = [W, H]` | the current pixel size (follows a window resize) |
| `anim_poll(Win)` | drain the X events: esc/q/window-close set the quit flag, a press+release without a drag becomes a click, a resize updates the size; every key press is recorded under `last_key` on the window map (0 = no key since the last consume) |
| `anim_quit(Win)` | the quit flag |
| `anim_take_events(Win) = Es` | the clicks since the last call, each `[kind = click, x, y]` |
| `anim_draw(Win)` | clear and draw every instance in add order (the item list is newest-first and walked in reverse — painter's order, so the first-added sprite is the background); each instance is translated to NDC and scaled in the library, and a non-zero rotation `a` gets a Picat-built translate·rotate·scale matrix |
| `anim_show(Win)` | swap the buffers, pace ~60 fps (counts the frame) |
| `anim_dump(Win, File)` | the frame as a P6 PPM (for tests) — call **between draw and show** (the dump reads the current buffer, not the swapped front one) |
| `anim_fps(Win) = Fps` / `anim_fps_report(Win[, Name])` | a live reading of the current fps / the exit report, one line: `"Name: N frames in X s (Y fps)"` |
| `anim_seed()` | seed the RNG from the wall clock so every launch starts a different scene |
| `anim_close(Win)` | destroy the window and clear the global-map registration |

## Worked example (a bouncing ball)

```picat
import anim2d.
import timex.
main =>
    Win = anim_open(640, 480),
    Id = anim_add_sprite(Win, 230, 126, 34, 'disc'),
    _ = anim_seed(),
    B = anim_add_item(Win, Id, 320.0, 240.0, 20.0),
    put(B, vx, 4.0), put(B, vy, 3.0),
    while (not anim_quit(Win))
        anim_poll(Win),
        if not anim_quit(Win) then
            X = B.get(x) + B.get(vx),
            if X < 20.0 ; X > 620.0 then
                put(B, vx, 0.0 - B.get(vx))
            end,
            put(B, x, X),
            anim_draw(Win),
            anim_show(Win)
        end
    end,
    anim_close(Win).
```

## Notes

- **One window per process.** Each `anim_open` creates its own GLX
  context (through [gl3d](gl3d.md)), and only one context
  can be current at a time per thread — see the notes there.
- **The window registration.** `anim_open` records the window in the
  global map under the atom `anim_last_win`, and `anim_close` clears
  it. [matshow](matshow.md) reuses the active window this way:
  if the user opens an anim2d window first, the matrix shower draws
  into it instead of opening another one. The value in the global map
  is a deep copy whose FFI pointers round-trip as integers, so the
  copy stays usable.
- `anim_add_item` returns the instance map; a bare-variable tail would
  compile to `call(It)` and die — the function-call result must be
  bound, even to discard it (`_ = anim_add_item(...)`).
- Native-only: an X display is required.
