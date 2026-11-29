#!/bin/bash
# opengl_check.sh -- the exs/opengl demo: run gltri.pi under a virtual X
# server (Xvfb via xvfb-run, Mesa llvmpipe over GLX) and validate the
# rendered PPM pixels.
#
# Usage:
#   ./test/opengl_check.sh
#
# Needs xvfb-run (the virtual X server wrapper), python3 (the pixel
# validation) and the picat binary at emu/picat. The demo renders a
# 256x256 gradient triangle on a dark blue background and writes it to
# scratch/gltri.ppm as raw PPM (P6).
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/.."
PICAT="$SRC/emu/picat"
LOG="$SRC/scratch/opengl_check"
PPM="$SRC/scratch/gltri.ppm"
mkdir -p "$LOG"

if [ ! -x "$PICAT" ]; then
    echo "FAIL: picat binary not found at $PICAT"
    exit 1
fi
command -v xvfb-run > /dev/null || { echo "FAIL: xvfb-run not on PATH"; exit 1; }
command -v python3 > /dev/null || { echo "FAIL: python3 not on PATH"; exit 1; }

rm -f "$PPM"

# The demo needs a display: xvfb-run provides a throwaway X server.
# Mesa's software renderer (llvmpipe) is forced so the check does not
# depend on the GPU driver stack.
cd "$SRC/scratch"
PICATPATH="$SRC/lib2:$SRC/lib" timeout 120 \
    xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    "$PICAT" "$SRC/exs/opengl/gltri.pi" > "$LOG/demo.log" 2>&1
RC=$?
cd "$SRC"

if [ $RC -ne 0 ]; then
    echo "FAIL: demo exited with rc=$RC"
    tail -5 "$LOG/demo.log"
    exit 1
fi
if [ ! -f "$PPM" ]; then
    echo "FAIL: no PPM produced"
    tail -5 "$LOG/demo.log"
    exit 1
fi

# Pixel validation: 256x256 P6, the dark blue background (25,51,102)
# at the corners (outside the gradient triangle), the red/green
# vertices at the bottom corners, the color blend at the center, and
# the GL version line on the demo's stdout.
if python3 - "$PPM" "$LOG/demo.log" <<'EOF'
import sys

data = open(sys.argv[1], "rb").read()
assert data.startswith(b"P6\n"), "not a P6 PPM"
i = data.index(b"255\n") + 4
px = data[i:]
assert len(px) == 256 * 256 * 3, f"pixel data {len(px)} bytes"
w = 256

def p(x, y):
    o = (y * w + x) * 3           # the demo writes PPM rows top-down
    return tuple(px[o:o+3])

# the background at the top corners (outside the gradient triangle)
for x, y in [(0, 0), (255, 0)]:
    assert p(x, y) == (25, 51, 102), f"corner ({x},{y}): {p(x, y)}"

# the bottom edge: red at the left, green at the right
assert p(0, 255)[0] >= 250 and p(0, 255)[1] <= 5, f"red vertex: {p(0, 255)}"
assert p(255, 255)[1] >= 250 and p(255, 255)[0] <= 5, f"green vertex: {p(255, 255)}"

# the center: the blend of the three vertex colors
c = p(128, 128)
assert all(30 <= ch <= 160 for ch in c), f"center blend: {c}"

# the top edge stays background (the apex is at (0,1), borderline)
assert p(128, 0) == (25, 51, 102), f"top edge: {p(128, 0)}"

# the demo's stdout reports the GL version
log = open(sys.argv[2]).read()
assert "GL " in log and "256x256" in log, log
EOF
then
    echo "PASS: opengl demo (256x256 PPM, gradient triangle, GL via GLX)"
    exit 0
else
    echo "FAIL: pixel validation"
    exit 1
fi
