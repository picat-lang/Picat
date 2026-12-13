#!/bin/bash
# test/gfx_events_check.sh -- the gfx_web application-level event API:
# take_events/0,1, the view region and the canvas->scene conversion they
# are built on, and dump's no-window path.
#
# take_events(Win) hands back the click events seen since the last take,
# in the shape graphics.pi does -- a list of maps with kind/x/y, the
# position in y-up WINDOW pixels, which is what a scene draws in.  The
# native drains a queue gl3d_poll filled from the X event stream; the
# page publishes a state SNAPSHOT (one click's position plus a monotonic
# counter), so a take reports at most the latest click.
#
# The canvas the page draws on is NOT the window: it maps the view region
# onto the pane with a uniform scale, centred and y-flipped.  Every click
# therefore arrives in canvas pixels and has to come back out through the
# inverse of that mapping -- gfx_canvas_to_scene, which shares its source
# of truth (gfx_view_region) with gfx_render_view, so the two cannot
# drift apart.
#
# The counter is primed on the first take: the page's click counter
# persists across runs while a fresh interpreter resets the Win, so a
# click left over from an earlier run would otherwise look like one that
# just happened.  gfx_prime does the same up front for examine2d; this is
# the safety net for programs that never call it.
#
# This check drives gfx_take_at directly with a fabricated /gfx_events
# snapshot, because the native interpreter cannot read / (the snapshot
# only exists in the browser).  It drives gfx_click_at -- the click
# check wait_click runs on the same baseline -- the same way: the first
# check primes, a right-click (button 3) is skipped as the autofit
# gesture, a left click reports the scene position, and the two
# consumers cannot double-report one click.  The end-to-end path -- a
# real click reaching a running program -- belongs to the webasm/headless
# test suite, as does dump/1,2 (the page renders the scene; there is no
# back buffer to read natively).
#
# Usage: bash test/gfx_events_check.sh   (PICAT=... to pick the interpreter)
set -e
cd "$(dirname "$0")/.."
PICAT="${PICAT:-picat}"
export PICATPATH="lib:lib2"
OUT="scratch/gfx_events_check.out"
mkdir -p scratch

cat > scratch/gfx_events_check.pi <<'EOF'
import gfx_web.

% a fabricated /gfx_events snapshot, one field per line in the order the
% page writes them: mouseX mouseY buttons wheel keySeq lastKey clickSeq
% clickBtn clickX clickY
snap(Seq, CX, CY) = Ls =>
    Ls = ["10", "20", "0", "0", "0", "0", to_string(Seq), "1",
          to_string(CX), to_string(CY)].

% the same snapshot with an explicit button (1 left, 3 right)
snap_b(Seq, CX, CY, Btn) = Ls =>
    Ls = ["10", "20", "0", "0", "0", "0", to_string(Seq), to_string(Btn),
          to_string(CX), to_string(CY)].

