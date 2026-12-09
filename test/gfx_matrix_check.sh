#!/bin/bash
# test/gfx_matrix_check.sh -- the gfx_web matrix check (the matrix
# display API on the 2D/top-view path).
#
# lib2/gfx_web.pi implements matrix/1,2, which graphics.pi draws as one
# quad per cell in the 3D scene.  Here the same layout is emitted as
# filled rect commands on the 2D canvas, because that is what a program
# showing a matrix actually displays -- a heatmap, read straight off,
# from above.  The primitive REPLACES the one at the current z layer
# rather than adding to it, which is what lets an animation call
# matrix() every frame with a fresh grid.
#
# The geometry is graphics.pi's draw_matrix_prim, cell for cell: the
# cell size is the larger of the two integer divisions of the window by
# the row and column counts, the grid is centred, the first matrix row
# is the TOP row (the scene is y-up, so it takes the largest y), and a
# cell is a square of side C - 2*Gap centred on its midpoint -- the
# native draws half-sizes, this emits the full side.  Numeric cells take
# the 3-stop ramp over the matrix's numeric range (blue at the low end,
# near-white at the middle, red at the high end); any other term takes a
# stable palette color, cached on the window, so the same symbol keeps
# its color across cells.
#
# This check exercises the Picat side directly (the native interpreter
# loads gfx_web from lib2): the layout arithmetic, the ragged-row and
# empty-row handling, the ramp endpoints and its flat-range fallback,
# the symbol palette and its cache, the Gap threshold, the
# replace-at-z-layer rule, and the public matrix/1,2 up to the point
# where it hands the frame to the page.  The end-to-end rendering -- the
# page filling the cells on the 2D canvas -- is covered by the
# webasm/headless/test_page.py gfxmatrix scenario.
#
# TWO THINGS THIS CHECK WORKS AROUND, both learned the hard way:
#
#   matrix/2 ends by emitting the frame to /gfx_frame, and the native
#   interpreter cannot write to / (permission_error on open).  The scene
#   store happens BEFORE the emit, so wrapping the call in catch/3 and
#   then reading the window back still exercises the whole primitive;
#   the emit itself is what the page scenario covers.
#
#   The catch handler must be `true`, not a bare atom.  Picat reads an
#   unbound atom in a goal position as a call to that atom as a 0-arity
#   predicate, so `catch(matrix(M), _, done)` fails with "Undefined
#   procedure: done/0" -- and the diagnostic points at the matrix call,
#   not at the handler, which is what makes it look like the import is
#   broken when it is not.
#
# Usage: bash test/gfx_matrix_check.sh   (PICAT=... to pick the interpreter)
set -e
cd "$(dirname "$0")/.."
PICAT="${PICAT:-picat}"
export PICATPATH="lib:lib2"
OUT="scratch/gfx_matrix_check.out"
mkdir -p scratch

cat > scratch/gfx_matrix_check.pi <<'EOF'
import gfx_web.

% one case: put the matrix prim straight into the scene and serialize.
% The prim carries the zlayer and ord that add_prim/2 would have put on
% it, so the emitter sees exactly what matrix/2 builds.
show_case(W, M) =>
    put(W, scene, [new_map([kind = 'matrix', zlayer = 0.0, ord = 1,
                            m = M])]),
    println(gfx_frame_text(W)).

