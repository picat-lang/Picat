#!/bin/bash
# miniweb_check.sh -- the exs/miniweb examples: start the mini web
# server, exercise its endpoints over HTTP, and run the UDP echo pair.
#
# Usage:
#   ./test/miniweb_check.sh [PORT_BASE]
#
# Needs curl (the HTTP client) and the picat binary at emu/picat.
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/.."
PICAT="$SRC/emu/picat"
PORT_BASE="${1:-8900}"
if [ ! -x "$PICAT" ]; then
    echo "FAIL: picat binary not found at $PICAT"
    exit 1
fi
command -v curl > /dev/null || { echo "FAIL: curl not on PATH"; exit 1; }

PASS=0
FAIL=0
FAILED=""
LOG="$SRC/scratch/miniweb_check"
mkdir -p "$LOG"

pass() { PASS=$((PASS+1)); echo "PASS: $1"; }
fail() { FAIL=$((FAIL+1)); FAILED="$FAILED $1"; echo "FAIL: $1"; }

# ---- the mini web server ---------------------------------------------

HTTP_PORT=$((PORT_BASE + RANDOM % 100))
PICATPATH="$SRC/lib2:$SRC/lib" "$PICAT" "$SRC/exs/miniweb/miniweb.pi" "$HTTP_PORT" \
    > "$LOG/server.log" 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null' EXIT

# wait for it to listen (up to ~5 s)
UP=0
for _ in $(seq 50); do
    if curl -s -m 2 -o /dev/null "http://127.0.0.1:$HTTP_PORT/" 2>/dev/null; then
        UP=1; break
    fi
    sleep 0.1
done
if [ "$UP" -ne 1 ]; then
    echo "FAIL: server did not come up on port $HTTP_PORT"
    tail -5 "$LOG/server.log"
    exit 1
fi

# HTML board: 8 rows, exactly one Q per row, the solution printed
HTML=$(curl -s -m 30 "http://127.0.0.1:$HTTP_PORT/queens?n=8")
QCOUNT=$(echo "$HTML" | grep -o 'Q' | wc -l)
ROWCOUNT=$(echo "$HTML" | grep -c '^\([Q.]\{8\}\)$' || true)
if [ "$QCOUNT" -eq 8 ] && [ "$ROWCOUNT" -eq 8 ] && echo "$HTML" | grep -q "solution:"; then
    pass "queens HTML board (n=8)"
else
    fail "queens HTML board (n=8): Q=$QCOUNT rows=$ROWCOUNT"
fi

# JSON answer: parseable, n=8, and a valid solution (8 distinct
# columns in 1..8, no diagonal conflicts)
JSON=$(curl -s -m 30 "http://127.0.0.1:$HTTP_PORT/queens?n=8&fmt=json")
if python3 - "$JSON" <<'EOF'
import json, sys
d = json.loads(sys.argv[1])
qs = d["solution"]
assert d["n"] == 8 and len(qs) == 8, d
assert sorted(qs) == list(range(1, 9)), d
assert all(abs(qs[i]-qs[j]) != j-i for i in range(8) for j in range(i+1, 8)), d
EOF
then
    pass "queens JSON answer (n=8, valid solution)"
else
    fail "queens JSON answer: got $JSON"
fi

# HTTP status codes + the edge cases
CODE404=$(curl -s -m 10 -o /dev/null -w "%{http_code}" "http://127.0.0.1:$HTTP_PORT/nope")
NOSOL=$(curl -s -m 30 "http://127.0.0.1:$HTTP_PORT/queens?n=3")
BADN=$(curl -s -m 10 "http://127.0.0.1:$HTTP_PORT/queens?n=300")
if [ "$CODE404" = "404" ] && echo "$NOSOL" | grep -q "no solution for N=3" \
   && echo "$BADN" | grep -q "n must be an integer 1..100"; then
    pass "404 / no-solution / bad-n"
else
    fail "404 / no-solution / bad-n (404=$CODE404)"
fi

kill $SRV 2>/dev/null
trap - EXIT

# ---- the UDP echo pair -----------------------------------------------

UDP_PORT=$((PORT_BASE + 100 + RANDOM % 100))
PICATPATH="$SRC/lib2:$SRC/lib" "$PICAT" "$SRC/exs/miniweb/udp_echo.pi" server "$UDP_PORT" \
    > "$LOG/udp_server.log" 2>&1 &
USRV=$!
sleep 1
REPLY=$(PICATPATH="$SRC/lib2:$SRC/lib" timeout 15 "$PICAT" \
        "$SRC/exs/miniweb/udp_echo.pi" client "$UDP_PORT" hello world 2>&1)
kill $USRV 2>/dev/null
if [ "$REPLY" = "HELLO WORLD" ]; then
    pass "udp echo (HELLO WORLD)"
else
    fail "udp echo: got $REPLY"
fi

echo "== summary: PASS=$PASS FAIL=$FAIL =="
if [ $FAIL -gt 0 ]; then
    echo "failed cases:$FAILED"
    exit 1
fi
echo "ALL PASS"
