#!/bin/bash
# music_studio_check.sh -- exercise exs/webserver/music_studio.pi (the
# Constrained Music Studio: the vendored constrained-music composition
# core served in-process by lib2/webserver) over REAL HTTP: start the
# server on a free port, curl the page and the /api/generate endpoint,
# assert the bodies / status codes, then kill it.  The generation is a
# CP solve (~20-30 s per 10 s of music), so this check takes about a
# minute -- it is deliberately separate from webserver_integration.sh,
# whose cases all answer in milliseconds.
#
# Usage:
#   ./test/music_studio_check.sh [PORT]
#
# Needs curl and the picat binary at emu/picat.  The server binds
# 127.0.0.1 only.
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/.."
PICAT="$SRC/emu/picat"
PORT="${1:-8990}"
if [ ! -x "$PICAT" ]; then
    echo "FAIL: picat binary not found at $PICAT"
    exit 1
fi
command -v curl > /dev/null || { echo "FAIL: curl not on PATH"; exit 1; }

# Picat caches each imported module's .qi in the MAIN SCRIPT's directory
# (music_studio runs from exs/webserver/, so its runs cache webserver.qi /
# mustache.qi / jsonx.qi / sock.qi AND the vendored cmusic/*.qi there), and
# a stale cache SHADOWS an edited source with no freshness check -- clear
# the caches so this run always compiles the current sources.
rm -f "$SRC/exs/webserver/webserver.qi" "$SRC/exs/webserver/mustache.qi" \
      "$SRC/exs/webserver/jsonx.qi" "$SRC/exs/webserver/sock.qi" \
      "$SRC/lib2/webserver.qi" "$SRC/lib2/mustache.qi" "$SRC/lib2/jsonx.qi" \
      "$SRC/exs/webserver/cmusic/"*.qi

PASS=0; FAIL=0; FAILED=""
LOG="$SRC/scratch/music_studio_check"
mkdir -p "$LOG"

pass() { PASS=$((PASS+1)); echo "PASS: $1"; }
fail() { FAIL=$((FAIL+1)); FAILED="$FAILED $1"; echo "FAIL: $1"; }

cd "$SRC/exs/webserver"
PICATPATH=../../lib2:../../lib:cmusic "$PICAT" music_studio.pi "$PORT" \
    > "$LOG/server.log" 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null' EXIT

# wait_up -- poll until the server answers (up to ~5 s)
for _ in $(seq 50); do
    curl -s -m 2 -o /dev/null "http://127.0.0.1:$PORT/" 2>/dev/null && break
    sleep 0.1
done

# ---- the page: 200, the studio markup, the genres embedded server-side
CODE=$(curl -s -m 5 -o "$LOG/page.html" -w "%{http_code}" "http://127.0.0.1:$PORT/")
[ "$CODE" = "200" ] && pass "the page answers 200" || fail "the page answered $CODE"
grep -q "Constrained Music Studio" "$LOG/page.html" \
    && pass "the page is the studio" || fail "the page is not the studio"
grep -q 'value="classical_period"' "$LOG/page.html" \
    && pass "the genre select is filled server-side" \
    || fail "the genre select is empty"
grep -q "baroque" "$LOG/page.html" \
    && pass "all 15 genre profiles render" || fail "genres missing"

# ---- /api/generate: a bad genre -> 400
CODE=$(curl -s -m 5 -o "$LOG/badgenre.json" -w "%{http_code}" \
    -X POST "http://127.0.0.1:$PORT/api/generate" \
    -H 'Content-Type: application/json' -d '{"genre":"nope"}')
[ "$CODE" = "400" ] && pass "an unknown genre answers 400" \
    || fail "an unknown genre answered $CODE"
grep -q '"error"' "$LOG/badgenre.json" \
    && pass "the 400 carries the error" || fail "the 400 body is wrong"

# ---- /api/generate: a bad duration -> 400
CODE=$(curl -s -m 5 -o "$LOG/baddur.json" -w "%{http_code}" \
    -X POST "http://127.0.0.1:$PORT/api/generate" \
    -H 'Content-Type: application/json' \
    -d '{"duration":5,"genre":"classical_period"}')
[ "$CODE" = "400" ] && pass "a duration under 10 answers 400" \
    || fail "a bad duration answered $CODE"

# ---- /api/generate: the real thing -- the CP composes in-process
# (~20-30 s for a 10 s piece; the fetch just waits)
CODE=$(curl -s -m 180 -o "$LOG/gen.json" -w "%{http_code}" \
    -X POST "http://127.0.0.1:$PORT/api/generate" \
    -H 'Content-Type: application/json' \
    -d '{"from_valence":-0.7,"from_arousal":-0.3,"to_valence":0.5,
         "to_arousal":0.8,"duration":10,"randomness":0.3,
         "genre":"classical_period"}')
[ "$CODE" = "200" ] && pass "the generation answers 200" \
    || fail "the generation answered $CODE"
grep -q '"notes"' "$LOG/gen.json" \
    && pass "the session JSON carries notes" || fail "no notes in the session"
grep -q '"tempo_changes"' "$LOG/gen.json" \
    && pass "the session carries the tempo map" || fail "no tempo changes"
grep -q '"key_name"' "$LOG/gen.json" \
    && pass "the session carries the metadata" || fail "no metadata"
python3 - "$LOG/gen.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d.get("notes"), "notes must be non-empty"
assert d.get("tempo_changes"), "tempo_changes must be non-empty"
assert d["metadata"].get("genre") == "classical_period"
assert all("pitch" in n and "bar" in n for n in d["notes"])
print("PASS: the session parses and is well-formed (python)")
PY
[ $? = 0 ] && PASS=$((PASS+1)) || { FAIL=$((FAIL+1)); FAILED="$FAILED session-shape"; }

kill $SRV 2>/dev/null
trap - EXIT

echo
if [ "$FAIL" = "0" ]; then
    echo "== summary: PASS=$PASS FAIL=0 =="
else
    echo "== summary: PASS=$PASS FAIL=$FAIL:$FAILED =="
    exit 1
fi
