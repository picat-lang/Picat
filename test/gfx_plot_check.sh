#!/bin/bash
# test/gfx_plot_check.sh -- the gfx_web plotting-layer check.
#
# gfx_web (lib2/gfx_web.pi) is the webasm graphics backend; its plotting
# layer (axes / plot_xy / bar_xy / scatter_xy / histogram / title /
# xlabel / ylabel / legend / subplot) is ported from lib2/graphics.pi so
# a native graphics program plots into the browser canvas with its code
# unchanged.  This check exercises the port on the native interpreter:
# build each chart on a KNOWN axes --
#
#     axes(50, 40, 300, 200, 0, 10, 0, 100)
#     plot area [50,350] x [40,240], data [0,10] x [0,100]
#     so  ax_px(x) = 50 + 30*x   and   ax_py(y) = 40 + 2*y
#
# serialize the scene to the /gfx_frame command stream, and verify each
# chart's primitives land at the hand-computed data->pixel coordinates.
# The page side (parsing + drawing the stream) is covered separately by
# webasm/headless/test_page.py (the gfxweb scenario).
#
# Usage: bash test/gfx_plot_check.sh   (PICAT=... to pick the interpreter)
cd "$(dirname "$0")/.."
PICAT="${PICAT:-picat}"
export PICATPATH="lib:lib2"
mkdir -p scratch
fail=0

# plot <name> <picat-chart-call> -- write + run one chart program; the
# axes are fixed, $2 is the chart call (empty-ish calls use the no-op
# `true`).  A Picat error is reported but does not abort the run, so every
# chart is exercised and reported.
plot() {
    cat > "scratch/gfx_plot_$1.pi" <<EOF
import gfx_web.
main =>
    _ = window(400, 300),
    axes(50, 40, 300, 200, 0, 10, 0, 100),
    $2,
    gfx_emit_to(window(), "scratch/gfx_plot_$1.frame").
EOF
    rm -f "scratch/gfx_plot_$1.frame"
    if ! "$PICAT" "scratch/gfx_plot_$1.pi" >/dev/null; then
        echo "  Picat error in: $1"
        fail=1
    fi
}
chk() {  # chk <name> <expected-substring> <description>
    if grep -qF "$2" "scratch/gfx_plot_$1.frame" 2>/dev/null; then
        echo "  ok: $3"
    else
        echo "  FAIL: $3 (expected a line containing '$2')"
        fail=1
    fi
}

echo "gfx_plot_check:"

# plot_xy on the known axes: the axes frame (axis line + a tick label) and
# the first polyline segment (1,10)->(2,50) maps to (80,60)->(110,140)
plot line "plot_xy([1,2,3],[10,50,30])"
chk line "line 50.0 40.0 50.0 240.0 1 216 216 216 0.0"  "the axes frame (y axis line, lgray, z 0)"
chk line "text 8.0 233.0 2 216 216 216 0.0 100"         "the top y tick label (100)"
chk line "line 80.0 60.0 110.0 140.0 2 70 120 180 1.0"  "plot_xy (the steel polyline, z 1)"

# scatter_xy: the point (5,50) maps to a disc at (200,140), radius 4
plot scat "scatter_xy([5],[50])"
chk scat "disc 200.0 140.0 4.0 70 120 180 1.0"          "scatter_xy (the disc, z 1)"

# bar_xy: the bar at x=5 of height 50 -> rect(95,90,24,100) from the y=0
# baseline (the bar is 0.8 of the unit x spacing, centered on x=5)
plot bar "bar_xy([5],[50])"
chk bar "rect 95.0 90.0 24.0 100.0 70 120 180 1.0"      "bar_xy (the bar rect, z 1)"

# the labels: title (top center), xlabel (bottom center), ylabel (left)
plot ttl "title(\"Hi\")"
chk ttl "text 182.0 250.0 3 255 255 255 2.0 Hi"         "title (top center, white, z 2)"
plot xl "xlabel(\"X\")"
chk xl "text 194.0 2.0 2 255 255 255 2.0 X"             "xlabel (bottom center)"
plot yl "ylabel(\"Y\")"
chk yl "text -2.0 140.0 2 255 255 255 2.0 Y"            "ylabel (left of the ticks)"

# legend: the entry's color key (red rect) + its label (white text), z 2
plot leg "legend([new_map([color='red', label=\"L\"])])"
chk leg "rect 305.0 227.0 12 8 204 0 0 2.0"             "legend (the color key rect)"
chk leg "text 316.0 220.0 2 255 255 255 2.0 L"          "legend (the label text)"

# histogram: [10,20,30,40,50] in 2 bins over [10,50] -> exactly 2 bars
plot hist "histogram([10,20,30,40,50], 2)"
Nrects=$(grep -c '^rect' "scratch/gfx_plot_hist.frame" 2>/dev/null || echo 0)
if [ "$Nrects" -eq 2 ]; then
    echo "  ok: histogram (2 bins -> 2 bars)"
else
    echo "  FAIL: histogram (expected 2 bars/rects, got $Nrects)"
    fail=1
fi

# subplot(2,2,1,1,...): the top-left cell of a 2x2 grid on the 400x300
# window -> axes(28,174,164,108,0,1,0,1), whose y axis line is (28,174)->(28,282)
plot sub "subplot(2, 2, 1, 1, 0, 1, 0, 1)"
chk sub "line 28.0 174.0 28.0 282.0 1 216 216 216 0.0"  "subplot (the cell's axes frame)"

rm -f scratch/gfx_plot_*.pi scratch/gfx_plot_*.frame
if [ "$fail" -eq 0 ]; then
    echo "PASS: gfx_plot_check"
else
    echo "FAIL: gfx_plot_check"
    exit 1
fi