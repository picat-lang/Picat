# exs/gog — the chart examples

Four examples over [lib2/gog.pi](../../lib2/gog.pi) (the mini grammar of graphics over
[lib2/surface.pi](../../lib2/surface.pi)). Each program is standalone: run it from the repo
root with `PICATPATH` including `lib2`, and it writes P6 PPM images
next to itself. The sample images below are committed so you can view
them without running anything.

## Run

From the repo root:

    PICATPATH=lib2 emu/picat exs/gog/bars.pi       -> exs/gog/bars.ppm
    PICATPATH=lib2 emu/picat exs/gog/labels.pi     -> exs/gog/labels.ppm
    PICATPATH=lib2 emu/picat exs/gog/lines.pi      -> exs/gog/line.ppm, point.ppm, area.ppm
    PICATPATH=lib2 emu/picat exs/gog/sweep.pi      -> exs/gog/sweep.ppm

Convert a PPM to PNG for viewing:  `convert bars.ppm bars.png`
(ImageMagick) or open it directly in any image viewer.

The samples: [bars.ppm](bars.ppm),
[labels.ppm](labels.ppm),
[line.ppm](line.ppm),
[point.ppm](point.ppm),
[area.ppm](area.ppm),
[sweep.ppm](sweep.ppm).

## The examples

### [bars.pi](bars.pi) — a bar chart

A map spec: `geom = bar`, 8 (month, value) pairs, title and axis
labels, a fixed fill color. The chart frame (grid, axes, tick labels,
titles) and the CP-solved label layout are all inside `gog.pi`.

### [labels.pi](labels.pi) — the CP label layout showcase

The same bar chart with 8 long category names
("temperature-sensor-a", ...). At this spacing no two horizontal
labels fit side by side, so the CP solver inside `gog.pi` alternates
horizontal/rotated: 4 rotations is the minimum (every pair of
horizontal labels would overlap), and the solved bboxes do not
overlap. Look at [labels.ppm](labels.ppm): the labels hang
below the axis, the rotated ones run downward.

### [lines.pi](lines.pi) — line, point and area geoms

One numeric series drawn three ways: a line plot with markers, a
point cloud, and a filled area. The x data is numeric, so the ticks
are nice values (steps of 1, 2 or 5 x 10^k).

### [sweep.pi](sweep.pi) — a parameter sweep as a facet grid

The records of a synthetic 2-parameter sweep: tuples
`{Solver, Size, Time}` with two solvers and three sizes.
`facet_row = 1` splits the rows by the solver field (one panel per
solver); `fill = value` colors every tile by its time through the
heat ramp (blue = fast, red = slow). This is the charts-of-constraint-
models use case: the output of a parameter sweep over a solved model,
drawn as a small-multiples grid.

## The spec map

Every example builds its chart from a Picat map. The keys:

| key | meaning |
|---|---|
| `geom` | `bar`, `barh`, `line`, `point`, `area`, `tile` (default `bar`) |
| `data` | the rows: 2-field pairs `(a, b)` or Picat tuples `{a, b, ...}` (rows with more than 2 fields MUST be tuples) |
| `x`, `y` | the field indices (default 1 and 2) |
| `title`, `xlab`, `ylab` | the texts (empty = not drawn) |
| `fill` | a color (`col_steel()`), a field index (categorical palette), or the atom `value` (a ramp through the y field) |
| `ramp` | `heat` (blue-white-red), `bw`, `blue_red` |
| `width`, `height` | the image size in pixels (default 640x400) |
| `facet_row`, `facet_col` | field indices for a small-multiples grid |

Entry points: `gog_render(Spec, File)` writes a PPM;
`gog_show(Spec[, Ms])` opens a GLX window (needs an X display, like
the opengl demo).
