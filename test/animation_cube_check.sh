#!/bin/bash
# animation_cube_check.sh -- the exs/animation 3D demo: run the dump
# variant of cubeballs.pi (test/animation_cubeballsdump.pi: the same
# live GLX animation, stopped after 120 frames, last frame written via
# glReadPixels) under a virtual X server and validate the rendered PPM
# pixels.
#
# Usage:
#   ./test/animation_cube_check.sh
#
# Needs xvfb-run (the virtual X server wrapper), python3 (the pixel
# validation) and the picat binary at emu/picat. The dump writes a
# 640x480 P6 PPM to scratch/animation_cube_dump.ppm: six lit sphere
# hues and the dim wireframe cube on a black background (the default
# glClearColor).
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/.."
PICAT="$SRC/emu/picat"
LOG="$SRC/scratch/animation_cube_check"
PPM="$SRC/scratch/animation_cube_dump.ppm"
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
# variant's default PPM path (scratch/animation_cube_dump.ppm) resolves.
cd "$SRC"
PICATPATH="$SRC/lib2" timeout 120 \
    xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    "$PICAT" "$SRC/test/animation_cubeballsdump.pi" > "$LOG/demo.log" 2>&1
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

# Pixel validation: 640x480 P6; the lit spheres are classified by their
# EXACT channel signatures, which survive any light factor (red and
# green have two zero channels, purple and teal have two equal
# channels plus one zero channel, steel is b>g>r, orange is r>g>b).
# The balls are 10x smaller than the original demo (radii 0.06-0.105
# model units -> projected radius 1.5-2.6 px at the dump camera), and a
# sphere that small is a mesh of SUB-PIXEL triangles: a triangle draws
# only when it covers a pixel center, so each ball renders as a 1-10 px
# cluster and the per-hue count is position-random (measured: steel
# 3-5, orange 1-4, green/red/purple/teal 27-54).  The check therefore
# requires each hue to be PRESENT (>= 1 px) and the ball total to be in
# a stable band (>= 60; measured 159-164 over four runs), the dim gray
# wireframe cube (110,110,110) to be present, and the black background
# (the default glClearColor) to cover most of the frame.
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
    r, g, b = int(px[i]), int(px[i+1]), int(px[i+2])
    if r > g > b:
        cnt["orange"] += 1
    elif b > g > r:
        cnt["steel"] += 1
    elif g == 0 and b == 0 and r > 0:
        cnt["red"] += 1
    elif r == 0 and b == 0 and g > 0:
        cnt["green"] += 1
    elif g == 0 and r == b and r > 0:
        cnt["purple"] += 1
    elif r == 0 and g == b and g > 0:
        cnt["teal"] += 1
    elif (r, g, b) == (110, 110, 110):
        cnt["cube"] += 1
    elif (r, g, b) == (0, 0, 0):
        cnt["bg"] += 1

total = 0
for name in ["steel", "orange", "green", "red", "purple", "teal"]:
    n = cnt.get(name, 0)
    assert n >= 1, f"{name}: absent"
    total += n
assert total >= 60, f"ball pixels only {total}"

assert cnt.get("cube", 0) > 200, f"wireframe cube only {cnt.get('cube', 0)} px"
bg = cnt.get("bg", 0)
assert bg > w * h * 0.7, f"black background only {100*bg/(w*h):.1f}%"
EOF
then
    echo "PASS: 3D animation demo (640x480 PPM, six lit sphere hues as small dots, wireframe cube, GL via GLX, 120 frames)"
    exit 0
else
    echo "FAIL: pixel validation"
    exit 1
fi
