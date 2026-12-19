#!/bin/bash
# webserver_integration.sh -- exercise the exs/webserver examples over REAL
# HTTP: start each server on a free port, curl its endpoints, assert the
# bodies / status codes, then kill it.  This is the phase the pure unit check
# (test/webserver_check.sh) cannot do -- it covers the request reader, the
# response serializer and the socket path end to end.
#
# Usage:
#   ./test/webserver_integration.sh [PORT_BASE]
#
# Needs curl and the picat binary at emu/picat.  Servers bind 127.0.0.1 only.
#   hello.pi  -- components, variable segment, 404/405
#   todo.pi   -- mustache layout + partial, app-scope state, POST form + JSON
#                + in-app form -> 302 (runs FROM exs/webserver so templates/
#                resolves)
#   queens.pi -- CP solver endpoint, HTML board + JSON, 400/no-solution
#   inline.pi -- mustache rendered from a template held in a Picat STRING
#                (no template file): partial, raw hole, sections, dotted names
#   showcase.pi -- the animated N-queens showcase (page + /api/solve JSON)
#   test/webserver_bad_handler.pi -- fixture: a serialize FAIL must not kill
#                the server (500 + survives)
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/.."
PICAT="$SRC/emu/picat"
PORT_BASE="${1:-8950}"
if [ ! -x "$PICAT" ]; then
    echo "FAIL: picat binary not found at $PICAT"
    exit 1
fi
command -v curl > /dev/null || { echo "FAIL: curl not on PATH"; exit 1; }

# Picat caches each imported module's .qi in the MAIN SCRIPT's directory
# (the examples live in exs/webserver/, so their runs cache webserver.qi /
# mustache.qi / sock.qi / jsonx.qi there), and a stale cache SHADOWS an edited
# lib2/*.pi with no freshness check -- clear the webserver/mustache caches so
# this run always compiles the current sources.
rm -f "$SRC/exs/webserver/webserver.qi" "$SRC/exs/webserver/mustache.qi" \
      "$SRC/lib2/webserver.qi" "$SRC/lib2/mustache.qi" \
      "$SRC/test/webserver.qi" "$SRC/test/mustache.qi" \
      "$SRC/scratch/webserver.qi" "$SRC/scratch/mustache.qi"

PASS=0; FAIL=0; FAILED=""
LOG="$SRC/scratch/webserver_integration"
mkdir -p "$LOG"

pass() { PASS=$((PASS+1)); echo "PASS: $1"; }
fail() { FAIL=$((FAIL+1)); FAILED="$FAILED $1"; echo "FAIL: $1"; }

# wait_up PORT -- poll until the server answers (up to ~5 s)
wait_up() {
    P=$1
    for _ in $(seq 50); do
        curl -s -m 2 -o /dev/null "http://127.0.0.1:$P/" 2>/dev/null && return 0
        sleep 0.1
    done
    return 1
}

# ---- hello.pi ----------------------------------------------------------
HP=$((PORT_BASE + RANDOM % 100))
PICATPATH="$SRC/lib2:$SRC/lib" "$PICAT" "$SRC/exs/webserver/hello.pi" "$HP" \
    > "$LOG/hello.log" 2>&1 &
HSRV=$!
if wait_up "$HP"; then
    BODY=$(curl -s -m 5 "http://127.0.0.1:$HP/")
    if echo "$BODY" | grep -q "Hello, world" && echo "$BODY" | grep -q 'class="lead"'; then
        pass "hello: GET / (component HTML)"
    else
        fail "hello: GET / ($BODY)"
    fi
    GREET=$(curl -s -m 5 "http://127.0.0.1:$HP/hello/World")
    GCODE=$(curl -s -m 5 -o /dev/null -w "%{http_code}" "http://127.0.0.1:$HP/hello/World")
    if [ "$GCODE" = "200" ] && echo "$GREET" | grep -q "Hi, World!"; then
        pass "hello: GET /hello/World (variable segment)"
    else
        fail "hello: greet ($GCODE $GREET)"
    fi
    QGREET=$(curl -s -m 5 "http://127.0.0.1:$HP/hello?who=Bsmr")
    QGCODE=$(curl -s -m 5 -o /dev/null -w "%{http_code}" "http://127.0.0.1:$HP/hello?who=Bsmr")
    if [ "$QGCODE" = "200" ] && echo "$QGREET" | grep -q "Hi, Bsmr"; then
        pass "hello: form submission /hello?who=Bsmr"
    else
        fail "hello: query greet ($QGCODE $QGREET)"
    fi
    if echo "$BODY" | grep -q 'action="/hello"' && echo "$BODY" | grep -q '<input name="who" placeholder'; then
        pass "hello: home form (GET /hello, input, button)"
    else
        fail "hello: home form missing ($BODY)"
    fi
    NOPE=$(curl -s -m 5 "http://127.0.0.1:$HP/nope")
    C404=$(curl -s -m 5 -o /dev/null -w "%{http_code}" "http://127.0.0.1:$HP/nope")
    C405=$(curl -s -m 5 -o /dev/null -w "%{http_code}" -X POST "http://127.0.0.1:$HP/")
    if [ "$C404" = "404" ] && [ "$C405" = "405" ]; then
        pass "hello: 404 unknown path / 405 wrong method"
    else
        fail "hello: status codes (404=$C404 405=$C405 $NOPE)"
    fi
