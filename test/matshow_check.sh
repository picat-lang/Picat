#!/bin/bash
# matshow_check.sh -- the lib2 matshow one-call matrix shower: run the
# harness program (test/matshow_test.pi) under a virtual X server and
# validate the rendered pixels and the window reuse:
#
#   plain mode (four phases, one persistent window):
#     1. a symbol matrix [[a,a,b,b],[b,b,a,a]]: a = the palette's first
#        hue (red 231,76,60), b = the second (blue 52,152,219)
#     2. the same symbols, 3x2, a list of arrays: a and b KEEP their
#        colors (the palette is cached across calls)
#     3. a numeric matrix {{1..4},{5..8}}: the ramp -- cell value 1
#        reads blue (28,90,200), value 8 reads red (200,45,40)
#     4. wait_key(60) returns quickly without a key (the program
#        reaches the 4th dump)
#     all four dumps are 1024x1024 and share one X display pointer
#     (the window was reused, not re-opened)
#   reuse mode: the user's own 600x600 anim window is reused (the
#     dump is 600x600, one display pointer)
#
# Usage:
#   ./test/matshow_check.sh
#
# Needs xvfb-run, python3 and the picat binary at emu/picat.
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/.."
PICAT="$SRC/emu/picat"
LOG="$SRC/scratch/matshow_check"
mkdir -p "$LOG"

if [ ! -x "$PICAT" ]; then
    echo "FAIL: picat binary not found at $PICAT"
    exit 1
fi
command -v xvfb-run > /dev/null || { echo "FAIL: xvfb-run not on PATH"; exit 1; }
command -v python3 > /dev/null || { echo "FAIL: python3 not on PATH"; exit 1; }

P1="$LOG/plain1.ppm"; P2="$LOG/plain2.ppm"; P3="$LOG/plain3.ppm"; P4="$LOG/plain4.ppm"
R1="$LOG/reuse1.ppm"
rm -f "$P1" "$P2" "$P3" "$P4" "$R1"
cd "$SRC"

# ---- plain mode ----
PICATPATH="$SRC/lib2" timeout 120 \
    xvfb-run -a -s "-screen 0 1280x1280x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    "$PICAT" "$SRC/test/matshow_test.pi" plain "$P1" "$P2" "$P3" "$P4" \
    > "$LOG/plain.log" 2>&1
RC=$?
if [ $RC -ne 0 ] || [ ! -f "$P4" ]; then
    echo "FAIL: plain mode exited with rc=$RC"
    tail -5 "$LOG/plain.log"
    exit 1
fi
NDPY=$(grep -c "^dpy " "$LOG/plain.log")
[ "$NDPY" -eq 4 ] || { echo "FAIL: expected 4 dpy lines, got $NDPY"; tail -5 "$LOG/plain.log"; exit 1; }
UNIQ=$(grep "^dpy " "$LOG/plain.log" | sort -u | wc -l)
[ "$UNIQ" -eq 1 ] || { echo "FAIL: the window was re-opened ($UNIQ distinct displays)"; exit 1; }

# ---- reuse mode ----
PICATPATH="$SRC/lib2" timeout 120 \
    xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    "$PICAT" "$SRC/test/matshow_test.pi" reuse "$R1" \
    > "$LOG/reuse.log" 2>&1
RC=$?
if [ $RC -ne 0 ] || [ ! -f "$R1" ]; then
    echo "FAIL: reuse mode exited with rc=$RC"
    tail -5 "$LOG/reuse.log"
    exit 1
fi

# ---- resize ----
# show, resize the window to 500x400 via the X FFI, wait_key: the
# matrix must be redrawn with the new geometry (the cells rescale)
R2="$LOG/resize.ppm"
rm -f "$R2"
PICATPATH="$SRC/lib2" timeout 120 \
    xvfb-run -a -s "-screen 0 1024x768x24" \
    env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
    "$PICAT" "$SRC/test/matshow_test.pi" resize "$R2" \
    > "$LOG/resize.log" 2>&1
RC=$?
if [ $RC -ne 0 ] || [ ! -f "$R2" ]; then
    echo "FAIL: resize mode exited with rc=$RC"
    tail -5 "$LOG/resize.log"
    exit 1
fi
grep -q "^resized 500 x 400" "$LOG/resize.log" || {
    echo "FAIL: the window size did not follow the resize"
    tail -3 "$LOG/resize.log"
    exit 1
}

# ---- titles ----
# a FIXED Xvfb so the window can be probed with xwininfo while mapped:
# the "title" mode names the window ("picat title check", the user's
# title survives the matshow reuse) and the "reuse" mode opens with
# the 2-arg anim_open default ("picat animation")
Xvfb :91 -screen 0 1024x768x24 > "$LOG/xvfb.log" 2>&1 &
XV=$!
sleep 1
MESE="__GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1"
DISPLAY=:91 env $MESE PICATPATH="$SRC/lib2" \
    "$PICAT" "$SRC/test/matshow_test.pi" title "$LOG/title.ppm" \
    > "$LOG/title.log" 2>&1 &
T1=$!
DISPLAY=:91 env $MESE PICATPATH="$SRC/lib2" \
    "$PICAT" "$SRC/test/matshow_test.pi" reuse "$R1" \
    > "$LOG/title_reuse.log" 2>&1 &
