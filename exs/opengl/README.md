# exs/opengl -- an OpenGL demo over the lib2 FFI

<a href="gltri.pi" target="_blank" rel="noopener noreferrer">gltri.pi</a> renders a 256x256 image -- a red/green/blue gradient
triangle on a dark blue background -- with **desktop OpenGL** called
through <a href="../../lib2/so.pi" target="_blank" rel="noopener noreferrer">lib2/so.pi</a> (the dynamic-loading foreign-function interface),
and writes it to a raw PPM file (`P6`, the plain binary portable-pixmap
format: a 15-byte ASCII header `P6\n256 256\n255\n` followed by 3 RGB
bytes per pixel, rows top-down).

Nothing is rendered on screen: the demo draws into an offscreen X
window (a real X11 window, but never mapped to a visible screen --
Xvfb provides a virtual one), reads the pixels back with
`glReadPixels`, and stores them as an image file. The result can be
inspected with any image viewer that reads PPM (e.g. `feh`, `gimp`,
`eog`) or converted with `pnmtopng`/ImageMagick.

## How to run

```bash
# from the Picat-src directory; needs xvfb-run and Mesa (llvmpipe)
cd scratch
PICATPATH=..:../lib2 timeout 90 xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    ../emu/picat ../exs/opengl/gltri.pi
# writes scratch/gltri.ppm
```

Definitions for the command above:

