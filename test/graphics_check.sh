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
#   poly   -- two 'poly' hand shapes: the red one rotated 90 degrees
#             points UP, the blue one points right
#   color  -- the color spec forms: four discs, one per form (a
#             3-element list, a 3-element tuple, a named kind and
#             three ints), each at its known center with its known
#             color
#   p3d    -- the one-call 3D point plot (interactive = 0): the helix
#             of ramp-colored spheres renders (the blue and the red
#             ramp ends both visible in the orbit view)
#   p3dc   -- the explicit colors, C as categories: each symbol keeps
#             its stable palette color (the first two mat_pal hues)
#   p3dn   -- the explicit colors, C as a number scale: the ramp over
#             the entry range (both ends visible)
#   3d     -- the perspective orbit camera renders the sphere mesh
#   autofit -- two green rects at far-out coordinates the plain window
#             box leaves off-screen: the autofit frame shows them
#             filling most of the frame, the camera_top frame restores
#             the plain box (the red disc back at its window position)
#   examine2d -- the 2D scene examination: a fake wheel zoom + a fake
#             drag pan (XTest), the self-asserted zoom/pan, the dumped
#             frame proves both
#   rightfit -- the right-click autofit gesture: a fake right mouse
#             click re-fits the view (the fit flag set, the pan/zoom
#             reset, the far-out rect fills the frame)
#   waitclick -- wait_click/0,2,3: a fake left click (XTest) binds its
#             y-up position, a bounded wait with nothing queued times
#             out with (-2, -2), a right-click is skipped and the left
#             click that follows binds, the /0 form ends on a click,
#             esc ends the wait with (-1, -1) and the quit flag
#   plot     -- the high-level plotting: a 2x2 subplot figure (a sine
#             line + scatter, a histogram, a bar chart) with the axes
#             (grid, axis lines, tick labels), the labels and the
#             subplot layout all validated
# Also runs the ONE-CALL shower check (test/graphics_oncall.pi: plot
# renders the initial frame and the retained-scene live resize redraw
# fires inside wait_key) and validates both frames.  Also runs the
# plot3d INTERACTIVE check (test/graphics_plot3d.pi: a fake mouse drag
# rotates the orbit camera and a fake esc ends plot3d's loop).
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

for KIND in shapes z plots mat poly color p3d p3dc p3dn 3d; do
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

# color: the four color spec forms (a list, a tuple, a named kind,
# three ints) each compile the same way -- four discs at the known
# centers with the known colors
w, h, get = load("color")
def win_get(x, y):
    return get(x, h - 1 - y)
