#!/bin/bash
# test/gfx_examine_check.sh -- the gfx_web 2D examination logic check.
#
# The webasm graphics backend (lib2/gfx_web.pi) implements the 2D scene
# examination (examine2d) that graphics.pi provides natively: the autofit
# box, the drag pan, the wheel zoom around the pointer and the gesture
# application (the quit on esc/q, the right-click re-fit).  This check
# exercises the Picat-side logic directly (the native interpreter loads
# gfx_web from lib2): the canvas default, the autofit box, the pan and
# zoom math, and the gesture effects.  The end-to-end examination -- the
# browser raising the pane, the gestures arriving through /gfx_events and
# the view repainting -- is covered by the gfxexamine scenario in
# webasm/headless/test_page.py.
#
# Usage: bash test/gfx_examine_check.sh   (PICAT=... to pick the interpreter)
set -e
cd "$(dirname "$0")/.."
PICAT="${PICAT:-picat}"
export PICATPATH="lib:lib2"
OUT="scratch/gfx_examine_check.out"
mkdir -p scratch

cat > scratch/gfx_examine_check.pi <<'EOF'
import gfx_web.
main =>
    _ = window(300, 200),
    color(255, 0, 0), rect(100, 100, 50, 40),
    Win = window(),
    % the canvas defaults to the window size with no /gfx_canvas
    [CW, CH] = gfx_canvas(),
    println(["canvas=" ++ to_string([CW, CH])]),
    % the autofit box: the rect (100,100) 50x40 -> [75,125,80,120], a 5%
    % margin, then widened to the 640/480 canvas aspect, centred
    [X1, X2, Y1, Y2] = fit_box(Win),
    println(["fit=" ++ to_string([X1, X2, Y1, Y2])]),
    % the pan: basew 300, zoomf 1, canvas width 640 -> 64px * 300/640 = 30
    put(Win, basew, 300.0),
    gfx_pan_2d(Win, 64.0, 0.0),
    println(["panx=" ++ to_string(Win.get(panx))]),
    % the zoom: one notch in around the pointer -> 1/0.9
    gfx_wheel_2d(Win, 4, 320.0, 240.0),
    println(["zoomf=" ++ to_string(Win.get(zoomf))]),
    % the gesture application: an esc (27) keydown quits ...
    gfx_apply(Win, [100, 100, 0, 0, 1, 27, 0, 0]),
    println(["quit=" ++ to_string(Win.get(quit))]),
    % ... and a right-click (button 3) re-fits the view
    gfx_apply(Win, [10, 10, 0, 0, 2, 65, 1, 3]),
    println(["fit-after-rightclick=" ++ to_string(Win.get(fit))]).
EOF

echo "gfx_examine_check:"
fail=0
"$PICAT" scratch/gfx_examine_check.pi > "$OUT" 2>&1

chk() {  # chk <substring> <description>
    if grep -qF "$1" "$OUT"; then
        echo "  ok: $2"
    else
        echo "  FAIL: $2 (expected a line containing '$1')"
        fail=1
    fi
}
chk "canvas=[640,480]"            "the canvas defaults to the window size with no /gfx_canvas"
chk "fit=[70.0,130.0,77.5,122.5]" "the autofit box (the scene + the margin, the canvas aspect)"
chk "panx=-30.0"                  "the drag pan (64px * basew 300 / canvas 640 = 30 scene units)"
chk "zoomf=1.111"                 "the wheel zoom (one notch in, 1/0.9)"
chk "quit=1"                      "an esc keydown sets the quit flag"
chk "fit-after-rightclick=1"      "a right-click re-fits the view"

rm -f scratch/gfx_examine_check.pi "$OUT"
if [ "$fail" -eq 0 ]; then
    echo "PASS: gfx_examine_check"
else
    echo "FAIL: gfx_examine_check"
    exit 1
fi