main =>
    % --- the layout: a 300x200 window holding a 2x3 grid.
    % C = max(1, min(floor(300/2), floor(200/3))) = min(150, 66) = 66,
    % X0 = (300 - 3*66)/2 = 51, Y0 = (200 - 2*66)/2 = 34, Gap = 1
    % (C >= 16), side = 66 - 2 = 64.  Cell (R,J) sits at
    % (51 + (J-0.5)*66, 34 + (3-R)*66): the FIRST matrix row is the top
    % row, so R=1 takes the largest y (the scene is y-up).
    W = window(300, 200),
    println("--- 300x200, 2x3 ---"),
    show_case(W, [[1, 2, 3], [4, 5, 6]]),
    println(["cols=" ++ to_string(gfx_mat_cols([[1, 2, 3], [4, 5, 6]],
                                               1, 2, 0))]),
    println(["range=" ++ to_string(gfx_mat_range([[1, 2, 3], [4, 5, 6]],
                                                 2))]),
    % --- the ramp: blue at the low end, near-white at the middle, red
    %     at the high end, and the flat-range fallback (Max =< Min puts
    %     everything at mid-ramp rather than dividing by zero)
    println(["ramp_lo=" ++ to_string(gfx_mat_ramp(1, 1, 6))]),
    println(["ramp_mid=" ++ to_string(gfx_mat_ramp(3.5, 1, 6))]),
    println(["ramp_hi=" ++ to_string(gfx_mat_ramp(6, 1, 6))]),
    println(["ramp_flat=" ++ to_string(gfx_mat_ramp(3, 4, 4))]),
    % --- ragged rows: the column count is the WIDEST row, and a short
    %     row contributes only the cells it has (no padding)
    println("--- ragged [[1,2,3],[4,5],[6]] ---"),
    show_case(W, [[1, 2, 3], [4, 5], [6]]),
    println(["cols_ragged=" ++ to_string(gfx_mat_cols([[1, 2, 3], [4, 5],
                                                       [6]], 1, 3, 0))]),
    % --- a matrix with no numbers at all: the range is [0, 0] and every
    %     cell takes a palette color, the first four base hues
    println("--- symbols only ---"),
    show_case(W, [[a, b], [c, d]]),
    println(["range_no_numbers=" ++ to_string(gfx_mat_range([[a, b], [c, d]],
                                                            2))]),
    % --- the palette cache: the same symbol in three cells keeps ONE
    %     color, and a second symbol gets the next hue.  This only holds
    %     because put/3 mutates a bound map in place, so the cache
    %     carries from cell to cell within the frame
    W2 = window(300, 200),
    println("--- [[a,a],[a,b]] ---"),
    show_case(W2, [[a, a], [a, b]]),
    % --- the Gap threshold: a cell smaller than 16 px gets no gap, so
    %     the cells tile edge to edge
    W3 = window(30, 30),
    println("--- 30x30, 2x2: C=15 so Gap=0 ---"),
    show_case(W3, [[1, 2], [3, 4]]),
    % --- the public matrix/1,2.  It emits to /gfx_frame, which the
    %     native cannot write, so the emit fails; the scene store is
    %     before it, so the prim is there to inspect.  The handler is
    %     `true`, not a bare atom -- see the header note.  window() is
    %     called first because every window/2 above replaced the active
    %     one, and matrix/2 picks up whichever window is up
    _ = window(300, 200),
    catch(matrix([[1, 2], [3, 4]]), _, true),
    Wd = winexists(),
    Sd = Wd.get(scene),
    Pd = Sd[1],
    println(["api_scene_len=" ++ to_string(Sd.length)
             ++ " kind=" ++ to_string(Pd.get(kind))
             ++ " zlayer=" ++ to_string(Pd.get(zlayer))]),
    % matrix/2 reaches the window through window(Title), which -- as in
    % graphics.pi -- REUSES the window already up instead of building a
    % new one, so the 300x200 above survives and the grid is laid out on
    % it rather than on the 640x480 default
    println(["api_window=" ++ to_string(round(Wd.get(w))) ++ "x"
             ++ to_string(round(Wd.get(h)))]),
    println("--- api frame ---"),
    println(gfx_frame_text(Wd)),
    % --- the replace-at-z-layer rule: a second matrix() REPLACES the
    %     first rather than stacking, which is what lets an animation
    %     redraw the grid every frame
    catch(matrix([[9, 8], [7, 6]]), _, true),
    Wd2 = winexists(),
    println(["api_scene_len_after_second="
             ++ to_string(Wd2.get(scene).length)]),
    println("--- api frame after the second ---"),
    println(gfx_frame_text(Wd2)).
