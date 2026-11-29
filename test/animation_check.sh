#!/bin/bash
# animation_check.sh -- the exs/animation demo: run the dump variant of
# balls.pi (test/animation_ballsdump.pi: the same live GLX animation,
# stopped after 40 frames, last frame written via glReadPixels) under a
# virtual X server and validate the rendered PPM pixels.
#
# Usage:
#   ./test/animation_check.sh
#
# Needs xvfb-run (the virtual X server wrapper), python3 (the pixel
# validation) and the picat binary at emu/picat. The dump writes a
# 640x480 P6 PPM to scratch/animation_dump.ppm: the six ball-palette
# disc colors on a black background (the default glClearColor).
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/.."
PICAT="$SRC/emu/picat"
LOG="$SRC/scratch/animation_check"
PPM="$SRC/scratch/animation_dump.ppm"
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
# depend on the GPU driver stack.  Run from the repo root so the dump
# variant's default PPM path (scratch/animation_dump.ppm) resolves.
cd "$SRC"
PICATPATH="$SRC/lib2" timeout 120 \
    xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    "$PICAT" "$SRC/test/animation_ballsdump.pi" > "$LOG/demo.log" 2>&1
RC=$?
cd "$SRC"

if [ $RC -ne 0 ]; then
    echo "FAIL: animation dump exited with rc=$RC"
    tail -5 "$LOG/demo.log"
    exit 1
fi
if [ ! -f "$PPM" ]; then
    echo "FAIL: no PPM produced"
    tail -5 "$LOG/demo.log"
    exit 1
fi

# Pixel validation: 640x480 P6; each of the six ball-palette colors
# (steel, orange, green, red, purple, teal) must appear as at least a
# thousand pixels (the 12-segment discs, r = 12..21), and the black
# background (the default glClearColor) must cover most of the frame.
if python3 - "$PPM" <<'EOF'
import sys
from collections import Counter

data = open(sys.argv[1], "rb").read()
assert data.startswith(b"P6\n"), "not a P6 PPM"
parts = data.split(b"\n", 3)
w, h = map(int, parts[1].split())
assert (w, h) == (640, 480), f"dims {w}x{h}"
px = parts[3]
assert len(px) == w * h * 3, f"pixel data {len(px)} bytes"

cnt = Counter()
for i in range(0, len(px), 3):
    cnt[px[i:i+3]] += 1

palette = {
    (70, 120, 180): "steel",
    (230, 126, 34): "orange",
    (0, 136, 0): "green",
    (204, 0, 0): "red",
    (128, 0, 128): "purple",
    (0, 170, 170): "teal",
}
for c, name in palette.items():
    n = cnt.get(bytes(c), 0)
    assert n >= 1000, f"{name} {c}: only {n} px"

bg = cnt.get(bytes((0, 0, 0)), 0)
assert bg > w * h * 0.7, f"black background only {100*bg/(w*h):.1f}%"
EOF
then
    echo "PASS: animation demo (640x480 PPM, six discs, GL via GLX, 40 frames)"
    exit 0
else
    echo "FAIL: pixel validation"
    exit 1
fi
