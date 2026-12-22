#!/bin/bash
# make_anyserver_demo.sh -- assemble the standalone anyserver demo of the
# queens_browser page: one folder holding picat_in_browser_anyserver.html
# (as index.html), queens_island.pi and the webasm build, ready to serve
# with ANY webserver (python http.server, nginx, ...).  The folder is a
# build artifact, gitignored like webasm/dist.
#
# Usage:
#     bash test/make_anyserver_demo.sh [TARGET]
#         TARGET default: exs/webserver/anyserver_demo
#
# Needs a webasm build first: bash tools/make_webasm.sh
set -u
cd "$(dirname "$0")/.."
ROOT="$PWD"
TARGET="${1:-$ROOT/exs/webserver/anyserver_demo}"
DIST="$ROOT/webasm/dist"
EXS="$ROOT/exs/webserver"

fail() { echo "make_anyserver_demo: FAIL -- $*" >&2; exit 1; }

for f in picat.js picat.wasm picat.data picat-dom.js; do
    [ -s "$DIST/$f" ] || fail "webasm/dist/$f missing or empty -- run bash tools/make_webasm.sh first"
done
for f in picat_in_browser_anyserver.html queens_island.pi; do
    [ -s "$EXS/$f" ] || fail "exs/webserver/$f missing"
done

mkdir -p "$TARGET"
cp "$EXS/picat_in_browser_anyserver.html" "$TARGET/index.html"
cp "$EXS/queens_island.pi"                "$TARGET/queens_island.pi"
cp "$DIST/picat.js"     "$DIST/picat.wasm" \
   "$DIST/picat.data"   "$DIST/picat-dom.js"  "$TARGET/"

for f in index.html queens_island.pi picat.js picat.wasm picat.data picat-dom.js; do
    [ -s "$TARGET/$f" ] || fail "assembled $TARGET/$f missing or empty"
done

echo "make_anyserver_demo: OK -- $TARGET"
echo "serve it with any webserver, e.g.:"
echo "    python3 -m http.server 8090 --directory $TARGET"
echo "then open http://127.0.0.1:8090/ (index.html)"
