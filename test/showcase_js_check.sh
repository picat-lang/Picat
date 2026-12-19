#!/bin/sh
# showcase_js_check.sh -- run the showcase page's JavaScript under a fake DOM
# (test/showcase_sim.js): load n=8, switch to n=4, then rapid-cycling of the
# solution pager, asserting board integrity, QUEEN POSITIONS and zero JS
# errors at every step.  The curl-based webserver_integration.sh never
# executes the page JS, so this is the front-end regression check.
# Needs node; skips loudly if node is missing.
cd "$(dirname "$0")/.." || exit 1
if ! command -v node > /dev/null 2>&1; then
    echo "SKIP: node not on PATH -- showcase JS check not run"
    exit 0
fi
exec node test/showcase_sim.js exs/webserver/templates/showcase.html