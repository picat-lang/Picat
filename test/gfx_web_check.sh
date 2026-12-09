#!/bin/bash
# test/gfx_web_check.sh -- the gfx_web webasm graphics backend check.
#
# gfx_web (lib2/gfx_web.pi) is the webasm graphics backend: a pure-Picat
# + io implementation of the 2D drawing API that renders to the browser
# canvas through the /gfx_frame command stream instead of the X11/OpenGL
# FFI (so it loads where lib2/graphics.pi, which imports the native-only
# so/timex/gl3d, cannot).  This check exercises the Picat-side core:
# build a scene (a rect, a disc, a line, a text) through the gfx_web
# API, serialize it to the /gfx_frame command stream, and verify the
# stream's format -- the leading background clear, one command per
# primitive, the field order, the colors and the z layer.  It also
# checks the bare application-level input forms poll/0 and quit/0:
# they are PREDICATES in graphics.pi (a program's pause loop reads
# `not quit()` through them, as graphics_tour's hold/0 does), and they
# were function stubs in gfx_web (poll() = [] / quit() = false), which
# made such a program die with "Function used as predicate: quit/0".
# The page side (webasm/browser/index.html) parses + draws that stream;
# the gfxrender and gfxpane scenarios in webasm/headless/test_page.py
# cover it there.
#
# Usage: bash test/gfx_web_check.sh   (PICAT=... to pick the interpreter)
set -e
cd "$(dirname "$0")/.."
PICAT="${PICAT:-picat}"
export PICATPATH="lib:lib2"
OUT="scratch/gfx_web_check.frame"
STDOUT="scratch/gfx_web_check.stdout"
mkdir -p scratch
rm -f "$OUT" "$STDOUT"

cat > scratch/gfx_web_check.pi <<'EOF'
import gfx_web.
main =>
    _ = window(300, 200),
    color(255, 0, 0), rect(100, 100, 50, 40),
    color(0, 255, 0), disc(200, 100, 30),
    color(0, 0, 255), line(10, 10, 100, 10),
    text(50, 50, "hi", 2),
    gfx_emit_to(window(), "scratch/gfx_web_check.frame"),
    % the bare application-level forms, as goals (the graphics.pi
    % reading): poll/0 drives the current window, quit/0 succeeds only
    % on the quit flag, and with no window it fails
    poll(),
    printf("barepoll_ok%n"),
    (quit() -> printf("barequit_set%n") ; printf("barequit_clear%n")),
    (not quit() -> printf("notquit_ok%n") ; printf("notquit_fail%n")),
    winclose(),
    (quit() -> printf("barequit_nowin_set%n")
     ; printf("barequit_nowin_clear%n")).
EOF

echo "gfx_web_check:"
fail=0
RC=0
"$PICAT" scratch/gfx_web_check.pi > "$STDOUT" 2>&1 || RC=$?

chk() {  # chk <substring> <description>
    if grep -qF "$1" "$OUT"; then
        echo "  ok: $2"
    else
        echo "  FAIL: $2 (expected a line containing '$1')"
        fail=1
    fi
}
chks() {  # chks <substring> <description>  (against the program's stdout)
    if grep -qF "$1" "$STDOUT"; then
        echo "  ok: $2"
    else
        echo "  FAIL: $2 (expected stdout containing '$1')"
        fail=1
    fi
}
chk "clear 245 245 245"        "the background clear leads the stream"
chk "rect 100 100 50 40 255 0 0"   "the red rect (center, size, color, z)"
chk "disc 200 100 30 0 255 0"      "the green disc"
chk "line 10 10 100 10 1 0 0 255"  "the blue line (endpoints, width, color, z)"
chk "text 50 50 2 0 0 255 0.0 hi"  "the text (position, scale, color, z, string last)"

# the stream is one clear + four primitive commands
Nlines=$(grep -c . "$OUT")
if [ "$Nlines" -eq 5 ]; then
    echo "  ok: the stream has the clear + exactly 4 primitive commands"
else
    echo "  FAIL: expected 5 non-empty lines, got $Nlines"
    fail=1
fi

chks "barepoll_ok"           "poll/0 is a predicate and runs on the current window"
chks "barequit_clear"        "quit/0 is a predicate and fails while the quit flag is clear"
chks "notquit_ok"            "not quit() succeeds -- the pause-loop reading (graphics_tour hold/0)"
chks "barequit_nowin_clear"  "quit/0 fails with no window, as graphics.pi's does"

if [ "$RC" -ne 0 ]; then
    echo "  FAIL: the test program exited rc=$RC"
    tail -3 "$STDOUT"
    fail=1
fi

rm -f scratch/gfx_web_check.pi
if [ "$fail" -eq 0 ]; then
    echo "PASS: gfx_web_check"
else
    echo "FAIL: gfx_web_check"
    exit 1
fi