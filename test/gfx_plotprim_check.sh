#!/bin/bash
# test/gfx_plotprim_check.sh -- the gfx_web strip chart check (the
# streaming plot subsystem on the 2D/top-view path).
#
# lib2/gfx_web.pi implements plot/1,2,3, plot_push/1,2 and
# plot_update/0,1, which graphics.pi draws as a line strip (or a quad
# ribbon) in the 3D scene.  Here the same vertices become one polyline
# command on the 2D canvas: left = oldest, right = newest.
#
# The buffer is a list held NEWEST FIRST so a push is an O(1) prepend,
# with progressive decimation past a 9000-sample cap -- keep every
# second sample and double the step, so a long trace keeps its whole
# history at half resolution rather than dropping its old end.  The
# drawing window decimates again to at most one min/max pair per pixel
# column, which is what bounds the command stream (a 900-pixel window
# emits at most 1800 vertices however many samples were pushed) and what
# makes a fast trace read as a filled band rather than a single line.
#
# This check exercises the Picat side directly (the native interpreter
# loads gfx_web from lib2): the buffer and its ordering, the pushes in
# both the explicit-window and the bare form, the decimation, the
# per-column min/max, the y mapping (auto and fixed), the vertex order,
# the replace-at-z-layer rule and the single-sample case.  The
# end-to-end rendering -- the page stroking the polyline -- is covered
# by the webasm/headless/test_page.py gfxstrip scenario.
#
# THREE THINGS THIS CHECK WORKS AROUND, all learned the hard way and all
# recorded in handover.md:
#
#   plot/1,2,3 and plot_push/1,2 are PREDICATES.  `_ = plot(...)` looks
#   for the FUNCTION plot/N, which does not exist, and fails with
#   "Undefined procedure" even though the predicate is right there.  The
#   same trap makes `R = catch(G, ...)` treat G as a TERM rather than a
#   goal.  Call them as goals.
#
#   plot/3 ends by emitting to /gfx_frame, which the native interpreter
#   cannot write.  catch/3 then ROLLS BACK the in-place map mutations
#   its goal made -- but the GLOBAL MAP is not trailed, so the state
#   written just before the emit survives.  Read it back with
#   winexists(), never with the window object the caller passed in.
#   This is the pattern test/gfx_plot3d_check.sh already uses.
#
# Usage: bash test/gfx_plotprim_check.sh   (PICAT=... to pick the interpreter)
set -e
cd "$(dirname "$0")/.."
PICAT="${PICAT:-picat}"
export PICATPATH="lib:lib2"
OUT="scratch/gfx_plotprim_check.out"
mkdir -p scratch

cat > scratch/gfx_plotprim_check.pi <<'EOF'
import gfx_web.

% a prim built by hand, so the buffer and the geometry helpers can be
% driven without going through plot/3's emit.  zlayer and ord are the
% two add_prim/2 would have put on it
mkprim(Samples, Count, Mode, NLast, Step) = P =>
    P = new_map([kind = 'plot', cr = 1, cg = 2, cb = 3, zlayer = 0.0,
                 wd = 1, mode = Mode, n_last = NLast, step = Step,
                 ymode = 'auto', ylo = 0.0, yhi = 1.0, smooth = 0,
                 samples = Samples, count = Count]).

