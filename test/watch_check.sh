#!/bin/bash
# watch_check.sh -- the watch example: run the dump mode of watch.pi
# (one frame with a FIXED start time -- 36722000 ms since midnight =
# 10:12:02, the classic watch pose -- at 600x600) under a virtual X
# server and validate the rendered PPM pixels.
#
# Usage:
#   ./test/watch_check.sh
#
# Needs xvfb-run (the virtual X server wrapper), python3 (the pixel
# validation) and the picat binary at emu/picat. The dump writes a
# 600x600 P6 PPM to scratch/watch_dump.ppm: a face disc (238,238,244),
# 12 hour marks (60,60,72), an hour+minute hand (28,28,34), a red
# second hand (205,32,32) and a black background.
#
# The pose check walks rays from the center at the expected hand
# angles of 10:12:02: the hour hand at (10 + 12.03/60)*30 = 306
# degrees from 12 o'clock (clockwise), the minute hand at 72.6
# degrees, the second hand at 12 degrees; the hand tails stick out a
# little in the opposite directions (by design).
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/.."
PICAT="$SRC/emu/picat"
LOG="$SRC/scratch/watch_check"
PPM="$SRC/scratch/watch_dump.ppm"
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
cd "$SRC"
PICATPATH="$SRC/lib2" timeout 120 \
    xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    "$PICAT" "$SRC/exs/animation/watch.pi" 36722000 600 600 "$PPM" \
    > "$LOG/watch.log" 2>&1
RC=$?
cd "$SRC"

if [ $RC -ne 0 ]; then
    echo "FAIL: watch dump exited with rc=$RC"
    tail -5 "$LOG/watch.log"
    exit 1
fi
if [ ! -f "$PPM" ]; then
    echo "FAIL: no PPM produced"
    tail -5 "$LOG/watch.log"
    exit 1
fi

# Pixel validation: 600x600 P6; the face, the marks and both hand
# colors must appear, the background must cover most of the frame,
# and the hands must lie along the 10:12:02 rays (with small tail
# counts in the opposite directions).
if python3 - "$PPM" <<'EOF'
import sys, math
from collections import Counter

data = open(sys.argv[1], "rb").read()
assert data.startswith(b"P6\n"), "not a P6 PPM"
parts = data.split(b"\n", 3)
w, h = map(int, parts[1].split())
assert (w, h) == (600, 600), f"dims {w}x{h}"
px = parts[3]

def get(x, y):
    i = (int(round(y)) * w + int(round(x))) * 3
    return px[i], px[i+1], px[i+2]

cnt = Counter()
for y in range(0, h, 2):
    for x in range(0, w, 2):
        cnt[get(x, y)] += 1

FACE = (238, 238, 244); HAND = (28, 28, 34); SEC = (205, 32, 32); MARK = (60, 60, 72)
assert cnt.get(FACE, 0) > 30000, f"face: only {cnt.get(FACE, 0)}"
assert cnt.get(HAND, 0) > 300, f"hands: only {cnt.get(HAND, 0)}"
assert cnt.get(SEC, 0) > 100, f"second hand: only {cnt.get(SEC, 0)}"
assert cnt.get(MARK, 0) > 80, f"marks: only {cnt.get(MARK, 0)}"
bg = cnt.get((0, 0, 0), 0)
assert bg > 12000, f"black background only {bg}"

# the pose: hand pixels along the expected rays from the center
cx, cy = 300.0, 300.0
def ray(a_deg, length, colors):
    th = math.radians(a_deg)
    dx, dy = math.sin(th), -math.cos(th)
    n = 0
    for t in range(10, length):
        if get(cx + dx * t, cy + dy * t) in colors:
            n += 1
    return n

# 10:12:02: hour 306 deg, minute 72.6 deg, second 12 deg (clockwise
# from 12 o'clock); the hand tails make small counts opposite
hour = ray(306.0, 140, {HAND}); minute = ray(72.6, 210, {HAND})
second = ray(12.0, 240, {SEC})
hour_tail = ray(126.0, 60, {HAND}); second_tail = ray(192.0, 60, {SEC})
assert hour > 60, f"hour hand at 306 deg: only {hour} px"
assert minute > 150, f"minute hand at 72.6 deg: only {minute} px"
assert second > 120, f"second hand at 12 deg: only {second} px"
assert hour_tail < 40, f"hour tail too long: {hour_tail} px"
assert second_tail < 50, f"second tail too long: {second_tail} px"
EOF
then
    echo "PASS: watch (600x600 PPM, face + 12 marks + 3 rotated hands at the 10:12:02 pose)"
    exit 0
else
    echo "FAIL: pixel validation"
    exit 1
fi