else
    fail "hello: server did not come up on $HP"
    tail -5 "$LOG/hello.log"
fi
kill $HSRV 2>/dev/null; wait $HSRV 2>/dev/null

# ---- todo.pi (runs from exs/webserver so templates/ resolves) ----------
TP=$((PORT_BASE + 100 + RANDOM % 100))
( cd "$SRC/exs/webserver" && exec env PICATPATH="$SRC/lib2:$SRC/lib" \
      "$PICAT" todo.pi "$TP" ) > "$LOG/todo.log" 2>&1 &
TSRV=$!
if wait_up "$TP"; then
    C1=$(curl -s -m 5 -o /dev/null -w "%{http_code}" -d 'title=milk' "http://127.0.0.1:$TP/todo")
    B2=$(curl -s -m 5 -d 'title=eggs' "http://127.0.0.1:$TP/todo")
    if [ "$C1" = "201" ] && echo "$B2" | grep -q '"id"'; then
        pass "todo: POST form -> 201 {id}"
    else
        fail "todo: POST form ($C1 $B2)"
    fi
    LIST=$(curl -s -m 5 "http://127.0.0.1:$TP/")
    if echo "$LIST" | grep -q "milk" && echo "$LIST" | grep -q "eggs" \
       && echo "$LIST" | grep -q "<nav>"; then
        pass "todo: GET / lists (mustache layout + partial)"
    else
        fail "todo: GET / ($LIST)"
    fi
    J1=$(curl -s -m 5 "http://127.0.0.1:$TP/todo/1")
    if python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d['id']==1 and d['title']=='milk'" "$J1" 2>/dev/null; then
        pass "todo: GET /todo/1 (JSON)"
    else
        fail "todo: GET /todo/1 ($J1)"
    fi
    CJ=$(curl -s -m 5 -o /dev/null -w "%{http_code}" -H 'content-type: application/json' \
            -d '{"title":"json item"}' "http://127.0.0.1:$TP/todo")
    if [ "$CJ" = "201" ]; then
        pass "todo: POST JSON -> 201"
    else
        fail "todo: POST JSON ($CJ)"
    fi
    FR=$(curl -s -m 5 -o /dev/null -w "%{http_code} %{redirect_url}" \
            -d 'title=from form' "http://127.0.0.1:$TP/todo/add")
    LIST2=$(curl -s -m 5 "http://127.0.0.1:$TP/")
    if [ "$FR" = "302 http://127.0.0.1:$TP/" ] && echo "$LIST2" | grep -q "from form" \
       && echo "$LIST2" | grep -q '<form class="add"'; then
        pass "todo: in-app form POST /todo/add -> 302 + refreshed list"
    else
        fail "todo: /todo/add ($FR)"
    fi
    J99=$(curl -s -m 5 "http://127.0.0.1:$TP/todo/99")
    if echo "$J99" | grep -q "not found"; then
        pass "todo: GET /todo/99 (not found)"
    else
        fail "todo: GET /todo/99 ($J99)"
    fi
else
    fail "todo: server did not come up on $TP"
    tail -5 "$LOG/todo.log"
fi
kill $TSRV 2>/dev/null; wait $TSRV 2>/dev/null

# ---- queens.pi ---------------------------------------------------------
QP=$((PORT_BASE + 200 + RANDOM % 100))
PICATPATH="$SRC/lib2:$SRC/lib" "$PICAT" "$SRC/exs/webserver/queens.pi" "$QP" \
    > "$LOG/queens.log" 2>&1 &
