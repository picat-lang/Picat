#!/bin/bash
# test/gfx_meshitem_check.sh -- the gfx_web mesh/item check (the
# lower-level primitive family on the 2D/top-view path).
#
# lib2/gfx_web.pi implements the mesh/item primitive family that
# graphics.pi draws through the OpenGL pipeline (gl3d display lists).
# mesh() compiles a shape with the current color baked in and returns an
# integer id; item() places an instance in the scene.  The top view looks
# straight down the z axis, so an item is expanded at serialization time
# into the 2D command its mesh stands for: a 'disc' (and a 'sphere',
# whose silhouette from above is its equator) is a disc of radius
# Size*S, a 'square' is the square spanning [-Size, Size] scaled by S and
# turned by A, a 'poly' is its unit-space vertex pairs scaled by S and
# turned by A, and a 'wire_cube' is the square outline -- the top view of
# the native mesh (two z-squares walked around the perimeter plus the
# four vertical edges) is four line segments, because the two squares
# coincide from above and the verticals collapse to the corners.  The
# expansion happens when the scene is serialized, never when the item is
# added, because an animation mutates the item map's rotation every frame
# and re-serializes.
#
# This check exercises the Picat side directly (the native interpreter
# loads gfx_web from lib2): the mesh registry and its id counting, the
# color baking, all five mesh kinds, the scale and the z-rotation, the
# per-frame mutation, the id-first and window-first item forms, and the
# explicit-window state family (color/width/setz/clear/winsize/winclose)
# that the frame-loop animations use.  The end-to-end rendering -- the
# page filling the polygon on the 2D canvas -- is covered by the
# webasm/headless/test_page.py gfxmesh scenario.
#
# Usage: bash test/gfx_meshitem_check.sh   (PICAT=... to pick the interpreter)
set -e
cd "$(dirname "$0")/.."
PICAT="${PICAT:-picat}"
export PICATPATH="lib:lib2"
OUT="scratch/gfx_meshitem_check.out"
mkdir -p scratch

cat > scratch/gfx_meshitem_check.pi <<'EOF'
import gfx_web.
main =>
    % --- the mesh registry: the ids count up from 1 and the CURRENT
    %     color bakes into each mesh
    Win = window(300, 200),
    color(Win, [231, 76, 60]),
    Face = mesh(Win, 'disc', 1.0),
    Mark = mesh(Win, 'square', 1.0),
    Hand = mesh(Win, 'poly', [[0.0, -0.1], [1.0, 0.0], [0.0, 0.1]]),
    Ball = mesh(Win, 'sphere', 1.0),
    println(["ids=" ++ to_string([Face, Mark, Hand, Ball])]),
    println(["winsize=" ++ to_string(winsize(Win))]),
    % --- the four kinds: a disc (r = Size*S = 50), a square (the four
    %     corners of the +-4 box at (20,20), unrotated), a poly hand
    %     turned 90 deg counterclockwise about (100,100) at scale 40,
    %     and a sphere seen from above (a disc of r = 10)
    _ = item(Win, Face, 100.0, 100.0, 0.0, 50.0),
    _ = item(Win, Mark, 20.0, 20.0, 0.0, 4.0),
    H = item(Win, Hand, 100.0, 100.0, 0.0, 40.0, 90.0),
    _ = item(Win, Ball, 200.0, 100.0, 0.0, 10.0),
    println("--- frame a=90 ---"),
    println(gfx_frame_text(Win)),
    % --- the animation pattern: a clock puts a new rotation on a hand
    %     every frame and re-serializes; the same item map, a new shape
    put(H, a, 0.0),
    println("--- frame a=0 ---"),
    println(gfx_frame_text(Win)),
    % --- the id-first (bare) style, used CONSISTENTLY.  The global map
    %     keeps a deep copy of the window, so the bare mesh/2 and the
    %     bare color() each re-store the registered window and the later
    %     item() sees the mesh registry and the color; mixing a
    %     window-first mesh(W2, ...) with an id-first item() would not,
    %     because window() hands back the earlier snapshot
    _ = window(300, 200),
    color([204, 0, 0]),
    D = mesh('disc', 2.0),
    _ = item(D, 10.0, 10.0, 0.0),
    _ = item(D, 20.0, 20.0, 0.0, 3.0),
    Wg = winexists(),
    println("--- id-first ---"),
    println(gfx_frame_text(Wg)),
    % --- the wire cube: the top view of the native mesh (two z-squares
    %     walked around the perimeter plus the four vertical edges) is
    %     the square outline, four line segments at the window's current
    %     line width, scaled by S and turned by A
    W4 = window(300, 200),
    color(W4, [46, 204, 113]),
    width(W4, 2),
    Cube = mesh(W4, 'wire_cube', 10.0),
    _ = item(W4, Cube, 100.0, 100.0, 0.0, 1.0, 0.0),
    println("--- wire a=0 s=1 ---"),
    println(gfx_frame_text(W4)),
    W5 = window(300, 200),
    color(W5, [230, 126, 34]),
    Cube2 = mesh(W5, 'wire_cube', 10.0),
    _ = item(W5, Cube2, 100.0, 100.0, 0.0, 2.0, 0.0),
    println("--- wire a=0 s=2 ---"),
    println(gfx_frame_text(W5)),
    W6 = window(300, 200),
    color(W6, [52, 152, 219]),
    Cube3 = mesh(W6, 'wire_cube', 10.0),
    _ = item(W6, Cube3, 100.0, 100.0, 0.0, 1.0, 45.0),
    println("--- wire a=45 ---"),
    println(gfx_frame_text(W6)),
    % --- the explicit-window state family the animations drive, and
    %     clearwindow: the scene clear that clear(Win) cannot be, since
    %     clear/1 is the builtin that empties a map.  It empties the
    %     scene and leaves the rest of the window state alone
    W3 = window(300, 200),
    setz(W3, 5.0),
    width(W3, 3),
    add_prim(W3, new_map([kind = 'rect', cr = 1, cg = 2, cb = 3,
                          x = 1.0, y = 1.0, w = 2.0, h = 2.0])),
    println(["zcur=" ++ to_string(W3.get(zcur))]),
    println(["lw=" ++ to_string(W3.get(lw))]),
    println(["scene_before=" ++ to_string(W3.get(scene).length)]),
    clearwindow(W3),
    println(["scene_after=" ++ to_string(W3.get(scene).length)]),
    println(["zcur_kept=" ++ to_string(W3.get(zcur, -1))]),
    println(["w_kept=" ++ to_string(W3.get(w, -1))]),
    % and the bare form (clearwindow/0 -> clear/0, which is not a builtin)
    rect(50.0, 50.0, 4.0, 4.0),
    println(["bare_before=" ++ to_string(winexists().get(scene).length)]),
    clearwindow(),
    println(["bare_after=" ++ to_string(winexists().get(scene).length)]),
    winclose(W3),
    println(["after_close=" ++ to_string(winexists())]).
