#!/bin/bash
# test/gfx_frameloop_check.sh -- the gfx_web frame-loop family: the clock,
# the frame pace, the fps report, the blocking waits, draw/0 and the
# camera.
#
# lib2/gfx_web.pi is the webasm graphics backend.  Its native counterpart
# (lib2/graphics.pi) takes its time from timex:mono_ms and paces inside
# gl3d_show, and neither is available in the wasm build: gfx_web imports
# no module, and the build links neither timex nor generic.c.  So the
# backend carries its own clock -- bp.gfx_now/1 (webasm/browser_stub.c,
# emscripten_get_now, monotonic, working under node too) -- with a
# monotonic 16 ms-per-reading fallback for the native interpreter, which
# has no page and would otherwise spin every timed loop forever on a
# clock stuck at zero.
#
# This check exercises the Picat side directly (the native interpreter
# loads gfx_web from lib2): the clock, the frame counter and the pace,
# the fps arithmetic and its report, wait/1 and wait_key/0,1 (the budget,
# the early exit on a key, and the key being consumed), draw/0 with no
# window, and camera/3, camera/4 and camera_top/1.  The browser half --
# the real Asyncify yield, draw/0 against a live canvas and the fps of an
# actual animation -- cannot be checked natively and belongs to the
# webasm/headless test suite.
#
# Three Picat facts this script is built around, all learned the hard way
# and all recorded in handover.md:
#
#   - a comparison is a GOAL, not an expression: [A > B] builds the TERM
#     >(A, B) and never reduces it, so every boolean here goes through
#     cond/3 (which does put its first argument in goal position) and is
#     printed as 1/0;
#
#   - the global map hands out a DEEP COPY on every read: winexists() and
#     window() each return a fresh copy, so a mutation made on one handle
#     is invisible to the next.  State that a BARE form (fps_report/1,
#     draw/0, wait/1) has to see is therefore written onto the window and
#     then registered explicitly with put(get_global_map(), gfx_last_win,
#     W) -- which is exactly what the library's own re-storing calls do;
#
#   - writing to / fails natively (a permission error), so the emitters
#     cannot run here: draw/0 and show() are checked for their no-window
#     path only, and their canvas path belongs to the browser tests.
#
# Usage: bash test/gfx_frameloop_check.sh   (PICAT=... to pick the interpreter)
set -e
cd "$(dirname "$0")/.."
PICAT="${PICAT:-picat}"
export PICATPATH="lib:lib2"
OUT="scratch/gfx_frameloop_check.out"
mkdir -p scratch

cat > scratch/gfx_frameloop_check.pi <<'EOF'
import gfx_web.

% register the window under test, so the BARE forms (which resolve the
% window through the global map) see the state written onto it
register(W) => put(get_global_map(), gfx_last_win, W).