QSRV=$!
if wait_up "$QP"; then
    HTML=$(curl -s -m 30 "http://127.0.0.1:$QP/queens?n=6")
    QC=$(echo "$HTML" | grep -o 'Q' | wc -l | tr -d ' ')
    RC=$(echo "$HTML" | grep -c '^\([Q.]\{6\}\)$' || true)
    if [ "$QC" = "6" ] && [ "$RC" = "6" ] && echo "$HTML" | grep -q "solution:"; then
        pass "queens: HTML board (n=6)"
    else
        fail "queens: HTML board (Q=$QC rows=$RC)"
    fi
    JSON=$(curl -s -m 30 "http://127.0.0.1:$QP/queens?n=6&fmt=json")
    if python3 - "$JSON" <<'EOF'
import json, sys
d = json.loads(sys.argv[1])
qs = d["solution"]
assert d["n"] == 6 and len(qs) == 6, d
assert sorted(qs) == list(range(1, 7)), d
assert all(abs(qs[i]-qs[j]) != j-i for i in range(6) for j in range(i+1, 6)), d
EOF
    then
        pass "queens: JSON (n=6, valid solution)"
    else
        fail "queens: JSON ($JSON)"
    fi
    NOSOL=$(curl -s -m 30 "http://127.0.0.1:$QP/queens?n=3")
    BAD=$(curl -s -m 10 -o /dev/null -w "%{http_code}" "http://127.0.0.1:$QP/queens?n=300")
    if echo "$NOSOL" | grep -q "no solution for N=3" && [ "$BAD" = "400" ]; then
        pass "queens: no-solution / bad-n (400)"
    else
        fail "queens: no-solution/bad-n (400=$BAD)"
    fi
else
    fail "queens: server did not come up on $QP"
    tail -5 "$LOG/queens.log"
fi
kill $QSRV 2>/dev/null; wait $QSRV 2>/dev/null

# ---- inline.pi (mustache from a Picat string -- no template file) --------
IP=$((PORT_BASE + 300 + RANDOM % 100))
PICATPATH="$SRC/lib2:$SRC/lib" "$PICAT" "$SRC/exs/webserver/inline.pi" "$IP" \
    > "$LOG/inline.log" 2>&1 &
ISRV=$!
if wait_up "$IP"; then
    PAGE=$(curl -s -m 5 "http://127.0.0.1:$IP/")
    if echo "$PAGE" | grep -q "<nav>" \
       && echo "$PAGE" | grep -q 'class="lead"' \
       && echo "$PAGE" | grep -q "<li>plain item</li>" \
       && echo "$PAGE" | grep -q 'a &lt; b &amp; &quot;quoted&quot;' \
       && echo "$PAGE" | grep -q "engine: mustache.pi" \
       && echo "$PAGE" | grep -q "4.0b18"; then
        pass "inline: GET / (partial + raw hole + escaped items + dotted names)"
    else
        fail "inline: GET / ($PAGE)"
    fi
    EMPTY=$(curl -s -m 5 "http://127.0.0.1:$IP/?empty=1")
    if echo "$EMPTY" | grep -q "No items right now" \
       && ! echo "$EMPTY" | grep -q "<li>plain item</li>"; then
        pass "inline: GET /?empty=1 (inverted section)"
    else
        fail "inline: /?empty=1 ($EMPTY)"
    fi
else
    fail "inline: server did not come up on $IP"
    tail -5 "$LOG/inline.log"
fi
kill $ISRV 2>/dev/null; wait $ISRV 2>/dev/null

# ---- showcase.pi (the animated N-queens showcase) ------------------------
SP=$((PORT_BASE + 400 + RANDOM % 100))
( cd "$SRC/exs/webserver" && exec env PICATPATH="$SRC/lib2:$SRC/lib" \
      "$PICAT" showcase.pi "$SP" ) > "$LOG/showcase.log" 2>&1 &
