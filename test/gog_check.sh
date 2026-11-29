#!/bin/bash
# gog_check.sh -- lib2/gog.pi: compile the three modules (surface,
# surface_gl, gog), run the four exs/gog examples and validate the
# rendered PPMs (bars, the CP label layout, line/point/area, the
# facet sweep).
#
# Usage:
#   ./test/gog_check.sh
#
# Needs python3 (the pixel validation) and the picat binary at
# emu/picat.  The gog pipeline is pure Picat (no display needed); the
# GLX show backend (surface_gl.surface_show) is exercised by
# test/opengl_check.sh (the same GLX path).
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/.."
PICAT="$SRC/emu/picat"
LOG="$SRC/scratch/gog_check"
GOGDIR="$SRC/exs/gog"
mkdir -p "$LOG"

if [ ! -x "$PICAT" ]; then
    echo "FAIL: picat binary not found at $PICAT"
    exit 1
fi
command -v python3 > /dev/null || { echo "FAIL: python3 not on PATH"; exit 1; }

# ---- 1. compile the three modules ----
for M in surface surface_gl gog; do
    PICATPATH="$SRC/lib2" timeout 120 "$PICAT" -c "$SRC/lib2/$M.pi" \
        > "$LOG/$M.clog" 2>&1
    if [ $? -ne 0 ]; then
        echo "FAIL: $M.pi does not compile"
        tail -5 "$LOG/$M.clog"
        exit 1
    fi
done
echo "ok: surface.pi, surface_gl.pi, gog.pi compile"

# ---- 2. run the four examples ----
cd "$GOGDIR"
for E in bars labels lines sweep; do
    case $E in
        bars)   OUT="bars.ppm" ;;
        labels) OUT="labels.ppm" ;;
        lines)  OUT="line.ppm point.ppm area.ppm" ;;
        sweep)  OUT="sweep.ppm" ;;
    esac
    rm -f $OUT
    PICATPATH="$SRC/lib2" timeout 300 "$PICAT" "$GOGDIR/$E.pi" \
        > "$LOG/$E.log" 2>&1
    RC=$?
    if [ $RC -ne 0 ]; then
        echo "FAIL: $E.pi exited with rc=$RC"
        tail -5 "$LOG/$E.log"
        cd "$SRC"
        exit 1
    fi
    for F in $OUT; do
        if [ ! -f "$GOGDIR/$F" ]; then
            echo "FAIL: $E.pi produced no $F"
            cd "$SRC"
            exit 1
        fi
    done
done
cd "$SRC"
echo "ok: bars, labels, lines, sweep render"

# ---- 3. pixel validation ----
if python3 - "$SRC" <<'EOF'
import sys

src = sys.argv[1]

def load(name):
    data = open(f"{src}/exs/gog/{name}.ppm", "rb").read()
    assert data.startswith(b"P6\n"), f"{name}: not a P6 PPM"
    parts = data.split(b"\n", 3)
    w, h = map(int, parts[1].split())
    px = parts[3]
    assert len(px) >= w * h * 3, f"{name}: pixel data short"
    def p(x, y):
        o = (y * w + x) * 3
        return tuple(px[o:o+3])
    return w, h, p

def dark(p, x0, x1, y0, y1, bg=(255, 255, 255)):
    return sum(1 for x in range(x0, x1) for y in range(y0, y1)
               if p(x, y) != bg)

# bars: white background, steel bars, a grey grid, the title
w, h, p = load("bars")
assert p(10, 150) == (255, 255, 255), f"bars bg: {p(10, 150)}"
assert dark(p, 150, 500, 2, 26) > 100, "bars: no title"
assert dark(p, 60, 630, 30, 371, (255, 255, 255)) > 5000, "bars: empty plot"
steel = sum(1 for x in range(0, w, 3) for y in range(0, h, 3)
            if p(x, y) == (70, 120, 180))
assert steel > 200, f"bars: steel bar pixels {steel}"

# labels: the CP layout -- horizontal AND rotated labels, no overlap
w, h, p = load("labels")
dg = (64, 64, 64)
below = sum(1 for x in range(0, w) for y in range(255, h) if p(x, y) == dg)
assert below > 1000, f"labels: tick labels below axis {below}"
tall = sum(1 for x in range(0, w) for y in range(300, 385) if p(x, y) == dg)
assert tall > 200, f"labels: no rotated labels {tall}"

# line/point/area: three plots with the title and the series
for name in ["line", "point", "area"]:
    w, h, p = load(name)
    assert p(5, 5) == (255, 255, 255), f"{name} bg: {p(5, 5)}"
    assert dark(p, 150, 500, 2, 26) > 100, f"{name}: no title"
    assert dark(p, 60, 630, 30, 370) > 500, f"{name}: empty plot"

# sweep: two facet panels, blue (fast) and red (slow) tiles
w, h, p = load("sweep")
assert p(5, 150) == (255, 255, 255), f"sweep bg: {p(5, 150)}"
assert dark(p, 150, 500, 2, 26) > 100, "sweep: no title"
assert dark(p, 150, 500, 28, 46) > 20, "sweep: no facet subtitles"
blue = sum(1 for x in range(0, w, 4) for y in range(0, h, 4)
           if p(x, y)[2] > 150 and p(x, y)[0] < 100)
red = sum(1 for x in range(0, w, 4) for y in range(0, h, 4)
          if p(x, y)[0] > 150 and p(x, y)[2] < 100)
assert blue > 50, f"sweep: blue tiles {blue}"
assert red > 50, f"sweep: red tiles {red}"
EOF
then
    echo "PASS: gog (surface + surface_gl + gog compile, 4 examples, pixels)"
    exit 0
else
    echo "FAIL: pixel validation"
    exit 1
fi