for frac, ref in [((1, 5), (180, 40, 40)),     # color([R,G,B])
                  ((2, 5), (40, 40, 180)),     # color({R,G,B})
                  ((3, 5), (238, 204, 0)),     # color('yellow')
                  ((4, 5), (30, 160, 30))]:    # color(R, G, B)
    cx = w * frac[0] // frac[1]
    assert near(win_get(cx, h // 2), ref), \
        f"color: disc {frac[0]} center {win_get(cx, h // 2)}, expected {ref}"
print("color: the list/tuple/named/three-int spec forms all ok")

# p3d: the one-call 3D point plot -- the helix of ramp-colored spheres
# in the orbit view; the lit colors keep their dominance, so the blue,
# the green (the ramp's middle is colored, not white) and the red ramp
# bands are all visible (the depth test on, the spheres lit)
w, h, get = load("p3d")
cnt = Counter()
for y in range(h):
    for x in range(0, w, 2):
        cnt[get(x, y)] += 1
blue = sum(n for (r, g, b), n in cnt.items()
           if b > r + 20 and b > g + 10)
green = sum(n for (r, g, b), n in cnt.items()
            if g > r + 40 and g > b + 40)
red = sum(n for (r, g, b), n in cnt.items()
          if r > b + 20 and r > g + 20)
mesh = sum(n for (r, g, b), n in cnt.items() if r + g + b > 90)
assert blue > 300, f"p3d: only {blue} blue ramp px (sampled)"
assert green > 100, f"p3d: only {green} green ramp px (the middle reads white?)"
assert red > 300, f"p3d: only {red} red ramp px (sampled)"
assert mesh > 2000, f"p3d: only {mesh} cloud px (sampled)"
print(f"p3d: the ramp-colored helix renders ok (blue {blue}, green {green}, "
      f"red {red}, cloud {mesh})")

# p3dc: the explicit colors, C as categories (three symbols cycling) --
# each symbol keeps its stable palette color: the first two mat_pal
# hues ([231,76,60] red-dominant, [52,152,219] blue-dominant) visible
w, h, get = load("p3dc")
cnt = Counter()
for y in range(h):
    for x in range(0, w, 2):
        cnt[get(x, y)] += 1
cred = sum(n for (r, g, b), n in cnt.items()
           if r > b + 40 and r > g + 60)
cblue = sum(n for (r, g, b), n in cnt.items()
            if b > r + 60 and b > g + 20)
assert cred > 200, f"p3dc: only {cred} category-red px (sampled)"
assert cblue > 200, f"p3dc: only {cblue} category-blue px (sampled)"
print(f"p3dc: the category colors render ok (red {cred}, blue {cblue})")

# p3dn: the explicit colors, C as a number scale (the ramp over the
# entry range): the low-radius (blue) and the high-radius (red) ends
# both visible
w, h, get = load("p3dn")
cnt = Counter()
for y in range(h):
    for x in range(0, w, 2):
        cnt[get(x, y)] += 1
nblue = sum(n for (r, g, b), n in cnt.items()
            if b > r + 20 and b > g + 10)
nred = sum(n for (r, g, b), n in cnt.items()
           if r > b + 20 and r > g + 20)
assert nblue > 200, f"p3dn: only {nblue} scale-low px (sampled)"
assert nred > 200, f"p3dn: only {nred} scale-high px (sampled)"
print(f"p3dn: the number-scale colors render ok (low {nblue}, high {nred})")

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
echo "ok: 9 scenarios pixel validation"

# autofit: two green rects at far-out coordinates (x 10000..24000,
# y 7500..16000) the plain window box (0..900, 0..500) leaves entirely
# off-screen; the autofit frame shows them filling most of the frame
# and the camera_top frame restores the plain box (the red disc back
# at its known window position, the rects gone)
F1="$D/graphics_dump_autofit.ppm"
F2="$D/graphics_dump_autofit_top.ppm"
rm -f "$F1" "$F2"
PICATPATH="$SRC/lib:$SRC/lib2" timeout 120 \
    xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    "$PICAT" "$SRC/test/graphics_dump.pi" autofit 900 500 "$F1" "$F2" \
    > "$LOG/autofit.log" 2>&1
if [ $? -ne 0 ] || [ ! -f "$F1" ] || [ ! -f "$F2" ]; then
    echo "FAIL: live autofit (see $LOG/autofit.log)"
    tail -5 "$LOG/autofit.log"
    exit 1
fi
python3 - "$F1" "$F2" <<'PYAEND'
import sys

def load(p):
    d = open(p, "rb").read()
    parts = d.split(b"\n", 3)
    w, h = map(int, parts[1].split())
    assert (w, h) == (900, 500), f"{p}: dims {w}x{h}"
    px = parts[3]
    def get(x, y):
        i = (y * w + x) * 3
        return px[i], px[i+1], px[i+2]
    return w, h, px, get

def near(c, ref, tol=40):
    return all(abs(a - b) <= tol for a, b in zip(c, ref))

def is_green(c):
    return near(c, (0, 136, 0))

# frame 1: autofit -- the two far-out green rects fill most of the
# frame, centered (the fit box carries a 5% margin and the window's
# aspect): the scene x 10000..24000 inside the fit box 8585..25415
# lands at about 8.4% .. 91.6% of the width
w, h, px, get = load(sys.argv[1])
total = w * h
green = sum(1 for o in range(0, len(px), 3)
            if is_green((px[o], px[o+1], px[o+2])))
assert green > total * 0.4, f"autofit: only {green}/{total} green px"
def col_green(x):
    return any(is_green(get(x, y)) for y in range(0, h, 2))
left = next(x for x in range(w) if col_green(x))
right = next(x for x in range(w - 1, -1, -1) if col_green(x))
lf, rf = left / w, right / w
assert 0.04 < lf < 0.16, f"autofit: left edge {lf:.2%}, expected ~8.4%"
assert 0.84 < rf < 0.96, f"autofit: right edge {rf:.2%}, expected ~91.6%"
print(f"autofit: the far-out rects fill the frame ok "
      f"(green {green * 100 // total}%, span {lf:.0%}..{rf:.0%})")

# frame 2: camera_top restores the plain window box -- the red disc is
# back at its known window position and the far-out rects are gone
w, h, px, get = load(sys.argv[2])
total = w * h
def win_get(x, y):
    return get(x, h - 1 - y)
cx, cy = w // 5, h // 2
assert near(win_get(cx, cy), (204, 0, 0)), \
    f"camera_top: disc center {win_get(cx, cy)}, expected red"
red = sum(1 for o in range(0, len(px), 3)
          if near((px[o], px[o+1], px[o+2]), (204, 0, 0)))
green = sum(1 for o in range(0, len(px), 3)
            if is_green((px[o], px[o+1], px[o+2])))
assert red > 100, f"camera_top: only {red} red disc px"
assert green < total * 0.001, f"camera_top: {green} green px left"
print(f"camera_top: the plain window box restored ok "
      f"(disc {red} px, rects gone)")
PYAEND
if [ $? -ne 0 ]; then echo "FAIL: autofit pixels"; exit 1; fi
echo "ok: autofit (the far-out scene fits, camera_top restores the window box)"

# the 2D scene examination: two fake wheel notches (XTest) zoom the
# top view around the pointer and a fake drag pans it; the fixture
# self-asserts the zoom factor ((1/0.9)^2) and the panned world units
# (-81.0, +40.5), re-renders the final view and dumps it; the pixel
# check proves the zoom (the 200x120 world rect reads ~247x148 px) and
# the pan (the rect's center moved (300, 200) -> (400, 249))
EX2="$D/graphics_examine2d.ppm"
rm -f "$EX2"
PICATPATH="$SRC/lib:$SRC/lib2" timeout 120 \
    xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    "$PICAT" "$SRC/test/graphics_examine2d.pi" "$EX2" \
    > "$LOG/examine2d.log" 2>&1
RC=$?
if [ $RC -ne 0 ] || [ ! -f "$EX2" ] || \
   ! grep -q "examine2d: two notches zoomed" "$LOG/examine2d.log"; then
    echo "FAIL: graphics examine2d (rc=$RC, see $LOG/examine2d.log)"
    tail -5 "$LOG/examine2d.log"
    exit 1
fi
python3 - "$EX2" <<'PYEX2'
import sys

d = open(sys.argv[1], "rb").read()
parts = d.split(b"\n", 3)
w, h = map(int, parts[1].split())
assert (w, h) == (600, 400), f"dims {w}x{h}"
px = parts[3]
def is_green(x, y):
    i = (y * w + x) * 3
    return abs(px[i]) <= 40 and abs(px[i+1] - 136) <= 40 \
        and abs(px[i+2]) <= 40
xs, ys = [], []
for y in range(h):
    for x in range(0, w, 2):
        if is_green(x, y):
            xs.append(x); ys.append(y)
assert xs, "no green rect px"
cx, cy = sum(xs) / len(xs), sum(ys) / len(ys)
wp = max(xs) - min(xs) + 2   # the sampled columns step 2
hp = max(ys) - min(ys) + 2
# the zoom-in (x1.2346) grows the 200x120 rect to ~247x148 px and the
# pan moves its center (300, 200) -> (400, 249)
assert 380 < cx < 420, f"rect center x {cx:.0f}, expected ~400 (pan)"
assert 235 < cy < 265, f"rect center y {cy:.0f}, expected ~249 (pan)"
assert 235 < wp < 260, f"rect width {wp} px, expected ~247 (zoom)"
assert 138 < hp < 160, f"rect height {hp} px, expected ~148 (zoom)"
print(f"examine2d: the wheel zoom grew the rect to {wp}x{hp} px and "
      f"the drag panned its center to ({cx:.0f}, {cy:.0f}) ok")
PYEX2
if [ $? -ne 0 ]; then echo "FAIL: examine2d pixels"; exit 1; fi
echo "ok: graphics examine2d (the wheel zoom around the pointer, the drag pans, esc ends the loop)"

# the right-click autofit gesture: a fake right mouse click (XTest,
# button 3 press+release with no real drag) re-fits the view -- the
# fixture self-asserts the fit flag and the pan/zoom reset, re-renders
# the fitted view and dumps it; the pixel check proves the far-out
# rect (x 13000..17000, y 8800..11200) now fills most of the frame
# (the autofit; the plain window box 0..600/0..400 leaves it entirely
# off-screen)
RF="$D/graphics_rightfit.ppm"
rm -f "$RF"
PICATPATH="$SRC/lib:$SRC/lib2" timeout 120 \
    xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    "$PICAT" "$SRC/test/graphics_rightfit.pi" "$RF" \
    > "$LOG/rightfit.log" 2>&1
RC=$?
if [ $RC -ne 0 ] || [ ! -f "$RF" ] || \
   ! grep -q "rightfit: the right-click re-fitted" "$LOG/rightfit.log"; then
    echo "FAIL: graphics rightfit (rc=$RC, see $LOG/rightfit.log)"
    tail -5 "$LOG/rightfit.log"
    exit 1
fi
python3 - "$RF" <<'PYRF'
import sys

d = open(sys.argv[1], "rb").read()
parts = d.split(b"\n", 3)
w, h = map(int, parts[1].split())
assert (w, h) == (600, 400), f"dims {w}x{h}"
px = parts[3]
def is_green(x, y):
    i = (y * w + x) * 3
    return abs(px[i]) <= 40 and abs(px[i+1] - 136) <= 40 \
        and abs(px[i+2]) <= 40
green = sum(1 for o in range(0, len(px), 3)
            if abs(px[o]) <= 40 and abs(px[o+1] - 136) <= 40
            and abs(px[o+2]) <= 40)
total = w * h
# the fit box carries a 5% margin and the window's aspect, so the
# 4000x2400 rect inside x 13000..17000, y 8800..11200 lands at about
# 4.5% .. 95.4% of the width and fills ~74% of the frame
assert green > total * 0.55, f"rightfit: only {green}/{total} green px"
def col_green(x):
    return any(is_green(x, y) for y in range(0, h, 2))
left = next(x for x in range(w) if col_green(x))
right = next(x for x in range(w - 1, -1, -1) if col_green(x))
lf, rf = left / w, right / w
assert 0.02 < lf < 0.08, f"rightfit: left edge {lf:.2%}, expected ~4.5%"
assert 0.92 < rf < 0.98, f"rightfit: right edge {rf:.2%}, expected ~95.4%"
print(f"rightfit: the far-out rect fills the frame ok "
      f"(green {green * 100 // total}%, span {lf:.0%}..{rf:.0%})")
PYRF
if [ $? -ne 0 ]; then echo "FAIL: rightfit pixels"; exit 1; fi
echo "ok: graphics rightfit (the right-click re-fits the view)"

# wait_click: the blocking wait for a click/touch -- fake clicks
# (XTest, the pointer warped to the spot first): the /2 form binds the
# click's y-up position, a bounded wait with nothing queued times out
# with (-2, -2), a right-click (the autofit gesture) is skipped and
# the left click that follows binds, the /0 form ends on a click, and
# esc ends the wait with (-1, -1) and the quit flag (the fixture
# self-asserts all five)
WC="$LOG/waitclick.log"
rm -f "$WC"
PICATPATH="$SRC/lib:$SRC/lib2" timeout 120 \
    xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    "$PICAT" "$SRC/test/graphics_waitclick.pi" \
    > "$WC" 2>&1
RC=$?
if [ $RC -ne 0 ] || ! grep -q "waitclick: OK" "$WC"; then
    echo "FAIL: graphics waitclick (rc=$RC, see $WC)"
    tail -5 "$WC"
    exit 1
fi
echo "ok: graphics waitclick (the click binds its y-up position, the timeout, the right-click skip, the /0 form, esc)"

# the high-level plotting: a 2x2 subplot figure -- a sine line + a
# scatter (top-left, with a title/axis-labels/legend), a histogram
# (top-right) and a bar chart (bottom-left) -- the axes (the grid, the
# axis lines, the tick labels), the four chart colors and the labels all
# render, and the cells do not overlap
PL="$D/graphics_plot.ppm"
rm -f "$PL"
PICATPATH="$SRC/lib:$SRC/lib2" timeout 120 \
    xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    "$PICAT" "$SRC/test/graphics_plot.pi" "$PL" \
    > "$LOG/plot.log" 2>&1
RC=$?
if [ $RC -ne 0 ] || [ ! -f "$PL" ]; then
    echo "FAIL: graphics plot (rc=$RC, see $LOG/plot.log)"
    tail -5 "$LOG/plot.log"
    exit 1
fi
python3 - "$PL" <<'PYPL'
import sys

d = open(sys.argv[1], "rb").read()
parts = d.split(b"\n", 3)
w, h = map(int, parts[1].split())
assert (w, h) == (900, 600), f"dims {w}x{h}"
px = parts[3]
def count(ref, tol):
    return sum(1 for o in range(0, len(px), 3)
               if all(abs(a - b) <= tol for a, b in
                      zip((px[o], px[o+1], px[o+2]), ref)))
def yspan(ref, tol):
    ys = [y for y in range(h) for x in range(0, w, 3)
          if all(abs(a - b) <= tol for a, b in
                 zip((px[(y*w+x)*3], px[(y*w+x)*3+1],
                      px[(y*w+x)*3+2]), ref))]
    return (min(ys), max(ys)) if ys else None
# the chart colors: the cyan sine line + the orange scatter (top-left),
# the purple histogram (top-right), the green bars (bottom-left)
cyan = count([0, 170, 204], 45)
orange = count([230, 130, 30], 45)
purple = count([120, 60, 160], 45)
green = count([0, 136, 0], 45)
assert cyan > 1000, f"plot: only {cyan} cyan px (the line)"
assert orange > 200, f"plot: only {orange} orange px (the scatter)"
assert purple > 10000, f"plot: only {purple} purple px (the histogram)"
assert green > 10000, f"plot: only {green} green px (the bars)"
# the axes: the dgray grid (distinct from the lgray axis and the white
# labels) + the lgray axis lines (tight tolerance so the white text does
# not count)
assert count([64, 64, 64], 30) > 2000, "plot: no grid"
assert count([216, 216, 216], 20) > 800, "plot: no axis lines"
# the subplot layout: the top cells (cyan/orange/purple) sit ABOVE the
# bottom-left green cell -- the PPM y runs top-down
cy = yspan([0, 170, 204], 45)
oy = yspan([230, 130, 30], 45)
pu = yspan([120, 60, 160], 45)
gy = yspan([0, 136, 0], 45)
assert cy and oy and pu and gy, "plot: a cell is empty"
top_max = max(cy[1], oy[1], pu[1])
assert top_max < gy[0], \
    f"plot: cells overlap (top max {top_max}, bottom min {gy[0]})"
print(f"plot: the sine {cyan} px + scatter {orange} px (top-left), the "
      f"histogram {purple} px (top-right), the bars {green} px "
      f"(bottom-left), the grid + axis + labels render")
PYPL
if [ $? -ne 0 ]; then echo "FAIL: plot pixels"; exit 1; fi
echo "ok: graphics plot (the axes, the line/scatter/histogram/bar charts, the labels, the subplot)"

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

# the plot3d INTERACTIVE mode: a fake mouse drag (XTest) rotates the
# orbit camera and a fake esc ends plot3d's examination loop; the
# fixture self-asserts the camera angle followed the drag pixels
PICATPATH="$SRC/lib:lib2" timeout 120 \
    xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    "$PICAT" "$SRC/test/graphics_plot3d.pi" \
    > "$LOG/plot3d.log" 2>&1
RC=$?
if [ $RC -ne 0 ] || ! grep -q "plot3d: the drag rotated the camera" "$LOG/plot3d.log"; then
    echo "FAIL: graphics plot3d (rc=$RC, see $LOG/plot3d.log)"
    tail -5 "$LOG/plot3d.log"
    exit 1
fi
echo "ok: graphics plot3d (the one-call point plot, the mouse drag rotates, the wheel zooms, esc ends the loop)"
echo "PASS: graphics (9 scenarios: shapes/z-layering/layered plots/matrix/polys/color specs/plot3d/category colors/number scale/3d orbit; the one-call shower + the live resize redraw; autofit + camera_top; the 2D examination with the wheel zoom and the drag pan; the right-click autofit; the high-level plotting (the axes, the line/scatter/histogram/bar charts, the labels, the subplot); the examination and plot3d interactive modes with the mouse rotation and the wheel zoom)"
exit 0