main =>
    % --- the buffer: newest first, so the head is the LAST sample
    %     pushed.  count is the number ever pushed, which is what the
    %     x scaling divides by, not the buffered length.  plot/1 ends by
    %     emitting to /gfx_frame, which the native cannot write, so read
    %     the state back out of the GLOBAL map -- catch rolls back the
    %     caller's window but not the global map
    catch(plot([0, 1, 2, 3, 4, 5, 6, 7, 8, 9]), _, true),
    W = winexists(),
    P = gfx_plot_find_last(W.get(scene)),
    Ss = P.get(samples),
    println(["buffer_count=" ++ to_string(P.get(count))
             ++ " step=" ++ to_string(P.get(step))]),
    println(["buffer_head=" ++ to_string(Ss[1])
             ++ " tail=" ++ to_string(Ss[10])]),
    println(["buffer=" ++ to_string(Ss)]),
    % --- plot_push/2 on a prim put on a window by hand: no emit, so no
    %     throw and no rollback, and the push is visible on the caller's
    %     own window object -- which is exactly the situation the live
    %     frame loop is in
    Wp = window(300, 200),
    add_prim(Wp, mkprim([30, 20, 10], 3, 'all', 1200, 1)),
    plot_push(Wp, 40),
    plot_push(Wp, 50),
    Sp = Wp.get(scene),
    Pp = Sp[1],
    Sh = Pp.get(samples),
    println(["push_count=" ++ to_string(Pp.get(count))]),
    println(["push_head=" ++ to_string(Sh[1])
             ++ " tail=" ++ to_string(Sh[3])]),
    % --- the bare form: window() hands back a deep copy, so plot_push/1
    %     has to store the window back for the push to survive
    _ = window(300, 200),
    catch(plot([1, 2, 3]), _, true),
    plot_push(4),
    Wb = winexists(),
    Pb = gfx_plot_find_last(Wb.get(scene)),
    Sb = Pb.get(samples),
    println(["bare_count=" ++ to_string(Pb.get(count))]),
    println(["bare_head=" ++ to_string(Sb[1])]),
    % --- decimation past the cap: every push is counted, the step
    %     doubles each time the buffer is halved, and the buffer stays
    %     near the cap.  The newest sample survives the halving
    Pd = mkprim([], 0, 'all', 1200, 1),
    foreach (I in 1..20000)
        gfx_plot_push_prim(Pd, I * 1.0)
    end,
    Sd = Pd.get(samples),
    println(["dec_count=" ++ to_string(Pd.get(count))
             ++ " dec_step=" ++ to_string(Pd.get(step))]),
    println(["dec_buffered=" ++ to_string(Sd.length)
             ++ " dec_head=" ++ to_string(Sd[1])]),
    % --- gfx_plot_decimate keeps every second sample, newest first
    %     stays newest first
    println(["decimate=" ++ to_string(gfx_plot_decimate([1, 2, 3, 4, 5, 6]))]),
    println(["decimate_odd=" ++ to_string(gfx_plot_decimate([7]))]),
    println(["decimate_empty=" ++ to_string(gfx_plot_decimate([]))]),
    % --- the geometry on a known prim: 10 samples over the default
    %     640x480 window, one per column, so 10 vertices, OLDEST column
    %     first.  Column 0 is the oldest sample (value 0) and column 639
    %     the newest (9); the y mapping keeps an 8px margin and the auto
    %     range carries 5% headroom
    catch(plot([0, 1, 2, 3, 4, 5, 6, 7, 8, 9]), _, true),
    Wg = winexists(),
    Pg = gfx_plot_find_last(Wg.get(scene)),
    Lines = gfx_plot_lines(Wg, Pg),
    L0 = Lines[1],
    println(["line_len=" ++ to_string(L0.length)]),
    println(["line=" ++ to_string(L0)]),
    % --- a banded column: 4 columns and 8 samples puts two samples in
    %     each, so min /= max and every column draws BOTH ends -- the
    %     band.  8 vertices over 4 distinct x values
    Wbnd = window(4, 40),
    Pbnd = mkprim([8, 7, 6, 5, 4, 3, 2, 1], 8, 'all', 1200, 1),
    Lbs = gfx_plot_lines(Wbnd, Pbnd),
    Lb = Lbs[1],
    println(["band=" ++ to_string(Lb)]),
    % --- a fixed y range replaces the auto range: 0..10 over the same
    %     samples, so the vertices move but the x values do not
    put(Pbnd, ymode, 'fixed'),
    put(Pbnd, ylo, 0.0),
    put(Pbnd, yhi, 10.0),
    Lfx = gfx_plot_lines(Wbnd, Pbnd),
    println(["fixed=" ++ to_string(Lfx[1])]),
    % --- one sample has no segment to draw
    W1 = window(60, 20),
    P1 = mkprim([5.0], 1, 'all', 1200, 1),
    println(["one_sample=" ++ to_string(gfx_plot_lines(W1, P1))]),
    % --- the replace-at-z-layer rule: a second plot() REPLACES the plot
    %     at the same z rather than stacking, which is what lets an
    %     animation re-create its chart.  Read back through the global
    %     map, as above
    _ = window(300, 200),
    catch(plot([1, 2, 3]), _, true),
    catch(plot([4, 5, 6]), _, true),
    Wr = winexists(),
    Sr = Wr.get(scene),
    Pls = [ Q.get(kind) : Q in Sr ],
    println(["replace_kinds=" ++ to_string(Pls)]),
    Pr = gfx_plot_find_last(Sr),
    Spr = Pr.get(samples),
    println(["replace_head=" ++ to_string(Spr[1])]),
    % --- mode 'last' with a sample cap: only the newest n_last original
    %     samples are drawn, decimated by the step
    Wlast = window(300, 200),
    Plast = mkprim([9, 8, 7, 6, 5, 4, 3, 2, 1, 0], 10, 'last', 4, 1),
    Lls = gfx_plot_lines(Wlast, Plast),
    println(["last_n4=" ++ to_string(Lls[1])]),
    % --- the min/max helpers over the per-column arrays
    Ay = new_array(3),
    Ay[1] := 2.0, Ay[2] := 8.0, Ay[3] := 5.0,
    println(["ymin=" ++ to_string(gfx_plot_ymin(Ay))
             ++ " ymax=" ++ to_string(gfx_plot_ymax(Ay))]).