SSRV=$!
if wait_up "$SP"; then
    SPAGE=$(curl -s -m 5 "http://127.0.0.1:$SP/")
    if echo "$SPAGE" | grep -q "<title>N-Queens, animated</title>" \
       && ! echo "$SPAGE" | grep -q "{{" \
       && echo "$SPAGE" | grep -q 'id="board"'; then
        pass "showcase: GET / (template rendered, no leftover holes)"
    else
        fail "showcase: GET /"
    fi
    S6=$(curl -s -m 10 "http://127.0.0.1:$SP/api/solve?n=6")
    if python3 -c "import json,sys; d=json.loads(sys.argv[1]); s=d['solutions']; assert d['count']==len(s)==4; [ (sorted(x)==list(range(1,7)) and all(abs(x[i]-x[j])!=j-i for i in range(6) for j in range(i+1,6))) or sys.exit(1) for x in s ]" "$S6" 2>/dev/null; then
        pass "showcase: GET /api/solve?n=6 (4 valid solutions)"
    else
        fail "showcase: /api/solve?n=6 ($S6)"
    fi
    S3=$(curl -s -m 5 "http://127.0.0.1:$SP/api/solve?n=3" | python3 -c "import json,sys; print(json.load(sys.stdin)['count'])" 2>/dev/null)
    S13=$(curl -s -m 5 -o /dev/null -w "%{http_code}" "http://127.0.0.1:$SP/api/solve?n=13")
    if [ "$S3" = "0" ] && [ "$S13" = "400" ]; then
        pass "showcase: n=3 empty / n=13 -> 400"
    else
        fail "showcase: n=3/n=13 (count=$S3 code=$S13)"
    fi
else
    fail "showcase: server did not come up on $SP"
    tail -5 "$LOG/showcase.log"
fi
kill $SSRV 2>/dev/null; wait $SSRV 2>/dev/null

# ---- bad-handler fixture (a serialize FAIL must not kill the server) -----
BP=$((PORT_BASE + 500 + RANDOM % 100))
PICATPATH="$SRC/lib2:$SRC/lib" "$PICAT" "$SRC/test/webserver_bad_handler.pi" "$BP" \
    > "$LOG/bad.log" 2>&1 &
BSRV=$!
if wait_up "$BP"; then
    BC1=$(curl -s -m 5 -o /dev/null -w "%{http_code}" "http://127.0.0.1:$BP/")
    BC2=$(curl -s -m 5 -o /dev/null -w "%{http_code}" "http://127.0.0.1:$BP/")
    if [ "$BC1" = "500" ] && [ "$BC2" = "500" ]; then
        pass "bad-handler: serialize fail -> 500 twice (server survives)"
    else
        fail "bad-handler: ($BC1 then $BC2)"
    fi
else
    fail "bad-handler: server did not come up on $BP"
    tail -5 "$LOG/bad.log"
fi
kill $BSRV 2>/dev/null; wait $BSRV 2>/dev/null

# ---- catchall.pi --------------------------------------------------------
# route(get, _, not_found) declared LAST matches any path: unknown paths AND
# requests whose handler failed (greet only knows World) land on the
# catchall page, which names the path.
CP=$((PORT_BASE + 600 + RANDOM % 100))
PICATPATH="$SRC/lib2:$SRC/lib" "$PICAT" "$SRC/exs/webserver/catchall.pi" "$CP" \
    > "$LOG/catchall.log" 2>&1 &
CSRV=$!
if wait_up "$CP"; then
    CBODY=$(curl -s -m 30 "http://127.0.0.1:$CP/hello/Bsmr")
    CCODE=$(curl -s -m 30 -o /dev/null -w "%{http_code}" "http://127.0.0.1:$CP/hello/Bsmr")
    WCODE=$(curl -s -m 30 -o /dev/null -w "%{http_code}" "http://127.0.0.1:$CP/hello/World")
    WBODY=$(curl -s -m 30 "http://127.0.0.1:$CP/hello/World")
    NCODE=$(curl -s -m 30 -o /dev/null -w "%{http_code}" "http://127.0.0.1:$CP/nope")
    PCODE=$(curl -s -m 30 -o /dev/null -w "%{http_code}" -X POST "http://127.0.0.1:$CP/")
    if [ "$CCODE" = "404" ] && echo "$CBODY" | grep -q "no route (or a handler failed) for /hello/Bsmr" \
       && [ "$WCODE" = "200" ] && echo "$WBODY" | grep -q "Hi, World!" \
       && [ "$NCODE" = "404" ] \
       && [ "$PCODE" = "405" ]; then
        pass "catchall: failing handler + unknown path -> the catchall page, 405 kept"
    else
        fail "catchall (Bsmr=$CCODE World=$WCODE nope=$NCODE post=$PCODE)"
    fi
else
    fail "catchall: server did not come up on $CP"
    tail -5 "$LOG/catchall.log"
fi
kill $CSRV 2>/dev/null; wait $CSRV 2>/dev/null

echo "== summary: PASS=$PASS FAIL=$FAIL =="
if [ $FAIL -gt 0 ]; then
    echo "failed cases:$FAILED"
    exit 1
fi
echo "ALL PASS"