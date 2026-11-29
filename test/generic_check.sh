#!/bin/bash
# generic_check.sh -- validation for the generic primitive layer
# (emu/generic.c + the lib2 modules over it).
#
# Usage:
#   ./test/generic_check.sh                # native checks
#   ./test/generic_check.sh --native DIR   # use the picat binary in DIR
#   ./test/generic_check.sh --wasm         # also the wasm round (needs
#                                          # webasm/dist and node)
#
# Checks:
#   1. all lib2 modules compile (-c, rc=0)
#   2. the FFI (so_open/so_sym/so_call/buf_peek over libcrypto SHA-256)
#   3. time (now_ms/mono_ms sanity)
#   4. bit buffers (put_bits/get_bits round trip)
#   5. JSON parse/emit round trip, including space-after-comma input
#   6. CSV parse/emit round trip
#   7. UDP echo through sock_select
#   8. subprocess spawn/wait over pipes
#   9. logx formatting
#  10. testx summary helpers
#  11. sleep_ms/usleep timing
#  12. keys over a pipe (key_wait + key_ready EOF)
#  13. (--wasm) the pure-Picat modules (jsonx, bits) under the wasm build
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/.."
CASES="$HERE/generic_cases"
PICAT=""
WASM=""
while [ $# -gt 0 ]; do
    case "$1" in
        --native) PICAT="$2/picat"; shift 2 ;;
        --wasm)   WASM=1; shift ;;
        *) echo "usage: $0 [--native DIR] [--wasm]"; exit 2 ;;
    esac
done
if [ -z "$PICAT" ]; then
    PICAT="$SRC/emu/picat"
fi
if [ ! -x "$PICAT" ]; then
    echo "FAIL: picat binary not found at $PICAT"
    exit 1
fi

PASS=0
FAIL=0
FAILED=""
LOG="$SRC/scratch/generic_check"
mkdir -p "$LOG"

run_case() {
    local name="$1" file="$2"
    if PICATPATH="$SRC/lib2:$SRC/lib" timeout 120 "$PICAT" "$file" > "$LOG/case.log" 2>&1; then
        PASS=$((PASS+1))
        echo "PASS: $name"
    else
        FAIL=$((FAIL+1))
        FAILED="$FAILED $name"
        echo "FAIL: $name"
        tail -5 "$LOG/case.log"
    fi
}

echo "== generic layer checks (picat: $PICAT) =="
echo "-- 1. compile all lib2 modules --"
COMPILE_FAIL=0
for m in so sock proc timex key bits jsonx csvx logx testx; do
    if PICATPATH="$SRC/lib2:$SRC/lib" timeout 120 "$PICAT" -c "$SRC/lib2/$m.pi" > /dev/null 2>&1; then
        echo "PASS: -c $m"
        PASS=$((PASS+1))
    else
        echo "FAIL: -c $m"
        FAIL=$((FAIL+1))
        COMPILE_FAIL=$((COMPILE_FAIL+1))
    fi
done

echo "-- 2..10 functional cases --"
run_case "smoke (ffi+time+bits+json+csv+udp+proc)" "$CASES/smoke.pi"
run_case "ipv4 parser" "$CASES/ip2.pi"
run_case "logx formatting" "$CASES/lx.pi"
run_case "testx summary" "$CASES/tx.pi"
run_case "json whitespace (space after comma)" "$CASES/jws.pi"
run_case "sleep_ms/usleep timing" "$CASES/sleep.pi"

printf 'ab' | PICATPATH="$SRC/lib2:$SRC/lib" timeout 120 "$PICAT" "$CASES/keyin.pi" \
    > "$LOG/case.log" 2>&1
if [ $? -eq 0 ]; then
    PASS=$((PASS+1))
    echo "PASS: keys (pipe: key_wait + key_ready EOF)"
else
    FAIL=$((FAIL+1))
    FAILED="$FAILED keys"
    echo "FAIL: keys (pipe: key_wait + key_ready EOF)"
    tail -5 "$LOG/case.log"
fi

if [ -n "$WASM" ]; then
    echo "-- 11. wasm round (pure-Picat modules) --"
    DIST="$SRC/webasm/dist"
    if [ ! -f "$DIST/picat.js" ]; then
        echo "FAIL: wasm dist not built at $DIST"
        FAIL=$((FAIL+1))
        FAILED="$FAILED wasm"
    else
        OUT=$( (cd "$DIST" && node "$SRC/webasm/headless/run_pi.js" "$CASES/wasm_pure.pi") 2>&1 )
        if echo "$OUT" | grep -q "^jsonx: ok$" && echo "$OUT" | grep -q "^bits: ok$" \
           && echo "$OUT" | grep -q "^rc=1 "; then
            echo "PASS: wasm (jsonx+bits)"
            PASS=$((PASS+1))
        else
            echo "FAIL: wasm (jsonx+bits)"
            echo "$OUT" | tail -5
            FAIL=$((FAIL+1))
            FAILED="$FAILED wasm"
        fi
    fi
fi

echo "== summary: PASS=$PASS FAIL=$FAIL =="
if [ $FAIL -gt 0 ]; then
    echo "failed cases:$FAILED"
    exit 1
fi
echo "ALL PASS"
