# The dynamic strip chart — the `plot2d` module

`import plot2d.` gives a strip chart for **very fast advancing time
series**: an application opens a plot, pushes samples (hundreds per
second) and runs a while loop of poll / draw / show. The library owns
all the OpenGL/GLX/FFI work (it draws into an
[anim2d](anim2d.md) window) and the buffer management: two
display modes (show ALL of the history since start, or the LAST N
samples), a bounded buffer with progressive decimation so the `all`
mode never grows unbounded, min/max decimation to at most two vertices
per pixel column, and an auto y-scale that can be pinned. One example
walks it: [exs/animation/chirp.pi](../exs/animation/chirp.pi)
(walkthrough:
[exs/animation/README.md](../exs/animation/README.md)).

**Definitions**

- **sample** — one y value pushed by the application with
  `plot_push`; the x axis is the sample index (implicit, advancing).
- **display mode** — `last` (the default) shows the last N samples;
  `all` shows the whole history since start. The buffer is decimated
  progressively in the `all` mode, so it never grows unbounded.
- **decimation** — the drawn window is reduced to at most two
  vertices per pixel column (a min/max pair), so the frame cost does
  not depend on the number of samples.

## The calls

| call | meaning |
|---|---|
| `plot(V[, Opts])` | THE ONE-CALL VECTOR SHOWER: render a vector of numbers (a list or array) as a strip chart in a persistent window and return immediately; the next call overwrites it. Opts (a map, all optional): `title = T` names the window (only when the one-call opens it; the default `picat plot`), `wait = Ms` waits up to Ms ms after showing (Ms < 0 = until a key). The mode is forced to `all` |
| `plot_wait_key[, Ms]` | block until any key is pressed (esc/q also close-flag the window); Ms < 0 = forever, otherwise the timeout in ms. THE WAY TO KEEP THE WINDOW UP: the wait services the event loop, so a resize is redrawn live (a resize during a plain sleep leaves the window black until the next polling call — the plot is drawn ONCE by `plot(V)`) |
| `plot_win() = P` | the active one-call plot window, or 0 (tests/dumps) |
| `plot_open(W, H[, Title]) = P` | open the strip chart (an [anim2d](anim2d.md) window underneath; the window title defaults to `picat plot`) |
| `plot_push(P, V)` | add one sample (O(1), newest first) |
| `plot_draw(P)` | min/max-decimate the drawn window and draw (a GL line strip at width 1, and a quad ribbon above when the thickness is > 1) |
| `plot_show(P)` | swap the buffers, pace ~60 fps (counts the frame) |
| `plot_set_color(P, Cr, Cg, Cb)` | the line color |
| `plot_set_last(P, N)` | the last-N window in the `last` mode (default 1200) |
| `plot_set_mode(P, Mode)` | the display mode: the atom `last` or `all` |
| `plot_set_width(P, Px)` | the line thickness (> 1 draws a Picat-built quad ribbon — `glLineWidth` is unusable on this stack) |
| `plot_set_smooth(P, On)` | `GL_LINE_SMOOTH` antialiasing on/off |
| `plot_set_ylim(P, Lo, Hi)` | pin the y range |
| `plot_set_yauto(P)` | back to the auto y range (min/max of the drawn window) |
| `plot_poll(P)` / `plot_quit(P)` | drain the X events (esc/q/close set the quit flag) / the quit flag |
| `plot_size(P) = [W, H]` | the current pixel size |
| `plot_dump(P, File)` | the frame as a P6 PPM (for tests) — call **between draw and show** |
| `plot_fps(P) = Fps` / `plot_fps_report(P[, Name])` | a live fps reading / the exit report, one line |
| `plot_close(P)` | destroy the plot |

## Worked example (a noisy sine at 120 values/s, the last 1200)

```picat
import plot2d.
main =>
    P = plot_open(800, 400),
    plot_set_color(P, 0, 190, 80),
    Frame = new_array(1), Frame[1] := 0,
    while (not plot_quit(P))
        plot_poll(P),
        if not plot_quit(P) then
            I = Frame[1] * 2,
            plot_push(P, sin(I / 120.0 * 6.28) + frand(-0.1, 0.1)),
            plot_push(P, sin((I + 1) / 120.0 * 6.28) + frand(-0.1, 0.1)),
            plot_draw(P),
            plot_show(P),
            Frame[1] := Frame[1] + 1
        end
    end,
    plot_close(P).
```

## Notes

- The window title can be named at open time with the
  [anim2d](anim2d.md) three-argument `anim_open(W, H,
  Title)`; `plot_open(W, H, Title)` passes it through, and the
  one-call `plot(V, Opts)` takes `title = T` (the default
  `picat plot`).
- **Resizing**: the window can be resized; the one-call `plot(V)`
  remembers the vector and redraws it with the new geometry whenever
  a size change is detected (in plot_wait_key's event loop, or on the
  next `plot(V)` call). X11 can redraw the window only from an event
  loop: a resize while the program does not poll leaves the window
  black until the program's next polling call — keep the window up
  with `plot_wait_key` (or the `wait` option), not a plain sleep.
- Native-only: an X display is required.
- **One window per process**: `plot_open` opens its own
  [anim2d](anim2d.md) window — see the notes there about the
  one-current-context rule.
