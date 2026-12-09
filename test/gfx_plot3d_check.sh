#!/bin/bash
# test/gfx_plot3d_check.sh -- the gfx_web 3D check (camera + plot3d +
# the /gfx_3d channel + the 3D examination gestures).
#
# The webasm graphics backend (lib2/gfx_web.pi) implements the 3D orbit
# camera + the one-call 3D point plot (plot3d) + the 3D scene examination
# that graphics.pi provides natively through the OpenGL pipeline (gl3d).
# This check exercises the Picat-side 3D logic directly (the native
# interpreter loads gfx_web from lib2): the orbit camera set/get, the
# plot3d data normalization into the world box, the sphere sizing and the
# z-height ramp, the /gfx_3d command-stream serialization, and the 3D
# examination gestures (the drag orbit, the wheel distance zoom, the
# right-click camera reset).  The end-to-end 3D rendering -- the page's
# WebGL instanced-sphere renderer drawing the cloud -- is covered by the
# webasm/headless/test_page.py 3D scenario.
#
# Usage: bash test/gfx_plot3d_check.sh   (PICAT=... to pick the interpreter)
set -e
cd "$(dirname "$0")/.."
PICAT="${PICAT:-picat}"
export PICATPATH="lib:lib2"
OUT="scratch/gfx_plot3d_check.out"
mkdir -p scratch

cat > scratch/gfx_plot3d_check.pi <<'EOF'
import gfx_web.
main =>
    % --- the foundation: the camera, the normalization, the size, the ramp
    Win = window(300, 200),
    gfx_set_camera(Win, 30.0, 20.0, 22.0),
    println(["cam=" ++ to_string(gfx_camera(Win))]),
    X = [0.0, 1.0, 2.0], Yl = [0.0, 1.0, 2.0], Zl0 = [0.0, 1.0, 2.0],
    [Xc, Yc, Zc, F, N] = plot3d_open(Win, X, Yl, Zl0),
    println(["open=" ++ to_string([Xc, Yc, Zc, F, N])]),
    println(["mode3d=" ++ to_string(Win.get(mode3d))]),
    println(["size10=" ++ to_string(plot3d_size(10, new_map()))]),
    println(["size600=" ++ to_string(plot3d_size(600, new_map()))]),
    println(["ramp0=" ++ to_string(plot3d_ramp(0.0))]),
    println(["ramp05=" ++ to_string(plot3d_ramp(0.5))]),
    println(["ramp1=" ++ to_string(plot3d_ramp(1.0))]),
    % --- the data side: a cloud (z extent 4 is the largest) + the text
    W2 = window(300, 200),
    Xa = [0.0, 1.0, 2.0], Ya = [0.0, 1.0, 2.0], Za = [0.0, 2.0, 4.0],
    [Xc2, Yc2, Zc2, F2, N2] = plot3d_open(W2, Xa, Ya, Za),
    Sz = plot3d_size(N2, new_map()),
    Zmin = min(Za), Zmax = max(Za), Zr = Zmax - Zmin,
    Pts = [ plot3d_pt(Xa[I], Ya[I], Za[I], Xc2, Yc2, Zc2, F2, Zmin, Zr, Sz)
            : I in 1..N2 ],
    put(W2, points3d, Pts),
    println(gfx_3d_text(W2)),
    % --- the gestures: the orbit, the zoom, the reset
    gfx_apply3d(W2, [100, 100, 1, 0, 0, 0, 0, 0]),
    gfx_apply3d(W2, [120, 90, 1, 0, 0, 0, 0, 0]),
    println(["orbit=" ++ to_string(gfx_camera(W2))]),
    gfx_apply3d(W2, [120, 90, 0, -100, 0, 0, 0, 0]),
    println(["zoom=" ++ to_string(W2.get(dist))]),
    gfx_apply3d(W2, [120, 90, 0, -100, 0, 0, 1, 3]),
    println(["reset=" ++ to_string(gfx_camera(W2))]).
EOF

echo "gfx_plot3d_check:"
fail=0
"$PICAT" scratch/gfx_plot3d_check.pi > "$OUT" 2>&1

chk() {  # chk <substring> <description>
    if grep -qF "$1" "$OUT"; then
        echo "  ok: $2"
    else
        echo "  FAIL: $2 (expected a line containing '$1')"
        fail=1
    fi
}
chk "cam=[30.0,20.0,22.0]"       "the orbit camera set/get"
chk "open=[1.0,1.0,1.0,4.0,3]"   "the plot3d normalization (center, scale, count)"
chk "mode3d=1"                   "plot3d_open sets the 3D mode flag"
chk "size10=0.45"                "the sphere size for a small cloud"
chk "size600=0.2"                "the sphere size for a dense cloud"
chk "ramp0=[30,60,200]"          "the ramp low end (blue)"
chk "ramp05=[40,180,60]"         "the ramp middle (green)"
chk "ramp1=[210,40,40]"          "the ramp high end (red)"
chk "cam 30.0 20.0 22.0"         "the /gfx_3d camera line"
chk "pt -2.0 -2.0 -4.0 30 60 200 0.45" "the first cloud point (normalized + ramp + radius)"
chk "pt 2.0 2.0 4.0 210 40 40 0.45"    "the last cloud point"
chk "orbit=[40.0,15.0,22.0]"     "the drag orbit (yaw +10, pitch -5)"
chk "zoom=19.8"                  "the wheel distance zoom (22 x 0.9)"
chk "reset=[30.0,20.0,19.8]"     "the right-click camera reset (30, 20, the dist)"

rm -f scratch/gfx_plot3d_check.pi "$OUT"
if [ "$fail" -eq 0 ]; then
    echo "PASS: gfx_plot3d_check"
else
    echo "FAIL: gfx_plot3d_check"
    exit 1
fi