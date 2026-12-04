#!/bin/bash
# graphics_check.sh -- the unified live graphics library (lib2/graphics.pi):
# run the dump fixture (test/graphics_dump.pi) under a virtual X server in
# the five scenarios and validate the rendered pixels:
#   shapes -- the top view: the red disc at its known center, the blue
#             rect at its center, the green line's midpoint, and white
#             text pixels in the top-left corner (x right, y UP, the
#             origin at the bottom-left corner)
#   z      -- the layering: the red disc at z=1 paints OVER the blue
#             rect at z=0 (the rect's corner stays blue, the center is
#             red)
#   plots  -- two plot layers at different z: both the green and the
#             orange line pixels are visible
#   mat    -- the matrix grid: the symbol cells keep the stable
#             palette colors (the first two hues) and the grid draws
#   3d     -- the perspective orbit camera renders the sphere mesh
# Also runs the ONE-CALL shower check (test/graphics_oncall.pi: plot
# renders the initial frame and the retained-scene live resize redraw
# fires inside wait_key) and validates both frames.
#
# Usage:
#   ./test/graphics_check.sh
#
# Needs xvfb-run, python3 and the picat binary at emu/picat.
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/.."
PICAT="$SRC/emu/picat"
LOG="$SRC/scratch/graphics_check"
D="$SRC/scratch"
mkdir -p "$LOG"

if [ ! -x "$PICAT" ]; then
    echo "FAIL: picat binary not found at $PICAT"
    exit 1
fi
command -v xvfb-run > /dev/null || { echo "FAIL: xvfb-run not on PATH"; exit 1; }
command -v python3 > /dev/null || { echo "FAIL: python3 not on PATH"; exit 1; }

for KIND in shapes z plots mat poly 3d; do
    PPM="$D/graphics_dump_$KIND.ppm"
    rm -f "$PPM"
    PICATPATH="$SRC/lib:$SRC/lib2" timeout 120 \
        xvfb-run -a -s "-screen 0 1024x768x24" \
        env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
        "$PICAT" "$SRC/test/graphics_dump.pi" "$KIND" 900 500 "$PPM" \
        > "$LOG/$KIND.log" 2>&1
    RC=$?
    if [ $RC -ne 0 ] || [ ! -f "$PPM" ]; then
        echo "FAIL: live dump '$KIND' exited with rc=$RC"
        tail -5 "$LOG/$KIND.log"
        exit 1
    fi
done

# Pixel validation per scenario.
python3 - "$D" <<'EOF'
import sys, os
from collections import Counter

D = sys.argv[1]

def load(kind):
    p = os.path.join(D, f"graphics_dump_{kind}.ppm")
    data = open(p, "rb").read()
    assert data.startswith(b"P6\n"), f"{kind}: not a P6 PPM"
    parts = data.split(b"\n", 3)
    w, h = map(int, parts[1].split())
    assert (w, h) == (900, 500), f"{kind}: dims {w}x{h}"
    px = parts[3]
    def get(x, y):
        i = (y * w + x) * 3
        return px[i], px[i+1], px[i+2]
    return w, h, get

def near(c, ref, tol=30):
    return all(abs(a - b) <= tol for a, b in zip(c, ref))

# shapes: the top view maps the window pixels directly (x right, y UP,
# the origin at the bottom-left corner) -- the fixture's coordinates
# are window pixels, so get(x, y) with y flipped: the fixture uses y
# UP, the PPM rows run top-down, so window (x, y) = ppm (x, h-1-y)
w, h, get = load("shapes")
def win_get(x, y):
    return get(x, h - 1 - y)
cx, cy = w // 5, h // 2
assert near(win_get(cx, cy), (204, 0, 0)), \
    f"shapes: disc center {win_get(cx, cy)}, expected red"
