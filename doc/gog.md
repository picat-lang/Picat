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
the summary; <a href="../exs/gog/README.md" target="_blank" rel="noopener noreferrer">exs/gog/README.md</a> is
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
| <a href="../lib2/surface.pi" target="_blank" rel="noopener noreferrer">lib2/surface.pi</a> | the drawing surface contract (primitives, 5x7 font, colors, PPM writer) |
| <a href="../lib2/surface_gl.pi" target="_blank" rel="noopener noreferrer">lib2/surface_gl.pi</a> | the GLX show backend (glDrawPixels of the surface matrix) |
| <a href="../lib2/gog.pi" target="_blank" rel="noopener noreferrer">lib2/gog.pi</a> | the mini grammar, the scales, the CP label layout, the facets |
| <a href="../exs/gog/README.md" target="_blank" rel="noopener noreferrer">exs/gog/README.md</a> | the four examples, walked through |
| <a href="../exs/gog/bars.pi" target="_blank" rel="noopener noreferrer">exs/gog/bars.pi</a>, <a href="../exs/gog/labels.pi" target="_blank" rel="noopener noreferrer">exs/gog/labels.pi</a>, <a href="../exs/gog/lines.pi" target="_blank" rel="noopener noreferrer">exs/gog/lines.pi</a>, <a href="../exs/gog/sweep.pi" target="_blank" rel="noopener noreferrer">exs/gog/sweep.pi</a> | bars; the CP label showcase; line/point/area; a facet sweep |
| <a href="../exs/gog/bars.ppm" target="_blank" rel="noopener noreferrer">exs/gog/bars.ppm</a>, <a href="../exs/gog/labels.ppm" target="_blank" rel="noopener noreferrer">exs/gog/labels.ppm</a>, <a href="../exs/gog/line.ppm" target="_blank" rel="noopener noreferrer">exs/gog/line.ppm</a>, <a href="../exs/gog/point.ppm" target="_blank" rel="noopener noreferrer">exs/gog/point.ppm</a>, <a href="../exs/gog/area.ppm" target="_blank" rel="noopener noreferrer">exs/gog/area.ppm</a>, <a href="../exs/gog/sweep.ppm" target="_blank" rel="noopener noreferrer">exs/gog/sweep.ppm</a> | the committed sample images |

## Test

<a href="../test/surface_check.sh" target="_blank" rel="noopener noreferrer">test/surface_check.sh</a> probes the surface
primitives pixel by pixel (13 probes);
<a href="../test/gog_check.sh" target="_blank" rel="noopener noreferrer">test/gog_check.sh</a> compiles the three modules,
runs the four examples and validates the rendered PPMs.
