# The 3D animation window — the `gl3d` module

`import gl3d.` gives a fixed-function-OpenGL 3D window: an application
opens it, fills the scene with unit display lists (meshes) and mutable
instance maps, and runs a while loop of poll / draw / show. The
library owns all the X11/GLX/FFI work: each window opens its own X
display connection, its own `XCreateWindow`, and its own GLX context,
and the application works in plain world coordinates — no NDC, no
matrices, no C pointers. One example walks it:
[exs/animation/cubeballs.pi](../exs/animation/cubeballs.pi)
(walkthrough:
[exs/animation/README.md](../exs/animation/README.md)).

**Definitions**

- **mesh** — a compiled OpenGL display list with the color baked in:
  a `sphere` or a `wire_cube`, each at half size `Size` (the cube
  spans `[-Size, Size]`).
- **instance** — a mutable Picat map `id/x/y/z/s`: which mesh, where
  in world coordinates, and its scale. The application keeps and
  mutates it with `put(It, x, ...)` between frames.
- **camera** — an orbit camera: yaw and pitch in degrees, distance
  from the origin. The mouse drag orbits it (0.5 degrees per pixel,
  the pitch clamped to ±89 so the scene never flips over).

## The calls

| call | meaning |
|---|---|
| `gl3d_open(W, H) = Win` | open the 3D window (depth-tested, one directional light from the camera, smooth shading, `GL_COLOR_MATERIAL`); the window title defaults to `picat 3D` |
| `gl3d_open(W, H, Title) = Win` | the same with an explicit window-manager title (`WM_NAME`, set with `XStoreName` — without a title a window manager shows "unnamed window") |
| `gl3d_add_mesh(Win, Cr, Cg, Cb, Kind, Size) = Id` | compile one mesh (`Kind` = `sphere` or `wire_cube`) |
| `gl3d_add_item(Win, Id, X, Y, Z) = It` | place one instance |
| `gl3d_set_camera(Win, Yaw, Pitch, Dist)` | orbit the camera (the transform is a Picat-built translate·rotate matrix loaded with one `glLoadMatrixd`) |
| `gl3d_camera(Win) = [Yaw, Pitch, Dist]` | the current camera |
| `gl3d_poll(Win)` | drain the X events: esc/q/window-close set the quit flag, a mouse drag orbits the camera, a press+release without a real drag becomes a click, a resize updates the viewport and the aspect; every key press is recorded under `last_key` on the window map (0 = no key since the last consume) |
| `gl3d_quit(Win)` | the quit flag |
| `gl3d_take_events(Win) = Es` | the clicks since the last call, each `[kind = click, x, y]` |
| `gl3d_draw(Win)` | build the frustum + camera matrices in Picat and draw every instance in add order (first added = background) |
| `gl3d_show(Win)` | swap the buffers, pace ~60 fps (counts the frame) |
| `gl3d_dump(Win, File)` | the frame as a P6 PPM (for tests) — call **between draw and show** (the dump reads the current buffer, not the swapped front one) |
| `gl3d_fps(Win) = Fps` / `gl3d_fps_report(Win[, Name])` | a live reading of the current fps / the exit report, one line: `"Name: N frames in X s (Y fps)"` |
| `gl3d_close(Win)` | destroy the window |

## Notes

- **One window per process.** Each `gl3d_open` creates its own GLX
  context, and only one context can be current at a time per thread.
  The context is made current once, at open time — opening a second
  window makes it current, and drawing the first window afterwards
  would render into the second's framebuffer. Two windows can coexist
  on screen, but interleaved drawing is not safe.
- The window is registered in the global map under the atom
  `anim_last_win` when opened through
  [anim2d](anim2d.md) (not by `gl3d_open` itself);
  [matshow](matshow.md) reuses that window if it is the
  active one. `gl3d_close` does not touch the registration.
- Native-only: an X display is required (under Wayland, XWayland).
  Without one, `gl3d_open` prints a clear error and fails.