assert near(win_get(w // 2 + 50, cy), (0, 68, 170)), \
    f"shapes: rect center {win_get(w // 2 + 50, cy)}, expected blue"
assert near(win_get(400, 250), (0, 136, 0)), \
    f"shapes: line midpoint {win_get(400, 250)}, expected green"
whites = 0
for y in range(60, 95):
    for x in range(55, 200):
        c = win_get(x, y)
        if all(v > 200 for v in c):
            whites += 1
assert whites > 50, f"shapes: only {whites} white text px"
print("shapes: disc/rect/line/text at the expected window pixels ok")

# z: the red disc at z=1 covers the blue rect's center; the rect's
# corner stays blue (both primitives visible, the higher z on top)
w, h, get = load("z")
def win_get(x, y):
    return get(x, h - 1 - y)
sx, sy = w // 2 - 50, h // 2
assert near(win_get(sx, sy), (204, 0, 0)), \
    f"z: center {win_get(sx, sy)}, expected red (disc on top)"
assert near(win_get(sx - 130, sy - 70), (0, 68, 170)), \
    f"z: corner {win_get(sx - 130, sy - 70)}, expected blue (rect visible)"
print("z: the z=1 disc paints over the z=0 rect ok")

# plots: two z layers, both line colors visible
w, h, get = load("plots")
cnt = Counter()
for y in range(h):
    for x in range(0, w, 2):
        cnt[get(x, y)] += 1
green = sum(n for (r, g, b), n in cnt.items()
            if g > 120 and r < 90 and b < 120)
orange = sum(n for (r, g, b), n in cnt.items()
             if r > 170 and 80 < g < 180 and b < 90)
assert green > 400, f"plots: only {green} green line px (sampled)"
assert orange > 400, f"plots: only {orange} orange line px (sampled)"
print(f"plots: both z layers visible ok (green {green}, orange {orange})")

# mat: the symbol cells keep the first two palette hues; the grid draws
w, h, get = load("mat")
cnt = Counter()
for y in range(h):
    for x in range(0, w, 2):
        cnt[get(x, y)] += 1
nonbg = sum(n for (r, g, b), n in cnt.items() if r + g + b > 60)
assert nonbg > 2000, f"mat: only {nonbg} grid px (sampled)"
pal1 = sum(n for (r, g, b), n in cnt.items()
           if abs(r - 231) < 30 and abs(g - 76) < 30 and abs(b - 60) < 30)
pal2 = sum(n for (r, g, b), n in cnt.items()
           if abs(r - 52) < 30 and abs(g - 152) < 30 and abs(b - 219) < 30)
assert pal1 > 100, f"mat: only {pal1} palette-1 px (sampled)"
assert pal2 > 100, f"mat: only {pal2} palette-2 px (sampled)"
print(f"mat: the grid draws and the symbols keep their colors ok "
      f"(grid {nonbg}, pal1 {pal1}, pal2 {pal2})")

# poly: two 'poly' hand shapes at the center; the red one is rotated
# 90 degrees so it points UP (the y-up window pixels), the blue one
# points right; the paint order is the add order (all at z=0)
w, h, get = load("poly")
def win_get(x, y):
    return get(x, h - 1 - y)
cx, cy = w // 2, h // 2
assert near(win_get(cx, cy + 100), (204, 0, 0)), \
    f"poly: above the center {win_get(cx, cy + 100)}, expected red (the 90-degree hand points up)"
assert near(win_get(cx + 100, cy), (0, 68, 170)), \
    f"poly: right of the center {win_get(cx + 100, cy)}, expected blue (the 0-degree hand points right)"
print("poly: the polygons draw and the instance rotation is applied ok")

# 3d: the orbit camera renders the lit sphere (the green default)
w, h, get = load("3d")
cnt = Counter()
for y in range(h):
    for x in range(0, w, 2):
        cnt[get(x, y)] += 1
mesh = sum(n for (r, g, b), n in cnt.items()
           if g > 60 and r < 160 and b < 160 and g > r and g > b)
assert mesh > 500, f"3d: only {mesh} mesh px (sampled)"
print(f"3d: the orbit camera renders the sphere ok ({mesh} mesh px)")
EOF
if [ $? -ne 0 ]; then echo "FAIL: pixel validation"; exit 1; fi
echo "ok: 5 scenarios pixel validation"

# the one-call shower: the initial 1024x640 frame and the 600x300
# retained-scene live-resize redraw fired inside wait_key, both
# with the green line present (never all black)
F1="$D/graphics_oncall_f1.ppm"
F2="$D/graphics_oncall_f2.ppm"
rm -f "$F1" "$F2"
PICATPATH="$SRC/lib:$SRC/lib2" timeout 120 \
    xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    "$PICAT" "$SRC/test/graphics_oncall.pi" "$F1" "$F2" \
    > "$LOG/oncall.log" 2>&1
if [ $? -ne 0 ] || [ ! -f "$F1" ] || [ ! -f "$F2" ]; then
    echo "FAIL: live oncall (see $LOG/oncall.log)"
    tail -5 "$LOG/oncall.log"
    exit 1
fi
python3 - "$F1" "$F2" <<'PYEND'
import sys
from collections import Counter

def load(p):
    d = open(p, "rb").read()
    parts = d.split(b"\n", 3)
    w, h = map(int, parts[1].split())
    px = parts[3]
    c = Counter()
    for o in range(0, len(px), 3):
        c[(px[o], px[o+1], px[o+2])] += 1
    return w, h, c

for path, dims in [(sys.argv[1], (1024, 640)), (sys.argv[2], (600, 300))]:
    w, h, c = load(path)
    assert (w, h) == dims, f"{path}: dims {w}x{h}, expected {dims}"
    green = sum(n for (r, g, b), n in c.items()
                if g > 120 and r < 90 and b < 120)
    black = sum(n for (r, g, b), n in c.items() if r < 10 and g < 10 and b < 10)
    total = w * h
    assert green > 500, f"{path}: only {green} line px"
    assert black < total * 0.999, f"{path}: all black"
print("oncall: initial frame + the retained-scene resize redraw both ok")
PYEND
if [ $? -ne 0 ]; then echo "FAIL: graphics oncall pixels"; exit 1; fi
echo "ok: graphics oncall (the one-call shower + the retained-scene live resize redraw)"

# the scene examination mode: a fake mouse drag (XTest) rotates the
# orbit camera and a fake esc ends the loop; the fixture self-asserts
# the camera angle followed the drag pixels
PICATPATH="$SRC/lib:$SRC/lib2" timeout 120 \
    xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    "$PICAT" "$SRC/test/graphics_examination.pi" \
    > "$LOG/examination.log" 2>&1
RC=$?
if [ $RC -ne 0 ] || ! grep -q "examination: the drag rotated the camera" "$LOG/examination.log"; then
    echo "FAIL: graphics examination (rc=$RC, see $LOG/examination.log)"
    tail -5 "$LOG/examination.log"
    exit 1
fi
echo "ok: graphics examination (the mouse drag rotates the orbit camera, esc ends the loop)"
echo "PASS: graphics (5 scenarios: shapes/z-layering/layered plots/matrix/3d orbit; the one-call shower + the live resize redraw; the examination mode with the mouse rotation)"
exit 0
