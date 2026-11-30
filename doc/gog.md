# Charts — the `gog` module over the `surface` contract

`import gog.` draws charts from a data table through a
**renderer-agnostic drawing surface** (`lib2/surface.pi`): the same
Picat matrix of colors renders to a PPM file (`gog_render`), a GLX
window (`gog_show`, via `lib2/surface_gl.pi`), or a browser canvas
(the webasm build can convert the same matrix into ImageData). The
novel part is the **constraint-solved axis label layout**: the x tick
labels are placed by the CP solver — each label is either horizontal
or rotated by 90 degrees, no two labels overlap, and the number of
rotated labels is minimised.

**The detailed guides are the example-folder READMEs:** this page is
the summary; [exs/gog/README.md](../exs/gog/README.md) is
the walkthrough of the four examples.

## Definitions

- **surface** — a 2D matrix of packed RGB colors plus an origin offset
  and a clip rectangle. All drawing primitives (`surface_line`,
  `surface_fill_rect`, `surface_text`, ...) write into it; the render
  backends read it out. Created with `surface_new(W, H[, Bg])`;
  `surface_sub(S, X, Y, W, H)` makes a clipped sub-view that shares
  the pixels and translates the coordinates (used for facets).
- **packed color** — an integer `R*65536 + G*256 + B` (0..255 per
  channel). `rgb(R, G, B)` builds one; `r_of`/`g_of`/`b_of` unpack it;
  16 named colors (`col_steel()`, `col_red()`, ...) are predefined.
- **GoG spec** — a Picat map: `geom` (`bar`, `barh`, `line`, `point`,
  `area`, `tile`), `data` (a list of rows; each row indexed by field —
  2-field pairs `(a, b)` or Picat tuples `{a, b, ...}` for more), `x`
  / `y` (field indices, default 1 / 2), `title`, `xlab`, `ylab`,
  `fill` (a color, a field index for a categorical palette, or the
  atom `value` for a ramp through the y field), `ramp` (`heat`, `bw`,
  `blue_red`), `size`, `width`, `height` (pixels, default 640x400),
  `facet_row` / `facet_col` (field indices for a small-multiples
  grid).
- **axis scales** — continuous data gets nice ticks (steps of 1, 2 or
  5 x 10^k); categorical data gets one slot per category. A scale maps
  a data value to a pixel.
- **CP label layout** — for each x tick label a 0/1 angle variable
  (0 = horizontal, 1 = rotated 90 degrees). The label bounding boxes
  at the solved angles must not overlap (a table constraint per
  overlapping pair); the sum of rotations is minimised. A fallback
  thins the ticks when nothing fits.

## Summary

- The surface contract is renderer-agnostic: `surface_write_ppm` is
  pure Picat (works everywhere, including wasm); `surface_show` (in
  `surface_gl`) draws the same matrix into a GLX window via
  glDrawPixels.
- The CP label layout is deterministic and fast (a few ms for dozens
  of labels): it is a real constraint program over the rendered
  image's geometry, solved before any pixel is drawn.
- The gog module imports `surface`, `surface_gl`, `util` and `cp2`
  (the label layout needs `bp.table_in`, exposed through the cp
  layer).
- Rows with more than 2 fields must be Picat tuples `{a, b, c}` —
  `(a, b, c)` is a comma-term, and `R[2]` would return `(b, c)`.

## Files

| file | what it shows |
|---|---|
| [lib2/surface.pi](../lib2/surface.pi) | the drawing surface contract (primitives, 5x7 font, colors, PPM writer) |
| [lib2/surface_gl.pi](../lib2/surface_gl.pi) | the GLX show backend (glDrawPixels of the surface matrix) |
| [lib2/gog.pi](../lib2/gog.pi) | the mini grammar, the scales, the CP label layout, the facets |
| [exs/gog/README.md](../exs/gog/README.md) | the four examples, walked through |
| [exs/gog/bars.pi](../exs/gog/bars.pi), [exs/gog/labels.pi](../exs/gog/labels.pi), [exs/gog/lines.pi](../exs/gog/lines.pi), [exs/gog/sweep.pi](../exs/gog/sweep.pi) | bars; the CP label showcase; line/point/area; a facet sweep |
| [exs/gog/bars.ppm](../exs/gog/bars.ppm), [exs/gog/labels.ppm](../exs/gog/labels.ppm), [exs/gog/line.ppm](../exs/gog/line.ppm), [exs/gog/point.ppm](../exs/gog/point.ppm), [exs/gog/area.ppm](../exs/gog/area.ppm), [exs/gog/sweep.ppm](../exs/gog/sweep.ppm) | the committed sample images |

## Test

[test/surface_check.sh](../test/surface_check.sh) probes the surface
primitives pixel by pixel (13 probes);
[test/gog_check.sh](../test/gog_check.sh) compiles the three modules,
runs the four examples and validates the rendered PPMs.