- `xvfb-run` -- a wrapper that starts **Xvfb** (the X virtual frame
  buffer: an in-memory X11 server with no real display hardware) and
  runs a command with `DISPLAY` pointed at it. The demo needs an X
  server because GLX (OpenGL's X11 binding) requires one, but nothing
  is shown on screen.
- `__GLX_VENDOR_LIBRARY_NAME=mesa` -- selects the Mesa GLX vendor
  library through glvnd (the GL vendor-neutral dispatch layer).
- `LIBGL_ALWAYS_SOFTWARE=1` -- forces Mesa's **llvmpipe** software
  rasterizer, so the demo does not depend on a GPU driver.

Or simply run the check script, which wraps the same command:

```bash
./test/opengl_check.sh
```

## What the demo does

1. `so_open` three shared libraries: `libc.so.6` (fopen/fwrite, the X
   functions actually live there too via Xlib's dependencies),
   `libX11.so.6` (the X11 client library), and `libGL.so` (OpenGL +
   GLX).
2. `XOpenDisplay(NULL)` to connect to the X server,
   `XDefaultRootWindow` for the root window.
3. `glXChooseVisual` with the attribute list
   `[GLX_RGBA(4), 1, GLX_DOUBLEBUFFER(5), 1, GLX_RED_SIZE(8), 8,
   GLX_GREEN_SIZE(9), 8, GLX_BLUE_SIZE(10), 8, 0]` -- note these GLX
   constants are *small* integers (unlike the `0x`-style GL enums).
4. `glXCreateContext` (direct rendering), then the window, created
   with the **chosen visual** via `XCreateColormap` + `XCreateWindow`
   (the `XSetWindowAttributes` colormap at offset 96) -- a window on
   the root's visual does not match the context's visual and
   `glXMakeCurrent` fails on real drivers (llvmpipe/Xvfb happens to
   forgive it, a real NVIDIA/GPU display does not).  Every handle
   (`Dpy`, `Vis`, `Ctx`, `Win`, the `glXMakeCurrent` result) is
   checked with a clear error instead of marching on into a
   segmentation fault.  `XMapWindow`, `XSync`, `glXMakeCurrent`.
5. Draw with plain-integer entry points only: `glViewport`,
   `glGetString(GL_VERSION)`, `glClear`, and two `glBegin(GL_TRIANGLES)`
   blocks -- a covering background triangle in dark blue and the
   gradient triangle (per-vertex colors red, green, blue).
6. Read the pixels back row by row with `glReadPixels` (rows read
   bottom-up and stored top-down), make the render visible with
   `glXSwapBuffers`, write the PPM with `fopen`/`fwrite`/`fclose`
   from libc, print one summary line, keep the window up for
   **5 seconds** (libc `usleep`), and clean up (`buf_free`,
   `so_close`).

## Quirks that shaped this demo

These are lessons about calling OpenGL through the `so.pi` FFI; they
are the reason some choices look unusual:

- **GLX, not EGL.** Through the NVIDIA EGL path `glBegin` is a silent
  no-op (a glvnd dispatch quirk); through GLX it draws. EGL would also
  work for modern (shader-based) rendering, but this demo sticks to
  the user's requirement: full desktop OpenGL via GLX.
- **The drawing goes into the BACK buffer -- `glXSwapBuffers` is what
  makes it visible.** The visual is double-buffered (`GLX_DOUBLEBUFFER`):
  `glBegin`/`glEnd` render into the back buffer, which is what
  `glReadPixels` reads (so the PPM is correct), but the window
  displays the FRONT buffer -- without `glXSwapBuffers(dpy, win)` the
  window stays black while the PPM looks fine. The demo swaps after
  the read (the back-buffer content is undefined after a swap, so the
  read must come first).
- **The 12-argument call is the FFI's maximum, inclusive.**
  `XCreateWindow` takes 12 arguments; the FFI's arg-count check
  originally read `n >= MAX_ARGS`, which silently rejected exactly the
  12-argument call (the effective maximum was 11).  The check is now
  `n > MAX_ARGS`, so 12 arguments work.
- **A function call in an expression context commits to the first
  matching clause.**  The demo's `peek_le` originally mixed the
  pointer clause and the list clauses under one name; the recursive
  list call matched the pointer clause first (committed),
  `buf_peek(list)` failed, and the list clauses were never reached --
  a silent failure.  The list accumulator is now a separate function
  (`le_val`), which is the general Picat lesson: a recursive call that
  must hit different clauses cannot rely on clause order from an
  expression context.
- **Wayland: works under XWayland, not on pure Wayland.** The demo is
  X11/GLX by design. On a Wayland desktop with XWayland (the X11
  compatibility layer GNOME/KDE/Sway ship by default) it runs
  unchanged: XWayland *is* an X server, `DISPLAY` points at it and
  Mesa provides GLX there. On a pure-Wayland setup (no XWayland)
  `XOpenDisplay` fails and there is no GLX — the Wayland-native path
  would be EGL, which this demo deliberately does not use. Either way
  no visible display is needed: under `xvfb-run` it works headless
  (what `test/opengl_check.sh` does).
- **Integer vertex coordinates are NDC.** With no matrix transform,
  `glVertex2i` coordinates are used directly as normalized device
  coordinates in `[-1,1]`, so the triangles use values like -1, 0, 1,
  5. Large values (e.g. 800) simply cover the whole viewport. Floats
  are unusable here: the FFI's `d()` marshals a C `double`, while
  `glVertex2f` takes `GLfloat` (32-bit) -- the bit patterns differ.
- **GL_QUADS does not draw through the FFI on this stack** (silent
  no-op), but `GL_TRIANGLES` does -- hence the background is a
  covering triangle, not a quad.
- **`glClearColor` is unusable** through the FFI: it takes 4 doubles
  and the FFI's all-double call path caps at 3 arguments. The
  background is drawn as geometry instead.
- **A `$`-structure does not evaluate plain arithmetic** in its
  arguments: `$i(W*H*3)` builds the unevaluated term `i(256*256*3)`
  and the FFI rejects it. Precompute into a variable first
  (`Sz = W*H*3`, then `$i(Sz)`). Dot notations (e.g. `$i(Hdr.length)`)
  *are* evaluated inside `$`-structures.
- **0-arity functions need parentheses**: `gl_triangles()` not
  `gl_triangles` (a bare name is just an atom, which the FFI's `i()`
  rejects).
- **glReadPixels rows are bottom-up** (the GL origin is the
  bottom-left corner) while PPM rows are top-down, so the demo reads
  the framebuffer one row at a time from the top.

## Requirements

- The picat binary at <a href="../../emu/picat" target="_blank" rel="noopener noreferrer">emu/picat</a> (built with the `lib2` support).
- `xvfb-run` (package `xvfb` on Debian/Ubuntu) for the virtual X
  server.
- Mesa with llvmpipe (any recent Ubuntu has it); a real X server and
  GPU also work by dropping the `xvfb-run`/env prefix.
- No Picat-side module beyond <a href="../../lib2/so.pi" target="_blank" rel="noopener noreferrer">lib2/so.pi</a> (in `PICATPATH`).