EOF

echo "gfx_plotprim_check:"
fail=0
"$PICAT" scratch/gfx_plotprim_check.pi > "$OUT" 2>&1

chk() {  # chk <substring> <description>
    if grep -qF "$1" "$OUT"; then
        echo "  ok: $2"
    else
        echo "  FAIL: $2 (expected a line containing '$1')"
        fail=1
    fi
}

# the buffer
chk "buffer_count=10 step=1"  "every sample is counted and the step starts at 1"
chk "buffer_head=9 tail=0"    "the buffer is held newest first"
chk "buffer=[9,8,7,6,5,4,3,2,1,0]" "the samples keep their order, newest first"

# the pushes
chk "push_count=5"            "plot_push/2 lands on the window the loop holds"
chk "push_head=50 tail=30"   "and the buffer stays newest first"
chk "bare_count=4"            "plot_push/1 survives by storing the window back"
chk "bare_head=4"              "and the push really landed on it"

# the decimation
chk "dec_count=20000"         "decimation still counts every sample ever pushed"
chk "dec_step=8"              "the step doubles each time the buffer is halved"
chk "dec_buffered=6500"       "the buffer stays near the 9000 cap"
chk "dec_head=20000.0"         "the newest sample survives the halving"
chk "decimate=[1,3,5]"        "gfx_plot_decimate keeps every second sample"
chk "decimate_odd=[7]"        "a one-element list is left alone"
chk "decimate_empty=[]"       "an empty list is left alone"

# the geometry
chk "line=polyline 0 170 70 0.0 1 10 0.0 16.3636363805326" "the command carries the color, the z layer, the width and the vertex count"
chk "299.0 183.636363619467]" "the newest sample is the LAST vertex, at the right edge"
chk "band=polyline 1 2 3 0.0 1 8 0.0 9.09090909374262 0.0 12.2077922098162" "a column holding two samples draws both ends of the band"
chk "fixed=polyline 1 2 3 0.0 1 8 0.0 10.4" "a fixed y range moves the vertices but not the x values"
chk "one_sample=[]"           "a single sample has no segment to draw"
chk "last_n4=polyline 1 2 3 0.0 1 5 0.0" "mode 'last' draws only the newest n_last samples"

# the replace rule
chk "replace_kinds=[plot]"    "a second plot() REPLACES the one at the same z layer"
chk "replace_head=6"          "the replacement chart is the new one, not the old"

# the range helpers
chk "ymin=2.0 ymax=8.0"       "the min/max helpers span the filled columns"

# the run itself must be clean: no Picat warning, lint note or error may
# slip past the substring checks above
if grep -qE 'warning|lint:|error|undefined' "$OUT"; then
    echo "  FAIL: the Picat run reported a diagnostic:"
    grep -nE 'warning|lint:|error|undefined' "$OUT" | head -5
    fail=1
else
    echo "  ok: the Picat run is clean (no warning, lint or error)"
fi

rm -f scratch/gfx_plotprim_check.pi "$OUT"
if [ "$fail" -eq 0 ]; then
    echo "PASS: gfx_plotprim_check"
else
    echo "FAIL: gfx_plotprim_check"
    exit 1
fi