#!/bin/bash
# wasm_yield_check.sh -- the node wasm runners drive Asyncify yields.
#
# runner-wasm.js (the VS Code extension's wasm runtime, also used by
# the debug session) and run_pi.js (the headless harness) call
# browser_rerun; a program that YIELDS -- wait/wait_key/wait_click,
# examine2d, any frame loop, everything that calls bp.gfx_sleep --
# makes that ccall return a Promise (emscripten Asyncify:
# emscripten_sleep is a setTimeout-backed Promise), so the runners
# await it and node's own event loop pumps the resume.  Before the
# await the runners read the Promise as the exit code and died
# (ERR_INVALID_ARG_TYPE "the code argument must be a number" /
# "rc=[object Promise]"), so no waiting program could ever run head-
# less.  The page's doRun awaits the same ccall, which is why the
# browser never had this bug.
#
# This check runs four bounded yielding programs through BOTH runners
# and asserts the run completed (rc / exit status, output) AND that
# the elapsed time covers the sleeps -- proof the timer pump actually
# ran the wait instead of crashing or skipping it.  The programs need
# no browser: wait_click under node sees no /gfx_events snapshot, so
# it takes its timeout path (binds -2, -2); show() paces through the
# same yield.
#
# Usage: bash test/wasm_yield_check.sh
set -e
cd "$(dirname "$0")/.."
DIST=webasm/dist
RUNNER=vscode-picat/src/runner-wasm.js
HARNESS=webasm/headless/run_pi.js
OUTDIR=scratch/wasm_yield
mkdir -p "$OUTDIR"

command -v node > /dev/null || { echo "FAIL: node not on PATH"; exit 1; }
[ -f "$DIST/picat.js" ] || { echo "FAIL: webasm/dist not built (run make in webasm/)"; exit 1; }
[ -f "$RUNNER" ]  || { echo "FAIL: $RUNNER missing"; exit 1; }
[ -f "$HARNESS" ] || { echo "FAIL: $HARNESS missing"; exit 1; }

fail=0
ok()  { echo "  ok: $1"; }
bad() { echo "  FAIL: $1"; fail=1; }

# --- the four bounded yielding programs
cat > "$OUTDIR/wc.pi" <<'EOF'
import graphics.
main =>
    wait_click(300, X, Y),
    println(X),
    println(Y).
EOF
cat > "$OUTDIR/wk.pi" <<'EOF'
import graphics.
main =>
    wait_key(300),
    println("wk done").
EOF
cat > "$OUTDIR/w.pi" <<'EOF'
import graphics.
main =>
    wait(300),
    println("w done").
EOF
cat > "$OUTDIR/loop.pi" <<'EOF'
import graphics.
main =>
    _ = window(300, 200),
    loop(5).
loop(N) =>
    N >= 5 ->
        println("5 frames done")
    ;
        N1 = N + 1,
        clear(),
        rect(100, 100, 30, 30),
        show(),
        loop(N1).
EOF

now_ms() { date +%s%3N; }

# harness_case <name> <pi> <expected substring> <min run_ms>
harness_case() {
    local name="$1" f="$2" expect="$3" minms="$4"
    local out ms
    if ! out=$(node "$HARNESS" "$f" 2>&1); then
        bad "$name: run_pi.js died: $(echo "$out" | head -2)"
    fi
    if echo "$out" | grep -q "^rc=1 "; then
        ok "$name: run_pi.js rc=1"
    else
        bad "$name: run_pi.js output: $(echo "$out" | tail -1)"
    fi
    if echo "$out" | grep -qF -- "$expect"; then
        ok "$name: the output has '$expect'"
    else
        bad "$name: the output lacks '$expect': $out"
    fi
    ms=$(echo "$out" | sed -n 's/.*run_ms=\([0-9]*\).*/\1/p')
    if [ -n "$ms" ] && [ "$ms" -ge "$minms" ]; then
        ok "$name: run_ms=$ms >= $minms (the timer pump ran the wait)"
    else
        bad "$name: run_ms=$ms < $minms (the pump did not run the wait?)"
    fi
}

# runner_case <name> <pi> <expected substring> <min wall_ms>
runner_case() {
    local name="$1" f="$2" expect="$3" minms="$4"
    local out t0 t1 wall rc
    t0=$(now_ms)
    if out=$(node "$RUNNER" "$DIST" "$f" 2>&1); then rc=0; else rc=$?; fi
    t1=$(now_ms)
    wall=$((t1 - t0))
    if [ $rc -eq 0 ]; then
        ok "$name: runner-wasm.js exit 0"
    else
        bad "$name: runner-wasm.js exit $rc: $(echo "$out" | head -2)"
    fi
    if echo "$out" | grep -qF -- "$expect"; then
        ok "$name: the output has '$expect'"
    else
        bad "$name: the output lacks '$expect': $out"
    fi
    if [ "$wall" -ge "$minms" ]; then
        ok "$name: wall ${wall}ms >= ${minms}ms (the pump ran; the instantiate adds to it)"
    else
        bad "$name: wall ${wall}ms < ${minms}ms (the pump did not run the wait?)"
    fi
}

echo "wasm_yield_check:"
harness_case "wait_click(300)" "$OUTDIR/wc.pi"   "-2"            300
harness_case "wait_key(300)"   "$OUTDIR/wk.pi"   "wk done"       300
harness_case "wait(300)"       "$OUTDIR/w.pi"    "w done"        300
harness_case "5-frame loop"    "$OUTDIR/loop.pi" "5 frames done" 40
runner_case  "wait_click(300)" "$OUTDIR/wc.pi"   "-2"            300
runner_case  "wait_key(300)"   "$OUTDIR/wk.pi"   "wk done"       300
runner_case  "wait(300)"       "$OUTDIR/w.pi"    "w done"        300
runner_case  "5-frame loop"    "$OUTDIR/loop.pi" "5 frames done" 40

# the wait_click case must bind the TIMEOUT position on both lines
# (under node there is no /gfx_events snapshot, so no click can land)
wc_out=$(node "$HARNESS" "$OUTDIR/wc.pi" 2>&1)
if [ "$(echo "$wc_out" | head -2)" = "-2
-2" ]; then
    ok "wait_click bound the timeout position (-2, -2) on both lines"
else
    bad "wait_click did not bind (-2, -2): $(echo "$wc_out" | head -3)"
fi

rm -rf "$OUTDIR"
if [ "$fail" -eq 0 ]; then
    echo "PASS: wasm_yield_check"
else
    echo "FAIL: wasm_yield_check"
    exit 1
fi