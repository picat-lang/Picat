#!/bin/sh
# webserver_check.sh -- run test/webserver_check.pi (the webserver UNIT check).
#
#   sh test/webserver_check.sh [PICAT_BIN]
#
# cd's to the repo root, removes any stale .qi caches (a stale cache shadows
# lib2/*.pi edits), and runs the unit check -- pure request/dispatch logic, no
# sockets.  The serializer + a live server are exercised by the integration
# phase (exs/webserver + curl); see workinprogress/webserver.md step 6.
#
# The exit status is decided by the ALL PASS marker, NOT by picat's exit
# code: this build exits 0 on an uncaught throw (see the lib2/pb.pi note),
# and a red run fails via throw -- so the marker is the reliable signal
# (the generic_check.sh / miniweb_check.sh convention).
cd "$(dirname "$0")/.." || exit 1
P=${1:-emu/picat}
# Picat caches imported modules' .qi in the MAIN SCRIPT's directory and a
# stale cache shadows edited sources with no freshness check -- clear every
# location an example run or a previous check could have cached them.
rm -f test/webserver.qi test/mustache.qi lib2/webserver.qi lib2/mustache.qi \
      exs/webserver/webserver.qi exs/webserver/mustache.qi \
      scratch/webserver.qi scratch/mustache.qi
mkdir -p scratch
OUT=scratch/webserver_check.out
PICATPATH=.:./lib2 $P test/webserver_check.pi > "$OUT" 2>&1
RC=$?
cat "$OUT"
if [ "$RC" -eq 0 ] && grep -q "^ALL PASS" "$OUT"; then
    exit 0
fi
exit 1