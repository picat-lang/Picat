#!/bin/bash
# matshow_live_resize.sh -- live-resize check against a REAL X display:
# runs test/matshow_live_resize.pi under $DISPLAY, finds the matshow
# window, and xwd's the VISIBLE window content (the front buffer, what
# the user actually sees) before the resize and after matshow's redraw
# fires, then compares the pixel colors.
#
# Usage: bash test/matshow_live_resize.sh [single|drag|matsleep]
#   single  -- one XResizeWindow 1024x1024 -> 500x400
#   drag    -- 20 shrinking steps flooding the event queue (a WM drag)
#   matsleep -- the redraw must fire inside mat_sleep (the polling
#               sleep)
# Needs: the picat binary + lib2 (the source tree), xwd, xwininfo,
# python3, and a running X server on $DISPLAY (default :0.0).
# NOTE: with a reparenting window manager (xfwm4 etc.) the matshow
# window is nested inside the WM's frame, so the window is found via
# xwininfo -root -tree (the plain -children listing shows the unnamed
# frame only); xwd of the frame captures the app content as well.

set -e
MODE=${1:-single}
DIR=$(cd "$(dirname "$0")/.." && pwd)
OUT="$DIR/scratch/live_resize"
mkdir -p "$OUT"
export DISPLAY=${DISPLAY:-:0.0}

echo "== mode $MODE on display $DISPLAY"
PICATPATH="$DIR/lib2" "$DIR/emu/picat" "$DIR/test/matshow_live_resize.pi" "$MODE" > "$OUT/prog_$MODE.log" 2>&1 &
PID=$!

# find the matshow window (nested inside the WM frame: use -tree)
WIN=""
for i in $(seq 1 40); do
    WIN=$(xwininfo -root -tree 2>/dev/null | grep -i "picat matrix" | head -1 | awk '{print $1}' | tr -d '"')
    [ -n "$WIN" ] && break
    sleep 0.25
done
if [ -z "$WIN" ]; then
    echo "FAIL: the matshow window was not found"; cat "$OUT/prog_$MODE.log"; kill $PID 2>/dev/null; exit 1
fi
echo "  window: $WIN"

# phase A: the program sleeps 3 s with the un-resized frame up
sleep 2.5
xwd -id "$WIN" -silent -out "$OUT/before_$MODE.xwd" 2>/dev/null || echo "  note: xwd before failed"
# the resize + the redraw land inside the program's wait_key(4000)
sleep 6.5
xwd -id "$WIN" -silent -out "$OUT/after_$MODE.xwd" 2>/dev/null || echo "  note: xwd after failed"
wait $PID || true

# the visible-pixel comparison
python3 - "$OUT/before_$MODE.xwd" "$OUT/after_$MODE.xwd" <<'EOF'
import sys
from collections import Counter

def load(path):
    d = open(path, "rb").read()
    n = 25
    h = [int.from_bytes(d[i*4:(i+1)*4], "big") for i in range(n)]
    header_size, depth, w, hh = h[0], h[3], h[4], h[5]
    bpl, bpp = h[12], h[11]
    ncolors = h[19]
    off = header_size + ncolors * 12
    px = d[off:]
    c = Counter()
    for y in range(hh):
        row = px[y*bpl:(y+1)*bpl]
        for x in range(w):
            if bpp == 32:
                v = int.from_bytes(row[x*4:(x+1)*4], "little")
                r = (v >> 16) & 0xFF; g = (v >> 8) & 0xFF; b = v & 0xFF
            else:
                o = x*3
                r, g, b = row[o+2], row[o+1], row[o]  # 24-bit xwd is BGR
            c[(r, g, b)] += 1
    return w, hh, c

w1, h1, c1 = load(sys.argv[1])
w2, h2, c2 = load(sys.argv[2])
print(f"before: {w1}x{h1}  top: {c1.most_common(3)}")
print(f"after:  {w2}x{h2}  top: {c2.most_common(3)}")
red = sum(n for (r, g, b), n in c2.items() if r > 200 and g < 120 and b < 120)
blue = sum(n for (r, g, b), n in c2.items() if b > 180 and r < 120 and g > 100 and g < 200)
black = sum(n for (r, g, b), n in c2.items() if r < 10 and g < 10 and b < 10)
total = w2 * h2
print(f"after: red={red} blue={blue} black={black} of {total}")
if red > 5000 and blue > 5000:
    print("PASS: the resized window shows the redrawn matrix")
elif black > total * 0.9:
    print("FAIL: the resized window is BLACK")
else:
    print("FAIL: unexpected content after the resize")
EOF
