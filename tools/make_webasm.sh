#!/bin/bash
# make_webasm.sh -- build the webassembly (wasm32/emscripten) version of
# the experimental Picat branch and verify it against the current commit.
#
# What it does:
#   1. checks the prerequisites (emsdk, node)
#   2. runs the webasm build (webasm/Makefile: the C sources are copied
#      into webasm/build/stage/, the patches are applied to that copy,
#      emcc compiles it into webasm/dist/picat.js + picat.wasm +
#      picat.data; the build-stamp badge and the compiled-in commit are
#      taken from the CURRENT git HEAD)
#   3. verifies the dist:
#      - all four dist files exist
#      - the badge id in dist/index.html is the current HEAD
#      - the compiled-in PICAT_BUILD_COMMIT inside picat.wasm is the
#        current HEAD (a stale id means the stamp mechanism broke)
#      - three example programs run headlessly under node and produce
#        the expected output (exit status 0)
#   4. reports OK or fails with a message
#
# Usage: bash tools/make_webasm.sh
# Output: webasm/dist/{picat.js,picat.wasm,picat.data,index.html}

set -e

REPO=$(cd "$(dirname "$0")/.." && pwd)
WASM="$REPO/webasm"
HEAD12=$(git -C "$REPO" rev-parse HEAD | cut -c1-12)

if [ ! -x "$HOME/emsdk/upstream/emscripten/emcc" ]; then
    echo "FAIL: emcc not found under ~/emsdk; install emsdk and run:"
    echo "  emsdk install latest; emsdk activate latest"
    exit 1
fi
if ! command -v node >/dev/null; then
    echo "FAIL: node not found (needed for the headless verification)"
    exit 1
fi

echo "== building the webasm dist (HEAD $HEAD12) =="
make -C "$WASM" all

for f in picat.js picat.wasm picat.data index.html; do
    if [ ! -f "$WASM/dist/$f" ]; then
        echo "FAIL: dist/$f missing"
        exit 1
    fi
done

if ! grep -q "$HEAD12" "$WASM/dist/index.html"; then
    echo "FAIL: the badge in dist/index.html is not the current HEAD $HEAD12"
    exit 1
fi

if ! grep -q "$HEAD12" "$WASM/dist/picat.wasm"; then
    echo "FAIL: the compiled-in build commit in picat.wasm is not the"
    echo "current HEAD $HEAD12 (a stale stamp -- check the CFLAGS stamp"
    echo "read in webasm/Makefile)"
    exit 1
fi

echo "== headless runs under node =="
for ex in sat_bqueens.pi cp_queens.pi queens.pi; do
    src="$WASM/examples/$ex"
    [ -f "$src" ] || continue
    if node "$WASM/headless/run_pi.js" "$src" >/dev/null 2>&1; then
        echo "  $ex: ok"
    else
        echo "FAIL: $ex did not run on the webasm runtime"
        exit 1
    fi
done

echo "OK: webasm/dist built from HEAD $HEAD12 and verified"
