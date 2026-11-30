# The one-call matrix shower — the `matshow` module

`import matshow.` gives a boilerplate-free matrix viewer:
`show_matrix(M)` renders any matrix as a grid of colored cells in a
persistent window and **returns immediately** — the program proceeds
while the frame stays up. Calling it again **overwrites** the window
with the new matrix. The library builds on
[anim2d](anim2d.md) (which owns all the OpenGL/GLX/FFI work)
and adds the color rules, the overwrite and the window reuse. One
example walks it:
[exs/animation/matshow_demo.pi](../exs/animation/matshow_demo.pi)
(walkthrough:
[exs/animation/README.md](../exs/animation/README.md)).

**Definitions**

- **matrix** — a list or array of lists or arrays, in any mix
  (indexing is uniform: lists and arrays are both 1-based and both
  answer `.length`). The cells are numbers or atoms (symbols like
  `a`, `b`, `c`); a mixed matrix is fine — each cell is colored by
  its own rule.
- **the numeric ramp** — 64 fixed sprites built lazily on the first
  numeric cell and kept for the window's lifetime: blue (28,90,200) at
  the low end, near-white (242,242,242) at the middle, red (200,45,40)
  at the high end, linear in between. A cell's bucket index is
  proportional to its value normalized over the numeric cells of the
  matrix, so **colors for numbers are proportional to the numbers**.
- **the symbol palette** — a cached map from the cell value to its
  sprite id, kept **across calls**: the same symbol keeps its color in
  the next matrix (so animations make sense). A new symbol takes the
  next hue of a 12-hue high-contrast base palette; once the hues are
  used up, further symbols reuse them darkened per ring.
- **the window** — an already-active 2D animation window is REUSED
  ([anim2d](anim2d.md)'s `anim_open` registers the window in
  the global map under `anim_last_win`; a reused window keeps its
  title); otherwise a 1024x1024 window is created. The cells are
  square (1:1), scaled to fill the window, the grid centered, with
  2 px gaps between the cells (none when the cells are tiny).
- **resizing** — the window can be resized: a resize discards the X
  window's contents, so matshow remembers the last matrix and redraws
  it with the new geometry (the cells rescale) whenever a size change
  is detected — in wait_key's event loop, in mat_sleep's
  event-serviced sleep, or on the next show_matrix call. X11 can
  redraw the window ONLY from an event loop: a resize while the
  program does not poll (e.g. a plain `sleep_ms`) leaves the window
  black until the program's next polling call — keep the window up
  with `mat_sleep(Ms)` (or `wait_key`), not `sleep_ms`.

## The calls

| call | meaning |
|---|---|
| `show_matrix(M)` | render the matrix and return (non-blocking); the window is reused if active, else created |
| `show_matrix(M, Opts)` | the same with options (a map): `title = T` names the window when matshow opens it (the default `picat matrix`), `wait = Ms` waits up to Ms ms after showing (`Ms < 0` = until a key) |
| `wait_key` | block until any key is pressed (esc/q also set the window's quit flag); the key is consumed, so the next wait waits for a NEW key |
| `wait_key(Ms)` | the same, giving up after Ms ms (`Ms < 0` = wait forever); the window's `last_key` records every key press ([gl3d](gl3d.md)'s `gl3d_poll` fills it) |
| `mat_sleep(Ms)` | sleep up to Ms ms (`Ms < 0` = until esc/q) WHILE servicing the window's event loop, so a resize is redrawn live; the way to keep the window up (a plain `sleep_ms` services no events) |
| `mat_close` | destroy the window (a no-op if none is open) |
| `mat_win() = Win` | the active window, or 0 (for tests and `anim_dump`) |

## Worked example

```picat
import matshow.
import timex.
main =>
    % a symbol matrix (a list of lists of atoms): the palette colors it
    show_matrix([[a,a,a,b,b,b,a,a,a],
                 [a,a,a,c,c,c,a,a,b],
                 [b,b,c,a,a,c,b,b,a]]),
    sleep_ms(1200),
    % overwrite with a numeric matrix (an array of arrays): the ramp
    show_matrix({{8,4,1,0,2,5,3,7},
                 {4,6,3,7,5,1,8,2}}),
    sleep_ms(1200),
    % the same symbols again: a and b keep their colors
    show_matrix([[c,c,b,a,a,b,c,c],
                 [c,b,a,c,c,a,b,c]]),
    wait_key(1500),
    mat_close.
```

## Notes

- The window title can be named with `show_matrix(M,
  new_map([title = "my view"]))` — the option only applies when
  matshow opens the window; a reused
  [anim2d](anim2d.md) window keeps the name the user gave it
  (see [anim2d.md](anim2d.md) for the open-time titles and
  the defaults).
- **One window per process**: matshow reuses the active
  [anim2d](anim2d.md) window or opens its own — see the
  notes there about the one-current-context rule.
- The color pools (the palette map and the ramp sprites) restart when
  a NEW window is opened and are kept for the window's lifetime.
- Native-only: an X display is required.