main =>
    % --- the view region: a plain window shows its own box, unpanned and
    %     unzoomed, and the base width is the box width
    W = window(300, 200),
    V = gfx_view_region(W),
    println(["view_plain=" ++ to_string(V)]),
    % a pan and a zoom move and scale it (the autofit box is off)
    put(W, panx, 10.0), put(W, pany, 5.0), put(W, zoomf, 2.0),
    println(["view_zoom=" ++ to_string(gfx_view_region(W))]),
    put(W, panx, 0.0), put(W, pany, 0.0), put(W, zoomf, 1.0),

    % --- the conversion.  The default canvas is 640x480 (no /gfx_canvas
    %     under the native interpreter), so for a 300x200 window the page
    %     scales by min(640/300, 480/200) = 2.1333, centres it horizontally
    %     (the letterboxing is vertical) and flips y
    C0 = gfx_canvas(),
    println(["canvas=" ++ to_string(C0)]),
    % the scene's own corners: the top-left maps to the top of the scene
    % box and the bottom-right to its lower-right corner
    S = min(C0[1] / 300.0, C0[2] / 200.0),
    Oy = (C0[2] - 200.0 * S) / 2.0,
    A = gfx_canvas_to_scene(W, 0.0, Oy),
    B = gfx_canvas_to_scene(W, C0[1], Oy + 200.0 * S),
    println(["corner_tl=" ++ to_string([round(A[1] * 1000) / 1000,
                                        round(A[2] * 1000) / 1000])]),
    println(["corner_br=" ++ to_string([round(B[1] * 1000) / 1000,
                                        round(B[2] * 1000) / 1000])]),
    % and the centre of the scene box lands on the centre of the canvas
    M = gfx_canvas_to_scene(W, C0[1] / 2.0, Oy + 100.0 * S),
    println(["centre=" ++ to_string([round(M[1] * 1000) / 1000,
                                     round(M[2] * 1000) / 1000])]),

    % --- take_events: the FIRST take only primes (the page's counter
    %     outlives the run), an unchanged counter reports nothing, and a
    %     new one reports the click in window pixels
    P = winexists(),
    E1 = gfx_take_at(P, snap(7, 100, 100)),
    println(["prime=" ++ to_string([E1.length, P.get(take_primed),
                                    P.get(take_clickseq)])]),
    E2 = gfx_take_at(P, snap(7, 100, 100)),
    println(["same_seq=" ++ to_string(E2.length)]),
    E3 = gfx_take_at(P, snap(8, 100, 100)),
    println(["new_seq=" ++ to_string([E3.length, E3[1].get(kind)])]),
    % the reported position is the canvas point converted back
    X = E3[1].get(x), Y = E3[1].get(y),
    println(["click_xy=" ++ to_string([round(X * 1000) / 1000,
                                       round(Y * 1000) / 1000])]),
    % the counter moved on, so the next identical snapshot is quiet again
    E4 = gfx_take_at(P, snap(8, 100, 100)),
    println(["after=" ++ to_string(E4.length)]),

    % --- wait_click's click check (gfx_click_at), on the SAME baseline
    %     take_events reads: the first check only primes, an unchanged
    %     counter reports nothing, a right-click (button 3) is the
    %     autofit gesture and is skipped (the counter consumed, nothing
    %     reported), and a left click reports the canvas point converted
    %     to scene pixels into the state array R
    Q = window(300, 200),
    R = new_array(4),
    R[1] := 0, R[2] := 0, R[3] := 0, R[4] := 0,
    gfx_click_at(Q, snap_b(7, 100, 100, 1), R),
    println(["wc_prime=" ++ to_string([R[1], Q.get(take_primed),
                                       Q.get(take_clickseq)])]),
    gfx_click_at(Q, snap_b(7, 100, 100, 1), R),
    println(["wc_same=" ++ to_string(R[1])]),
    gfx_click_at(Q, snap_b(8, 100, 100, 3), R),
    println(["wc_right=" ++ to_string([R[1], Q.get(take_clickseq)])]),
    gfx_click_at(Q, snap_b(9, 100, 100, 1), R),
    println(["wc_left=" ++ to_string([R[1],
                                      round(R[2] * 1000) / 1000,
                                      round(R[3] * 1000) / 1000])]),
    % the baseline is shared: take_events on the same window sees the
    % counter wait_click consumed and stays quiet until the next click
    E5 = gfx_take_at(Q, snap(9, 100, 100)),
    println(["wc_shared=" ++ to_string(E5.length)]),

    % --- take_events with no window is an empty list, not an error
    winclose(),
    println(["no_window=" ++ to_string(take_events().length)]),
    % and dump with no window is a no-op rather than an error (with a
    %     window it asks the page to render the scene; that path needs the
    %     browser and is covered by the webasm/headless test)
    dump("scratch/never.ppm"),
    println(["survived_no_window_dump"]).
EOF

echo "gfx_events_check:"
fail=0
"$PICAT" scratch/gfx_events_check.pi > "$OUT" 2>&1

chk() {  # chk <substring> <description>
    if grep -qF "$1" "$OUT"; then
        echo "  ok: $2"
    else
        echo "  FAIL: $2 (expected a line containing '$1')"
        fail=1
    fi
}

chk "view_plain=[300.0,200.0,0.0,0.0,300.0]" "the view region of a plain window is its own box"
chk "view_zoom=[150.0,100.0,85.0,55.0,300.0]" "a pan and a 2x zoom scale and move the view region"
chk "canvas=[640,480]"     "the canvas falls back to the default when the page has not published one"
chk "corner_tl=[0.0,200.0]" "the top-left of the scene box converts to the scene's top-left"
chk "corner_br=[300.0,0.0]" "the bottom-right converts to the scene's lower-right corner"
chk "centre=[150.0,100.0]" "the centre of the scene box converts to the centre of the canvas"
chk "prime=[0,1,7]"        "the first take only primes the click baseline"
chk "same_seq=0"        "an unchanged click counter reports nothing"
chk "new_seq=[1,click]"    "a new click counter reports one click event"
chk "click_xy=[46.875,165.625]" "the click is reported in window pixels, converted back from the canvas"
chk "after=0"             "the counter moves on, so the same snapshot is quiet again"
chk "wc_prime=[0,1,7]"    "wait_click's first check only primes (the shared baseline)"
chk "wc_same=0"           "an unchanged counter reports no click"
chk "wc_right=[0,8]"      "a right-click is the autofit gesture: skipped, the counter consumed"
chk "wc_left=[1,46.875,165.625]" "a left click reports the scene position into the state array"
chk "wc_shared=0"         "the baseline is shared with take_events: the consumed click is not re-reported"
chk "no_window=0"         "take_events/0 with no window is an empty list"
chk "survived_no_window_dump" "dump/1 with no window is a no-op"

# the run itself must be clean: no Picat warning, lint note or error may
# slip past the substring checks above
if grep -qE 'warning|lint:|error|undefined' "$OUT"; then
    echo "  FAIL: the Picat run reported a diagnostic:"
    grep -nE 'warning|lint:|error|undefined' "$OUT" | head -5
    fail=1
else
    echo "  ok: the Picat run is clean (no warning, lint or error)"
fi

rm -f scratch/gfx_events_check.pi "$OUT"
if [ "$fail" -eq 0 ]; then
    echo "PASS: gfx_events_check"
else
    echo "FAIL: gfx_events_check"
    exit 1
fi