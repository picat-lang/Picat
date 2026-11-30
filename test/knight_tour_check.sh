#!/bin/bash
# knight_tour_check.sh -- the exs/animation/knight_tour.pi during-solve
# animation: run the dump form (the board size, the frame pace, the
# assignment count, a PPM) under a virtual X server and validate the
# rendered pixels of the MID-SOLVE frame: after 12 assignments the
# board shows exactly 11 green visited squares plus the orange knight
# (which covers the 12th), the rest still the blue checkerboard.  Also
# validates the exit report line (the frame count and the fps).
#
# The example is deliberately a SCRIPT (no module line): a $label/$report
# hook passed to solve/2 resolves ONLY in the top-level module, so it is
# run directly, not imported (see test/lint_location_cases/case_
# metacall_hook_unresolved.pi).
#
# Usage:
#   ./test/knight_tour_check.sh
#
# Needs xvfb-run, python3 and the picat binary at emu/picat.
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/.."
PICAT="$SRC/emu/picat"
LOG="$SRC/scratch/knight_tour_check"
PPM="$SRC/scratch/knight_tour_mid.ppm"
mkdir -p "$LOG"

if [ ! -x "$PICAT" ]; then
    echo "FAIL: picat binary not found at $PICAT"
    exit 1
fi
command -v xvfb-run > /dev/null || { echo "FAIL: xvfb-run not on PATH"; exit 1; }
command -v python3 > /dev/null || { echo "FAIL: python3 not on PATH"; exit 1; }

# the mid-solve dump: 8x8 board, frame pace 6, dump after 12 assignments
rm -f "$PPM"
cd "$SRC"
PICATPATH="$SRC/lib2" timeout 120 \
    xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    "$PICAT" "$SRC/exs/animation/knight_tour.pi" 8 6 12 "$PPM" \
    > "$LOG/dump.log" 2>&1
RC=$?
if [ $RC -ne 0 ] || [ ! -f "$PPM" ]; then
    echo "FAIL: knight_tour dump exited with rc=$RC"
    tail -5 "$LOG/dump.log"
    exit 1
fi
grep -q "knight_tour: [0-9]* frames in [0-9.]* s ([0-9.]* fps)" "$LOG/dump.log" || {
    echo "FAIL: exit report line missing"
    tail -5 "$LOG/dump.log"
    exit 1
}

# Pixel validation of the mid-solve frame.
if python3 - "$PPM" <<'EOF'
import sys

p = sys.argv[1]
d = open(p, "rb").read()
assert d.startswith(b"P6\n"), "not a P6 PPM"
i = 2
vals = []
while len(vals) < 3:
    while d[i:i+1].isspace():
        i += 1
    j = i
    while not d[j:j+1].isspace():
        j += 1
    vals.append(int(d[i:j]))
    i = j
i += 1
w, h, _ = vals
px = d[i:]
assert (w, h) == (640, 640), f"dims {w}x{h}"

sq = w // 8

def center(r, c):
    x = int((c - 0.5) * sq)
    y = int((r - 0.5) * sq)
    o = (y * w + x) * 3
    return px[o], px[o+1], px[o+2]

def close(a, b, t=30):
    return all(abs(x - y) <= t for x, y in zip(a, b))

DARK_V = (58, 118, 58)
# the domain heat map: four blue shades for the undecided squares
# (the lighter the more options the square had when decided)
DOM8 = (150, 180, 230)
DOM6 = (115, 150, 215)
DOM4 = (85, 120, 195)
DOM2 = (60, 90, 170)

greens = 0
undecided = 0
for r in range(1, 9):
    for c in range(1, 9):
        p = center(r, c)
        if close(p, DARK_V):
            greens += 1
        elif close(p, DOM8) or close(p, DOM6) or close(p, DOM4) or close(p, DOM2):
            undecided += 1

# after 12 assignments: 11 green squares visible, the 12th covered by
# the knight, the other 52 still blue (the domain heat map)
assert greens == 11, f"{greens} green squares, expected 11"
assert undecided == 52, f"{undecided} undecided squares, expected 52"

# the knight: the orange disc is present (it covers the 12th square)
orange = sum(1 for o in range(0, len(px), 3)
             if close((px[o], px[o+1], px[o+2]), (230, 90, 30), 25))
assert orange > 500, f"only {orange} orange px"
EOF
then
    echo "PASS: knight_tour (mid-solve frame: 11 green + the knight, report line)"
    exit 0
else
    echo "FAIL: pixel validation"
    exit 1
fi