T2=$!
sleep 2
DISPLAY=:91 xwininfo -root -tree > "$LOG/tree.txt" 2>&1
wait $T1 || { echo "FAIL: the title mode exited nonzero"; tail -5 "$LOG/title.log"; kill $XV 2>/dev/null; exit 1; }
wait $T2 || { echo "FAIL: the reuse mode exited nonzero"; tail -5 "$LOG/title_reuse.log"; kill $XV 2>/dev/null; exit 1; }
kill $XV 2>/dev/null
grep -q "picat title check" "$LOG/tree.txt" || {
    echo "FAIL: the user's window title not found (WM_NAME missing)"
    grep -i "picat" "$LOG/tree.txt" | head -3
    exit 1
}
grep -q "picat animation" "$LOG/tree.txt" || {
    echo "FAIL: the default title \"picat animation\" not found"
    grep -i "picat" "$LOG/tree.txt" | head -3
    exit 1
}
grep -q "unnamed" "$LOG/tree.txt" && {
    echo "FAIL: an unnamed window exists"
    exit 1
}

# ---- pixel validation ----
if python3 - "$P1" "$P2" "$P3" "$R1" "$R2" <<'EOF'
import sys

def load(p):
    d = open(p, "rb").read()
    assert d.startswith(b"P6\n"), f"{p}: not a P6 PPM"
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
    return w, h, d[i:]

def close(a, b, t=30):
    return all(abs(x - y) <= t for x, y in zip(a, b))

def cell(w, h, px, rows, cols, r, c):
    # the grid is centered, square cells; sample the cell center
    sq = min(w // rows, h // cols)
    x0 = (w - cols * sq) / 2.0
    y0 = (h - rows * sq) / 2.0
    x = int(x0 + (c - 0.5) * sq)
    y = int(y0 + (r - 0.5) * sq)
    o = (y * w + x) * 3
    return px[o], px[o+1], px[o+2]

RED = (231, 76, 60)
BLUE = (52, 152, 219)
RAMP_LO = (28, 90, 200)
RAMP_HI = (200, 45, 40)

p1, p2, p3, pr, p_res = sys.argv[1:6]

# (1) the symbol matrix 2 rows x 4 cols: row 1 = a,a,b,b, row 2 = b,b,a,a
w1, h1, x1 = load(p1)
assert (w1, h1) == (1024, 1024), f"plain1 dims {w1}x{h1}"
assert close(cell(w1, h1, x1, 2, 4, 1, 1), RED), f"a reads wrong at (1,1)"
assert close(cell(w1, h1, x1, 2, 4, 1, 3), BLUE), f"b reads wrong at (1,3)"
assert close(cell(w1, h1, x1, 2, 4, 2, 1), BLUE), f"b reads wrong at (2,1)"
assert close(cell(w1, h1, x1, 2, 4, 2, 3), RED), f"a reads wrong at (2,3)"

# (2) the same symbols 3x2 (a list of arrays): the colors kept
w2, h2, x2 = load(p2)
assert (w2, h2) == (1024, 1024), f"plain2 dims {w2}x{h2}"
assert close(cell(w2, h2, x2, 3, 2, 1, 1), RED), "a lost its color"
assert close(cell(w2, h2, x2, 3, 2, 1, 2), BLUE), "b lost its color"
assert close(cell(w2, h2, x2, 3, 2, 2, 1), BLUE), "b lost its color"
assert close(cell(w2, h2, x2, 3, 2, 3, 1), RED), "a lost its color"

# (3) the numeric matrix 2x4: the ramp -- 1 = blue, 8 = red
w3, h3, x3 = load(p3)
assert (w3, h3) == (1024, 1024), f"plain3 dims {w3}x{h3}"
c_lo = cell(w3, h3, x3, 2, 4, 1, 1)   # value 1
c_hi = cell(w3, h3, x3, 2, 4, 2, 4)   # value 8
assert close(c_lo, RAMP_LO), f"value 1 reads {c_lo}, expected {RAMP_LO}"
assert close(c_hi, RAMP_HI), f"value 8 reads {c_hi}, expected {RAMP_HI}"
c_mid = cell(w3, h3, x3, 2, 4, 1, 3)  # value 3: t=2/7, blue-ish but lighter
assert c_mid[0] > c_lo[0] + 20, f"the ramp not proportional at the mid ({c_mid})"

# (4) the reuse mode: the user's 600x600 window reused
wr, hr, xr = load(pr)
assert (wr, hr) == (600, 600), f"reuse dims {wr}x{hr}"
assert close(cell(wr, hr, xr, 2, 2, 1, 1), RED), "a reads wrong in the reused window"
assert close(cell(wr, hr, xr, 2, 2, 1, 2), BLUE), "b reads wrong in the reused window"

# (5) the resize: the matrix redrawn with the new geometry (500x400)
wres, hres, xres = load(p_res)
assert (wres, hres) == (500, 400), f"resize dims {wres}x{hres}"
assert close(cell(wres, hres, xres, 2, 2, 1, 1), RED), "a reads wrong after the resize"
assert close(cell(wres, hres, xres, 2, 2, 1, 2), BLUE), "b reads wrong after the resize"
EOF
then
    echo "PASS: matshow (the palette kept across calls, the ramp proportional, the window reused)"
    exit 0
else
    echo "FAIL: pixel validation"
    exit 1
fi
