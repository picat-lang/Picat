#!/bin/sh
# surface_check.sh -- run test/surface_check.pi (the lib2/surface.pi
# primitive check) and fail on any FAIL line.
#
#   sh test/surface_check.sh [PICAT_BIN]
cd "$(dirname "$0")/.." || exit 1
P=${1:-emu/picat}
LOG=scratch/surface_check.log
mkdir -p scratch
PICATPATH=lib2 timeout 120 $P test/surface_check.pi > "$LOG" 2>&1
RC=$?
if [ $RC -ne 0 ]; then
    echo "FAIL: surface_check.pi exited with rc=$RC"
    tail -5 "$LOG"
    exit 1
fi
if grep -q "FAIL" "$LOG"; then
    echo "FAIL: surface_check.pi probes failed"
    grep FAIL "$LOG"
    exit 1
fi
echo "PASS: surface.pi primitives (13 probes)"