EOF

echo "gfx_matrix_check:"
fail=0
"$PICAT" scratch/gfx_matrix_check.pi > "$OUT" 2>&1

chk() {  # chk <substring> <description>
    if grep -qF "$1" "$OUT"; then
        echo "  ok: $2"
    else
        echo "  FAIL: $2 (expected a line containing '$1')"
        fail=1
    fi
}

# the layout arithmetic, checked cell by cell against the native formula
chk "rect 84.0 133.0 64.0 64.0 28 90 200 0.0"  "cell (1,1): top-left, blue at the low end"
chk "rect 150.0 133.0 64.0 64.0 114 151 217 0.0" "cell (1,2): mid-ramp"
chk "rect 216.0 133.0 64.0 64.0 199 212 234 0.0" "cell (1,3)"
chk "rect 84.0 67.0 64.0 64.0 234 203 202 0.0" "cell (2,1): the SECOND matrix row is below the first"
chk "rect 216.0 67.0 64.0 64.0 200 45 40 0.0"  "cell (2,3): red at the high end"
chk "cols=3"          "the column count is the widest row"
chk "range=[1,6]"     "the ramp range is the min/max of the numeric cells"

# the ramp endpoints and the fallback
chk "ramp_lo=[28,90,200]"   "the ramp starts blue"
chk "ramp_mid=[242,242,242]" "the ramp is near-white at the middle"
chk "ramp_hi=[200,45,40]"   "the ramp ends red"
chk "ramp_flat=[242,242,242]" "a flat range (Max =< Min) puts everything at mid-ramp"

# ragged rows
chk "cols_ragged=3"    "a ragged matrix is laid out for its widest row"
chk "rect 84.0 34.0 64.0 64.0 200 45 40 0.0" "the short last row contributes only its own cell"

# symbols and the palette cache
chk "range_no_numbers=[0,0]" "a matrix with no numbers gets the [0,0] range"
chk "rect 100.0 150.0 98.0 98.0 231 76 60 0.0" "the first symbol takes the first base hue"
chk "rect 200.0 50.0 98.0 98.0 241 196 15 0.0" "the fourth symbol takes the fourth base hue"
chk "rect 200.0 150.0 98.0 98.0 231 76 60 0.0" "the same symbol in another cell keeps its color"
chk "rect 200.0 50.0 98.0 98.0 52 152 219 0.0" "a second symbol gets the next hue"

# the Gap threshold
chk "rect 7.5 22.5 15.0 15.0 28 90 200 0.0" "a cell under 16 px tiles with no gap"

# the public predicate and the replace rule
chk "api_scene_len=1 kind=matrix zlayer=0.0" "matrix/1 stores a matrix prim on the active window"
chk "api_window=300x200" "matrix/2 REUSES the window already up rather than windowing the default size"
chk "rect 100.0 150.0 98.0 98.0 28 90 200 0.0" "the grid is laid out on the reused window"
chk "api_scene_len_after_second=1" "a second matrix() REPLACES the one at the same z layer"
chk "rect 100.0 150.0 98.0 98.0 200 45 40 0.0" "the replacement grid is the new one, not the old"

# the run itself must be clean: no Picat warning, lint note or error may
# slip past the substring checks above
if grep -qE 'warning|lint:|error|undefined' "$OUT"; then
    echo "  FAIL: the Picat run reported a diagnostic:"
    grep -nE 'warning|lint:|error|undefined' "$OUT" | head -5
    fail=1
else
    echo "  ok: the Picat run is clean (no warning, lint or error)"
fi

rm -f scratch/gfx_matrix_check.pi "$OUT"
if [ "$fail" -eq 0 ]; then
    echo "PASS: gfx_matrix_check"
else
    echo "FAIL: gfx_matrix_check"
    exit 1
fi