EOF

echo "gfx_meshitem_check:"
fail=0
"$PICAT" scratch/gfx_meshitem_check.pi > "$OUT" 2>&1

chk() {  # chk <substring> <description>
    if grep -qF "$1" "$OUT"; then
        echo "  ok: $2"
    else
        echo "  FAIL: $2 (expected a line containing '$1')"
        fail=1
    fi
}
chkcount() {  # chkcount <substring> <expected count> <description>
    n=$(grep -cF "$1" "$OUT")
    if [ "$n" -eq "$2" ]; then
        echo "  ok: $3"
    else
        echo "  FAIL: $3 (expected $2 lines containing '$1', got $n)"
        fail=1
    fi
}
chk "ids=[1,2,3,4]"              "the mesh ids count up from 1"
chk "winsize=[300.0,200.0]"         "the explicit-window winsize/1"
chk "disc 100.0 100.0 50.0 231 76 60 0.0" "a disc item: the radius is Size*S and the color baked in"
chk "poly 231 76 60 0.0 4 16.0 16.0 24.0 16.0 24.0 24.0 16.0 24.0" "a square item: the four corners of the scaled box, unrotated"
chk "poly 231 76 60 0.0 3 104.0 100.0 100.0 140.0 96.0 100.0" "a poly item turned 90 deg CCW (the clock hand at 12)"
chk "disc 200.0 100.0 10.0 231 76 60 0.0" "a sphere item seen from above: its silhouette disc"
chk "poly 231 76 60 0.0 3 100.0 96.0 140.0 100.0 100.0 104.0" "mutating the item's rotation re-shapes it on re-serialize"
chk "disc 10.0 10.0 2.0 204 0 0 0.0" "the id-first item/4 defaults the scale to 1 (r = 2)"
chk "disc 20.0 20.0 6.0 204 0 0 0.0" "the id-first item/5 takes the scale (r = 6)"
chk "line 90.0 90.0 110.0 90.0 2 46 204 113 0.0" "a wire_cube item: the first side of the square outline, at the window's line width"
chk "line 110.0 90.0 110.0 110.0 2 46 204 113 0.0" "a wire_cube item: the second side"
chk "line 110.0 110.0 90.0 110.0 2 46 204 113 0.0" "a wire_cube item: the third side"
chk "line 90.0 110.0 90.0 90.0 2 46 204 113 0.0" "a wire_cube item: the fourth side, closed back onto the first"
chk "line 80.0 80.0 120.0 80.0 1 230 126 34 0.0" "a wire_cube item scales by S (Size 10, S 2 -> a +-20 box)"
chk "line 80.0 120.0 80.0 80.0 1 230 126 34 0.0" "a wire_cube item's closing side, scaled too"
chkcount "52 152 219" 4             "a turned wire_cube still emits exactly four sides"
chk "zcur=5.0"                   "setz/1 sets the z layer"
chk "lw=3"                       "width/1 sets the line width"
chk "scene_before=1"             "a prim lands in the scene"
chk "scene_after=0"              "clearwindow/1 empties the scene"
chk "zcur_kept=5.0"              "clearwindow/1 leaves the z layer alone"
chk "w_kept=300.0"               "clearwindow/1 leaves the window geometry alone"
chk "bare_before=1"              "the bare rect lands in the registered window"
chk "bare_after=0"               "clearwindow/0 empties the registered scene"
chk "after_close=0"              "winclose/1 clears the active window"

# the run itself must be clean: no Picat warning, lint note or error may
# slip past the substring checks above
if grep -qE 'warning|lint:|error|undefined' "$OUT"; then
    echo "  FAIL: the Picat run reported a diagnostic:"
    grep -nE 'warning|lint:|error|undefined' "$OUT" | head -5
    fail=1
else
    echo "  ok: the Picat run is clean (no warning, lint or error)"
fi

rm -f scratch/gfx_meshitem_check.pi "$OUT"
if [ "$fail" -eq 0 ]; then
    echo "PASS: gfx_meshitem_check"
else
    echo "FAIL: gfx_meshitem_check"
    exit 1
fi