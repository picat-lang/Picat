#!/bin/bash
# plot2d_check.sh -- the lib2/plot2d.pi strip chart: run the dump
# fixture (test/plot2d_dump.pi: a fixed history of the chirp signal,
# one frame, a PPM) under a virtual X server in the four setups
# (last/all/ribbon/smooth + the pinned ylim) and validate the
# rendered pixels: the line color, the full-width coverage, the chirp
# shape (the high-frequency end fills a much taller band than the
# low-frequency start), the thicker ribbon and the pinned ylim.
# Also runs the ONE-CALL vector shower check (test/plot2d_oncall.pi:
# plot(V) renders the initial frame and the live resize redraw fires
# inside plot_wait_key) and validates both frames.
#
# Usage:
#   ./test/plot2d_check.sh
#
# Needs xvfb-run, python3 and the picat binary at emu/picat.
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/.."
PICAT="$SRC/emu/picat"
LOG="$SRC/scratch/plot2d_check"
D="$SRC/scratch"
mkdir -p "$LOG"

if [ ! -x "$PICAT" ]; then
    echo "FAIL: picat binary not found at $PICAT"
    exit 1
fi
command -v xvfb-run > /dev/null || { echo "FAIL: xvfb-run not on PATH"; exit 1; }
command -v python3 > /dev/null || { echo "FAIL: python3 not on PATH"; exit 1; }

# one throwaway X server for all five dumps
XVFB_DISPLAY=""
xvfb-run -a -s "-screen 0 1024x768x24" bash -c 'sleep 1' > /dev/null 2>&1
cd "$SRC"
for KIND in last all ribbon smooth fixed; do
    PPM="$D/plot2d_dump_$KIND.ppm"
    rm -f "$PPM"
    PICATPATH="$SRC/lib2" timeout 120 \
        xvfb-run -a -s "-screen 0 1024x768x24" \
        env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
        "$PICAT" "$SRC/test/plot2d_dump.pi" "$KIND" 900 400 "$PPM" \
        > "$LOG/$KIND.log" 2>&1
    RC=$?
    if [ $RC -ne 0 ] || [ ! -f "$PPM" ]; then
        echo "FAIL: plot2d dump '$KIND' exited with rc=$RC"
        tail -5 "$LOG/$KIND.log"
        exit 1
    fi
done
cd "$SRC"

# Pixel validation per kind.
python3 - "$D" <<'EOF'
import sys, os
from collections import Counter

D = sys.argv[1]

def load(kind):
    p = os.path.join(D, f"plot2d_dump_{kind}.ppm")
    data = open(p, "rb").read()
    assert data.startswith(b"P6\n"), f"{kind}: not a P6 PPM"
    parts = data.split(b"\n", 3)
    w, h = map(int, parts[1].split())
    assert (w, h) == (900, 400), f"{kind}: dims {w}x{h}"
    px = parts[3]
    def get(x, y):
        i = (y * w + x) * 3
        return px[i], px[i+1], px[i+2]
    return w, h, get

def is_line(c):
    r, g, b = c
    return g > 120 and r < 80 and b < 120

LINE = (0, 170, 70)

# last: the 1-px strip, the chirp shape: within the newest sweep
# block (x 898 back to ~718; the chirp repeats every 240 samples =
# 180 px) the high-frequency right half fills far more pixels per
# column than the low-frequency left half (the min/max envelope height
# is the same everywhere -- the amplitude is constant -- so the
# frequency shows in the per-column fill density)
w, h, get = load("last")
cols = set(); n = 0
for y in range(h):
    for x in range(w):
        if is_line(get(x, y)):
            n += 1; cols.add(x)
assert n > 4000, f"last: only {n} line px"
assert len(cols) > 890, f"last: covers only {len(cols)} columns"

def mean_col(x0, x1):
    vals = []
    for x in range(x0, x1):
        vals.append(sum(1 for y in range(h) if is_line(get(x, y))))
    return sum(vals) / len(vals)

lo = mean_col(725, 805)
hi = mean_col(810, 895)
assert hi > lo * 1.5, \
    f"last: chirp shape wrong (low-freq {lo:.1f} px/col, high-freq {hi:.1f})"

# all: mode 'all' draws the full 4000-sample history
w, h, get = load("all")
n = sum(1 for y in range(h) for x in range(0, w, 2) if is_line(get(x, y)))
assert n > 5000, f"all: only {n} line px (sampled)"

# ribbon: width 3 is visibly thicker than the 1-px strip
w, h, get = load("ribbon")
n = sum(1 for y in range(h) for x in range(w) if is_line(get(x, y)))
assert n > 12000, f"ribbon: only {n} line px"

# smooth: the antialiased 1-px strip still draws the line
w, h, get = load("smooth")
n = sum(1 for y in range(h) for x in range(0, w, 2) if is_line(get(x, y)))
assert n > 4000, f"smooth: only {n} line px (sampled)"

# fixed: the y range pinned to -2..2 leaves the line in the middle
w, h, get = load("fixed")
ys = set()
for y in range(h):
    for x in range(0, w, 2):
        if is_line(get(x, y)):
            ys.add(y)
assert len(ys) < 0.75 * h, f"fixed: band {len(ys)} px, expected under 0.75*h"
EOF
if [ $? -ne 0 ]; then echo "FAIL: pixel validation"; exit 1; fi
echo "ok: 5 dumps pixel validation"

# the one-call vector shower: the initial 1024x512 frame and the
# 600x300 live-resize redraw fired inside plot_wait_key, both with the
# green line present (never all black)
F1="$D/plot2d_oncall_f1.ppm"
F2="$D/plot2d_oncall_f2.ppm"
rm -f "$F1" "$F2"
PICATPATH="$SRC/lib2" timeout 120 \
    xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    "$PICAT" "$SRC/test/plot2d_oncall.pi" "$F1" "$F2" \
    > "$LOG/oncall.log" 2>&1
if [ $? -ne 0 ] || [ ! -f "$F1" ] || [ ! -f "$F2" ]; then
    echo "FAIL: plot2d oncall (see $LOG/oncall.log)"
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

for path, dims in [(sys.argv[1], (1024, 512)), (sys.argv[2], (600, 300))]:
    w, h, c = load(path)
    assert (w, h) == dims, f"{path}: dims {w}x{h}, expected {dims}"
    green = sum(n for (r, g, b), n in c.items() if g > 120 and r < 60 and 30 < b < 110)
    black = sum(n for (r, g, b), n in c.items() if r < 10 and g < 10 and b < 10)
    total = w * h
    assert green > 500, f"{path}: only {green} line px"
    assert black < total * 0.999, f"{path}: all black"
print("oncall: initial frame + the live resize redraw both ok")
PYEND
if [ $? -ne 0 ]; then echo "FAIL: plot2d oncall pixels"; exit 1; fi
echo "ok: plot2d oncall (the one-call shower + the live resize redraw)"
echo "PASS: plot2d (5 dumps: last/all/ribbon/smooth/fixed, the chirp shape, thickness, ylim; the one-call shower + the live resize redraw)"
exit 0
