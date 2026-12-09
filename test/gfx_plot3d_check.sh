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
# z-height ramp, the explicit-color resolution (a number takes the ramp
# over its own range, an RGB spec passes through, any other term is a
# category taking the stable symbol palette), the /gfx_3d
# command-stream serialization, the dispatch between the two plot3d/4
# forms (the map(Opts) guard), the 3D examination gestures (the drag
# orbit, the wheel distance zoom, the right-click camera reset), and the
# scene's ITEMS in the 3D channel (camera/4's cam='orbit' flag that the
# show()/poll() branch reads; a sphere as one instanced-sphere pt line,
# a wire cube as its 12 ln edges, kinds with no 3D representation
# skipped).  The end-to-end 3D rendering -- the page's WebGL
# instanced-sphere renderer drawing the cloud and the wire cube -- is
# covered by the webasm/headless/test_page.py 3D scenarios.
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
    println(["reset=" ++ to_string(gfx_camera(W2))]),
    % --- the explicit colors: a NUMBER takes the ramp scale over its
    %     own range, an RGB spec (a 3-element list or tuple) passes
    %     straight through, any other term is a category taking the
    %     stable symbol palette (plot3d_color)
    W3 = window(300, 200),
    B = 6,
    Csc = [0.0, 5.0, 10.0],
    Cnums = [ Ci : Ci in Csc, number(Ci) ],
    Cmin = min(Cnums), Cmax = max(Cnums),
    println(["cnums=" ++ to_string(Cnums)]),
    println(["cminmax=" ++ to_string([Cmin, Cmax])]),
    println(["scale_lo=" ++ to_string(plot3d_color(W3, Csc[1], Cmin, Cmax, B))]),
    println(["scale_hi=" ++ to_string(plot3d_color(W3, Csc[3], Cmin, Cmax, B))]),
    println(["scale_flat=" ++ to_string(plot3d_color(W3, 7.0, 0.0, 0.0, B))]),
    println(["rgb_list=" ++ to_string(plot3d_color(W3, [10, 200, 30], 0.0, 0.0, B))]),
    println(["rgb_tuple=" ++ to_string(plot3d_color(W3, {200, 10, 30}, 0.0, 0.0, B))]),
    println(["cat_a=" ++ to_string(plot3d_color(W3, 'a', 0.0, 0.0, B))]),
    println(["cat_b=" ++ to_string(plot3d_color(W3, 'b', 0.0, 0.0, B))]),
    println(["cat_a_again=" ++ to_string(plot3d_color(W3, 'a', 0.0, 0.0, B))]),
    println(["cat_c=" ++ to_string(plot3d_color(W3, 'c', 0.0, 0.0, B))]),
    % --- the cloud the explicit colors build, serialized to the channel.
    %     X = Y = Z = [0, 1, 2]: the center is 1 on every axis, the
    %     largest extent is 2 so Half = 1 and F = 4, and 3 points take
    %     the 0.45 radius; C mixes a category, another category and an
    %     RGB list (no numbers, so the scale range falls back to 0/0)
    W4 = window(300, 200),
    Xe = [0.0, 1.0, 2.0], Ye = [0.0, 1.0, 2.0], Ze = [0.0, 1.0, 2.0],
    [Xc4, Yc4, Zc4, F4, N4] = plot3d_open(W4, Xe, Ye, Ze),
    Sz4 = plot3d_size(N4, new_map()),
    Ce = ['a', 'b', [9, 250, 9]],
    Cn4 = [ Ci : Ci in Ce, number(Ci) ],
    ( Cn4 != [] -> Cmin4 = min(Cn4), Cmax4 = max(Cn4)
    ; Cmin4 = 0.0, Cmax4 = 0.0 ),
    println(["cnums_none=" ++ to_string(Cn4)]),
    Colors4 = [ plot3d_color(W4, Ce[I], Cmin4, Cmax4, B) : I in 1..N4 ],
    Pts4 = [ plot3d_pt_rgb(Xe[I], Ye[I], Ze[I], Xc4, Yc4, Zc4, F4,
                           Colors4[I], Sz4)
             : I in 1..N4 ],
    put(W4, points3d, Pts4),
    println(gfx_3d_text(W4)),
    % --- the clause dispatch: the explicit-colour plot3d/4 must not be
    %     swallowed by the map(Opts)-guarded z-height plot3d/4.  The
    %     loop re-stores the window in the global map before it writes
    %     /gfx_3d (which the native interpreter cannot), so catch that
    %     and read the cloud back out: the categories keep their palette
    %     colors, while the map argument still colors by z
    X5 = [0.0, 1.0, 2.0], Y5 = [0.0, 1.0, 2.0], Z5 = [0.0, 1.0, 2.0],
    catch(plot3d(X5, Y5, Z5, ['a', 'b', 'c'],
                 new_map([interactive = 0])), _E1, true),
    W5 = winexists(),
    Pts5 = W5.get(points3d, []),
    println(["dispatch_c_n=" ++ to_string(Pts5.length)]),
    println(["dispatch_c_rgb=" ++ to_string([P[4] : P in Pts5])]),
    catch(plot3d(X5, Y5, Z5, new_map([interactive = 0])), _E2, true),
    W6 = winexists(),
    Pts6 = W6.get(points3d, []),
    println(["dispatch_o_rgb=" ++ to_string([P[4] : P in Pts6])]),
    % --- items in the 3D channel: camera/3,4 puts cam='orbit' on the
    %     window (the flag the show()/poll() branch reads); a sphere
    %     item becomes one pt line (the page's instanced sphere, radius
    %     = the mesh size x the item scale), a wire cube its 12 ln
    %     edges, and a 'square' has no 3D representation here (the 2D
    %     top view has one) and is skipped
    W7 = window(300, 200),
    camera(W7, 0.0, 0.0, 22.0),
    println(["camflag=" ++ to_string(W7.get(cam))]),
    color(W7, [70, 120, 180]),
    Sph = mesh(W7, 'sphere', 0.5),
    _ = item(W7, Sph, 1.0, 2.0, 3.0),
    color(W7, [110, 110, 110]),
    Cube = mesh(W7, 'wire_cube', 2.0),
    _ = item(W7, Cube, 0.0, 0.0, 0.0),
    color(W7, [200, 30, 90]),
    Sq = mesh(W7, 'square', 1.0),
    _ = item(W7, Sq, 9.0, 9.0, 9.0),
    % a 'poly' item: its Size is the unit-space vertex LIST, so any
    % Size arithmetic on it is a type_error -- the 3D walk must skip
    % it without touching Size (this is how graphics_tour chapter 8
    % crashed the first browser port of the item path)
    color(W7, [30, 200, 250]),
    Pl = mesh(W7, 'poly', [[-0.8, -0.7], [0.8, -0.7], [0.0, 0.9]]),
    _ = item(W7, Pl, 5.0, 5.0, 5.0),
    Itl = gfx_3d_item_lines(W7),
    println(["item_n=" ++ to_string(Itl.length)]),
    println(["item_ln_n=" ++ to_string(length([1 : L in Itl, L[1] == 'l']))]),
    println(["item_sphere=" ++ to_string(Itl[1])]),
    println(gfx_3d_text(W7)),
    % camera_top drops back to the top view: it clears the orbit flag
    % (the show()/poll() branch reads it), so a program that orbited
    % and then asks for the top view is back in the 2D path
    camera_top(W7),
    println(["camflag_top=[" ++ to_string(W7.get(cam)) ++ "]"]).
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
chk "cnums=[0.0,5.0,10.0]"       "the numeric entries of C (the ramp scale range)"
chk "cminmax=[0.0,10.0]"         "the ramp scale range taken from C"
chk "scale_lo=[30,103,203]"      "the scale low end takes the ramp (blue-dominant)"
chk "scale_hi=[213,90,37]"       "the scale high end takes the ramp (red-dominant)"
chk "scale_flat=[100,183,50]"    "a flat C (no range) takes the ramp middle"
chk "rgb_list=[10,200,30]"       "an RGB list passes straight through"
chk "rgb_tuple=[200,10,30]"      "an RGB tuple passes straight through"
chk "cat_a=[231,76,60]"          "the first category takes the first palette hue"
chk "cat_b=[52,152,219]"         "the second category takes the second hue"
chk "cat_a_again=[231,76,60]"    "a repeated category keeps its color (the palette cache)"
chk "cat_c=[46,204,113]"         "the third category takes the third hue"
chk "cnums_none=[]"              "C with no numbers leaves the scale range empty"
chk "pt -4.0 -4.0 -4.0 231 76 60 0.45" "the explicit-colour cloud: the category point"
chk "pt 0.0 0.0 0.0 52 152 219 0.45"   "the explicit-colour cloud: the second category"
chk "pt 4.0 4.0 4.0 9 250 9 0.45"      "the explicit-colour cloud: the RGB point"
chk "dispatch_c_n=3"             "plot3d/4-C builds a cloud (the map(Opts) form did not swallow it)"
chk "dispatch_c_rgb=[231,52,46]" "plot3d/4-C colors by category, not by z"
chk "dispatch_o_rgb=[30,40,210]" "plot3d/4-Opts still colors by z (the guard holds)"
chk "camflag=orbit"              "camera/4 puts cam='orbit' on the window (the show/poll branch)"
chk "item_n=13"                 "items serialize: 1 pt + 12 ln; the square and the poly (a vertex-list Size) skipped"
chk "item_ln_n=12"              "the wire cube stands for its 12 edges"
chk "item_sphere=pt 1.0 2.0 3.0 70 120 180 0.5" "the sphere item: position, color, radius = mesh size x scale"
chk "ln -2.0 -2.0 -2.0 2.0 -2.0 -2.0 110 110 110" "the wire cube's first edge (half-size 2, the registered color)"
chk "cam 0.0 0.0 22.0"          "gfx_3d_text carries the camera line together with the items"
chk "camflag_top=[]"            "camera_top clears the orbit flag (back to the 2D/top-view path)"

# the run itself must be clean: no Picat warning, lint note or error may
# slip past the substring checks above
if grep -qE 'warning|lint:|error|undefined' "$OUT"; then
    echo "  FAIL: the Picat run reported a diagnostic:"
    grep -nE 'warning|lint:|error|undefined' "$OUT" | head -5
    fail=1
else
    echo "  ok: the Picat run is clean (no warning, lint or error)"
fi

rm -f scratch/gfx_plot3d_check.pi "$OUT"
if [ "$fail" -eq 0 ]; then
    echo "PASS: gfx_plot3d_check"
else
    echo "FAIL: gfx_plot3d_check"
    exit 1
fi