main =>
    % --- the window carries the pacing + fps state, from the start
    _ = window(300, 200),
    W = winexists(),
    println(["defaults=" ++ to_string([W.get(frames), W.get(last_ms),
                                       W.get(fps_t0)])]),
    % --- the clock is monotonic: three readings, each later than the last
    T1 = gfx_now(), T2 = gfx_now(), T3 = gfx_now(),
    println(["clock=" ++ to_string([cond(T1 < T2, 1, 0),
                                    cond(T2 < T3, 1, 0)])]),
    % --- the tick: the first stamps the clock and the fps baseline (they
    %     start at -1, because gfx_now is ms since the page loaded and a 0
    %     baseline would report an absurd elapsed time), each one counts
    gfx_tick(W),
    println(["tick1=" ++ to_string([W.get(frames),
                                    cond(W.get(last_ms) > 0, 1, 0),
                                    cond(W.get(fps_t0) > 0, 1, 0)])]),
    gfx_tick(W), gfx_tick(W),
    println(["tick3=" ++ to_string([W.get(frames),
                                    cond(W.get(frames) =:= 3, 1, 0)])]),
    % --- the fps arithmetic: three frames over a two-second window is
    %     about 1.5 fps (the exact figure depends on when the reading
    %     lands, so the check is a band around it)
    put(W, frames, 3), put(W, fps_tl, 0 - 2000), put(W, fps_nl, 0),
    F = gfx_fps(W),
    println(["fps_band=" ++ to_string(cond(F > 1.4, cond(F < 1.6, 1, 0), 0))]),
    % and the reading restarts the window: the next one sees no new frames
    G = gfx_fps(W),
    println(["fps_restart=" ++ to_string([cond(G < F, 1, 0),
                                          cond(W.get(fps_nl) =:= W.get(frames), 1, 0)])]),
    % --- the fps report: the frame count and the average since the fps
    %     window opened, one line.  The baseline is stamped one reading
    %     before, so the elapsed time is exactly one frame (0.016 s)
    put(W, frames, 120),
    TT = gfx_now(),
    put(W, fps_t0, TT),
    println("--- fps_report ---"),
    fps_report(W, "balls"),
    % the bare form resolves the window through the global map, so the
    % state has to be registered for it to see
    put(W, frames, 7),
    register(W),
    println("--- fps_report bare ---"),
    fps_report("clock"),
    fps_report(),
    % --- wait/1: the budget is respected and the loop returns.  The loop
    %     re-stores the window when it finishes, so the handle below is
    %     taken fresh
    Wa = gfx_now(),
    wait(200),
    Wb = gfx_now(),
    println(["wait200=" ++ to_string(cond(Wb - Wa >= 200, 1, 0))]),
    % --- wait_key/1: a key already on the registered window ends it at
    %     once and is consumed, so the next wait waits for a NEW one; with
    %     no key it runs out its budget instead
    Wk = winexists(),
    put(Wk, last_key, 65),
    register(Wk),
    Ka = gfx_now(),
    wait_key(5000),
    Kb = gfx_now(),
    println(["wait_key=" ++ to_string([cond(Kb - Ka < 100, 1, 0),
                                       winexists().get(last_key)])]),
    Ta = gfx_now(),
    wait_key(100),
    Tb = gfx_now(),
    println(["wait_key_timeout=" ++ to_string(cond(Tb - Ta >= 100, 1, 0))]),
    % --- draw/0 with no window is a no-op rather than an error (with a
    %     window it emits the frame, which the native interpreter cannot
    %     do: writing to / is a permission error there)
    winclose(),
    println(["no_window=" ++ to_string(winexists())]),
    draw(),
    fps_report("nothing"),
    println(["survived_no_window"]),
    % --- the camera: graphics.pi's camera() switches to the orbit camera
    %     and sets yaw/pitch/dist; gfx_web already carries those on the
    %     window (the plot3d orbit camera), so this is the same state
    %     under the name the animations use
    camera(30.0, 20.0, 14.0),
    Wc = winexists(),
    println(["camera3=" ++ to_string([Wc.get(cam), Wc.get(yaw),
                                      Wc.get(pitch), Wc.get(dist)])]),
    camera(Wc, 10.0, 5.0, 22.0),
    println(["camera4=" ++ to_string([Wc.get(yaw), Wc.get(pitch),
                                      Wc.get(dist)])]),
    put(Wc, fit, 1),
    camera_top(Wc),
    println(["camera_top=" ++ to_string(Wc.get(fit))]).
EOF

echo "gfx_frameloop_check:"
fail=0
"$PICAT" scratch/gfx_frameloop_check.pi > "$OUT" 2>&1

chk() {  # chk <substring> <description>
    if grep -qF "$1" "$OUT"; then
        echo "  ok: $2"
    else
        echo "  FAIL: $2 (expected a line containing '$1')"
        fail=1
    fi
}

chk "defaults=[0,-1,-1]"  "the window starts with the pacing + fps state unset"
chk "clock=[1,1]"         "the clock is monotonic"
chk "tick1=[1,1,1]"       "the first tick counts the frame and stamps the clock + the fps baseline"
chk "tick3=[3,1]"         "every tick counts a frame"
chk "fps_band=1"         "the fps is the frames over the seconds since the last reading"
chk "fps_restart=[1,1]"   "a reading restarts the fps window"
chk "balls: 120 frames in 0.0" "fps_report/2 prints the frame count and the elapsed time"
chk " s (7500.0 fps)"     "fps_report/2 prints the average fps over that window"
chk "clock: 7 frames in"  "fps_report/1 reports the registered window under its own name"
chk "fps: 7 frames in"    "fps_report/0 defaults the name to \"fps\""
chk "wait200=1"          "wait/1 honours its millisecond budget"
chk "wait_key=[1,0]"      "wait_key/1 ends on a key and consumes it"
chk "wait_key_timeout=1" "wait_key/1 runs out its budget when no key comes"
chk "no_window=0"         "winclose/0 drops the registration"
chk "survived_no_window"  "draw/0 and fps_report/1 are no-ops with no window"
chk "camera3=[orbit,30.0,20.0,14.0]" "camera/3 switches to the orbit camera and sets yaw/pitch/dist"
chk "camera4=[10.0,5.0,22.0]" "camera/4 sets them on the window it is given"
chk "camera_top=0"        "camera_top/1 clears the fit flag"

# the run itself must be clean: no Picat warning, lint note or error may
# slip past the substring checks above
if grep -qE 'warning|lint:|error|undefined' "$OUT"; then
    echo "  FAIL: the Picat run reported a diagnostic:"
    grep -nE 'warning|lint:|error|undefined' "$OUT" | head -5
    fail=1
else
    echo "  ok: the Picat run is clean (no warning, lint or error)"
fi

rm -f scratch/gfx_frameloop_check.pi "$OUT"
if [ "$fail" -eq 0 ]; then
    echo "PASS: gfx_frameloop_check"
else
    echo "FAIL: gfx_frameloop_check"
    exit 1
fi